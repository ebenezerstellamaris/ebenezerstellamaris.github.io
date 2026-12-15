-- =====================================================================
--  Lista de "Membros" mostra membros, congregados e visitantes (dez/2026).
--  Pode rodar mais de uma vez. Quem ainda está "pendente" continua fora.
--  A coluna "vinculo" passa a trazer o nível dado pela administração
--  (membro / congregado / visitante), não o que a pessoa declarou.
-- =====================================================================
create or replace function public.diretorio_base()
returns table (id uuid, nome text, foto_url text, profissao text, empresa text, bio text, bairro text, cidade text, instagram text, whatsapp text, vinculo text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.profissao, p.empresa, p.bio, p.bairro, p.cidade, p.instagram,
         case when p.mostrar_whatsapp then p.telefone end,
         case when public.liberado(p.id) then 'membro' else a.status end
  from public.perfis p
  left join public.acessos a on a.user_id = p.id
  where (select auth.uid()) is not null
    and coalesce(trim(p.nome),'') <> ''
    and (public.liberado(p.id) or a.status in ('congregado','visitante'))
  order by lower(p.nome);
$$;

select 'diretorio_ok' as status,
  (select count(*) from public.diretorio_base()) as total,
  (select string_agg(v||':'||n, ' ') from (select vinculo v, count(*)::text n from public.diretorio_base() group by 1) z) as por_nivel;
