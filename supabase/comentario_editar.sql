-- =====================================================================
--  Editar o próprio comentário do feed em até 15 minutos (dez/2026). Pode rodar mais de uma vez.
-- =====================================================================
alter table public.comentarios add column if not exists editado_em timestamptz;

create or replace function public.comentario_editar(cid bigint, txt text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare k record; t text := btrim(coalesce(txt, ''));
begin
  if (select auth.uid()) is null or not public.aprovado() then raise exception 'so_membros'; end if;
  if t = '' then raise exception 'comentario_vazio'; end if;
  if length(t) > 2000 then raise exception 'comentario_longo'; end if;
  select * into k from public.comentarios where id = cid;
  if not found or k.autor_id <> (select auth.uid()) then raise exception 'comentario_alheio'; end if;
  if k.criado_em < now() - interval '15 minutes' then raise exception 'prazo_edicao'; end if;
  update public.comentarios set texto = t, editado_em = now() where id = cid and texto is distinct from t;
end;
$$;
revoke all on function public.comentario_editar(bigint, text) from public, anon;
grant execute on function public.comentario_editar(bigint, text) to authenticated;

drop function if exists public.comentarios_extras(bigint);
create function public.comentarios_extras(p bigint)
returns table(id bigint, pai_id bigint, curtidas int, eu boolean, editado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select k.id, k.pai_id,
    (select count(*)::int from public.comentario_curtidas c where c.comentario_id = k.id),
    exists(select 1 from public.comentario_curtidas c where c.comentario_id = k.id and c.user_id = (select auth.uid())),
    k.editado_em
  from public.comentarios k where k.post_id = p and public.aprovado()
$$;
revoke all on function public.comentarios_extras(bigint) from public, anon;
grant execute on function public.comentarios_extras(bigint) to authenticated;

select 'comentario_editar_ok' as status;
