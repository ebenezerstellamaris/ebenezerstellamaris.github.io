-- =====================================================================
--  Editores do Louvor (dez/2026). Pode rodar mais de uma vez.
--  Além dos administradores, podem cadastrar/editar/apagar músicas e repertórios:
--  - quem estiver na tabela louvor_editores (ex.: Glauber Amaral)
--  - os líderes do ministério de Louvor
-- =====================================================================
create table if not exists public.louvor_editores (
  user_id uuid primary key references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now()
);
alter table public.louvor_editores enable row level security;
drop policy if exists le_admin on public.louvor_editores;
create policy le_admin on public.louvor_editores for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, insert, delete on public.louvor_editores to authenticated;

create or replace function public.pode_louvor()
returns boolean language sql stable security definer set search_path = ''
as $$
  select (select auth.uid()) is not null and (
    public.is_admin()
    or exists (select 1 from public.louvor_editores e where e.user_id = (select auth.uid()))
    or exists (select 1 from public.ministerios m where m.nome ilike '%louvor%' and public.eh_lider(m.id)));
$$;
revoke all on function public.pode_louvor() from public, anon;
grant execute on function public.pode_louvor() to authenticated;

do $$ declare t text; begin
  foreach t in array array['musicas','repertorios','repertorio_musicas'] loop
    execute format('drop policy if exists %I on public.%I', t||'_admin_inserir', t);
    execute format('create policy %I on public.%I for insert to authenticated with check ((select public.pode_louvor()))', t||'_admin_inserir', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_editar', t);
    execute format('create policy %I on public.%I for update to authenticated using ((select public.pode_louvor())) with check ((select public.pode_louvor()))', t||'_admin_editar', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_apagar', t);
    execute format('create policy %I on public.%I for delete to authenticated using ((select public.pode_louvor()))', t||'_admin_apagar', t);
  end loop; end $$;

-- Glauber Amaral
insert into public.louvor_editores (user_id)
select id from public.perfis where nome ilike 'glauber%amaral%' on conflict do nothing;

select 'louvor_editores_ok' as status,
  (select string_agg(p.nome, ', ') from public.louvor_editores e join public.perfis p on p.id = e.user_id) as editores;
