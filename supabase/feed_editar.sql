-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Feed: o autor pode editar a própria publicação (texto e link)
--  (rodar depois do feed.sql; pode rodar mais de uma vez)
-- =====================================================================
alter table public.posts add column if not exists editado_em timestamptz;

create or replace function public.posts_ao_editar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  -- só texto e link mudam; o resto fica como estava
  new.autor_id := old.autor_id; new.oficial := old.oficial; new.criado_em := old.criado_em;
  new.midia_url := old.midia_url; new.midia_tipo := old.midia_tipo;
  if new.texto is distinct from old.texto or new.video_link is distinct from old.video_link then
    new.editado_em := now();
  else
    new.editado_em := old.editado_em;
  end if;
  return new;
end;
$$;
drop trigger if exists posts_ao_editar on public.posts;
create trigger posts_ao_editar before update on public.posts for each row execute function public.posts_ao_editar();

drop policy if exists posts_editar on public.posts;
create policy posts_editar on public.posts for update to authenticated
  using (autor_id = (select auth.uid())) with check (autor_id = (select auth.uid()));
grant update (texto, video_link) on public.posts to authenticated;

-- feed passa a informar se o post foi editado
drop function if exists public.feed(timestamptz, int);
create function public.feed(antes timestamptz default null, limite int default 15)
returns table (id bigint, texto text, midia_url text, midia_tipo text, video_link text, oficial boolean,
               criado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text,
               curtidas bigint, curti boolean, comentarios bigint, meu boolean, editado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.texto, p.midia_url, p.midia_tipo, p.video_link, p.oficial, p.criado_em,
         p.autor_id, a.nome, a.foto_url,
         (select count(*) from public.curtidas c where c.post_id = p.id),
         exists (select 1 from public.curtidas c where c.post_id = p.id and c.user_id = (select auth.uid())),
         (select count(*) from public.comentarios k where k.post_id = p.id),
         p.autor_id = (select auth.uid()),
         p.editado_em
  from public.posts p
  join public.perfis a on a.id = p.autor_id
  where (p.oficial or (select auth.uid()) is not null)
    and (antes is null or p.criado_em < antes)
  order by p.criado_em desc
  limit least(greatest(coalesce(limite,15),1),50);
$$;
revoke all on function public.feed(timestamptz, int) from public;
grant execute on function public.feed(timestamptz, int) to anon, authenticated;
