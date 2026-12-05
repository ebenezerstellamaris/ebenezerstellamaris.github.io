-- =====================================================================
--  Notificação para a igreja em toda novidade de interesse geral (dez/2026). Pode rodar mais de uma vez.
--  Já existiam: novo post no feed, novo aviso, nova aula da EBD, stories, louvor, "amanhã tem culto".
--  Agora também: novo evento na agenda, culto novo, mudança de dia/horário de culto e "não haverá culto".
--  (Escalas continuam indo só para quem foi escalado.)
-- =====================================================================
drop trigger if exists push_eventos on public.eventos;
create trigger push_eventos after insert on public.eventos for each row execute function public.push_ao_inserir();

drop trigger if exists push_cultos on public.cultos;
create trigger push_cultos after insert on public.cultos for each row execute function public.push_ao_inserir();

create or replace function public.push_culto_mudou()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if new.dia_semana is distinct from old.dia_semana or new.horario is distinct from old.horario then
    perform public.push_chamar('cultos_mudou', new.id);
  end if;
  return new;
end; $$;
revoke all on function public.push_culto_mudou() from public, anon, authenticated;
drop trigger if exists push_cultos_mudou on public.cultos;
create trigger push_cultos_mudou after update on public.cultos for each row execute function public.push_culto_mudou();

drop trigger if exists push_cultos_excecoes on public.cultos_excecoes;
create trigger push_cultos_excecoes after insert on public.cultos_excecoes for each row execute function public.push_ao_inserir();

select 'push_novidades_ok' as status;
