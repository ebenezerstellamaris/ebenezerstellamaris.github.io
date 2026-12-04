-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Barra de "vida" da disponibilidade: prazo definido pelo líder e resumo (quantos marcaram) para a equipe
create table if not exists public.escala_prazos (
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  mes text not null check (mes ~ '^\d{4}-\d{2}$'),
  prazo date not null,
  primary key (ministerio_id, mes)
);
alter table public.escala_prazos enable row level security;
drop policy if exists prazos_ver on public.escala_prazos;
create policy prazos_ver on public.escala_prazos for select to authenticated using (true);
drop policy if exists prazos_lider on public.escala_prazos;
create policy prazos_lider on public.escala_prazos for all to authenticated
  using (public.is_admin() or exists(select 1 from public.ministerio_lideres l where l.ministerio_id = escala_prazos.ministerio_id and l.user_id = auth.uid()))
  with check (public.is_admin() or exists(select 1 from public.ministerio_lideres l where l.ministerio_id = escala_prazos.ministerio_id and l.user_id = auth.uid()));
grant select, insert, update, delete on public.escala_prazos to authenticated;

-- resumo para quem é da equipe: total, quantos já marcaram no mês e o prazo
create or replace function public.disp_resumo(p_min bigint, p_mes text)
returns table(total int, marcaram int, prazo date)
language sql stable security definer set search_path = ''
as $$
  select
    (select count(*)::int from public.ministerio_membros m where m.ministerio_id = p_min),
    (select count(distinct d.membro_id)::int from public.disponibilidade d join public.ministerio_membros m on m.id = d.membro_id
      where m.ministerio_id = p_min and to_char(d.data, 'YYYY-MM') = p_mes),
    (select x.prazo from public.escala_prazos x where x.ministerio_id = p_min and x.mes = p_mes)
  where exists(select 1 from public.ministerio_membros m where m.ministerio_id = p_min and m.user_id = auth.uid())
     or exists(select 1 from public.ministerio_lideres l where l.ministerio_id = p_min and l.user_id = auth.uid())
     or public.is_admin()
$$;
revoke all on function public.disp_resumo(bigint, text) from public, anon;
grant execute on function public.disp_resumo(bigint, text) to authenticated;
select 'ok' as resultado;
