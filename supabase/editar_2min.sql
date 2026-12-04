-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Mensagem só pode ser editada até 2 minutos depois do envio (apagar continua liberado)
drop policy if exists msg_editar on public.mensagens;
create policy msg_editar on public.mensagens for update to authenticated
  using (de = (select auth.uid()) and audio_path is null and criado_em > now() - interval '2 minutes')
  with check (de = (select auth.uid()));
select 'ok' as editar_2min;
