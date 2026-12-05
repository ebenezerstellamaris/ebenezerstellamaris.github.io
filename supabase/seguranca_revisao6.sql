-- =====================================================================
--  Revisão — 8ª rodada (dez/2026). Pode rodar mais de uma vez.
--  Lista de membros e aniversariantes: só aparece quem já foi liberado
--  (membro, admin ou líder). Cadastro pendente/visitante fica só na tela do admin.
-- =====================================================================
create or replace function public.liberado(u uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.acessos a where a.user_id = u and a.status = 'membro')
          or exists (select 1 from public.admins ad where ad.user_id = u)
          or exists (select 1 from public.ministerio_lideres l where l.user_id = u) $$;
revoke all on function public.liberado(uuid) from public, anon, authenticated;

create or replace function public.diretorio_base()
returns table (id uuid, nome text, foto_url text, profissao text, empresa text, bio text, bairro text, cidade text, instagram text, whatsapp text, vinculo text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.profissao, p.empresa, p.bio, p.bairro, p.cidade, p.instagram,
         case when p.mostrar_whatsapp then p.telefone end, p.vinculo
  from public.perfis p
  where (select auth.uid()) is not null
    and coalesce(trim(p.nome),'') <> ''
    and public.liberado(p.id)
  order by lower(p.nome);
$$;

create or replace function public.aniversariantes_base()
returns table (id uuid, nome text, foto_url text, dia integer, mes integer)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, extract(day from p.data_nascimento)::int, extract(month from p.data_nascimento)::int
  from public.perfis p
  where (select auth.uid()) is not null
    and p.data_nascimento is not null and p.mostrar_aniversario
    and coalesce(trim(p.nome),'') <> ''
    and public.liberado(p.id)
  order by 5, 4, lower(p.nome);
$$;

select 'revisao6_ok' as status, (select count(*) from public.diretorio_base()) as no_diretorio;
