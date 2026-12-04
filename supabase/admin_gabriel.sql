-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Dá acesso de administrador à conta gabrielbessapr@gmail.com (pedido do Max em 29/11/2026)
insert into public.admins(user_id)
select u.id from auth.users u where lower(u.email) = 'gabrielbessapr@gmail.com'
on conflict do nothing;

select (select count(*) from auth.users where lower(email) = 'gabrielbessapr@gmail.com') as conta_existe,
       string_agg(coalesce(p.nome, u.email), ', ' order by p.nome) as administradores
from public.admins a
left join public.perfis p on p.id = a.user_id
left join auth.users u on u.id = a.user_id;
