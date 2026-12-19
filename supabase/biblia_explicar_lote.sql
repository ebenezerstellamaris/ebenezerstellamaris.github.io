-- =====================================================================
--  Preparação noturna das explicações da IA (dez/2026). Pode rodar mais de uma vez.
--  Toda madrugada (4h) a função "explicar" deixa prontos o versículo do dia escolhido
--  pelos admins e, aos poucos, os ~150 versículos mais lidos. Assim quase ninguém espera.
-- =====================================================================
create or replace function public.ia_lote(n int default 12)
returns void language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  select * into c from public.push_config where id = 1;
  if c is null or c.segredo is null then return; end if;
  perform net.http_post(
    url := c.url || '/functions/v1/explicar',
    headers := jsonb_build_object('Content-Type','application/json','x-segredo', c.segredo),
    body := jsonb_build_object('n', n),
    timeout_milliseconds := 140000
  );
end;
$$;
revoke all on function public.ia_lote(int) from public, anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname = 'ia-explicar-lote';
select cron.schedule('ia-explicar-lote', '0 7 * * *', $$select public.ia_lote(12)$$);

select 'ia_lote_ok' as status, (select count(*) from cron.job where jobname = 'ia-explicar-lote') as agendado;
