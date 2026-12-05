-- =====================================================================
--  Revisão de segurança — 4ª rodada (dez/2026). Pode rodar mais de uma vez.
--  Inscrição de notificação: só servidores de push oficiais, chaves de tamanho normal,
--  e no máximo 5 aparelhos por conta.
-- =====================================================================
create or replace function public.push_endpoint_ok(u text)
returns boolean language sql immutable set search_path = ''
as $$ select length(u) <= 1000 and u ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)?push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/' $$;

create or replace function public.push_registrar(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then raise exception 'sem_login'; end if;
  if not public.push_endpoint_ok(p_endpoint) or length(coalesce(p_p256dh,'')) not between 20 and 120
     or length(coalesce(p_auth,'')) not between 10 and 40 then raise exception 'endpoint_invalido'; end if;
  -- o mesmo aparelho (mesmas chaves) pode passar de uma conta para outra; endpoint alheio com outras chaves, não
  delete from public.push_inscricoes where endpoint = p_endpoint and (user_id = eu or (p256dh = p_p256dh and auth = p_auth));
  if exists (select 1 from public.push_inscricoes where endpoint = p_endpoint) then raise exception 'inscricao_de_outra_conta'; end if;
  insert into public.push_inscricoes(user_id, endpoint, p256dh, auth) values (eu, p_endpoint, p_p256dh, p_auth);
  delete from public.push_inscricoes where user_id = eu
    and id not in (select id from public.push_inscricoes where user_id = eu order by id desc limit 5);
end;
$$;

delete from public.push_inscricoes where not public.push_endpoint_ok(endpoint);
alter table public.push_inscricoes drop constraint if exists push_endpoint_oficial;
alter table public.push_inscricoes add constraint push_endpoint_oficial check (public.push_endpoint_ok(endpoint));

select 'revisao4_ok' as status;
