-- =====================================================================
--  Três níveis de acesso (dez/2026): visitante, congregado e membro. Pode rodar mais de uma vez.
--  • Visitante (e cadastro pendente): avisos, galeria, como chegar, Pix, oração, agenda, Bíblia…
--  • Congregado: tudo do visitante + feed (ver, curtir, comentar, publicar, stories), louvor e EBD.
--    Não vê a lista de membros, aniversariantes nem o chat.
--  • Membro: tudo, menos a administração.
--  Quem define e muda o nível: só os aprovadores (Pr. Gabriel, Pr. Israel e Dora).
-- =====================================================================

-- 1) novo status
alter table public.acessos drop constraint if exists acessos_status_check;
alter table public.acessos add constraint acessos_status_check check (status in ('pendente','membro','visitante','congregado'));

-- 2) "congregado ou mais": membro aprovado (aprovado()) ou congregado
create or replace function public.congregado_ou_mais()
returns boolean language sql stable security definer set search_path = ''
as $$
  select (select auth.uid()) is not null and (
    public.aprovado()
    or exists (select 1 from public.acessos a where a.user_id = (select auth.uid()) and a.status = 'congregado'));
$$;
revoke all on function public.congregado_ou_mais() from public;
grant execute on function public.congregado_ou_mais() to authenticated, anon, service_role;

-- 3) aprovadores escolhem o nível
create or replace function public.admin_definir_acesso(u uuid, s text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare antes text;
begin
  if not public.eh_aprovador() then raise exception 'so_aprovador'; end if;
  if s not in ('pendente','membro','visitante','congregado') then raise exception 'status_invalido'; end if;
  select status into antes from public.acessos where user_id = u;
  insert into public.acessos(user_id, status, decidido_por, decidido_em) values (u, s, (select auth.uid()), now())
  on conflict (user_id) do update set status = excluded.status, decidido_por = excluded.decidido_por, decidido_em = excluded.decidido_em;
  if s = 'membro' and coalesce(antes,'') <> 'membro' then perform public.push_chamar_ref('liberado', u::text); end if;
end;
$$;
revoke all on function public.admin_definir_acesso(uuid,text) from public, anon;
grant execute on function public.admin_definir_acesso(uuid,text) to authenticated;

-- 4) Feed e EBD passam a aceitar congregado: troca aprovado() por congregado_ou_mais() nessas funções
do $$
declare f record; def text; novo text;
begin
  for f in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in (
      'feed','comentarios_do_post','stories_ativos','materiais_lista','feed_base','comentarios_do_post_base','stories_ativos_base','materiais_lista_base',
      'comentarios_extras','story_enquete','story_votantes','quem_curtiu','comentario_editar',
      'ebd_aulas_lista','ebd_curtir','ebd_duvidas')
  loop
    def := pg_get_functiondef(f.oid);
    novo := regexp_replace(def, '(public\.)?aprovado\(\)', 'public.congregado_ou_mais()', 'g');
    if novo <> def then execute novo; end if;
  end loop;
end $$;

-- 5) ...e nas regras das tabelas e arquivos do feed e da EBD
do $$
declare p record; q text; c text; sqltxt text;
begin
  for p in
    select schemaname, tablename, policyname, qual, with_check from pg_policies
    where ((schemaname = 'public' and tablename in ('posts','comentarios','curtidas','stories','materiais','comentario_curtidas','story_votos','ebd_aulas','ebd_comentarios'))
        or (schemaname = 'storage' and tablename = 'objects' and policyname = 'feed_inserir'))
      and (coalesce(qual,'') ~ 'aprovado\(\)' or coalesce(with_check,'') ~ 'aprovado\(\)')
  loop
    q := regexp_replace(p.qual, '(public\.)?aprovado\(\)', 'public.congregado_ou_mais()', 'g');
    c := regexp_replace(p.with_check, '(public\.)?aprovado\(\)', 'public.congregado_ou_mais()', 'g');
    sqltxt := format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename);
    if q is not null then sqltxt := sqltxt || ' using (' || q || ')'; end if;
    if c is not null then sqltxt := sqltxt || ' with check (' || c || ')'; end if;
    execute sqltxt;
  end loop;
end $$;

-- conferência: o que ainda depende de aprovado() nessas áreas deveria ser zero
select
  (select count(*) from pg_policies where ((schemaname='public' and tablename in ('posts','comentarios','curtidas','stories','materiais','comentario_curtidas','story_votos','ebd_aulas','ebd_comentarios')) or policyname='feed_inserir')
     and (coalesce(qual,'') ~ 'aprovado\(\)' or coalesce(with_check,'') ~ 'aprovado\(\)')) as regras_restantes,
  (select count(*) from pg_policies where ((schemaname='public' and tablename in ('posts','comentarios','curtidas','stories','materiais','comentario_curtidas','story_votos','ebd_aulas','ebd_comentarios')) or policyname='feed_inserir')
     and (coalesce(qual,'') ~ 'congregado_ou_mais' or coalesce(with_check,'') ~ 'congregado_ou_mais')) as regras_trocadas,
  (select count(*) from pg_proc where pronamespace='public'::regnamespace and prosrc ~ 'congregado_ou_mais') as funcoes_trocadas;
