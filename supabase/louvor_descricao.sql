-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

update public.ministerios set descricao = 'Conduzimos a igreja em adoração nos cultos.'
where nome ilike '%louvor%' and descricao ilike 'Conduz a igreja em adoração nos cultos%';
select nome, descricao from public.ministerios where nome ilike '%louvor%';
