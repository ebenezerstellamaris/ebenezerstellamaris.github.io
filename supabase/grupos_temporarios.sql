-- =====================================================================
--  Grupo com data para acabar (dez/2026). Pode rodar mais de uma vez.
--  Quem administra o grupo escolhe o último dia (opcional). Na véspera os participantes são avisados;
--  passada a data, o grupo e as mensagens são apagados automaticamente.
-- =====================================================================
alter table public.grupos add column if not exists encerra_em date;
grant select (encerra_em) on public.grupos to authenticated;

create or replace function public.grupo_definir_fim(p_grupo bigint, p_data date)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  if p_data is not null and (p_data < hoje or p_data > hoje + 366) then raise exception 'data_fim_invalida'; end if;
  update public.grupos set encerra_em = p_data where id = p_grupo;
end;
$$;
revoke all on function public.grupo_definir_fim(bigint, date) from public, anon;
grant execute on function public.grupo_definir_fim(bigint, date) to authenticated;

-- apaga os grupos cujo último dia já passou (as mensagens e participantes vão junto)
create or replace function public.grupos_encerrar()
returns int language plpgsql volatile security definer set search_path = ''
as $$
declare n int;
begin
  delete from public.grupos where encerra_em is not null and encerra_em < (now() at time zone 'America/Sao_Paulo')::date;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function public.grupos_encerrar() from public, anon, authenticated;

select cron.unschedule('grupos-encerrar') where exists (select 1 from cron.job where jobname = 'grupos-encerrar');
select cron.schedule('grupos-encerrar', '10 3 * * *', $c$ select public.grupos_encerrar() $c$);   -- 0h10 em Brasília
select cron.unschedule('push-grupos-fim') where exists (select 1 from cron.job where jobname = 'push-grupos-fim');
select cron.schedule('push-grupos-fim', '0 12 * * *', $c$ select public.push_chamar('grupos_fim', 0) $c$);  -- 9h em Brasília, véspera

select 'grupos_temporarios_ok' as status;
