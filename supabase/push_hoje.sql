-- Push de manhã no dia de todo culto/evento (10h de Brasília/Bahia = 13h UTC), dez/2026. Pode rodar mais de uma vez.
-- Precisa da função push publicada com o tipo "hoje".
do $$ begin perform cron.unschedule('push-hoje'); exception when others then null; end $$;
select cron.schedule('push-hoje', '0 13 * * *', $c$ select public.push_chamar('hoje', 0) $c$);
select jobname, schedule from cron.job where jobname like 'push%' order by jobname;
