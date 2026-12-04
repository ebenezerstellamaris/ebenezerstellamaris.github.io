-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Corrige "sem permissão" ao criar plano: o autor sempre vê o próprio plano (checagem direta, sem depender da função)
drop policy if exists pl_ver on public.planos_leitura;
create policy pl_ver on public.planos_leitura for select to authenticated
  using (autor_id = (select auth.uid()) or (select public.plano_visivel(id)));

-- Membros podem enviar capa de plano e foto de grupo (pastas planos/ e grupos/ do bucket fotos)
drop policy if exists fotos_membros_planos_grupos on storage.objects;
create policy fotos_membros_planos_grupos on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] in ('planos','grupos'));
select 'ok' as resultado;
