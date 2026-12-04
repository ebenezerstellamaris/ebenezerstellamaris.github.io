-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
-- Notificações no celular (Web Push) + "recebida / visualizada" nas mensagens
-- Rode uma vez no SQL Editor do Supabase. As chaves secretas NÃO ficam
-- neste arquivo: são gravadas em push_config direto no painel.
-- =====================================================================
create extension if not exists pg_net;

-- ---------- Recebida (✓✓ cinza) ----------
alter table public.mensagens add column if not exists entregue_em timestamptz;
grant select (entregue_em) on public.mensagens to authenticated;

create or replace function public.marcar_entregues()
returns void language sql volatile security definer set search_path = ''
as $$ update public.mensagens set entregue_em = now() where para = (select auth.uid()) and entregue_em is null; $$;
revoke all on function public.marcar_entregues() from public;
grant execute on function public.marcar_entregues() to authenticated;

-- ao ler, também conta como recebida
create or replace function public.marcar_lidas(outro uuid)
returns void language sql volatile security definer set search_path = ''
as $$ update public.mensagens set lida_em = now(), entregue_em = coalesce(entregue_em, now())
      where para = (select auth.uid()) and de = outro and lida_em is null; $$;
revoke all on function public.marcar_lidas(uuid) from public;
grant execute on function public.marcar_lidas(uuid) to authenticated;

-- lista de conversas agora diz se a última mensagem que eu mandei foi recebida/vista
drop function if exists public.minhas_conversas();
create function public.minhas_conversas()
returns table (outro uuid, nome text, foto_url text, ultima text, quando timestamptz, eu_enviei boolean, nao_lidas bigint, entregue boolean, lida boolean)
language sql stable security definer set search_path = ''
as $$
  with eu as (select (select auth.uid()) as id),
  m as (
    select case when x.de = eu.id then x.para else x.de end as outro, x.*
    from public.mensagens x, eu where x.de = eu.id or x.para = eu.id
  ),
  ult as (select distinct on (outro) outro, texto, criado_em, de, entregue_em, lida_em from m order by outro, criado_em desc)
  select u.outro, p.nome, p.foto_url, u.texto, u.criado_em, u.de = (select auth.uid()),
         (select count(*) from m where m.outro = u.outro and m.para = (select auth.uid()) and m.lida_em is null),
         u.entregue_em is not null, u.lida_em is not null
  from ult u join public.perfis p on p.id = u.outro
  order by u.criado_em desc;
$$;
revoke all on function public.minhas_conversas() from public;
grant execute on function public.minhas_conversas() to authenticated;

-- ---------- Inscrições de notificação (um registro por celular) ----------
create table if not exists public.push_inscricoes (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.perfis(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  criado_em timestamptz not null default now()
);
create index if not exists push_inscricoes_user_idx on public.push_inscricoes(user_id);
alter table public.push_inscricoes enable row level security;
revoke all on public.push_inscricoes from anon, authenticated;
grant all on public.push_inscricoes to service_role;

create or replace function public.push_registrar(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then raise exception 'sem_login'; end if;
  delete from public.push_inscricoes where endpoint = p_endpoint;
  insert into public.push_inscricoes(user_id, endpoint, p256dh, auth) values (eu, p_endpoint, p_p256dh, p_auth);
end;
$$;
revoke all on function public.push_registrar(text,text,text) from public;
grant execute on function public.push_registrar(text,text,text) to authenticated;

create or replace function public.push_remover(p_endpoint text)
returns void language sql volatile security definer set search_path = ''
as $$ delete from public.push_inscricoes where endpoint = p_endpoint and user_id = (select auth.uid()); $$;
revoke all on function public.push_remover(text) from public;
grant execute on function public.push_remover(text) to authenticated;

-- ---------- Configuração privada (ninguém do app lê) ----------
create table if not exists public.push_config (
  id int primary key default 1 check (id = 1),
  url text not null,
  segredo text not null default gen_random_uuid()::text,
  vapid_publica text,
  vapid_privada text
);
alter table public.push_config enable row level security;
revoke all on public.push_config from anon, authenticated;
grant all on public.push_config to service_role;

-- ---------- Disparo: chama a função "push" quando algo novo acontece ----------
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
    body := jsonb_build_object('tipo', tipo, 'id', rid)
  );
exception when others then null;  -- notificação nunca pode travar o app
end;
$$;
revoke all on function public.push_chamar(text,bigint) from public, anon, authenticated;

create or replace function public.push_ao_inserir()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin perform public.push_chamar(tg_table_name, new.id); return new; end; $$;

drop trigger if exists push_mensagens on public.mensagens;
create trigger push_mensagens after insert on public.mensagens for each row execute function public.push_ao_inserir();
drop trigger if exists push_escalas on public.escalas;
create trigger push_escalas after insert on public.escalas for each row execute function public.push_ao_inserir();
drop trigger if exists push_avisos on public.avisos;
create trigger push_avisos after insert on public.avisos for each row execute function public.push_ao_inserir();

-- ---------- Aniversariantes: todo dia às 8h (horário de Brasília) ----------
do $$
begin
  create extension if not exists pg_cron;
  perform cron.unschedule('push-aniversarios') where exists (select 1 from cron.job where jobname = 'push-aniversarios');
  perform cron.schedule('push-aniversarios', '0 11 * * *', $c$ select public.push_chamar('aniversario', 0) $c$);
exception when others then raise notice 'pg_cron indisponível: %', sqlerrm;
end $$;

-- Grava a URL do projeto (as chaves VAPID são gravadas à parte, no painel)
insert into public.push_config(id, url) values (1, 'https://jrkeqwldnsaadhbyjidi.supabase.co')
on conflict (id) do update set url = excluded.url;
