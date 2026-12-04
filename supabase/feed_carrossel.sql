-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Feed: carrossel (várias fotos/vídeos no mesmo post, até 10)
--  (rodar depois de aniversarios_mensagens.sql; pode rodar mais de uma vez)
-- =====================================================================
alter table public.posts add column if not exists midias jsonb;
alter table public.posts drop constraint if exists posts_midias_chk;
alter table public.posts add constraint posts_midias_chk
  check (midias is null or (jsonb_typeof(midias) = 'array' and jsonb_array_length(midias) between 1 and 10));
grant insert (midias) on public.posts to authenticated;

-- a edição continua mexendo só no texto e no link
create or replace function public.posts_ao_editar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.autor_id := old.autor_id; new.oficial := old.oficial; new.criado_em := old.criado_em;
  new.midia_url := old.midia_url; new.midia_tipo := old.midia_tipo; new.midias := old.midias;
  if new.texto is distinct from old.texto or new.video_link is distinct from old.video_link then
    new.editado_em := now();
  else
    new.editado_em := old.editado_em;
  end if;
  return new;
end;
$$;

drop function if exists public.feed(timestamptz, int);
create function public.feed(antes timestamptz default null, limite int default 15)
returns table (id bigint, texto text, midia_url text, midia_tipo text, video_link text, oficial boolean,
               criado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text,
               curtidas bigint, curti boolean, comentarios bigint, meu boolean, editado_em timestamptz, midias jsonb)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.texto, p.midia_url, p.midia_tipo, p.video_link, p.oficial, p.criado_em,
         p.autor_id, a.nome, a.foto_url,
         (select count(*) from public.curtidas c where c.post_id = p.id),
         exists (select 1 from public.curtidas c where c.post_id = p.id and c.user_id = (select auth.uid())),
         (select count(*) from public.comentarios k where k.post_id = p.id),
         p.autor_id = (select auth.uid()),
         p.editado_em, p.midias
  from public.posts p
  join public.perfis a on a.id = p.autor_id
  where (p.oficial or (select auth.uid()) is not null)
    and (antes is null or p.criado_em < antes)
  order by p.criado_em desc
  limit least(greatest(coalesce(limite,15),1),50);
$$;
revoke all on function public.feed(timestamptz, int) from public;
grant execute on function public.feed(timestamptz, int) to anon, authenticated;
