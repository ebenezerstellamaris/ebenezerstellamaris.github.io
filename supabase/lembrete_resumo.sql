-- =====================================================================
--  Lembrete para os pastores publicarem o resumo do culto de domingo (dez/2026). Pode rodar mais de uma vez.
--  Domingo 15h e segunda 10h (Brasília). Só envia se ainda faltar resumo de algum culto de domingo que já aconteceu.
-- =====================================================================
select cron.unschedule('push-lembrete-resumo-dom') where exists (select 1 from cron.job where jobname = 'push-lembrete-resumo-dom');
select cron.unschedule('push-lembrete-resumo-seg') where exists (select 1 from cron.job where jobname = 'push-lembrete-resumo-seg');
select cron.schedule('push-lembrete-resumo-dom', '0 18 * * 0', $c$ select public.push_chamar('lembrete_resumo', 0) $c$);  -- domingo 15h
select cron.schedule('push-lembrete-resumo-seg', '0 13 * * 1', $c$ select public.push_chamar('lembrete_resumo', 0) $c$);  -- segunda 10h
select 'lembrete_resumo_ok' as status;
