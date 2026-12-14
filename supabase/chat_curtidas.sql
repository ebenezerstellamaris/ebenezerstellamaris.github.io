-- Curtir mensagem do chat com dois toques (dez/2026): conversas e grupos.
create table if not exists public.chat_curtidas (
  tabela text not null check (tabela in ('mensagens','grupo_mensagens')),
  msg_id bigint not null,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (tabela, msg_id, user_id)
);
alter table public.chat_curtidas enable row level security;
revoke all on public.chat_curtidas from anon, authenticated;
grant all on public.chat_curtidas to service_role;

-- quem pode ver/curtir: quem está na conversa (de/para) ou é do grupo
create or replace function public.chat_pode(t text, id bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select case
  when t = 'mensagens' then exists (select 1 from public.mensagens m where m.id = chat_pode.id and (select auth.uid()) in (m.de, m.para))
  when t = 'grupo_mensagens' then exists (select 1 from public.grupo_mensagens g where g.id = chat_pode.id and public.eh_do_grupo(g.grupo_id))
  else false end $$;
revoke all on function public.chat_pode(text, bigint) from public, anon, authenticated;

-- curtir / descurtir (alterna); devolve se ficou curtida
create or replace function public.chat_curtir(t text, id bigint)
returns boolean language plpgsql volatile security definer set search_path = ''
as $$ declare u uuid := (select auth.uid()); begin
  if u is null or not public.aprovado() or not public.chat_pode(t, id) then raise exception 'sem_permissao'; end if;
  if exists (select 1 from public.chat_curtidas c where c.tabela = t and c.msg_id = id and c.user_id = u) then
    delete from public.chat_curtidas c where c.tabela = t and c.msg_id = id and c.user_id = u; return false;
  end if;
  insert into public.chat_curtidas(tabela, msg_id, user_id) values (t, id, u); return true;
end; $$;
-- curtidas das mensagens que estão na tela
create or replace function public.chat_curtidas_de(t text, ids bigint[])
returns table (msg_id bigint, n int, eu boolean) language sql stable security definer set search_path = ''
as $$ select c.msg_id, count(*)::int, bool_or(c.user_id = (select auth.uid()))
  from public.chat_curtidas c where c.tabela = t and c.msg_id = any(ids) and public.chat_pode(t, c.msg_id)
  group by c.msg_id $$;
revoke all on function public.chat_curtir(text, bigint) from public, anon;
revoke all on function public.chat_curtidas_de(text, bigint[]) from public, anon;
grant execute on function public.chat_curtir(text, bigint) to authenticated;
grant execute on function public.chat_curtidas_de(text, bigint[]) to authenticated;
select 'ok' as chat_curtidas;
