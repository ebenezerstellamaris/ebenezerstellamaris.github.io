-- =====================================================================
--  Versículos marcados no culto (dez/2026). Pode rodar mais de uma vez.
--  • Na Bíblia do app, o membro seleciona/grifa versículos e vincula a um culto
--    (ex.: o pastor está pregando 2 Timóteo 4:6 no culto de domingo à noite).
--  • Cada um vê só os próprios; aparecem na Agenda (no culto) e no Resumo do culto.
-- =====================================================================
create table if not exists public.biblia_culto (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  data date not null,
  culto_id bigint references public.cultos(id) on delete set null,
  livro text not null check (char_length(livro) between 1 and 12),
  cap int not null check (cap between 1 and 150),
  versos int[] not null check (cardinality(versos) between 1 and 200),
  texto text check (texto is null or char_length(texto) <= 4000),
  criado_em timestamptz not null default now()
);
create index if not exists biblia_culto_user_data on public.biblia_culto(user_id, data);
alter table public.biblia_culto enable row level security;

drop policy if exists bc_ver on public.biblia_culto;
create policy bc_ver on public.biblia_culto for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists bc_inserir on public.biblia_culto;
create policy bc_inserir on public.biblia_culto for insert to authenticated
  with check (user_id = (select auth.uid()) and (select public.aprovado())
              and data between current_date - 60 and current_date + 1);
drop policy if exists bc_apagar on public.biblia_culto;
create policy bc_apagar on public.biblia_culto for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.biblia_culto from anon, authenticated;
grant select, delete on public.biblia_culto to authenticated;
grant insert (data, culto_id, livro, cap, versos, texto) on public.biblia_culto to authenticated;
grant select, insert, update, delete on public.biblia_culto to service_role;

create or replace function public.biblia_culto_antes()
returns trigger language plpgsql set search_path = ''
as $$ begin new.user_id := (select auth.uid()); new.criado_em := now(); return new; end; $$;
drop trigger if exists biblia_culto_antes on public.biblia_culto;
create trigger biblia_culto_antes before insert on public.biblia_culto for each row execute function public.biblia_culto_antes();

select 'biblia_culto_ok' as status;
