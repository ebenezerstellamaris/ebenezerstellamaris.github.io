-- Quem curtiu uma aula da EBD (dez/2026). Pode rodar mais de uma vez.
create or replace function public.ebd_quem_curtiu(a bigint)
returns table (id uuid, nome text, foto_url text, quando timestamptz)
language sql stable security definer set search_path = ''
as $$
  select pf.id, pf.nome, pf.foto_url, c.criado_em
  from public.ebd_curtidas c join public.perfis pf on pf.id = c.user_id
  where c.aula_id = a and public.congregado_ou_mais()
  order by c.criado_em desc
  limit 500;
$$;
revoke all on function public.ebd_quem_curtiu(bigint) from public, anon;
grant execute on function public.ebd_quem_curtiu(bigint) to authenticated;
select 'ok' as ebd_quem_curtiu;
