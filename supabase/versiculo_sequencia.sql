-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Sequência de dias (🔥): cada dia que a pessoa abre o versículo do dia conta
create table if not exists public.versiculo_leituras (
  data date not null,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  primary key (data, user_id)
);
alter table public.versiculo_leituras enable row level security;
revoke all on public.versiculo_leituras from anon, authenticated;
grant all on public.versiculo_leituras to service_role;

-- dias seguidos até "ate" (hoje ou, se ainda não leu hoje, até ontem)
create or replace function public.sequencia_de(u uuid, ate date)
returns int language sql stable security definer set search_path = ''
as $$
  with recursive s(d) as (
    select ate where exists (select 1 from public.versiculo_leituras where user_id = u and data = ate)
    union all
    select s.d - 1 from s where exists (select 1 from public.versiculo_leituras where user_id = u and data = s.d - 1)
  ) select count(*)::int from s;
$$;
revoke all on function public.sequencia_de(uuid, date) from public, anon, authenticated;

-- marca a leitura de hoje e devolve a sequência
create or replace function public.versiculo_lido(hoje date)
returns table (sequencia int, recorde int)
language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then return; end if;
  if hoje not between current_date - 1 and current_date + 1 then hoje := current_date; end if;
  insert into public.versiculo_leituras(data, user_id) values (hoje, eu) on conflict do nothing;
  return query select public.sequencia_de(eu, hoje),
    (select coalesce(max(n), 0)::int from (
       select count(*) n from (select data, data - (row_number() over (order by data))::int g from public.versiculo_leituras where user_id = eu) x group by g) y);
end; $$;
revoke all on function public.versiculo_lido(date) from public;
grant execute on function public.versiculo_lido(date) to authenticated;

-- para o lembrete das 20h: quem leu ontem e ainda não leu hoje (com a sequência que vai perder)
create or replace function public.sequencias_em_risco(hoje date)
returns table (user_id uuid, sequencia int)
language sql stable security definer set search_path = ''
as $$
  select l.user_id, public.sequencia_de(l.user_id, hoje - 1)
  from public.versiculo_leituras l
  where l.data = hoje - 1
    and not exists (select 1 from public.versiculo_leituras h where h.user_id = l.user_id and h.data = hoje);
$$;
revoke all on function public.sequencias_em_risco(date) from public, anon, authenticated;
grant execute on function public.sequencias_em_risco(date) to service_role;

do $$ begin perform cron.unschedule('push-sequencia'); exception when others then null; end $$;
select cron.schedule('push-sequencia', '0 23 * * *', $c$ select public.push_chamar('sequencia', 0) $c$);
