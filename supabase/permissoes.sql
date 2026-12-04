-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Permissões do app (projetos novos do Supabase vêm sem nenhuma).
--  As regras de RLS continuam decidindo QUEM vê/altera O QUÊ.
-- =====================================================================
grant usage on schema public to anon, authenticated;

-- Conteúdo público: todos leem; só admin altera (garantido pelo RLS)
grant select on public.configuracoes, public.cultos, public.avisos, public.eventos, public.celulas to anon, authenticated;
grant insert, update, delete on public.configuracoes, public.cultos, public.avisos, public.eventos, public.celulas to authenticated;

-- Membros
grant select, update on public.perfis to authenticated;
grant select on public.admins to authenticated;

-- Pedidos de oração (só o status pode ser alterado)
grant select, insert, delete on public.pedidos_oracao to authenticated;
grant update (status) on public.pedidos_oracao to authenticated;

grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.is_admin() to anon, authenticated;
