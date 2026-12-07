-- =====================================================================
--  Novidades (07/dez/2026). Pode rodar mais de uma vez.
--  1) Dízimos e ofertas: registro de cada Pix copiado no app + relatório (só pastores e Dora)
--  2) Estado civil no cadastro
--  3) Carteira de membro: número (Gabriel 0001, Israel 0002, depois pela data em que virou membro) e QR de verificação
--  4) Pedidos para entrar em ministérios
--  5) Batismo: data, número do certificado, quem batizou
-- =====================================================================

-- ---------- 1) Dízimos e ofertas ----------
create table if not exists public.pix_registros (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tipo text not null check (tipo in ('dizimo','oferta')),
  valor numeric(12,2) not null check (valor > 0 and valor <= 1000000),
  criado_em timestamptz not null default now()
);
create index if not exists pix_registros_data on public.pix_registros(criado_em);
alter table public.pix_registros enable row level security;
drop policy if exists pix_inserir on public.pix_registros;
create policy pix_inserir on public.pix_registros for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists pix_ver on public.pix_registros;
create policy pix_ver on public.pix_registros for select to authenticated using (user_id = (select auth.uid()) or (select public.eh_aprovador()));
revoke all on public.pix_registros from anon, authenticated;
grant select on public.pix_registros to authenticated;
grant insert (tipo, valor) on public.pix_registros to authenticated;
grant select, insert, update, delete on public.pix_registros to service_role;
create or replace function public.pix_registros_antes()
returns trigger language plpgsql set search_path = ''
as $$ begin new.user_id := (select auth.uid()); new.criado_em := now(); return new; end; $$;
drop trigger if exists pix_registros_antes on public.pix_registros;
create trigger pix_registros_antes before insert on public.pix_registros for each row execute function public.pix_registros_antes();

-- relatório: só pastores e Dora; o Max (quem administra o app) fica de fora da lista
create or replace function public.dizimos_relatorio(ini date, fim date)
returns table (user_id uuid, nome text, foto_url text, tipo text, valor numeric, vezes bigint)
language sql stable security definer set search_path = ''
as $$
  select r.user_id, p.nome, p.foto_url, r.tipo, sum(r.valor), count(*)
  from public.pix_registros r left join public.perfis p on p.id = r.user_id
  where public.eh_aprovador()
    and r.criado_em >= (ini::timestamp at time zone 'America/Sao_Paulo')
    and r.criado_em <  ((fim + 1)::timestamp at time zone 'America/Sao_Paulo')
    and r.user_id <> '4746bba3-cfd5-4e5d-b6bc-a7f76940a205'
  group by r.user_id, p.nome, p.foto_url, r.tipo;
$$;
revoke all on function public.dizimos_relatorio(date,date) from public, anon;
grant execute on function public.dizimos_relatorio(date,date) to authenticated;

-- ---------- 2) Estado civil ----------
alter table public.perfis add column if not exists estado_civil text;
alter table public.perfis drop constraint if exists perfis_estado_civil_ok;
alter table public.perfis add constraint perfis_estado_civil_ok check (estado_civil is null or estado_civil in ('solteiro','casado','divorciado','viuvo','uniao_estavel'));

-- ---------- 3) Carteira de membro ----------
create table if not exists public.membros_numero (
  user_id uuid primary key references public.perfis(id) on delete cascade,
  numero int not null unique,
  token uuid not null default gen_random_uuid() unique,
  desde date not null default current_date
);
alter table public.membros_numero enable row level security;
revoke all on public.membros_numero from anon, authenticated;
drop policy if exists mn_ver on public.membros_numero;
create policy mn_ver on public.membros_numero for select to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));
grant select (user_id, numero, desde) on public.membros_numero to authenticated;
grant select, insert, update, delete on public.membros_numero to service_role;

create or replace function public.membro_numerar(u uuid, quando date default current_date)
returns int language plpgsql security definer set search_path = ''
as $$
declare n int;
begin
  select numero into n from public.membros_numero where user_id = u;
  if n is not null then return n; end if;
  perform pg_advisory_xact_lock(424242);
  select greatest(coalesce(max(numero), 0), 2) + 1 into n from public.membros_numero;
  insert into public.membros_numero(user_id, numero, desde) values (u, n, coalesce(quando, current_date)) on conflict (user_id) do nothing;
  return (select numero from public.membros_numero where user_id = u);
end;
$$;
revoke all on function public.membro_numerar(uuid,date) from public, anon, authenticated;

-- numeração inicial: Pr. Gabriel 0001, Pr. Israel 0002, depois os membros pela data em que viraram membro
insert into public.membros_numero(user_id, numero, desde) values
  ('52c45425-89ba-41af-a697-8cfaa9d5507a', 1, coalesce((select (decidido_em at time zone 'America/Sao_Paulo')::date from public.acessos where user_id = '52c45425-89ba-41af-a697-8cfaa9d5507a'), current_date)),
  ('c47b7b47-5822-48cd-b5ee-b702a15e2c38', 2, coalesce((select (decidido_em at time zone 'America/Sao_Paulo')::date from public.acessos where user_id = 'c47b7b47-5822-48cd-b5ee-b702a15e2c38'), current_date))
on conflict (user_id) do nothing;
do $$
declare r record;
begin
  for r in
    select a.user_id, coalesce(a.decidido_em, p.criado_em) as quando
    from public.acessos a join public.perfis p on p.id = a.user_id
    where a.status = 'membro' and not exists (select 1 from public.membros_numero m where m.user_id = a.user_id)
    order by coalesce(a.decidido_em, p.criado_em), p.criado_em, p.nome
  loop
    perform public.membro_numerar(r.user_id, (r.quando at time zone 'America/Sao_Paulo')::date);
  end loop;
end $$;

-- quem vira membro daqui pra frente ganha o próximo número
create or replace function public.acesso_numerar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'membro' then perform public.membro_numerar(new.user_id, current_date); end if;
  return new;
exception when others then return new;
end;
$$;
drop trigger if exists acesso_numerar on public.acessos;
create trigger acesso_numerar after insert or update of status on public.acessos for each row execute function public.acesso_numerar();

-- ---------- 5) Batismo (antes da carteira, que mostra o número do certificado) ----------
create table if not exists public.batismos (
  user_id uuid primary key references public.perfis(id) on delete cascade,
  data date not null,
  numero text not null unique check (char_length(numero) between 3 and 30),
  oficiante text check (oficiante is null or char_length(oficiante) <= 80),
  criado_em timestamptz not null default now(),
  criado_por uuid default auth.uid()
);
alter table public.batismos enable row level security;
revoke all on public.batismos from anon, authenticated;
drop policy if exists bat_ver on public.batismos;
create policy bat_ver on public.batismos for select to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists bat_admin on public.batismos;
create policy bat_admin on public.batismos for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select on public.batismos to authenticated;
grant insert, update, delete on public.batismos to authenticated;
grant select, insert, update, delete on public.batismos to service_role;

-- próximo número de certificado: BAT-AAAA-NNN
create or replace function public.batismo_proximo_numero(ano int)
returns text language sql stable security definer set search_path = ''
as $$
  select 'BAT-' || ano || '-' || lpad((coalesce(max(nullif(split_part(numero, '-', 3), '')::int), 0) + 1)::text, 3, '0')
  from public.batismos where numero ~ ('^BAT-' || ano || '-\d+$') and public.is_admin();
$$;
revoke all on function public.batismo_proximo_numero(int) from public, anon;
grant execute on function public.batismo_proximo_numero(int) to authenticated;

-- avisar o membro que o certificado está disponível no app
create or replace function public.batismo_avisar(u uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'so_admin'; end if;
  if not exists (select 1 from public.batismos where user_id = u) then raise exception 'sem_batismo'; end if;
  perform public.push_chamar_ref('batismo', u::text);
end;
$$;
revoke all on function public.batismo_avisar(uuid) from public, anon;
grant execute on function public.batismo_avisar(uuid) to authenticated;

-- minha carteira (para a tela do próprio membro)
create or replace function public.minha_carteira()
returns table (numero int, token uuid, desde date, ativo boolean, batismo_numero text, batismo_data date)
language sql stable security definer set search_path = ''
as $$
  select m.numero, m.token, m.desde, public.liberado(m.user_id), b.numero, b.data
  from public.membros_numero m left join public.batismos b on b.user_id = m.user_id
  where m.user_id = (select auth.uid());
$$;
revoke all on function public.minha_carteira() from public, anon;
grant execute on function public.minha_carteira() to authenticated;

-- verificação pelo QR code (qualquer pessoa, mesmo sem conta)
create or replace function public.carteira_verificar(t uuid)
returns table (nome text, foto_url text, numero int, ativo boolean)
language sql stable security definer set search_path = ''
as $$
  select p.nome, p.foto_url, m.numero, exists (select 1 from public.acessos a where a.user_id = m.user_id and a.status = 'membro')
  from public.membros_numero m join public.perfis p on p.id = m.user_id
  where m.token = t;
$$;
revoke all on function public.carteira_verificar(uuid) from public;
grant execute on function public.carteira_verificar(uuid) to anon, authenticated;

-- ---------- 4) Pedidos para entrar em ministérios ----------
create table if not exists public.ministerio_pedidos (
  id bigint generated always as identity primary key,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  texto text not null check (char_length(texto) between 3 and 1000),
  status text not null default 'novo' check (status in ('novo','aceito','recusado')),
  criado_em timestamptz not null default now(),
  decidido_por uuid,
  decidido_em timestamptz
);
create index if not exists ministerio_pedidos_min on public.ministerio_pedidos(ministerio_id, status);
alter table public.ministerio_pedidos enable row level security;
revoke all on public.ministerio_pedidos from anon, authenticated;
drop policy if exists mp_inserir on public.ministerio_pedidos;
create policy mp_inserir on public.ministerio_pedidos for insert to authenticated
  with check (user_id = (select auth.uid()) and (select public.aprovado())
    and not exists (select 1 from public.ministerio_pedidos x where x.user_id = (select auth.uid()) and x.ministerio_id = ministerio_pedidos.ministerio_id and x.status = 'novo'));
drop policy if exists mp_ver on public.ministerio_pedidos;
create policy mp_ver on public.ministerio_pedidos for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()) or public.eh_lider(ministerio_id));
drop policy if exists mp_decidir on public.ministerio_pedidos;
create policy mp_decidir on public.ministerio_pedidos for update to authenticated
  using ((select public.is_admin()) or public.eh_lider(ministerio_id))
  with check ((select public.is_admin()) or public.eh_lider(ministerio_id));
drop policy if exists mp_apagar on public.ministerio_pedidos;
create policy mp_apagar on public.ministerio_pedidos for delete to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
grant select, delete on public.ministerio_pedidos to authenticated;
grant insert (ministerio_id, texto) on public.ministerio_pedidos to authenticated;
grant update (status) on public.ministerio_pedidos to authenticated;
grant select, insert, update, delete on public.ministerio_pedidos to service_role;
create or replace function public.ministerio_pedidos_antes()
returns trigger language plpgsql set search_path = ''
as $$ begin
  if tg_op = 'INSERT' then new.user_id := (select auth.uid()); new.criado_em := now(); new.status := 'novo';
  else new.decidido_por := (select auth.uid()); new.decidido_em := now(); end if;
  return new; end; $$;
drop trigger if exists ministerio_pedidos_antes on public.ministerio_pedidos;
create trigger ministerio_pedidos_antes before insert or update on public.ministerio_pedidos for each row execute function public.ministerio_pedidos_antes();
drop trigger if exists push_ministerio_pedidos on public.ministerio_pedidos;
create trigger push_ministerio_pedidos after insert on public.ministerio_pedidos for each row execute function public.push_ao_inserir();

-- lista para a administração / líderes, com nome e foto de quem pediu
create or replace function public.ministerio_pedidos_lista()
returns table (id bigint, ministerio_id bigint, ministerio text, user_id uuid, nome text, foto_url text, telefone text, texto text, status text, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select x.id, x.ministerio_id, mi.nome, x.user_id, p.nome, p.foto_url, p.telefone, x.texto, x.status, x.criado_em
  from public.ministerio_pedidos x join public.ministerios mi on mi.id = x.ministerio_id join public.perfis p on p.id = x.user_id
  where public.is_admin() or public.eh_lider(x.ministerio_id)
  order by (x.status = 'novo') desc, x.criado_em desc
  limit 200;
$$;
revoke all on function public.ministerio_pedidos_lista() from public, anon;
grant execute on function public.ministerio_pedidos_lista() to authenticated;

-- aceitar: coloca a pessoa na equipe do ministério
create or replace function public.ministerio_pedido_aceitar(pid bigint)
returns void language plpgsql security definer set search_path = ''
as $$
declare x record;
begin
  select * into x from public.ministerio_pedidos where id = pid;
  if x is null then raise exception 'nao_encontrado'; end if;
  if not (public.is_admin() or public.eh_lider(x.ministerio_id)) then raise exception 'sem_permissao'; end if;
  if not exists (select 1 from public.ministerio_membros where ministerio_id = x.ministerio_id and user_id = x.user_id) then
    insert into public.ministerio_membros(ministerio_id, nome, user_id, ordem)
    select x.ministerio_id, p.nome, x.user_id, 999 from public.perfis p where p.id = x.user_id;
  end if;
  update public.ministerio_pedidos set status = 'aceito' where id = pid;
  perform public.push_chamar_ref('ministerio_aceito', pid::text);
end;
$$;
revoke all on function public.ministerio_pedido_aceitar(bigint) from public, anon;
grant execute on function public.ministerio_pedido_aceitar(bigint) to authenticated;

select
  (select count(*) from public.membros_numero) as membros_numerados,
  (select string_agg(lpad(numero::text,4,'0') || ' ' || coalesce(p.nome,''), ' | ' order by numero) from (select * from public.membros_numero order by numero limit 4) m left join public.perfis p on p.id = m.user_id) as primeiros,
  (select count(*) from information_schema.tables where table_schema='public' and table_name in ('pix_registros','batismos','ministerio_pedidos','membros_numero')) as tabelas_novas;
