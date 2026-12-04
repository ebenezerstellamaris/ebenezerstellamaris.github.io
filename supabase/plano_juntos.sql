-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Plano de leitura "lendo juntos": ver quem participa, o progresso de cada um e quem já leu cada dia
create or replace function public.plano_participantes(p_plano bigint)
returns table(user_id uuid, nome text, foto_url text, feitos int, ultimo_dia int, ultima_leitura timestamptz)
language sql stable security definer set search_path = ''
as $$
  select i.user_id, p.nome, p.foto_url,
    (select count(*)::int from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id),
    (select max(m.dia) from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id),
    (select max(m.feito_em) from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id)
  from public.plano_inscricoes i left join public.perfis p on p.id = i.user_id
  where i.plano_id = p_plano and public.aprovado() and public.plano_visivel(p_plano)
  order by 4 desc, p.nome
$$;
create or replace function public.plano_leitores_dia(p_plano bigint, p_dia int)
returns table(user_id uuid, nome text, foto_url text, feito_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select m.user_id, p.nome, p.foto_url, m.feito_em
  from public.plano_marcacoes m left join public.perfis p on p.id = m.user_id
  where m.plano_id = p_plano and m.dia = p_dia and public.aprovado() and public.plano_visivel(p_plano)
  order by m.feito_em
$$;
do $$ declare f text; begin
  foreach f in array array['plano_participantes(bigint)','plano_leitores_dia(bigint,int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
