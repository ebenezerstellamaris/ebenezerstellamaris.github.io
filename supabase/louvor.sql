-- =====================================================================
--  Louvor: músicas, repertórios por culto e a ordem das músicas
--  (rodar depois do schema.sql; pode rodar mais de uma vez)
-- =====================================================================
create table if not exists public.musicas (
  id bigint generated always as identity primary key,
  titulo text not null,
  artista text,
  tom text,
  letra text not null default '',
  youtube_url text,
  cifra_url text,
  criado_em timestamptz not null default now()
);

create table if not exists public.repertorios (
  id bigint generated always as identity primary key,
  data date not null,
  culto text,
  observacao text
);

create table if not exists public.repertorio_musicas (
  repertorio_id bigint not null references public.repertorios(id) on delete cascade,
  musica_id bigint not null references public.musicas(id) on delete cascade,
  ordem int not null default 0,
  primary key (repertorio_id, musica_id)
);
create index if not exists repertorio_musicas_musica_idx on public.repertorio_musicas(musica_id);
create index if not exists repertorios_data_idx on public.repertorios(data);

alter table public.musicas enable row level security;
alter table public.repertorios enable row level security;
alter table public.repertorio_musicas enable row level security;

-- Qualquer pessoa lê; só admin altera
do $$
declare t text;
begin
  foreach t in array array['musicas','repertorios','repertorio_musicas'] loop
    execute format('drop policy if exists %1$s_ler on public.%1$s', t);
    execute format('create policy %1$s_ler on public.%1$s for select to anon, authenticated using (true)', t);
    execute format('drop policy if exists %1$s_admin_inserir on public.%1$s', t);
    execute format('create policy %1$s_admin_inserir on public.%1$s for insert to authenticated with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_editar on public.%1$s', t);
    execute format('create policy %1$s_admin_editar on public.%1$s for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_apagar on public.%1$s', t);
    execute format('create policy %1$s_admin_apagar on public.%1$s for delete to authenticated using ((select public.is_admin()))', t);
  end loop;
end $$;

grant select on public.musicas, public.repertorios, public.repertorio_musicas to anon, authenticated;
grant insert, update, delete on public.musicas, public.repertorios, public.repertorio_musicas to authenticated;
grant usage, select on all sequences in schema public to authenticated;
