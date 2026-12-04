-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
-- 1) Cadastro único: a mesma pessoa não cria duas contas
--    (mesmo telefone, ou mesmo nome + data de nascimento)
-- 2) Curtida única: cada membro curte uma vez; tocar de novo descurte
-- =====================================================================

-- telefone só com DDD + 8 últimos dígitos (ignora +55 e o 9 extra)
create or replace function public.tel_chave(t text)
returns text language sql immutable set search_path = ''
as $$
  with d as (select regexp_replace(coalesce(t,''), '\D', '', 'g') as n),
       s as (select case when length(n) >= 12 and left(n,2) = '55' then substr(n,3) else n end as n from d)
  select case when length(n) >= 10 then left(n,2) || right(n,8) end from s;
$$;

create or replace function public.nome_chave(t text)
returns text language sql immutable set search_path = ''
as $$
  select nullif(regexp_replace(lower(translate(coalesce(t,''),
    'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇçÑñ',
    'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn')), '[^a-z]+', ' ', 'g'), ' ');
$$;

create or replace function public.mascarar_email(e text)
returns text language sql immutable set search_path = ''
as $$ select left(split_part(e,'@',1), 2) || '•••@' || split_part(e,'@',2); $$;

-- procura outra conta ATIVA (e-mail confirmado ou já entrou) da mesma pessoa
create or replace function public.conta_parecida(p_id uuid, p_nome text, p_tel text, p_nasc date)
returns table (email text, google boolean)
language sql stable security definer set search_path = ''
as $$
  select public.mascarar_email(u.email), coalesce(u.raw_app_meta_data->>'provider','') = 'google'
  from public.perfis p join auth.users u on u.id = p.id
  where p.id <> coalesce(p_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and (u.email_confirmed_at is not null or u.last_sign_in_at is not null)
    and (
      (public.tel_chave(p_tel) is not null and public.tel_chave(p.telefone) = public.tel_chave(p_tel))
      or (p_nasc is not null and p.data_nascimento = p_nasc
          and public.nome_chave(p.nome) is not null and public.nome_chave(p.nome) = public.nome_chave(p_nome))
    )
  order by u.created_at
  limit 1;
$$;
revoke all on function public.conta_parecida(uuid,text,text,date) from public, anon, authenticated;

-- usado na tela "Criar conta", antes de enviar
create or replace function public.verificar_cadastro(p_nome text, p_tel text, p_nasc date)
returns table (email text, google boolean)
language sql stable security definer set search_path = ''
as $$ select * from public.conta_parecida(null, p_nome, p_tel, p_nasc); $$;
revoke all on function public.verificar_cadastro(text,text,date) from public;
grant execute on function public.verificar_cadastro(text,text,date) to anon, authenticated;

-- trava no banco: ao preencher/alterar telefone, nome ou nascimento
create or replace function public.perfis_sem_duplicidade()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  if tg_op = 'UPDATE' and new.telefone is not distinct from old.telefone
     and new.nome is not distinct from old.nome and new.data_nascimento is not distinct from old.data_nascimento then
    return new;
  end if;
  select * into c from public.conta_parecida(new.id, new.nome, new.telefone, new.data_nascimento);
  if found then
    raise exception 'cadastro_duplicado|%|%', c.email, case when c.google then 'google' else 'email' end;
  end if;
  return new;
end;
$$;
drop trigger if exists perfis_sem_duplicidade on public.perfis;
create trigger perfis_sem_duplicidade before update of telefone, nome, data_nascimento on public.perfis
  for each row execute function public.perfis_sem_duplicidade();

-- a pessoa que criou uma conta repetida por engano pode descartá-la
-- (só funciona se a conta for nova, ainda aguardando, e houver outra conta ativa igual)
create or replace function public.descartar_conta_repetida(p_nome text, p_tel text, p_nasc date)
returns boolean language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then return false; end if;
  if public.aprovado() then return false; end if;
  if not exists (select 1 from public.conta_parecida(eu, p_nome, p_tel, p_nasc)) then return false; end if;
  if exists (select 1 from public.posts where autor_id = eu) or exists (select 1 from public.mensagens where de = eu) then return false; end if;
  delete from auth.users where id = eu;
  return true;
exception when others then return false;
end;
$$;
revoke all on function public.descartar_conta_repetida(text,text,date) from public;
grant execute on function public.descartar_conta_repetida(text,text,date) to authenticated;

-- notificações do admin (pendentes, com data do cadastro)
create or replace function public.admin_pendentes()
returns table (id uuid, nome text, foto_url text, telefone text, data_nascimento date, vinculo text, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.telefone, p.data_nascimento, p.vinculo, p.criado_em
  from public.acessos a join public.perfis p on p.id = a.user_id
  where public.is_admin() and a.status = 'pendente'
  order by p.criado_em desc;
$$;
revoke all on function public.admin_pendentes() from public;
grant execute on function public.admin_pendentes() to authenticated;

-- ---------- Curtida única ----------
create or replace function public.curtida(p bigint, quero boolean default null)
returns table (curti boolean, total bigint)
language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid()); tem boolean;
begin
  if eu is null or not public.aprovado() then raise exception 'so_membros'; end if;
  tem := exists (select 1 from public.curtidas c where c.post_id = p and c.user_id = eu);
  if coalesce(quero, not tem) then
    insert into public.curtidas(post_id, user_id) values (p, eu) on conflict do nothing;
    curti := true;
  else
    delete from public.curtidas c where c.post_id = p and c.user_id = eu;
    curti := false;
  end if;
  total := (select count(*) from public.curtidas c where c.post_id = p);
  return next;
end;
$$;
revoke all on function public.curtida(bigint, boolean) from public;
grant execute on function public.curtida(bigint, boolean) to authenticated;

select (select count(*) from public.perfis) as cadastros;
