-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Feed mais vivo: respostas e curtidas em comentários, @menções, avisos para o autor
-- (comentários, respostas, menções e curtidas agrupadas) e enquete nos stories.

-- ---------- Respostas e curtidas em comentários ----------
alter table public.comentarios add column if not exists pai_id bigint references public.comentarios(id) on delete cascade;
grant insert (post_id, texto, pai_id) on public.comentarios to authenticated;

create table if not exists public.comentario_curtidas (
  comentario_id bigint not null references public.comentarios(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (comentario_id, user_id)
);
alter table public.comentario_curtidas enable row level security;
drop policy if exists so_membros on public.comentario_curtidas;
create policy so_membros on public.comentario_curtidas as restrictive for all to authenticated
  using ((select public.aprovado())) with check ((select public.aprovado()));
drop policy if exists cc_inserir on public.comentario_curtidas;
create policy cc_inserir on public.comentario_curtidas for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists cc_apagar on public.comentario_curtidas;
create policy cc_apagar on public.comentario_curtidas for delete to authenticated using (user_id = (select auth.uid()));
drop policy if exists cc_ver on public.comentario_curtidas;
create policy cc_ver on public.comentario_curtidas for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.comentario_curtidas from anon, authenticated;
grant insert (comentario_id) on public.comentario_curtidas to authenticated;
grant delete, select on public.comentario_curtidas to authenticated;

create or replace function public.comentarios_extras(p bigint)
returns table(id bigint, pai_id bigint, curtidas int, eu boolean)
language sql stable security definer set search_path = ''
as $$
  select k.id, k.pai_id,
    (select count(*)::int from public.comentario_curtidas c where c.comentario_id = k.id),
    exists(select 1 from public.comentario_curtidas c where c.comentario_id = k.id and c.user_id = (select auth.uid()))
  from public.comentarios k where k.post_id = p and public.aprovado()
$$;
revoke all on function public.comentarios_extras(bigint) from public, anon;
grant execute on function public.comentarios_extras(bigint) to authenticated;

-- ---------- Avisos para o autor ----------
-- comentário novo (o push decide: menção, resposta ou comentário no post)
drop trigger if exists push_comentarios on public.comentarios;
create trigger push_comentarios after insert on public.comentarios for each row execute function public.push_ao_inserir();

-- curtidas: no máximo um aviso a cada 10 minutos por publicação ("Flávio e mais 4 curtiram")
create table if not exists public.curtidas_aviso (post_id bigint primary key references public.posts(id) on delete cascade, em timestamptz not null);
alter table public.curtidas_aviso enable row level security;
revoke all on public.curtidas_aviso from anon, authenticated;
create or replace function public.push_curtida()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if exists (select 1 from public.posts p where p.id = new.post_id and p.autor_id <> new.user_id)
     and not exists (select 1 from public.curtidas_aviso a where a.post_id = new.post_id and a.em > now() - interval '10 minutes') then
    insert into public.curtidas_aviso(post_id, em) values (new.post_id, now())
      on conflict (post_id) do update set em = excluded.em;
    perform public.push_chamar('curtidas', new.post_id);
  end if;
  return new; end; $$;
drop trigger if exists push_curtidas on public.curtidas;
create trigger push_curtidas after insert on public.curtidas for each row execute function public.push_curtida();

-- ---------- Enquete nos stories ----------
create table if not exists public.story_enquetes (
  story_id bigint primary key references public.stories(id) on delete cascade,
  pergunta text not null check (char_length(btrim(pergunta)) between 1 and 80),
  opcoes jsonb not null check (jsonb_typeof(opcoes) = 'array' and jsonb_array_length(opcoes) between 2 and 4),
  x real not null default .5, y real not null default .5, s real not null default .06,
  criado_em timestamptz not null default now()
);
create table if not exists public.story_votos (
  story_id bigint not null references public.story_enquetes(story_id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  opcao int not null check (opcao between 0 and 3),
  criado_em timestamptz not null default now(),
  primary key (story_id, user_id)
);
alter table public.story_enquetes enable row level security;
alter table public.story_votos enable row level security;
drop policy if exists se_inserir on public.story_enquetes;
create policy se_inserir on public.story_enquetes for insert to authenticated
  with check (exists (select 1 from public.stories s where s.id = story_id and s.autor_id = (select auth.uid())));
drop policy if exists sv_inserir on public.story_votos;
create policy sv_inserir on public.story_votos for insert to authenticated
  with check (user_id = (select auth.uid()) and (select public.aprovado()));
revoke all on public.story_enquetes, public.story_votos from anon, authenticated;
grant insert (story_id, pergunta, opcoes, x, y, s) on public.story_enquetes to authenticated;
grant insert (story_id, opcao) on public.story_votos to authenticated;

create or replace function public.story_enquete(sid bigint)
returns table(pergunta text, opcoes jsonb, x real, y real, s real, votos jsonb, total int, meu int, autor boolean)
language sql stable security definer set search_path = ''
as $$
  select e.pergunta, e.opcoes, e.x, e.y, e.s,
    (select jsonb_agg((select count(*) from public.story_votos v where v.story_id = sid and v.opcao = g) order by g)
       from generate_series(0, jsonb_array_length(e.opcoes) - 1) g),
    (select count(*)::int from public.story_votos v where v.story_id = sid),
    (select v.opcao from public.story_votos v where v.story_id = sid and v.user_id = (select auth.uid())),
    exists (select 1 from public.stories st where st.id = sid and st.autor_id = (select auth.uid()))
  from public.story_enquetes e where e.story_id = sid and public.aprovado()
$$;
create or replace function public.story_votantes(sid bigint)
returns table(opcao int, user_id uuid, nome text, foto_url text)
language sql stable security definer set search_path = ''
as $$
  select v.opcao, v.user_id, p.nome, p.foto_url
  from public.story_votos v join public.perfis p on p.id = v.user_id
  where v.story_id = sid and (public.is_admin() or exists (select 1 from public.stories st where st.id = sid and st.autor_id = (select auth.uid())))
  order by v.opcao, v.criado_em
$$;
revoke all on function public.story_enquete(bigint) from public, anon;
revoke all on function public.story_votantes(bigint) from public, anon;
grant execute on function public.story_enquete(bigint) to authenticated;
grant execute on function public.story_votantes(bigint) to authenticated;

select (select count(*) from information_schema.columns where table_name = 'comentarios' and column_name = 'pai_id') as pai_id,
       to_regclass('public.story_enquetes') is not null as enquetes;
