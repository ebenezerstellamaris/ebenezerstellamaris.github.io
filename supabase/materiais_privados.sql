-- =====================================================================
--  Materiais da EBD protegidos (dez/2026). Pode rodar mais de uma vez.
--  • O bucket "materiais" deixa de ser público: o link direto do arquivo para de funcionar.
--  • O app gera um link temporário (4 horas) só para quem está logado.
-- =====================================================================
update storage.buckets set public = false where id = 'materiais';

-- quem está logado pode ler (é o que permite gerar o link temporário)
drop policy if exists materiais_arq_ler on storage.objects;
create policy materiais_arq_ler on storage.objects for select to authenticated
  using (bucket_id = 'materiais');

select id, public from storage.buckets where id = 'materiais';
