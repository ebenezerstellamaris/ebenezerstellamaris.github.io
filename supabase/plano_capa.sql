-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Plano de leitura no modelo YouVersion: capa e data de início (leitura em grupo sincronizada)
alter table public.planos_leitura add column if not exists capa_url text;
alter table public.planos_leitura add column if not exists data_inicio date;

drop function if exists public.planos_lista();
create function public.planos_lista()
returns table(id bigint, titulo text, descricao text, n_dias int, autor_id uuid, autor_nome text, autor_foto text,
              destaque boolean, publico boolean, criado_em timestamptz, n_participantes int, inscrito boolean, feitos int,
              capa_url text, data_inicio date, iniciado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select x.id, x.titulo, x.descricao, jsonb_array_length(x.dias), x.autor_id, p.nome, p.foto_url, x.destaque, x.publico, x.criado_em,
    (select count(*)::int from public.plano_inscricoes i where i.plano_id = x.id),
    exists(select 1 from public.plano_inscricoes i where i.plano_id = x.id and i.user_id = auth.uid()),
    (select count(*)::int from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = auth.uid()),
    x.capa_url, x.data_inicio,
    (select i.iniciado_em from public.plano_inscricoes i where i.plano_id = x.id and i.user_id = auth.uid())
  from public.planos_leitura x left join public.perfis p on p.id = x.autor_id
  where auth.uid() is not null and public.plano_visivel(x.id)
  order by x.destaque desc, x.criado_em desc
$$;
revoke all on function public.planos_lista() from public, anon;
grant execute on function public.planos_lista() to authenticated;
select count(*) as colunas from information_schema.columns where table_name='planos_leitura' and column_name in ('capa_url','data_inicio');
