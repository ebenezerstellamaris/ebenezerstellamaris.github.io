-- =====================================================================
--  (dez/2026) Fotos das equipes dos ministérios + relatório de dízimos visível ao Max. Pode rodar mais de uma vez.
-- =====================================================================
-- foto do perfil de cada pessoa ligada a uma equipe de ministério (para todos os membros verem na equipe)
create or replace function public.ministerio_fotos()
returns table (user_id uuid, foto_url text)
language sql stable security definer set search_path = ''
as $$
  select distinct mm.user_id, p.foto_url
  from public.ministerio_membros mm join public.perfis p on p.id = mm.user_id
  where public.aprovado() and mm.user_id is not null and p.foto_url is not null and p.foto_url <> '';
$$;
revoke all on function public.ministerio_fotos() from public, anon;
grant execute on function public.ministerio_fotos() to authenticated;

-- relatório de dízimos: pastores, Dora e o Max (criador do app, para conferir). O Max continua fora da lista de quem contribuiu.
create or replace function public.dizimos_relatorio(ini date, fim date)
returns table (user_id uuid, nome text, foto_url text, tipo text, valor numeric, vezes bigint)
language sql stable security definer set search_path = ''
as $$
  select r.user_id, p.nome, p.foto_url, r.tipo, sum(r.valor), count(*)
  from public.pix_registros r left join public.perfis p on p.id = r.user_id
  where (public.eh_aprovador() or (select auth.uid()) = '4746bba3-cfd5-4e5d-b6bc-a7f76940a205')
    and r.criado_em >= (ini::timestamp at time zone 'America/Sao_Paulo')
    and r.criado_em <  ((fim + 1)::timestamp at time zone 'America/Sao_Paulo')
    and r.user_id <> '4746bba3-cfd5-4e5d-b6bc-a7f76940a205'
  group by r.user_id, p.nome, p.foto_url, r.tipo;
$$;

select (select count(*) from public.ministerio_membros where user_id is not null) as equipe_com_conta,
       (select count(*) from public.pix_registros) as pix_registrados;
