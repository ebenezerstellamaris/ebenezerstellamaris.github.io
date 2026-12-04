-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Avisos com data, hora e imagem (opcionais)
alter table public.avisos add column if not exists data_evento date;
alter table public.avisos add column if not exists hora_evento time;
alter table public.avisos add column if not exists imagem_url text;
select 'ok' as avisos_evento;
