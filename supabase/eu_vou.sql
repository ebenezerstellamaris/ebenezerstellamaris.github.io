-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- "Eu vou": confirmação de presença em qualquer culto ou evento + aviso um dia antes
create table if not exists public.evento_presencas (
  evento_id bigint not null references public.eventos(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (evento_id, user_id)
);
alter table public.evento_presencas enable row level security;
drop policy if exists ep_meu on public.evento_presencas;
create policy ep_meu on public.evento_presencas for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, delete on public.evento_presencas to authenticated;

-- quem vai em cada culto/evento entre duas datas (com nome e foto, para as bolinhas)
create or replace function public.quem_vai(ini date, fim date)
returns table (tipo text, ref_id bigint, data date, total bigint, eu boolean, pessoas jsonb)
language sql stable security definer set search_path = ''
as $$
  select 'culto', p.culto_id, p.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id
  where p.data between ini and fim and (select auth.uid()) is not null
  group by p.culto_id, p.data
  union all
  select 'evento', e.id, e.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
  from public.evento_presencas p join public.eventos e on e.id = p.evento_id join public.perfis pf on pf.id = p.user_id
  where e.data between ini and fim and (select auth.uid()) is not null
  group by e.id, e.data;
$$;
revoke all on function public.quem_vai(date, date) from public;
grant execute on function public.quem_vai(date, date) to authenticated;

-- aviso "Amanhã tem…" todo dia às 19h (Brasília), para o que houver no dia seguinte
do $$ begin perform cron.unschedule('push-domingo'); exception when others then null; end $$;
do $$ begin perform cron.unschedule('push-amanha'); exception when others then null; end $$;
select cron.schedule('push-amanha', '0 22 * * *', $c$ select public.push_chamar('amanha', 0) $c$);
select jobname, schedule from cron.job where jobname like 'push%' order by jobname;
