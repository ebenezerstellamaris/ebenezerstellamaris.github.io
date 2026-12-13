-- Local do evento nos avisos (endereço ou link do Google Maps), dez/2026. Pode rodar mais de uma vez.
alter table public.avisos add column if not exists local text;
select 'ok' as avisos_local;
