-- =====================================================================
--  Revisão — 12ª rodada (dez/2026). Pode rodar mais de uma vez.
--  "Eu vou" para visitante/pendente: vê o total e a própria confirmação (e pode desmarcar);
--  nomes e fotos dos outros só para quem já é membro, e só de quem já foi liberado.
-- =====================================================================
create or replace function public.quem_vai(ini date, fim date)
returns table(tipo text, ref_id bigint, data date, total bigint, eu boolean, pessoas jsonb)
language sql stable security definer set search_path = ''
as $$
  select 'culto', p.culto_id, p.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         coalesce(jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
                  filter (where pf.id = (select auth.uid()) or (public.aprovado() and public.liberado(pf.id))), '[]'::jsonb)
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id
  where p.data between ini and fim and (select auth.uid()) is not null
  group by p.culto_id, p.data
  union all
  select 'evento', e.id, e.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         coalesce(jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
                  filter (where pf.id = (select auth.uid()) or (public.aprovado() and public.liberado(pf.id))), '[]'::jsonb)
  from public.evento_presencas p join public.eventos e on e.id = p.evento_id join public.perfis pf on pf.id = p.user_id
  where e.data between ini and fim and (select auth.uid()) is not null
    and (coalesce(e.visibilidade, 'membros') <> 'admin' or public.is_admin())
  group by e.id, e.data;
$$;

select 'revisao9_ok' as status;
