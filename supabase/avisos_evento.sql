-- Avisos com data, hora e imagem (opcionais)
alter table public.avisos add column if not exists data_evento date;
alter table public.avisos add column if not exists hora_evento time;
alter table public.avisos add column if not exists imagem_url text;
select 'ok' as avisos_evento;
