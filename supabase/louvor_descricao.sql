update public.ministerios set descricao = 'Conduzimos a igreja em adoração nos cultos.'
where nome ilike '%louvor%' and descricao ilike 'Conduz a igreja em adoração nos cultos%';
select nome, descricao from public.ministerios where nome ilike '%louvor%';
