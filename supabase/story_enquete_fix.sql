-- =====================================================================
--  Correção (dez/2026): a enquete do story não era salva.
--  A regra que conferia "o story é seu?" lia stories.autor_id, coluna que o app
--  não pode mais ler direto (proteção de privacidade) -> "permission denied".
--  Agora a conferência é feita por uma função do servidor. Pode rodar mais de uma vez.
-- =====================================================================
create or replace function public.story_e_meu(sid bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.stories where id = sid and autor_id = (select auth.uid())) $$;
revoke all on function public.story_e_meu(bigint) from public, anon;
grant execute on function public.story_e_meu(bigint) to authenticated;

drop policy if exists se_inserir on public.story_enquetes;
create policy se_inserir on public.story_enquetes for insert to authenticated
  with check (public.story_e_meu(story_id));

select 'story_enquete_fix_ok' as status;
