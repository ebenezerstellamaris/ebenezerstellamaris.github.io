-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
-- Liberação de acesso de membro
-- Quem se cadastra fica "pendente" até um administrador liberar.
-- Pendentes e visitantes NÃO veem: feed, stories, membros, mensagens,
-- aniversariantes e EBD. Veem avisos, eventos, cultos, Bíblia etc.
--
-- ATENÇÃO para arquivos futuros: as funções feed, comentarios_do_post,
-- diretorio, stories_ativos, aniversariantes, minhas_conversas,
-- perfil_basico e materiais_lista agora são "portões" que chamam a
-- versão *_base. Para mudar a lógica, altere a função *_base.
-- =====================================================================

create table if not exists public.acessos (
  user_id uuid primary key references public.perfis(id) on delete cascade,
  status text not null default 'pendente' check (status in ('pendente','membro','visitante')),
  decidido_por uuid,
  decidido_em timestamptz
);
alter table public.acessos enable row level security;
revoke all on public.acessos from anon, authenticated;
grant select on public.acessos to authenticated;
drop policy if exists acessos_admin_ver on public.acessos;
create policy acessos_admin_ver on public.acessos for select to authenticated using ((select public.is_admin()));

-- Quem já está cadastrado hoje continua como membro
insert into public.acessos(user_id, status, decidido_em)
select id, 'membro', now() from public.perfis
on conflict (user_id) do nothing;

create or replace function public.aprovado()
returns boolean language sql stable security definer set search_path = ''
as $$
  select (select auth.uid()) is not null and (
    public.is_admin() or public.lidera_algum()
    or exists (select 1 from public.acessos a where a.user_id = (select auth.uid()) and a.status = 'membro'));
$$;
revoke all on function public.aprovado() from public;
grant execute on function public.aprovado() to authenticated, anon;

create or replace function public.meu_acesso()
returns text language sql stable security definer set search_path = ''
as $$
  select case when public.aprovado() then 'membro'
              else coalesce((select a.status from public.acessos a where a.user_id = (select auth.uid())), 'pendente') end;
$$;
revoke all on function public.meu_acesso() from public;
grant execute on function public.meu_acesso() to authenticated;

-- ---------- Avisos por notificação (usa a função "push") ----------
create or replace function public.push_chamar_ref(tipo text, ref text)
returns void language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  select * into c from public.push_config where id = 1;
  if c is null or c.vapid_privada is null then return; end if;
  perform net.http_post(
    url := c.url || '/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json','x-segredo', c.segredo),
    body := jsonb_build_object('tipo', tipo, 'ref', ref)
  );
exception when others then null;
end;
$$;
revoke all on function public.push_chamar_ref(text,text) from public, anon, authenticated;

-- Novo cadastro: entra como pendente e avisa os administradores
create or replace function public.acesso_novo_perfil()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.acessos(user_id, status) values (new.id, 'pendente') on conflict (user_id) do nothing;
  perform public.push_chamar_ref('cadastro', new.id::text);
  return new;
end;
$$;
drop trigger if exists acesso_novo_perfil on public.perfis;
create trigger acesso_novo_perfil after insert on public.perfis for each row execute function public.acesso_novo_perfil();

-- Administrador decide
create or replace function public.admin_definir_acesso(u uuid, s text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare antes text;
begin
  if not public.is_admin() then raise exception 'so_admin'; end if;
  if s not in ('pendente','membro','visitante') then raise exception 'status_invalido'; end if;
  select status into antes from public.acessos where user_id = u;
  insert into public.acessos(user_id, status, decidido_por, decidido_em) values (u, s, (select auth.uid()), now())
  on conflict (user_id) do update set status = excluded.status, decidido_por = excluded.decidido_por, decidido_em = excluded.decidido_em;
  if s = 'membro' and coalesce(antes,'') <> 'membro' then perform public.push_chamar_ref('liberado', u::text); end if;
end;
$$;
revoke all on function public.admin_definir_acesso(uuid,text) from public;
grant execute on function public.admin_definir_acesso(uuid,text) to authenticated;

-- ---------- Portões nas funções de leitura ----------
do $$
declare f record; chamada text;
begin
  for f in
    select p.oid, p.proname, p.pronargs, pg_get_function_arguments(p.oid) as args,
           pg_get_function_identity_arguments(p.oid) as idargs, pg_get_function_result(p.oid) as res, p.provolatile
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('feed','comentarios_do_post','diretorio','stories_ativos','aniversariantes','minhas_conversas','perfil_basico','materiais_lista')
  loop
    if exists (select 1 from pg_proc p2 join pg_namespace n2 on n2.oid = p2.pronamespace
               where n2.nspname = 'public' and p2.proname = f.proname || '_base'
                 and pg_get_function_identity_arguments(p2.oid) = f.idargs) then
      continue;  -- já tem portão
    end if;
    execute format('alter function public.%I(%s) rename to %I', f.proname, f.idargs, f.proname || '_base');
    execute format('revoke all on function public.%I(%s) from public, anon, authenticated', f.proname || '_base', f.idargs);
    select string_agg('$' || i, ', ') into chamada from generate_series(1, f.pronargs) i;
    execute format(
      'create function public.%I(%s) returns %s language sql %s security definer set search_path = '''' as $w$ select * from public.%I(%s) where public.aprovado() $w$',
      f.proname, f.args, f.res, case f.provolatile when 'v' then 'volatile' else 'stable' end,
      f.proname || '_base', coalesce(chamada, ''));
    execute format('revoke all on function public.%I(%s) from public', f.proname, f.idargs);
    execute format('grant execute on function public.%I(%s) to authenticated', f.proname, f.idargs);
  end loop;
end $$;

-- ---------- Tabelas da área de membros ----------
do $$
declare t text;
begin
  foreach t in array array['posts','comentarios','curtidas','stories','mensagens','materiais'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop policy if exists so_membros on public.%I', t);
      execute format('create policy so_membros on public.%I as restrictive for all to authenticated using ((select public.aprovado())) with check ((select public.aprovado()))', t);
    end if;
  end loop;
end $$;

select (select count(*) from public.acessos where status = 'membro') as membros_liberados,
       (select count(*) from pg_proc where proname like '%\_base') as portoes;
