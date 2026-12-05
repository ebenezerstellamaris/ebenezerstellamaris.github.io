-- =====================================================================
--  Aprovação de novos cadastros: só o Pr. Gabriel Bessa (dez/2026). Pode rodar mais de uma vez.
--  Ele vê a fila de "Aguardando liberação", recebe o aviso de novo cadastro e decide.
--  Os outros administradores não veem a fila nem aprovam/recusam quem está aguardando.
-- =====================================================================
create table if not exists public.aprovadores (
  user_id uuid primary key references auth.users(id) on delete cascade,
  criado_em timestamptz not null default now()
);
alter table public.aprovadores enable row level security;
revoke all on public.aprovadores from anon, authenticated;
insert into public.aprovadores(user_id) values ('52c45425-89ba-41af-a697-8cfaa9d5507a') on conflict do nothing;  -- Gabriel Bessa Oliveira

create or replace function public.eh_aprovador()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.aprovadores a where a.user_id = (select auth.uid())) $$;
revoke all on function public.eh_aprovador() from public, anon;
grant execute on function public.eh_aprovador() to authenticated;

create or replace function public.admin_pendentes()
returns table (id uuid, nome text, foto_url text, telefone text, data_nascimento date, vinculo text, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.telefone, p.data_nascimento, p.vinculo, p.criado_em
  from public.acessos a join public.perfis p on p.id = a.user_id
  where public.eh_aprovador() and a.status = 'pendente'
  order by p.criado_em desc;
$$;

create or replace function public.admin_definir_acesso(u uuid, s text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare antes text;
begin
  if not public.is_admin() and not public.eh_aprovador() then raise exception 'so_admin'; end if;
  if s not in ('pendente','membro','visitante') then raise exception 'status_invalido'; end if;
  select status into antes from public.acessos where user_id = u;
  -- quem está aguardando (ou voltar alguém para "aguardando") é decisão só do aprovador
  if (coalesce(antes, 'pendente') = 'pendente' or s = 'pendente') and not public.eh_aprovador() then raise exception 'so_aprovador'; end if;
  insert into public.acessos(user_id, status, decidido_por, decidido_em) values (u, s, (select auth.uid()), now())
  on conflict (user_id) do update set status = excluded.status, decidido_por = excluded.decidido_por, decidido_em = excluded.decidido_em;
  if s = 'membro' and coalesce(antes,'') <> 'membro' then perform public.push_chamar_ref('liberado', u::text); end if;
end;
$$;
revoke all on function public.admin_definir_acesso(uuid,text) from public, anon;
grant execute on function public.admin_definir_acesso(uuid,text) to authenticated;

-- a notificação ficou mais tolerante: o envio leva até 2 min (antes cortava em 5 s)
create or replace function public.push_chamar(tipo text, rid bigint)
returns void language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  select * into c from public.push_config where id = 1;
  if c is null or c.vapid_privada is null then return; end if;
  perform net.http_post(
    url := c.url || '/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json','x-segredo', c.segredo),
    body := jsonb_build_object('tipo', tipo, 'id', rid),
    timeout_milliseconds := 120000
  );
exception when others then null;  -- notificação nunca pode travar o app
end;
$$;

create or replace function public.push_chamar_ref(tipo text, ref text)
returns void language plpgsql security definer set search_path = ''
as $$
declare c record;
begin
  select * into c from public.push_config where id = 1;
  if c is null or c.vapid_privada is null then return; end if;
  perform net.http_post(
    url := c.url || '/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json','x-segredo', c.segredo),
    body := jsonb_build_object('tipo', tipo, 'ref', ref),
    timeout_milliseconds := 120000
  );
exception when others then null;
end;
$$;

select 'aprovador_ok' as status, (select count(*) from public.aprovadores) as aprovadores;
