-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Grupos no chat: qualquer membro aprovado cria um grupo e coloca pessoas.
-- Quem cria é administrador do grupo (adiciona, remove, renomeia). Todos podem sair.

create table if not exists public.grupos (
  id bigint generated always as identity primary key,
  nome text not null check (char_length(btrim(nome)) between 1 and 60),
  foto_url text,
  criado_por uuid default auth.uid() references auth.users(id) on delete set null,
  criado_em timestamptz not null default now()
);
create table if not exists public.grupo_membros (
  grupo_id bigint not null references public.grupos(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  admin boolean not null default false,
  lido_em timestamptz not null default now(),
  entrou_em timestamptz not null default now(),
  primary key (grupo_id, user_id)
);
create index if not exists grupo_membros_user on public.grupo_membros(user_id);
create table if not exists public.grupo_mensagens (
  id bigint generated always as identity primary key,
  grupo_id bigint not null references public.grupos(id) on delete cascade,
  de uuid not null default auth.uid() references auth.users(id) on delete cascade,
  texto text not null check (char_length(texto) between 1 and 2000),
  criado_em timestamptz not null default now(),
  editado_em timestamptz
);
create index if not exists grupo_mensagens_g on public.grupo_mensagens(grupo_id, criado_em);

alter table public.grupos enable row level security;
alter table public.grupo_membros enable row level security;
alter table public.grupo_mensagens enable row level security;

create or replace function public.eh_do_grupo(g bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.grupo_membros where grupo_id = g and user_id = auth.uid()) $$;
create or replace function public.eh_adm_grupo(g bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.grupo_membros where grupo_id = g and user_id = auth.uid() and admin) $$;
revoke all on function public.eh_do_grupo(bigint) from public, anon;
revoke all on function public.eh_adm_grupo(bigint) from public, anon;
grant execute on function public.eh_do_grupo(bigint) to authenticated;
grant execute on function public.eh_adm_grupo(bigint) to authenticated;

-- leitura direta só para quem está no grupo; alterações de grupo/membros só pelas funções abaixo
drop policy if exists grupos_ver on public.grupos;
create policy grupos_ver on public.grupos for select to authenticated using ((select public.eh_do_grupo(id)));
drop policy if exists gm_ver on public.grupo_membros;
create policy gm_ver on public.grupo_membros for select to authenticated using ((select public.eh_do_grupo(grupo_id)));
drop policy if exists gmsg_ver on public.grupo_mensagens;
create policy gmsg_ver on public.grupo_mensagens for select to authenticated using ((select public.eh_do_grupo(grupo_id)));
drop policy if exists gmsg_inserir on public.grupo_mensagens;
create policy gmsg_inserir on public.grupo_mensagens for insert to authenticated
  with check (de = (select auth.uid()) and (select public.eh_do_grupo(grupo_id)));
drop policy if exists gmsg_editar on public.grupo_mensagens;
create policy gmsg_editar on public.grupo_mensagens for update to authenticated
  using (de = (select auth.uid()) and criado_em > now() - interval '2 minutes')
  with check (de = (select auth.uid()));
drop policy if exists gmsg_apagar on public.grupo_mensagens;
create policy gmsg_apagar on public.grupo_mensagens for delete to authenticated
  using (de = (select auth.uid()) or (select public.eh_adm_grupo(grupo_id)));

-- visitantes (não aprovados) não usam grupos
do $$ declare t text; begin
  foreach t in array array['grupos','grupo_membros','grupo_mensagens'] loop
    execute format('drop policy if exists so_membros on public.%I', t);
    execute format('create policy so_membros on public.%I as restrictive for all to authenticated using ((select public.aprovado())) with check ((select public.aprovado()))', t);
  end loop;
end $$;

-- marca editada e não deixa mudar autor/grupo
create or replace function public.gmsg_ao_editar()
returns trigger language plpgsql set search_path = ''
as $$ begin new.de := old.de; new.grupo_id := old.grupo_id; new.criado_em := old.criado_em;
  if new.texto is distinct from old.texto then new.editado_em := now(); end if; return new; end; $$;
drop trigger if exists gmsg_editar on public.grupo_mensagens;
create trigger gmsg_editar before update on public.grupo_mensagens for each row execute function public.gmsg_ao_editar();

-- ---------- funções ----------
create or replace function public.criar_grupo(p_nome text, p_membros uuid[])
returns bigint language plpgsql security definer set search_path = ''
as $$
declare g bigint;
begin
  if auth.uid() is null or not public.aprovado() then raise exception 'so_membros'; end if;
  insert into public.grupos(nome, criado_por) values (btrim(p_nome), auth.uid()) returning id into g;
  insert into public.grupo_membros(grupo_id, user_id, admin) values (g, auth.uid(), true);
  insert into public.grupo_membros(grupo_id, user_id)
    select g, u from unnest(coalesce(p_membros, '{}')) u
    where u <> auth.uid() and exists(select 1 from auth.users x where x.id = u)
    on conflict do nothing;
  return g;
end $$;

create or replace function public.grupo_adicionar(p_grupo bigint, p_membros uuid[])
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  insert into public.grupo_membros(grupo_id, user_id)
    select p_grupo, u from unnest(coalesce(p_membros, '{}')) u
    where exists(select 1 from auth.users x where x.id = u)
    on conflict do nothing;
end $$;

-- remove alguém (admin do grupo) ou sai do grupo (a própria pessoa)
create or replace function public.grupo_remover(p_grupo bigint, p_user uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if p_user <> auth.uid() and not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  delete from public.grupo_membros where grupo_id = p_grupo and user_id = p_user;
  if not exists(select 1 from public.grupo_membros where grupo_id = p_grupo) then
    delete from public.grupos where id = p_grupo; return;
  end if;
  if not exists(select 1 from public.grupo_membros where grupo_id = p_grupo and admin) then
    update public.grupo_membros set admin = true
     where grupo_id = p_grupo and user_id = (select user_id from public.grupo_membros where grupo_id = p_grupo order by entrou_em limit 1);
  end if;
end $$;

create or replace function public.grupo_editar(p_grupo bigint, p_nome text, p_foto text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  update public.grupos set nome = coalesce(nullif(btrim(p_nome),''), nome), foto_url = p_foto where id = p_grupo;
end $$;

create or replace function public.grupo_tornar_admin(p_grupo bigint, p_user uuid, p_admin boolean)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  update public.grupo_membros set admin = p_admin where grupo_id = p_grupo and user_id = p_user;
  if not exists(select 1 from public.grupo_membros where grupo_id = p_grupo and admin) then
    update public.grupo_membros set admin = true where grupo_id = p_grupo and user_id = auth.uid();
  end if;
end $$;

create or replace function public.grupo_lido(p_grupo bigint)
returns void language sql security definer set search_path = ''
as $$ update public.grupo_membros set lido_em = now() where grupo_id = p_grupo and user_id = auth.uid() $$;

create or replace function public.meus_grupos()
returns table(id bigint, nome text, foto_url text, n_membros int, sou_admin boolean,
              ultima text, ultima_de uuid, ultima_nome text, quando timestamptz, nao_lidas int)
language sql stable security definer set search_path = ''
as $$
  select g.id, g.nome, g.foto_url,
    (select count(*)::int from public.grupo_membros x where x.grupo_id = g.id),
    eu.admin,
    u.texto, u.de, (select p.nome from public.perfis p where p.id = u.de),
    coalesce(u.criado_em, g.criado_em),
    (select count(*)::int from public.grupo_mensagens m where m.grupo_id = g.id and m.de <> auth.uid() and m.criado_em > eu.lido_em)
  from public.grupo_membros eu
  join public.grupos g on g.id = eu.grupo_id
  left join lateral (select m.texto, m.de, m.criado_em from public.grupo_mensagens m where m.grupo_id = g.id order by m.criado_em desc limit 1) u on true
  where eu.user_id = auth.uid() and public.aprovado()
  order by coalesce(u.criado_em, g.criado_em) desc
$$;

create or replace function public.grupo_info(p_grupo bigint)
returns table(user_id uuid, nome text, foto_url text, admin boolean)
language sql stable security definer set search_path = ''
as $$
  select gm.user_id, p.nome, p.foto_url, gm.admin
  from public.grupo_membros gm left join public.perfis p on p.id = gm.user_id
  where gm.grupo_id = p_grupo and public.eh_do_grupo(p_grupo) and public.aprovado()
  order by gm.admin desc, p.nome
$$;

-- mensagens do grupo com o nome e a foto de quem enviou
create or replace function public.grupo_conversa(p_grupo bigint)
returns table(id bigint, de uuid, nome text, foto_url text, texto text, criado_em timestamptz, editado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select * from (
    select m.id, m.de, p.nome, p.foto_url, m.texto, m.criado_em, m.editado_em
    from public.grupo_mensagens m left join public.perfis p on p.id = m.de
    where m.grupo_id = p_grupo and public.eh_do_grupo(p_grupo) and public.aprovado()
    order by m.criado_em desc limit 300) x
  order by criado_em
$$;

do $$ declare f text; begin
  foreach f in array array['criar_grupo(text,uuid[])','grupo_adicionar(bigint,uuid[])','grupo_remover(bigint,uuid)','grupo_editar(bigint,text,text)',
    'grupo_tornar_admin(bigint,uuid,boolean)','grupo_lido(bigint)','meus_grupos()','grupo_info(bigint)','grupo_conversa(bigint)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- notificação no celular para todos do grupo (menos quem enviou)
drop trigger if exists push_grupo_mensagens on public.grupo_mensagens;
create trigger push_grupo_mensagens after insert on public.grupo_mensagens for each row execute function public.push_ao_inserir();
