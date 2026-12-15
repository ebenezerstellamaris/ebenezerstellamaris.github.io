-- =====================================================================
--  Bloco de notas da Bíblia (dez/2026): cada pessoa anota suas dúvidas e
--  reflexões no capítulo ou versículo que está lendo. Só a própria pessoa vê.
--  Pode rodar mais de uma vez.
-- =====================================================================
create table if not exists public.biblia_notas (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  livro text not null,
  cap int not null check (cap between 1 and 150),
  verso int check (verso between 1 and 176),
  verso_fim int check (verso_fim between 1 and 176),
  texto text not null check (char_length(trim(texto)) between 1 and 4000),
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists biblia_notas_cap on public.biblia_notas (user_id, livro, cap);
alter table public.biblia_notas enable row level security;
drop policy if exists notas_minhas on public.biblia_notas;
create policy notas_minhas on public.biblia_notas for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on public.biblia_notas from anon;
grant select, insert, update, delete on public.biblia_notas to authenticated;

create or replace function public.biblia_notas_hora() returns trigger language plpgsql set search_path = '' as $$
begin new.atualizado_em := now(); new.user_id := old.user_id; return new; end $$;
drop trigger if exists biblia_notas_hora on public.biblia_notas;
create trigger biblia_notas_hora before update on public.biblia_notas for each row execute function public.biblia_notas_hora();

select 'biblia_notas_ok' as status, (select count(*) from public.biblia_notas) as notas;
