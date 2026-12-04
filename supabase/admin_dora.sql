-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Dá acesso de administrador a Dora Leão (pedido do Max em 29/11/2026)
-- Pelo id da conta (o nome pode ser trocado por qualquer pessoa, então nunca usar nome aqui)
insert into public.admins(user_id) values ('687e5f3c-cf26-40ea-9ad5-8029daf053bc')
on conflict do nothing;

-- confere quem é administrador agora
select p.nome, u.email from public.admins a
join public.perfis p on p.id = a.user_id
left join auth.users u on u.id = a.user_id
order by p.nome;
