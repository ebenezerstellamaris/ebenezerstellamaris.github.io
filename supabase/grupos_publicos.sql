-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Grupos públicos (qualquer membro aprovado pode ver e entrar) ou privados (só quem foi adicionado)
alter table public.grupos add column if not exists publico boolean not null default false;

create or replace function public.grupo_definir_publico(p_grupo bigint, p_publico boolean)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.eh_adm_grupo(p_grupo) then raise exception 'so_admin_grupo'; end if;
  update public.grupos set publico = p_publico where id = p_grupo;
end $$;

create or replace function public.grupos_publicos()
returns table(id bigint, nome text, foto_url text, n_membros int)
language sql stable security definer set search_path = ''
as $$
  select g.id, g.nome, g.foto_url, (select count(*)::int from public.grupo_membros x where x.grupo_id = g.id)
  from public.grupos g
  where g.publico and public.aprovado()
    and not exists(select 1 from public.grupo_membros m where m.grupo_id = g.id and m.user_id = auth.uid())
  order by g.nome
$$;

create or replace function public.grupo_entrar(p_grupo bigint)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.aprovado() then raise exception 'so_membros'; end if;
  if not exists(select 1 from public.grupos where id = p_grupo and publico) then raise exception 'grupo_privado'; end if;
  insert into public.grupo_membros(grupo_id, user_id) values (p_grupo, auth.uid()) on conflict do nothing;
end $$;

do $$ declare f text; begin
  foreach f in array array['grupo_definir_publico(bigint,boolean)','grupos_publicos()','grupo_entrar(bigint)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
