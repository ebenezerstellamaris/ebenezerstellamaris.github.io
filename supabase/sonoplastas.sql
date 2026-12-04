-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Maxwell e Denis no Ministério de Louvor como Sonoplasta (pedido do Max em 30/11/2026)
insert into public.ministerio_membros (ministerio_id, nome, funcao, user_id)
select m.id, p.nome, 'Sonoplasta', p.id
from public.ministerios m
cross join public.perfis p
where m.nome ilike '%louvor%'
  and p.id in ('4746bba3-cfd5-4e5d-b6bc-a7f76940a205', '74d2cc6c-355f-4c9c-baf2-869c9889e80a')   -- Maxwell e Denis (pelo id, nunca pelo nome)
  and not exists (select 1 from public.ministerio_membros x where x.ministerio_id = m.id and x.user_id = p.id);

select mm.nome, mm.funcao from public.ministerio_membros mm join public.ministerios m on m.id = mm.ministerio_id
where m.nome ilike '%louvor%' order by mm.funcao, mm.nome;
