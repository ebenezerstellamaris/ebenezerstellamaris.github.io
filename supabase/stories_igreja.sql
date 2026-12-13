-- Story da Igreja (dez/2026): administrador publica story em nome da igreja (círculo próprio, 24 h).
alter table public.stories add column if not exists oficial boolean not null default false;

create or replace function public.stories_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.autor_id := (select auth.uid());
  new.criado_em := now();
  new.oficial := coalesce(new.oficial, false) and (select public.is_admin());   -- só administrador posta como igreja
  return new;
end;
$$;
grant insert (oficial) on public.stories to authenticated;

drop function if exists public.stories_ativos();
drop function if exists public.stories_ativos_base();
create function public.stories_ativos_base()
returns table (id bigint, autor_id uuid, autor_nome text, autor_foto text, midia_url text, midia_tipo text, legenda text, criado_em timestamptz, meu boolean, oficial boolean)
language sql stable security definer set search_path = ''
as $$
  select s.id, s.autor_id, a.nome, a.foto_url, s.midia_url, s.midia_tipo, s.legenda, s.criado_em,
         s.autor_id = (select auth.uid()), s.oficial
  from public.stories s join public.perfis a on a.id = s.autor_id
  where (select auth.uid()) is not null and s.criado_em > now() - interval '24 hours'
  order by s.criado_em;
$$;
create function public.stories_ativos()
returns table (id bigint, autor_id uuid, autor_nome text, autor_foto text, midia_url text, midia_tipo text, legenda text, criado_em timestamptz, meu boolean, oficial boolean)
language sql stable security definer set search_path = ''
as $$ select * from public.stories_ativos_base() where public.aprovado() $$;
revoke all on function public.stories_ativos_base() from public, anon, authenticated;
revoke all on function public.stories_ativos() from public, anon;
grant execute on function public.stories_ativos() to authenticated;
select 'ok' as stories_igreja;
