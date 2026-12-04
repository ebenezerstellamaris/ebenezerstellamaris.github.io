-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Feed (rede social interna) e lista de Membros
--  (rodar depois de cadastro.sql; pode rodar mais de uma vez)
--
--  Segurança:
--   • Só quem está logado vê o feed completo e a lista de membros.
--     Visitantes sem login veem apenas os posts oficiais da igreja.
--   • Cada pessoa escolhe se aparece na lista de membros e se mostra o WhatsApp.
--   • Cada um publica/apaga só o que é seu; a administração apaga qualquer post.
-- =====================================================================

-- ---------- Perfil público (tudo opcional) ----------
alter table public.perfis add column if not exists foto_url text;
alter table public.perfis add column if not exists profissao text;
alter table public.perfis add column if not exists empresa text;
alter table public.perfis add column if not exists bio text;
alter table public.perfis add column if not exists bairro text;
alter table public.perfis add column if not exists cidade text;
alter table public.perfis add column if not exists instagram text;
alter table public.perfis add column if not exists no_diretorio boolean not null default false;
alter table public.perfis add column if not exists mostrar_whatsapp boolean not null default false;

-- Lista de membros: só para quem está logado, só quem aceitou aparecer
create or replace function public.diretorio()
returns table (id uuid, nome text, foto_url text, profissao text, empresa text, bio text,
               bairro text, cidade text, instagram text, whatsapp text, vinculo text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.profissao, p.empresa, p.bio, p.bairro, p.cidade, p.instagram,
         case when p.mostrar_whatsapp then p.telefone end, p.vinculo
  from public.perfis p
  where (select auth.uid()) is not null
    and p.no_diretorio
    and coalesce(trim(p.nome),'') <> ''
  order by lower(p.nome);
$$;
revoke all on function public.diretorio() from public;
grant execute on function public.diretorio() to authenticated;

-- ---------- Posts ----------
create table if not exists public.posts (
  id bigint generated always as identity primary key,
  autor_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  texto text not null default '' check (char_length(texto) <= 3000),
  midia_url text,
  midia_tipo text check (midia_tipo is null or midia_tipo in ('imagem','video')),
  video_link text,
  oficial boolean not null default false,
  criado_em timestamptz not null default now()
);
create index if not exists posts_criado_idx on public.posts(criado_em desc);

create table if not exists public.curtidas (
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.comentarios (
  id bigint generated always as identity primary key,
  post_id bigint not null references public.posts(id) on delete cascade,
  autor_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  texto text not null check (char_length(trim(texto)) between 1 and 1000),
  criado_em timestamptz not null default now()
);
create index if not exists comentarios_post_idx on public.comentarios(post_id, criado_em);

-- Post "oficial" (em nome da igreja) só pode vir de administrador
create or replace function public.posts_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.autor_id := (select auth.uid());
  new.oficial := coalesce(new.oficial, false) and (select public.is_admin());
  new.criado_em := now();
  return new;
end;
$$;
drop trigger if exists posts_antes on public.posts;
create trigger posts_antes before insert on public.posts for each row execute function public.posts_antes();

alter table public.posts enable row level security;
alter table public.curtidas enable row level security;
alter table public.comentarios enable row level security;

drop policy if exists posts_inserir on public.posts;
create policy posts_inserir on public.posts for insert to authenticated with check (autor_id = (select auth.uid()));
drop policy if exists posts_apagar on public.posts;
create policy posts_apagar on public.posts for delete to authenticated using (autor_id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists curtidas_inserir on public.curtidas;
create policy curtidas_inserir on public.curtidas for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists curtidas_apagar on public.curtidas;
create policy curtidas_apagar on public.curtidas for delete to authenticated using (user_id = (select auth.uid()));

drop policy if exists comentarios_inserir on public.comentarios;
create policy comentarios_inserir on public.comentarios for insert to authenticated with check (autor_id = (select auth.uid()));
drop policy if exists comentarios_apagar on public.comentarios;
create policy comentarios_apagar on public.comentarios for delete to authenticated using (autor_id = (select auth.uid()) or (select public.is_admin()));

-- Leitura é feita pelas funções abaixo (não direto nas tabelas)
revoke all on public.posts, public.curtidas, public.comentarios from anon, authenticated;
grant insert (texto, midia_url, midia_tipo, video_link, oficial) on public.posts to authenticated;
grant delete on public.posts to authenticated;
grant insert (post_id) on public.curtidas to authenticated;
grant delete on public.curtidas to authenticated;
grant select (post_id, user_id) on public.curtidas to authenticated;
grant insert (post_id, texto) on public.comentarios to authenticated;
grant delete on public.comentarios to authenticated;
grant select (id) on public.posts, public.comentarios to authenticated;
drop policy if exists posts_ver_id on public.posts;
create policy posts_ver_id on public.posts for select to authenticated using (true);
drop policy if exists comentarios_ver_id on public.comentarios;
create policy comentarios_ver_id on public.comentarios for select to authenticated using (true);
drop policy if exists curtidas_ver on public.curtidas;
create policy curtidas_ver on public.curtidas for select to authenticated using (user_id = (select auth.uid()));
grant usage, select on all sequences in schema public to authenticated;

-- Feed: posts com autor, curtidas e comentários
create or replace function public.feed(antes timestamptz default null, limite int default 15)
returns table (id bigint, texto text, midia_url text, midia_tipo text, video_link text, oficial boolean,
               criado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text,
               curtidas bigint, curti boolean, comentarios bigint, meu boolean)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.texto, p.midia_url, p.midia_tipo, p.video_link, p.oficial, p.criado_em,
         p.autor_id, a.nome, a.foto_url,
         (select count(*) from public.curtidas c where c.post_id = p.id),
         exists (select 1 from public.curtidas c where c.post_id = p.id and c.user_id = (select auth.uid())),
         (select count(*) from public.comentarios k where k.post_id = p.id),
         p.autor_id = (select auth.uid())
  from public.posts p
  join public.perfis a on a.id = p.autor_id
  where (p.oficial or (select auth.uid()) is not null)
    and (antes is null or p.criado_em < antes)
  order by p.criado_em desc
  limit least(greatest(coalesce(limite,15),1),50);
$$;
revoke all on function public.feed(timestamptz, int) from public;
grant execute on function public.feed(timestamptz, int) to anon, authenticated;

create or replace function public.comentarios_do_post(p bigint)
returns table (id bigint, texto text, criado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text, meu boolean)
language sql stable security definer set search_path = ''
as $$
  select k.id, k.texto, k.criado_em, k.autor_id, a.nome, a.foto_url, k.autor_id = (select auth.uid())
  from public.comentarios k
  join public.perfis a on a.id = k.autor_id
  join public.posts po on po.id = k.post_id
  where k.post_id = p and (po.oficial or (select auth.uid()) is not null)
  order by k.criado_em;
$$;
revoke all on function public.comentarios_do_post(bigint) from public;
grant execute on function public.comentarios_do_post(bigint) to anon, authenticated;

-- ---------- Arquivos do feed e fotos de perfil ----------
-- Pasta "feed": cada pessoa só grava dentro da própria pasta (o id dela).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('feed', 'feed', true, 52428800,
        array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','video/webm'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists feed_inserir on storage.objects;
create policy feed_inserir on storage.objects for insert to authenticated
  with check (bucket_id = 'feed' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists feed_apagar on storage.objects;
create policy feed_apagar on storage.objects for delete to authenticated
  using (bucket_id = 'feed' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));
