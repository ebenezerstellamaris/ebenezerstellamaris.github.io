-- =====================================================================
--  Carteira de membro: QR code que muda a cada 30 segundos (dez/2026). Pode rodar mais de uma vez.
--  Um print da carteira não serve: o QR vence em ~2 minutos e a verificação acusa "expirado".
-- =====================================================================
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.carteira_segredo (id int primary key default 1 check (id = 1), chave bytea not null);
alter table public.carteira_segredo enable row level security;
revoke all on public.carteira_segredo from anon, authenticated;
insert into public.carteira_segredo(id, chave) values (1, extensions.gen_random_bytes(32)) on conflict (id) do nothing;

-- código do momento para o próprio membro: token.janela.assinatura
create or replace function public.carteira_codigo()
returns text language sql volatile security definer set search_path = ''
as $$
  select m.token::text || '.' || w::text || '.' ||
         left(encode(extensions.hmac(convert_to(m.token::text || ':' || w::text, 'UTF8'), (select chave from public.carteira_segredo where id = 1), 'sha256'::text), 'hex'), 12)
  from public.membros_numero m, (select floor(extract(epoch from now()) / 30)::bigint as w) j
  where m.user_id = (select auth.uid());
$$;
revoke all on function public.carteira_codigo() from public, anon;
grant execute on function public.carteira_codigo() to authenticated;

-- verificação pelo QR (qualquer pessoa): válido só se a assinatura confere e tem no máximo ~2 minutos
create or replace function public.carteira_verificar_qr(q text)
returns table (nome text, foto_url text, numero int, ativo boolean, valido boolean, idade_seg int)
language plpgsql stable security definer set search_path = ''
as $$
declare t uuid; w bigint; c text; agora bigint := floor(extract(epoch from now()) / 30)::bigint; ok boolean;
begin
  begin
    t := split_part(q, '.', 1)::uuid; w := split_part(q, '.', 2)::bigint; c := split_part(q, '.', 3);
  exception when others then return; end;
  ok := c = left(encode(extensions.hmac(convert_to(t::text || ':' || w::text, 'UTF8'), (select chave from public.carteira_segredo where id = 1), 'sha256'::text), 'hex'), 12)
        and w between agora - 4 and agora + 1;
  return query
    select p.nome, p.foto_url, m.numero,
           exists (select 1 from public.acessos a where a.user_id = m.user_id and a.status = 'membro'),
           ok, ((agora - w) * 30)::int
    from public.membros_numero m join public.perfis p on p.id = m.user_id
    where m.token = t;
end;
$$;
revoke all on function public.carteira_verificar_qr(text) from public;
grant execute on function public.carteira_verificar_qr(text) to anon, authenticated;

-- o QR fixo antigo deixa de valer
revoke execute on function public.carteira_verificar(uuid) from anon, authenticated;

select (select count(*) from public.carteira_segredo) as segredo_ok;
