-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Stories dos membros (somem em 24 h) e convite de líder por e-mail
--  (rodar depois de disponibilidade.sql; pode rodar mais de uma vez)
-- =====================================================================

-- ---------- Stories ----------
create table if not exists public.stories (
  id bigint generated always as identity primary key,
  autor_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  midia_url text not null,
  midia_tipo text not null check (midia_tipo in ('imagem','video')),
  legenda text check (legenda is null or char_length(legenda) <= 200),
  criado_em timestamptz not null default now()
);
create index if not exists stories_criado_idx on public.stories(criado_em desc);

create or replace function public.stories_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.autor_id := (select auth.uid());
  new.criado_em := now();
  return new;
end;
$$;
drop trigger if exists stories_antes on public.stories;
create trigger stories_antes before insert on public.stories for each row execute function public.stories_antes();

alter table public.stories enable row level security;
drop policy if exists stories_inserir on public.stories;
create policy stories_inserir on public.stories for insert to authenticated with check (autor_id = (select auth.uid()));
drop policy if exists stories_apagar on public.stories;
create policy stories_apagar on public.stories for delete to authenticated using (autor_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists stories_ver_id on public.stories;
create policy stories_ver_id on public.stories for select to authenticated using (true);
revoke all on public.stories from anon, authenticated;
grant insert (midia_url, midia_tipo, legenda) on public.stories to authenticated;
grant delete on public.stories to authenticated;
grant select (id) on public.stories to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Stories das últimas 24 horas (só para quem está logado)
create or replace function public.stories_ativos()
returns table (id bigint, autor_id uuid, autor_nome text, autor_foto text, midia_url text, midia_tipo text,
               legenda text, criado_em timestamptz, meu boolean)
language sql stable security definer set search_path = ''
as $$
  select s.id, s.autor_id, a.nome, a.foto_url, s.midia_url, s.midia_tipo, s.legenda, s.criado_em,
         s.autor_id = (select auth.uid())
  from public.stories s join public.perfis a on a.id = s.autor_id
  where (select auth.uid()) is not null and s.criado_em > now() - interval '24 hours'
  order by s.criado_em;
$$;
revoke all on function public.stories_ativos() from public;
grant execute on function public.stories_ativos() to authenticated;

-- ---------- Convite de líder: vira líder ao criar a conta ----------
create table if not exists public.lideres_convite (
  email text not null,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  primary key (email, ministerio_id)
);
alter table public.lideres_convite enable row level security;
drop policy if exists convite_admin on public.lideres_convite;
create policy convite_admin on public.lideres_convite for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, insert, delete on public.lideres_convite to authenticated;

create or replace function public.aplicar_convite_lider()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.ministerio_lideres (ministerio_id, user_id)
  select c.ministerio_id, new.id from public.lideres_convite c
  where lower(c.email) = lower(new.email)
    and exists (select 1 from public.perfis p where p.id = new.id)
  on conflict do nothing;
  delete from public.lideres_convite where lower(email) = lower(new.email);
  return new;
exception when others then
  return new; -- nunca impedir o cadastro
end;
$$;
-- o nome começa com "ao_criar_usuario_" para rodar DEPOIS do gatilho que cria o perfil
drop trigger if exists ao_criar_usuario_z_lider on auth.users;
create trigger ao_criar_usuario_z_lider after insert on auth.users
  for each row execute function public.aplicar_convite_lider();
