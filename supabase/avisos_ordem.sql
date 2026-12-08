-- Ordem dos avisos escolhida pela administração (dez/2026). Pode rodar mais de uma vez.
alter table public.avisos add column if not exists ordem int;
grant update (ordem) on public.avisos to authenticated;
select count(*) as avisos from public.avisos;
