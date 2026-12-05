-- =====================================================================
--  Revisão de segurança — 2ª rodada (dez/2026). Pode rodar mais de uma vez.
-- =====================================================================

-- 1) Foto de perfil: qualquer conta logada envia a PRÓPRIA foto (na sua pasta, arquivo avatar-*.jpg);
--    o resto do feed continua só para membros aprovados. Capa de plano: qualquer conta logada.
drop policy if exists feed_inserir on storage.objects;
create policy feed_inserir on storage.objects for insert to authenticated
  with check (bucket_id = 'feed' and (storage.foldername(name))[1] = (select auth.uid())::text
    and ((select public.aprovado()) or storage.filename(name) like 'avatar-%.jpg'));
drop policy if exists fotos_membros_planos_grupos on storage.objects;
create policy fotos_membros_planos_grupos on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (
    (storage.foldername(name))[1] = 'planos'
    or ((storage.foldername(name))[1] = 'grupos' and (select public.aprovado()))));

-- 2) Conta repetida: só acusa (e só mostra o e-mail mascarado) quando telefone, nome E nascimento batem juntos
create or replace function public.conta_identica(p_id uuid, p_nome text, p_tel text, p_nasc date)
returns table (email text, google boolean)
language sql stable security definer set search_path = ''
as $$
  select public.mascarar_email(u.email), coalesce(u.raw_app_meta_data->>'provider','') = 'google'
  from public.perfis p join auth.users u on u.id = p.id
  where p.id <> coalesce(p_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and public.tel_chave(p_tel) is not null and p_nasc is not null and public.nome_chave(p_nome) is not null
    and (u.email_confirmed_at is not null or u.last_sign_in_at is not null)
    and public.tel_chave(p.telefone) = public.tel_chave(p_tel)
    and p.data_nascimento = p_nasc
    and public.nome_chave(p.nome) = public.nome_chave(p_nome)
  order by u.created_at
  limit 1;
$$;
revoke all on function public.conta_identica(uuid,text,text,date) from public, anon, authenticated;

create or replace function public.perfis_sem_duplicidade()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  if tg_op = 'UPDATE' and new.telefone is not distinct from old.telefone
     and new.nome is not distinct from old.nome and new.data_nascimento is not distinct from old.data_nascimento then
    return new;
  end if;
  select * into c from public.conta_identica(new.id, new.nome, new.telefone, new.data_nascimento);
  if found then
    raise exception 'cadastro_duplicado|%|%', c.email, case when c.google then 'google' else 'email' end;
  end if;
  return new;
end;
$$;

create or replace function public.descartar_conta_repetida(p_nome text, p_tel text, p_nasc date)
returns boolean language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then return false; end if;
  if public.aprovado() then return false; end if;
  if not exists (select 1 from public.conta_identica(eu, p_nome, p_tel, p_nasc)) then return false; end if;
  if exists (select 1 from public.posts where autor_id = eu) or exists (select 1 from public.mensagens where de = eu) then return false; end if;
  delete from auth.users where id = eu;
  return true;
exception when others then return false;
end;
$$;
revoke all on function public.descartar_conta_repetida(text,text,date) from public;
grant execute on function public.descartar_conta_repetida(text,text,date) to authenticated;

-- 3) Líder convidado por e-mail já entra como membro (recebe notificações e aparece no ranking)
create or replace function public.aplicar_convite_lider()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.email_confirmed_at is null then return new; end if;
  if exists (select 1 from public.lideres_convite c where lower(c.email) = lower(new.email))
     and exists (select 1 from public.perfis p where p.id = new.id) then
    insert into public.ministerio_lideres (ministerio_id, user_id)
    select c.ministerio_id, new.id from public.lideres_convite c where lower(c.email) = lower(new.email)
    on conflict do nothing;
    insert into public.acessos(user_id, status, decidido_em) values (new.id, 'membro', now())
    on conflict (user_id) do update set status = 'membro', decidido_em = now();
    delete from public.lideres_convite where lower(email) = lower(new.email);
  end if;
  return new;
exception when others then
  return new;
end;
$$;

-- 4) Mensagens de grupo: autor e data sempre do servidor; só o texto é editável
revoke insert, update on public.grupo_mensagens from anon, authenticated;
grant insert (grupo_id, texto), update (texto) on public.grupo_mensagens to authenticated;
create or replace function public.gmsg_ao_inserir()
returns trigger language plpgsql set search_path = ''
as $$ begin new.de := (select auth.uid()); new.criado_em := now(); new.editado_em := null; return new; end; $$;
drop trigger if exists gmsg_inserir on public.grupo_mensagens;
create trigger gmsg_inserir before insert on public.grupo_mensagens for each row execute function public.gmsg_ao_inserir();

-- 5) Instagram: só o @ (letras, números, ponto e _)
alter table public.perfis drop constraint if exists perfis_insta_ok;
alter table public.perfis add constraint perfis_insta_ok check (instagram is null or instagram = '' or instagram ~ '^(-|[A-Za-z0-9._]{1,30})$');

-- 6) Fotos e vídeos só do armazenamento do próprio app
create or replace function public.url_do_app(u text)
returns boolean language sql immutable set search_path = ''
as $$ select u is null or u = '' or u ~ '^https://jrkeqwldnsaadhbyjidi\.supabase\.co/storage/v1/object/public/' $$;
alter table public.posts drop constraint if exists posts_midia_app;
alter table public.posts add constraint posts_midia_app check (public.url_do_app(midia_url));
create or replace function public.midias_do_app(m jsonb)
returns boolean language sql immutable set search_path = ''
as $$ select m is null or not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(m) = 'array' then m else '[]'::jsonb end) e
                                        where not public.url_do_app(e->>'url')) $$;
alter table public.posts drop constraint if exists posts_midias_app;
alter table public.posts add constraint posts_midias_app check (public.midias_do_app(midias));
alter table public.stories drop constraint if exists stories_midia_app;
alter table public.stories add constraint stories_midia_app check (public.url_do_app(midia_url));
alter table public.grupos drop constraint if exists grupos_foto_app;
alter table public.grupos add constraint grupos_foto_app check (public.url_do_app(foto_url));
alter table public.planos_leitura drop constraint if exists planos_capa_app;
alter table public.planos_leitura add constraint planos_capa_app check (public.url_do_app(capa_url));

-- 7) Stories com mais de 7 dias: a limpeza agora apaga também o arquivo (feita pela função "push", tipo limpar_stories)
create or replace function public.stories_para_limpar()
returns table (id bigint, midia_url text)
language sql stable security definer set search_path = ''
as $$ select s.id, s.midia_url from public.stories s where s.criado_em < now() - interval '7 days' order by s.id limit 200 $$;
revoke all on function public.stories_para_limpar() from public, anon, authenticated;
grant execute on function public.stories_para_limpar() to service_role;
select cron.unschedule('stories_limpeza') where exists (select 1 from cron.job where jobname = 'stories_limpeza');
select cron.unschedule('stories_limpeza_arquivos') where exists (select 1 from cron.job where jobname = 'stories_limpeza_arquivos');
select cron.schedule('stories_limpeza_arquivos', '17 * * * *', $c$ select public.push_chamar('limpar_stories', 0) $c$);

select 'revisao2_ok' as status;
