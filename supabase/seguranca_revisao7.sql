-- =====================================================================
--  Revisão — 9ª rodada (dez/2026). Pode rodar mais de uma vez.
--  Quem vira líder de ministério (por convite ou pelo admin) passa a ser membro liberado:
--  recebe as notificações de membro e entra na Caminhada (ranking).
-- =====================================================================
create or replace function public.lider_vira_membro()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  insert into public.acessos(user_id, status, decidido_em) values (new.user_id, 'membro', now())
  on conflict (user_id) do update set status = 'membro', decidido_em = now() where public.acessos.status <> 'membro';
  return new;
exception when others then return new;
end; $$;
revoke all on function public.lider_vira_membro() from public, anon, authenticated;
drop trigger if exists lider_vira_membro on public.ministerio_lideres;
create trigger lider_vira_membro after insert on public.ministerio_lideres for each row execute function public.lider_vira_membro();

select 'revisao7_ok' as status;
