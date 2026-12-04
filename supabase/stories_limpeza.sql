-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Stories: some exatamente 24 h depois de postado e o arquivo é apagado para liberar espaço
-- 1) a lista de stories só traz os das últimas 24 h (reforço da regra)
create or replace function public.stories_ativos_base()
returns table (id bigint, autor_id uuid, autor_nome text, autor_foto text, midia_url text, midia_tipo text,
               legenda text, criado_em timestamptz, meu boolean)
language sql stable security definer set search_path = ''
as $$
  select s.id, s.autor_id, a.nome, a.foto_url, s.midia_url, s.midia_tipo, s.legenda, s.criado_em,
         s.autor_id = (select auth.uid())
  from public.stories s join public.perfis a on a.id = s.autor_id
  where (select auth.uid()) is not null and s.criado_em > now() - interval '24 hours'
  order by s.criado_em;
$$;

-- 2) meus stories vencidos (para o app apagar o arquivo e o registro)
create or replace function public.meus_stories_vencidos()
returns table (id bigint, midia_url text)
language sql stable security definer set search_path = ''
as $$ select s.id, s.midia_url from public.stories s
      where s.autor_id = (select auth.uid()) and s.criado_em <= now() - interval '24 hours' $$;
revoke all on function public.meus_stories_vencidos() from public, anon;
grant execute on function public.meus_stories_vencidos() to authenticated;

-- 3) limpeza automática de hora em hora dos registros com mais de 7 dias (se o autor não abriu o app)
create extension if not exists pg_cron;
select cron.unschedule('stories_limpeza') where exists (select 1 from cron.job where jobname = 'stories_limpeza');
select cron.schedule('stories_limpeza', '17 * * * *', $$delete from public.stories where criado_em < now() - interval '7 days'$$);

select (select count(*) from public.stories where criado_em > now() - interval '24 hours') as ativos,
       (select count(*) from public.stories where criado_em <= now() - interval '24 hours') as vencidos;
