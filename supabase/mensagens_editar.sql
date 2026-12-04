-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Editar e apagar a própria mensagem no chat
alter table public.mensagens add column if not exists editado_em timestamptz;
grant select (editado_em) on public.mensagens to authenticated;
grant update (texto) on public.mensagens to authenticated;

drop policy if exists msg_editar on public.mensagens;
create policy msg_editar on public.mensagens for update to authenticated
  using (de = (select auth.uid()) and audio_path is null)
  with check (de = (select auth.uid()));

create or replace function public.mensagens_ao_editar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.texto is distinct from old.texto then new.editado_em := now(); end if;
  return new;
end;
$$;
drop trigger if exists mensagens_ao_editar on public.mensagens;
create trigger mensagens_ao_editar before update on public.mensagens for each row execute function public.mensagens_ao_editar();

select 'ok' as mensagens_editar;
