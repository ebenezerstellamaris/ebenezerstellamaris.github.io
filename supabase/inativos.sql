-- =====================================================================
--  Lembrete para quem não abre o app há mais de 2 dias (dez/2026). Pode rodar mais de uma vez.
-- =====================================================================
alter table public.perfis add column if not exists ultimo_acesso timestamptz;
alter table public.perfis add column if not exists inativo_avisado_em timestamptz;
-- começa contando a partir de agora (ninguém recebe lembrete por ausência passada)
update public.perfis set ultimo_acesso = now() where ultimo_acesso is null;
alter table public.perfis alter column ultimo_acesso set default now();

create or replace function public.marcar_acesso()
returns void language sql volatile security definer set search_path = ''
as $$ update public.perfis set ultimo_acesso = now() where id = (select auth.uid()); $$;
revoke all on function public.marcar_acesso() from public, anon;
grant execute on function public.marcar_acesso() to authenticated;

-- todo dia às 9h (Bahia): quem completou 2 dias sem abrir recebe o lembrete no 3º dia
select cron.unschedule('push-inativos') where exists (select 1 from cron.job where jobname = 'push-inativos');
select cron.schedule('push-inativos', '0 12 * * *', $$ select public.push_chamar('inativos', 0) $$);

select (select count(*) from public.perfis where ultimo_acesso is not null) as perfis_com_acesso,
       (select schedule from cron.job where jobname = 'push-inativos') as horario;
