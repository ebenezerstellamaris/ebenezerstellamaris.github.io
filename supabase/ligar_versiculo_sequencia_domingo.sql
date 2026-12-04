-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Liga de uma vez: versículo do dia + sequência (🔥) + domingo. Pode rodar mais de uma vez sem problema.

-- ===== versiculo_dia.sql =====
-- Versículo do dia: o pastor/admin pode escolher o versículo de cada data; sem escolha, o app usa a lista padrão.
create table if not exists public.versiculos_dia (
  data date primary key,
  livro text not null,
  cap int not null check (cap > 0),
  verso int not null check (verso > 0),
  verso_fim int check (verso_fim is null or verso_fim >= verso),
  texto text not null check (char_length(texto) between 1 and 1500),
  referencia text not null,
  definido_por uuid default auth.uid()
);
alter table public.versiculos_dia enable row level security;
drop policy if exists vd_ler on public.versiculos_dia;
create policy vd_ler on public.versiculos_dia for select to anon, authenticated using (true);
drop policy if exists vd_admin on public.versiculos_dia;
create policy vd_admin on public.versiculos_dia for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select on public.versiculos_dia to anon, authenticated;
grant insert, update, delete on public.versiculos_dia to authenticated;

-- "Amém" de cada membro no versículo do dia
create table if not exists public.versiculo_amem (
  data date not null,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (data, user_id)
);
alter table public.versiculo_amem enable row level security;
drop policy if exists va_meu on public.versiculo_amem;
create policy va_meu on public.versiculo_amem for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, delete on public.versiculo_amem to authenticated;

create or replace function public.versiculo_amens(d date)
returns table (total bigint, eu boolean)
language sql stable security definer set search_path = ''
as $$ select count(*), coalesce(bool_or(user_id = (select auth.uid())), false) from public.versiculo_amem where data = d; $$;
revoke all on function public.versiculo_amens(date) from public;
grant execute on function public.versiculo_amens(date) to anon, authenticated;

-- notificação todo dia às 6h30 (Brasília)
do $$ begin perform cron.unschedule('push-versiculo'); exception when others then null; end $$;
select cron.schedule('push-versiculo', '30 9 * * *', $c$ select public.push_chamar('versiculo', 0) $c$);

-- ===== versiculo_sequencia.sql =====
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

-- ===== domingo.sql =====
-- Domingo: "Eu vou" nos cultos + resumo da mensagem pregada
create table if not exists public.culto_presencas (
  data date not null,
  culto_id bigint not null references public.cultos(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (data, culto_id, user_id)
);
alter table public.culto_presencas enable row level security;
drop policy if exists cp_meu on public.culto_presencas;
create policy cp_meu on public.culto_presencas for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, delete on public.culto_presencas to authenticated;

-- quantos vão em cada culto da data (e se eu vou); admin recebe também os nomes
create or replace function public.presencas_do_dia(d date)
returns table (culto_id bigint, total bigint, eu boolean, nomes text[])
language sql stable security definer set search_path = ''
as $$
  select p.culto_id, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         case when (select public.is_admin()) then array_agg(pf.nome order by pf.nome) else null end
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id
  where p.data = d group by p.culto_id;
$$;
revoke all on function public.presencas_do_dia(date) from public;
grant execute on function public.presencas_do_dia(date) to authenticated;

create table if not exists public.mensagens_culto (
  id bigint generated always as identity primary key,
  data date not null default current_date,
  titulo text not null check (char_length(btrim(titulo)) between 1 and 120),
  pregador text,
  versiculo_base text,
  resumo text not null check (char_length(resumo) between 1 and 6000),
  autor_id uuid default auth.uid(),
  criado_em timestamptz not null default now()
);
alter table public.mensagens_culto enable row level security;
drop policy if exists mc_ler on public.mensagens_culto;
create policy mc_ler on public.mensagens_culto for select to authenticated using (true);
drop policy if exists mc_admin on public.mensagens_culto;
create policy mc_admin on public.mensagens_culto for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, insert, update, delete on public.mensagens_culto to authenticated;

drop trigger if exists push_mensagens_culto on public.mensagens_culto;
create trigger push_mensagens_culto after insert on public.mensagens_culto for each row execute function public.push_ao_inserir();

-- sábado às 19h (Brasília): "Amanhã tem culto!"
do $$ begin perform cron.unschedule('push-domingo'); exception when others then null; end $$;
select cron.schedule('push-domingo', '0 22 * * 6', $c$ select public.push_chamar('domingo', 0) $c$);

select jobname, schedule from cron.job where jobname like 'push%' order by jobname;
