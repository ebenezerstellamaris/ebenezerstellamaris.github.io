-- =====================================================================
--  Vigia das notificações (dez/2026). Pode rodar mais de uma vez.
--  Todo dia às 6h (antes do versículo das 6h30) a função confere se consegue ler tudo o que as
--  notificações usam. Se algo estiver errado, os administradores recebem "⚠️ Notificações do app com problema".
-- =====================================================================
select cron.unschedule('push-vigia') where exists (select 1 from cron.job where jobname = 'push-vigia');
select cron.schedule('push-vigia', '0 9 * * *', $c$ select public.push_chamar('vigia', 0) $c$);  -- 6h em Brasília
select 'vigia_ok' as status;
