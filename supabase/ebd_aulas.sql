-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
-- EBD em aulas: cada aula tem capa, título, descrição breve, arquivos
-- (PDF, imagem, áudio, vídeo, documentos), link do YouTube, curtidas e
-- dúvidas (comentários). Só professores da EBD (líderes do ministério
-- EBD, definidos pelo administrador) publicam.
-- =====================================================================
create table if not exists public.ebd_aulas (
  id bigint generated always as identity primary key,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  autor_id uuid references public.perfis(id) on delete set null,
  titulo text not null check (char_length(trim(titulo)) between 1 and 160),
  descricao text check (descricao is null or char_length(descricao) <= 1500),
  capa_url text,
  youtube_url text check (youtube_url is null or youtube_url ~* '^https://'),
  criado_em timestamptz not null default now()
);
create index if not exists ebd_aulas_min_idx on public.ebd_aulas(ministerio_id, criado_em desc);

create or replace function public.ebd_aulas_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin new.autor_id := coalesce((select auth.uid()), new.autor_id); return new; end; $$;
drop trigger if exists ebd_aulas_antes on public.ebd_aulas;
create trigger ebd_aulas_antes before insert on public.ebd_aulas for each row execute function public.ebd_aulas_antes();

alter table public.ebd_aulas enable row level security;
drop policy if exists ebd_aulas_ver on public.ebd_aulas;
create policy ebd_aulas_ver on public.ebd_aulas for select to authenticated using ((select public.aprovado()));
drop policy if exists ebd_aulas_criar on public.ebd_aulas;
create policy ebd_aulas_criar on public.ebd_aulas for insert to authenticated with check (public.eh_lider(ministerio_id));
drop policy if exists ebd_aulas_editar on public.ebd_aulas;
create policy ebd_aulas_editar on public.ebd_aulas for update to authenticated using (public.eh_lider(ministerio_id)) with check (public.eh_lider(ministerio_id));
drop policy if exists ebd_aulas_apagar on public.ebd_aulas;
create policy ebd_aulas_apagar on public.ebd_aulas for delete to authenticated using (public.eh_lider(ministerio_id));
revoke all on public.ebd_aulas from anon, authenticated;
grant select, delete on public.ebd_aulas to authenticated;
grant insert (ministerio_id, titulo, descricao, capa_url, youtube_url) on public.ebd_aulas to authenticated;
grant update (titulo, descricao, capa_url, youtube_url) on public.ebd_aulas to authenticated;

-- arquivos da aula
alter table public.materiais add column if not exists aula_id bigint references public.ebd_aulas(id) on delete cascade;
grant insert (aula_id) on public.materiais to authenticated;

-- materiais antigos (soltos) viram uma aula cada
do $$ declare r record; nova bigint; begin
  for r in select * from public.materiais where aula_id is null loop
    insert into public.ebd_aulas(ministerio_id, autor_id, titulo, descricao, capa_url, criado_em)
    values (r.ministerio_id, r.autor_id, r.titulo, r.descricao, case when r.tipo = 'imagem' then r.arquivo_url end, r.criado_em)
    returning id into nova;
    update public.materiais set aula_id = nova where id = r.id;
  end loop;
end $$;

-- curtidas e dúvidas
create table if not exists public.ebd_curtidas (
  aula_id bigint not null references public.ebd_aulas(id) on delete cascade,
  user_id uuid not null references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (aula_id, user_id)
);
create table if not exists public.ebd_comentarios (
  id bigint generated always as identity primary key,
  aula_id bigint not null references public.ebd_aulas(id) on delete cascade,
  autor_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  texto text not null check (char_length(trim(texto)) between 1 and 1000),
  criado_em timestamptz not null default now()
);
create index if not exists ebd_comentarios_aula_idx on public.ebd_comentarios(aula_id, criado_em);

alter table public.ebd_curtidas enable row level security;
alter table public.ebd_comentarios enable row level security;
revoke all on public.ebd_curtidas, public.ebd_comentarios from anon, authenticated;
drop policy if exists ebd_com_inserir on public.ebd_comentarios;
create policy ebd_com_inserir on public.ebd_comentarios for insert to authenticated
  with check (autor_id = (select auth.uid()) and (select public.aprovado()));
drop policy if exists ebd_com_apagar on public.ebd_comentarios;
create policy ebd_com_apagar on public.ebd_comentarios for delete to authenticated
  using (autor_id = (select auth.uid()) or exists (select 1 from public.ebd_aulas a where a.id = aula_id and public.eh_lider(a.ministerio_id)));
grant insert (aula_id, texto) on public.ebd_comentarios to authenticated;
grant delete on public.ebd_comentarios to authenticated;

-- lista de aulas (com arquivos, curtidas e nº de dúvidas)
create or replace function public.ebd_aulas_lista(m bigint)
returns table (id bigint, titulo text, descricao text, capa_url text, youtube_url text, criado_em timestamptz,
               autor_id uuid, autor_nome text, autor_foto text, curtidas bigint, curti boolean, comentarios bigint,
               arquivos jsonb, posso_editar boolean)
language sql stable security definer set search_path = ''
as $$
  select a.id, a.titulo, a.descricao, a.capa_url, a.youtube_url, a.criado_em, a.autor_id, p.nome, p.foto_url,
         (select count(*) from public.ebd_curtidas c where c.aula_id = a.id),
         exists (select 1 from public.ebd_curtidas c where c.aula_id = a.id and c.user_id = (select auth.uid())),
         (select count(*) from public.ebd_comentarios k where k.aula_id = a.id),
         coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'url', x.arquivo_url, 'nome', x.arquivo_nome, 'tipo', x.tipo, 'tamanho', x.tamanho) order by x.id)
                   from public.materiais x where x.aula_id = a.id), '[]'::jsonb),
         public.eh_lider(a.ministerio_id)
  from public.ebd_aulas a left join public.perfis p on p.id = a.autor_id
  where public.aprovado() and a.ministerio_id = m
  order by a.criado_em desc;
$$;
revoke all on function public.ebd_aulas_lista(bigint) from public;
grant execute on function public.ebd_aulas_lista(bigint) to authenticated;

create or replace function public.ebd_curtir(a bigint, quero boolean default null)
returns table (curti boolean, total bigint)
language plpgsql volatile security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid()); tem boolean;
begin
  if eu is null or not public.aprovado() then raise exception 'so_membros'; end if;
  tem := exists (select 1 from public.ebd_curtidas c where c.aula_id = a and c.user_id = eu);
  if coalesce(quero, not tem) then insert into public.ebd_curtidas(aula_id, user_id) values (a, eu) on conflict do nothing; curti := true;
  else delete from public.ebd_curtidas c where c.aula_id = a and c.user_id = eu; curti := false; end if;
  total := (select count(*) from public.ebd_curtidas c where c.aula_id = a);
  return next;
end;
$$;
revoke all on function public.ebd_curtir(bigint, boolean) from public;
grant execute on function public.ebd_curtir(bigint, boolean) to authenticated;

create or replace function public.ebd_duvidas(a bigint)
returns table (id bigint, texto text, criado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text,
               professor boolean, posso_apagar boolean)
language sql stable security definer set search_path = ''
as $$
  select k.id, k.texto, k.criado_em, k.autor_id, p.nome, p.foto_url,
         exists (select 1 from public.ministerio_lideres l join public.ebd_aulas au on au.ministerio_id = l.ministerio_id where au.id = k.aula_id and l.user_id = k.autor_id),
         k.autor_id = (select auth.uid()) or exists (select 1 from public.ebd_aulas au where au.id = k.aula_id and public.eh_lider(au.ministerio_id))
  from public.ebd_comentarios k join public.perfis p on p.id = k.autor_id
  where public.aprovado() and k.aula_id = a
  order by k.criado_em;
$$;
revoke all on function public.ebd_duvidas(bigint) from public;
grant execute on function public.ebd_duvidas(bigint) to authenticated;

-- notificações: aula nova e dúvidas
drop trigger if exists push_ebd_aulas on public.ebd_aulas;
create trigger push_ebd_aulas after insert on public.ebd_aulas for each row execute function public.push_ao_inserir();
drop trigger if exists push_ebd_comentarios on public.ebd_comentarios;
create trigger push_ebd_comentarios after insert on public.ebd_comentarios for each row execute function public.push_ao_inserir();

select (select count(*) from public.ebd_aulas) as aulas, (select count(*) from public.materiais where aula_id is null) as soltos;
