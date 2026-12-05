-- =====================================================================
--  (dez/2026) Pode rodar mais de uma vez.
--  1) Pr. Israel Oliveira (prysrael@gmail.com) = pastor líder: admin, aprova novos cadastros,
--     recebe os pedidos de oração e lidera o Ministério Pastoral — os mesmos poderes do Pr. Gabriel.
--  2) Versículo do dia: registro de envio + nova tentativa às 6h35 se o das 6h30 não saiu.
-- =====================================================================
do $$
declare israel uuid := 'c47b7b47-5822-48cd-b5ee-b702a15e2c38';
begin
  if not exists (select 1 from auth.users where id = israel and lower(email) = 'prysrael@gmail.com') then
    raise exception 'conta do Pr. Israel não encontrada';
  end if;
  insert into public.admins(user_id) values (israel) on conflict do nothing;
  insert into public.aprovadores(user_id) values (israel) on conflict do nothing;
  insert into public.pastores_oracao(user_id) values (israel) on conflict do nothing;
  insert into public.ministerio_lideres(ministerio_id, user_id) values (9, israel) on conflict do nothing;  -- Ministério Pastoral
  insert into public.acessos(user_id, status, decidido_em) values (israel, 'membro', now())
    on conflict (user_id) do update set status = 'membro';
  update public.ministerio_membros set funcao = 'Pastor Líder' where ministerio_id = 9 and user_id = israel;
end $$;

create table if not exists public.push_envios (
  tipo text not null,
  data date not null,
  enviado_em timestamptz not null default now(),
  primary key (tipo, data)
);
alter table public.push_envios enable row level security;
revoke all on public.push_envios from anon, authenticated;
insert into public.push_envios(tipo, data) values ('versiculo', (now() at time zone 'America/Sao_Paulo')::date) on conflict do nothing;  -- hoje já foi enviado

select cron.unschedule('push-versiculo-garantia') where exists (select 1 from cron.job where jobname = 'push-versiculo-garantia');
select cron.schedule('push-versiculo-garantia', '35 9 * * *', $c$ select public.push_chamar('versiculo_garantia', 0) $c$);  -- 6h35 em Brasília

select 'ok' as status,
  (select count(*) from public.aprovadores) as aprovadores,
  exists(select 1 from public.admins where user_id = 'c47b7b47-5822-48cd-b5ee-b702a15e2c38') as israel_admin;

-- a função de notificações (service_role) precisa ler/gravar estas tabelas novas
grant select, insert, update on public.push_envios to service_role;
grant select on public.aprovadores to service_role;
