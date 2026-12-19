-- =====================================================================
--  Mensagem privada de boas-vindas (dez/2026). Pode rodar mais de uma vez.
--  Quando um novo cadastro é liberado (membro, congregado ou visitante),
--  a conta da igreja manda automaticamente uma mensagem no chat do app para a pessoa.
--  Congregados e visitantes passam a poder ler e responder as mensagens que recebem
--  (não podem iniciar conversa com ninguém).
-- =====================================================================

-- ---------- configuração: quem envia e o texto ([nome] = primeiro nome) ----------
create table if not exists public.boas_vindas_config (
  id int primary key default 1 check (id = 1),
  remetente uuid references public.perfis(id) on delete set null,
  texto text not null,
  ativo boolean not null default true
);
alter table public.boas_vindas_config enable row level security;
drop policy if exists bv_admin on public.boas_vindas_config;
create policy bv_admin on public.boas_vindas_config for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, update on public.boas_vindas_config to authenticated;

insert into public.boas_vindas_config (id, remetente, texto) values (1,
  -- conta da igreja: o e-mail igrejaebenezermaris@gmail.com (precisa ter entrado no app ao menos uma vez)
  (select u.id from auth.users u join public.perfis p on p.id = u.id where lower(u.email) = 'igrejaebenezermaris@gmail.com' limit 1),
'Olá, [nome]! Que alegria ter você com a gente!

Por aqui, você já pode começar a explorar o app:
- Compartilhar um versículo com seus amigos ou nas suas redes sociais.
- Entrar em um plano de leitura bíblico.
- Ouvir a Rádio Gospel Ebenézer.
- Consultar a agenda da igreja e se programar para participar dos cultos, eventos e voluntariado.

E tem muito mais, viu?
- Fazer uma oferta ou contribuir de forma rápida, segura e prática.
- Consultar a lista de aniversariantes.
- Compartilhar o app ou o endereço da igreja com seus amigos e parentes.

Qualquer dúvida é só chamar, estamos por aqui!')
on conflict (id) do update set texto = excluded.texto,
  remetente = coalesce(excluded.remetente, public.boas_vindas_config.remetente);

create table if not exists public.boas_vindas_enviadas (
  user_id uuid primary key references public.perfis(id) on delete cascade,
  enviada_em timestamptz not null default now()
);
alter table public.boas_vindas_enviadas enable row level security;
revoke all on public.boas_vindas_enviadas from anon, authenticated;

-- ---------- o envio automático usa o remetente configurado (não quem aprovou) ----------
create or replace function public.mensagens_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if coalesce(current_setting('app.envio_sistema', true), '') <> '1' then
    new.de := (select auth.uid());
  end if;
  new.criado_em := now(); new.lida_em := null;
  if new.para = new.de then raise exception 'mensagem_para_si'; end if;
  return new;
end;
$$;

create or replace function public.boas_vindas_enviar(uid uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare c record; nome text;
begin
  select * into c from public.boas_vindas_config where id = 1 and ativo;
  if c is null or c.remetente is null or uid = c.remetente then return; end if;
  if exists (select 1 from public.boas_vindas_enviadas where user_id = uid) then return; end if;
  select split_part(trim(p.nome), ' ', 1) into nome from public.perfis p where p.id = uid;
  perform set_config('app.envio_sistema', '1', true);
  insert into public.mensagens (de, para, texto)
    values (c.remetente, uid, replace(c.texto, '[nome]', coalesce(nullif(nome, ''), 'irmão(ã)')));
  perform set_config('app.envio_sistema', '', true);
  insert into public.boas_vindas_enviadas (user_id) values (uid) on conflict do nothing;
exception when others then
  perform set_config('app.envio_sistema', '', true);
  raise warning 'boas_vindas_enviar: %', sqlerrm;   -- nunca atrapalha a liberação do cadastro
end;
$$;
revoke all on function public.boas_vindas_enviar(uuid) from public, anon, authenticated;

create or replace function public.boas_vindas_gatilho()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status in ('membro','congregado','visitante')
     and (tg_op = 'INSERT' or coalesce(old.status, '') not in ('membro','congregado','visitante')) then
    perform public.boas_vindas_enviar(new.user_id);
  end if;
  return new;
end;
$$;
drop trigger if exists boas_vindas on public.acessos;
create trigger boas_vindas after insert or update of status on public.acessos
  for each row execute function public.boas_vindas_gatilho();

-- ---------- congregados e visitantes: leem e respondem só o que receberam ----------
create or replace function public.pode_responder(p uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.mensagens m where m.de = p and m.para = (select auth.uid())) $$;
revoke all on function public.pode_responder(uuid) from public, anon;
grant execute on function public.pode_responder(uuid) to authenticated;

drop policy if exists so_membros on public.mensagens;
create policy so_membros on public.mensagens as restrictive for all to authenticated
  using ((select public.aprovado()) or ((select public.participa()) and ((select auth.uid()) in (de, para))))
  with check ((select public.aprovado()) or ((select public.participa()) and (para = (select auth.uid()) or public.pode_responder(para))));

select 'boas_vindas_ok' as status,
  (select p.nome from public.boas_vindas_config c join public.perfis p on p.id = c.remetente where c.id = 1) as remetente;
