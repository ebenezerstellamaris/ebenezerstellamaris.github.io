-- Aviso do tipo comunicado (mudança importante, ex.: culto cancelado)
alter table public.avisos add column if not exists comunicado boolean not null default false;
select 'ok' as avisos_comunicado;
