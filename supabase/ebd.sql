-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  EBD — Escola Bíblica Dominical: biblioteca de materiais
--  (rodar depois de feed_carrossel.sql; pode rodar mais de uma vez)
--
--  • Quem envia: administração e os professores (líderes do ministério "EBD").
--  • Quem vê: todos os membros logados.
--  • Arquivos: PDF, imagens, áudios, vídeos e documentos (Word, PowerPoint, Excel), até 50 MB.
-- =====================================================================

-- Ministério da EBD (os professores entram como "líderes" dele)
insert into public.ministerios (nome, descricao, ordem)
select 'EBD — Escola Bíblica Dominical', 'Estudo da Palavra aos domingos, com classes para todas as idades.', 2
where not exists (select 1 from public.ministerios where nome ilike 'EBD%' or nome ilike '%escola b%blica%');

create table if not exists public.materiais (
  id bigint generated always as identity primary key,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  autor_id uuid not null default auth.uid() references public.perfis(id) on delete set null,
  titulo text not null check (char_length(trim(titulo)) between 1 and 160),
  descricao text check (descricao is null or char_length(descricao) <= 1000),
  turma text check (turma is null or char_length(turma) <= 80),
  arquivo_url text not null,
  arquivo_nome text,
  tipo text not null check (tipo in ('pdf','imagem','audio','video','doc')),
  tamanho bigint,
  criado_em timestamptz not null default now()
);
create index if not exists materiais_min_idx on public.materiais(ministerio_id, criado_em desc);

create or replace function public.materiais_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin new.autor_id := (select auth.uid()); new.criado_em := now(); return new; end; $$;
drop trigger if exists materiais_antes on public.materiais;
create trigger materiais_antes before insert on public.materiais for each row execute function public.materiais_antes();

alter table public.materiais enable row level security;
drop policy if exists materiais_ver on public.materiais;
create policy materiais_ver on public.materiais for select to authenticated using (true);
drop policy if exists materiais_inserir on public.materiais;
create policy materiais_inserir on public.materiais for insert to authenticated with check (public.eh_lider(ministerio_id));
drop policy if exists materiais_editar on public.materiais;
create policy materiais_editar on public.materiais for update to authenticated using (public.eh_lider(ministerio_id)) with check (public.eh_lider(ministerio_id));
drop policy if exists materiais_apagar on public.materiais;
create policy materiais_apagar on public.materiais for delete to authenticated using (public.eh_lider(ministerio_id));
revoke all on public.materiais from anon, authenticated;
grant select on public.materiais to authenticated;
grant insert (ministerio_id, titulo, descricao, turma, arquivo_url, arquivo_nome, tipo, tamanho) on public.materiais to authenticated;
grant update (titulo, descricao, turma) on public.materiais to authenticated;
grant delete on public.materiais to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Nome de quem enviou (sem expor o perfil inteiro)
create or replace function public.materiais_lista(m bigint)
returns table (id bigint, titulo text, descricao text, turma text, arquivo_url text, arquivo_nome text, tipo text,
               tamanho bigint, criado_em timestamptz, autor_nome text, posso_editar boolean)
language sql stable security definer set search_path = ''
as $$
  select x.id, x.titulo, x.descricao, x.turma, x.arquivo_url, x.arquivo_nome, x.tipo, x.tamanho, x.criado_em,
         p.nome, public.eh_lider(x.ministerio_id)
  from public.materiais x left join public.perfis p on p.id = x.autor_id
  where (select auth.uid()) is not null and x.ministerio_id = m
  order by x.criado_em desc;
$$;
revoke all on function public.materiais_lista(bigint) from public;
grant execute on function public.materiais_lista(bigint) to authenticated;

-- ---------- Arquivos ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('materiais', 'materiais', true, 52428800, array[
  'application/pdf','image/jpeg','image/png','image/webp','image/heic',
  'audio/mpeg','audio/mp4','audio/x-m4a','audio/aac','audio/ogg','audio/wav','audio/webm',
  'video/mp4','video/quicktime','video/webm',
  'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'text/plain'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists materiais_arq_inserir on storage.objects;
create policy materiais_arq_inserir on storage.objects for insert to authenticated
  with check (bucket_id = 'materiais' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.lidera_algum()));
drop policy if exists materiais_arq_apagar on storage.objects;
create policy materiais_arq_apagar on storage.objects for delete to authenticated
  using (bucket_id = 'materiais' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));
