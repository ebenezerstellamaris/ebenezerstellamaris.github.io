-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Lista de quem curtiu uma publicação (só para membros liberados)
create or replace function public.quem_curtiu(p bigint)
returns table (id uuid, nome text, foto_url text, quando timestamptz)
language sql stable security definer set search_path = ''
as $$
  select pf.id, pf.nome, pf.foto_url, c.criado_em
  from public.curtidas c join public.perfis pf on pf.id = c.user_id
  where c.post_id = p and public.aprovado()
  order by c.criado_em desc
  limit 500;
$$;
revoke all on function public.quem_curtiu(bigint) from public;
grant execute on function public.quem_curtiu(bigint) to authenticated;
select 'ok' as quem_curtiu;
