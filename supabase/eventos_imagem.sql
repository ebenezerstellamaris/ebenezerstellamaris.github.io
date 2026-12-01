-- Imagem opcional do evento (aparece ao lado do evento na Agenda da Semana)
alter table public.eventos add column if not exists imagem_url text;
