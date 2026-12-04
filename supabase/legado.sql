-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Legado: pontos que nunca zeram, níveis (Semente → Fiel Servo), selos e ranking (Legado / Este mês).
-- Pontos: versículo lido (+10/dia), leitura de plano (+15/dia), plano da igreja concluído (+100),
-- sequência 🔥 de 7/30/100/365 dias (+50/+150/+500/+1500). Top 10 do mês ganha selo.

create table if not exists public.pontos (
  user_id uuid not null references public.perfis(id) on delete cascade,
  tipo text not null,
  ref text not null,
  pontos int not null,
  criado_em timestamptz not null default now(),
  primary key (user_id, tipo, ref)
);
create index if not exists pontos_data_idx on public.pontos(criado_em);
create table if not exists public.selos (
  user_id uuid not null references public.perfis(id) on delete cascade,
  codigo text not null,
  titulo text not null,
  criado_em timestamptz not null default now(),
  primary key (user_id, codigo)
);
alter table public.pontos enable row level security;
alter table public.selos enable row level security;
revoke all on public.pontos from anon, authenticated;
revoke all on public.selos from anon, authenticated;
grant all on public.pontos, public.selos to service_role;

-- dá pontos uma única vez por (pessoa, tipo, ref)
create or replace function public.pontos_dar(u uuid, t text, r text, n int, quando timestamptz default now())
returns void language sql security definer set search_path = ''
as $$ insert into public.pontos(user_id, tipo, ref, pontos, criado_em) values (u, t, r, n, quando) on conflict do nothing $$;
create or replace function public.selo_dar(u uuid, c text, t text, quando timestamptz default now())
returns void language sql security definer set search_path = ''
as $$ insert into public.selos(user_id, codigo, titulo, criado_em) values (u, c, t, quando) on conflict do nothing $$;
revoke all on function public.pontos_dar(uuid,text,text,int,timestamptz) from public, anon, authenticated;
revoke all on function public.selo_dar(uuid,text,text,timestamptz) from public, anon, authenticated;

-- maior sequência de dias seguidos da pessoa
create or replace function public.recorde_de(u uuid)
returns int language sql stable security definer set search_path = ''
as $$ select coalesce(max(n), 0)::int from (
  select count(*) n from (select data, data - (row_number() over (order by data))::int g
    from public.versiculo_leituras where user_id = u) x group by g) y $$;
revoke all on function public.recorde_de(uuid) from public, anon, authenticated;

create or replace function public.seq_marcos(u uuid)
returns void language plpgsql security definer set search_path = ''
as $$ declare r int := public.recorde_de(u); m int; v int; begin
  foreach m in array array[7,30,100,365] loop
    exit when r < m;
    v := case m when 7 then 50 when 30 then 150 when 100 then 500 else 1500 end;
    perform public.pontos_dar(u, 'seq', m::text, v);
    perform public.selo_dar(u, 'seq-'||m, '🔥 '||m||' dias seguidos');
  end loop; end; $$;
revoke all on function public.seq_marcos(uuid) from public, anon, authenticated;

-- versículo lido
create or replace function public.pontos_versiculo()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  perform public.pontos_dar(new.user_id, 'versiculo', new.data::text, 10);
  perform public.seq_marcos(new.user_id);
  return new; end; $$;
drop trigger if exists pontos_versiculo on public.versiculo_leituras;
create trigger pontos_versiculo after insert on public.versiculo_leituras for each row execute function public.pontos_versiculo();

-- leitura de plano: 15 pontos por dia do calendário (marcar vários dias de uma vez não multiplica)
create or replace function public.pontos_plano()
returns trigger language plpgsql security definer set search_path = ''
as $$ declare p record; feitos int; begin
  if not exists (select 1 from public.perfis where id = new.user_id) then return new; end if;
  perform public.pontos_dar(new.user_id, 'plano_dia', ((now() at time zone 'America/Sao_Paulo')::date)::text, 15);
  select id, titulo, destaque, jsonb_array_length(dias) n into p from public.planos_leitura where id = new.plano_id;
  if p.destaque then
    select count(*) into feitos from public.plano_marcacoes where plano_id = new.plano_id and user_id = new.user_id;
    if feitos >= p.n then
      perform public.pontos_dar(new.user_id, 'plano_fim', p.id::text, 100);
      perform public.selo_dar(new.user_id, 'plano-'||p.id, '📖 '||p.titulo);
    end if;
  end if;
  return new; end; $$;
drop trigger if exists pontos_plano on public.plano_marcacoes;
create trigger pontos_plano after insert on public.plano_marcacoes for each row execute function public.pontos_plano();

-- quem conta no ranking: membros aprovados
create or replace function public.membros_ids()
returns table(user_id uuid) language sql stable security definer set search_path = ''
as $$ select p.id from public.perfis p where exists (select 1 from public.acessos a where a.user_id = p.id and a.status = 'membro') $$;
revoke all on function public.membros_ids() from public, anon, authenticated;

create or replace function public.inicio_mes()
returns timestamptz language sql stable set search_path = ''
as $$ select (date_trunc('month', now() at time zone 'America/Sao_Paulo')) at time zone 'America/Sao_Paulo' $$;

-- ranking: 'legado' (todos os tempos) ou 'mes'. Membros veem o Top 10; pastores e admin veem todos.
create or replace function public.ranking(periodo text)
returns table(pos int, user_id uuid, nome text, foto_url text, pontos int, total int)
language sql stable security definer set search_path = ''
as $$
  with base as (
    select m.user_id, p.nome, p.foto_url,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id
        and (periodo = 'legado' or x.criado_em >= public.inicio_mes())), 0)::int pts,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id), 0)::int tot
    from public.membros_ids() m join public.perfis p on p.id = m.user_id
  ), r as (select *, (rank() over (order by pts desc))::int ps from base)
  select ps, user_id, nome, foto_url, pts, tot from r
  where public.aprovado() and (public.is_admin() or public.is_pastor_oracao() or (ps <= 10 and pts > 0))
  order by ps, nome
$$;
revoke all on function public.ranking(text) from public, anon;
grant execute on function public.ranking(text) to authenticated;

-- meu resumo: pontos, posições e selos
create or replace function public.meu_legado()
returns table(total int, mes int, pos_legado int, pos_mes int, n int, selos jsonb)
language sql stable security definer set search_path = ''
as $$
  with eu as (select (select auth.uid()) id),
  base as (select m.user_id,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id), 0) tot,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id and x.criado_em >= public.inicio_mes()), 0) ms
    from public.membros_ids() m)
  select
    coalesce((select sum(x.pontos) from public.pontos x, eu where x.user_id = eu.id), 0)::int,
    coalesce((select sum(x.pontos) from public.pontos x, eu where x.user_id = eu.id and x.criado_em >= public.inicio_mes()), 0)::int,
    (select 1 + count(*) from base, eu where base.tot > coalesce((select sum(x.pontos) from public.pontos x where x.user_id = eu.id), 0))::int,
    (select 1 + count(*) from base, eu where base.ms > coalesce((select sum(x.pontos) from public.pontos x where x.user_id = eu.id and x.criado_em >= public.inicio_mes()), 0))::int,
    (select count(*) from base)::int,
    coalesce((select jsonb_agg(jsonb_build_object('codigo', s.codigo, 'titulo', s.titulo, 'em', s.criado_em) order by s.criado_em desc)
      from public.selos s, eu where s.user_id = eu.id), '[]'::jsonb)
  from eu where eu.id is not null
$$;
revoke all on function public.meu_legado() from public, anon;
grant execute on function public.meu_legado() to authenticated;

-- pontos de todos (para o anel de nível nas fotos) e selos de uma pessoa (perfil)
create or replace function public.pontos_todos()
returns table(user_id uuid, total int) language sql stable security definer set search_path = ''
as $$ select x.user_id, sum(x.pontos)::int from public.pontos x where public.aprovado() group by x.user_id $$;
create or replace function public.selos_de(u uuid)
returns table(codigo text, titulo text, criado_em timestamptz) language sql stable security definer set search_path = ''
as $$ select s.codigo, s.titulo, s.criado_em from public.selos s where s.user_id = u and public.aprovado() order by s.criado_em desc $$;
revoke all on function public.pontos_todos() from public, anon;
revoke all on function public.selos_de(uuid) from public, anon;
grant execute on function public.pontos_todos() to authenticated;
grant execute on function public.selos_de(uuid) to authenticated;

-- todo dia 1º: selo para o Top 10 do mês que terminou
create or replace function public.selos_top10_mes()
returns void language plpgsql security definer set search_path = ''
as $$ declare fim timestamptz := public.inicio_mes();
  ini timestamptz := (date_trunc('month', (fim at time zone 'America/Sao_Paulo') - interval '1 day')) at time zone 'America/Sao_Paulo';
  d date := (ini at time zone 'America/Sao_Paulo')::date;
  nomes text[] := array['janeiro','fevereiro','março','abril','maio','junho','julho','agosto','setembro','outubro','novembro','dezembro'];
  r record; begin
  for r in select user_id from (
      select x.user_id, sum(x.pontos) s, rank() over (order by sum(x.pontos) desc) k
      from public.pontos x where x.criado_em >= ini and x.criado_em < fim
        and x.user_id in (select user_id from public.membros_ids())
      group by x.user_id) t where k <= 10 and s > 0 loop
    perform public.selo_dar(r.user_id, 'top10-'||to_char(d,'YYYY-MM'), '🏆 Top 10 · '||nomes[extract(month from d)::int]||' '||extract(year from d)::int, fim);
  end loop; end; $$;
revoke all on function public.selos_top10_mes() from public, anon, authenticated;
do $$ begin perform cron.unschedule('selos-top10'); exception when others then null; end $$;
select cron.schedule('selos-top10', '5 3 1 * *', $c$ select public.selos_top10_mes() $c$);

-- lembrete do plano da igreja (18h): quem participa, ainda não terminou e não marcou nada hoje
create or replace function public.plano_lembrete_alvos()
returns table(user_id uuid, plano_id bigint, titulo text, proximo int, n int)
language sql stable security definer set search_path = ''
as $$
  select i.user_id, x.id, x.titulo,
    coalesce((select min(g) from generate_series(1, jsonb_array_length(x.dias)) g
      where not exists (select 1 from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = i.user_id and m.dia = g)), 1),
    jsonb_array_length(x.dias)
  from public.planos_leitura x join public.plano_inscricoes i on i.plano_id = x.id
  where x.destaque
    and (x.data_inicio is null or x.data_inicio <= (now() at time zone 'America/Sao_Paulo')::date)
    and (select count(*) from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = i.user_id) < jsonb_array_length(x.dias)
    and not exists (select 1 from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = i.user_id
      and (m.feito_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date)
$$;
revoke all on function public.plano_lembrete_alvos() from public, anon, authenticated;
grant execute on function public.plano_lembrete_alvos() to service_role;
do $$ begin perform cron.unschedule('push-plano'); exception when others then null; end $$;
select cron.schedule('push-plano', '0 21 * * *', $c$ select public.push_chamar('plano_lembrete', 0) $c$);

-- legado: tudo o que já foi feito até hoje conta
insert into public.pontos(user_id, tipo, ref, pontos, criado_em)
select l.user_id, 'versiculo', l.data::text, 10, (l.data + time '12:00') at time zone 'America/Sao_Paulo'
from public.versiculo_leituras l on conflict do nothing;
insert into public.pontos(user_id, tipo, ref, pontos, criado_em)
select m.user_id, 'plano_dia', d::text, 15, min(m.feito_em)
from (select user_id, feito_em, (feito_em at time zone 'America/Sao_Paulo')::date d from public.plano_marcacoes) m
where exists (select 1 from public.perfis p where p.id = m.user_id)
group by m.user_id, d on conflict do nothing;
do $$ declare r record; begin
  for r in select distinct user_id from public.versiculo_leituras loop perform public.seq_marcos(r.user_id); end loop;
  for r in select i.user_id, x.id, x.titulo, (select max(m.feito_em) from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = i.user_id) em
      from public.planos_leitura x join public.plano_inscricoes i on i.plano_id = x.id
      where x.destaque and exists (select 1 from public.perfis p where p.id = i.user_id)
        and (select count(*) from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = i.user_id) >= jsonb_array_length(x.dias) loop
    perform public.pontos_dar(r.user_id, 'plano_fim', r.id::text, 100, r.em);
    perform public.selo_dar(r.user_id, 'plano-'||r.id, '📖 '||r.titulo, r.em);
  end loop; end $$;

select (select count(*) from public.pontos) as pontos, (select count(*) from public.selos) as selos,
       (select count(distinct user_id) from public.pontos) as pessoas;
