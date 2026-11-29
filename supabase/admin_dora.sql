-- Dá acesso de administrador a Dora Leão (pedido do Max em 29/11/2026)
insert into public.admins(user_id)
select p.id from public.perfis p
where translate(lower(p.nome),'ãâáàéêíóôõúç','aaaaeeiooouc') like '%dora%leao%'
on conflict do nothing;

-- confere quem é administrador agora
select p.nome, u.email from public.admins a
join public.perfis p on p.id = a.user_id
left join auth.users u on u.id = a.user_id
order by p.nome;
