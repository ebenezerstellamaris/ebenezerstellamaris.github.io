-- =====================================================================
--  Novas formas de ganhar pontos (lista da Dora, dez/2026)
--  Prioridade: levar a igreja para fora. Visitantes e congregados também pontuam
--  e entram no ranking. Pode rodar mais de uma vez.
--  Valores e limites ficam aqui; para mudar, edite e rode de novo.
-- =====================================================================

-- quem participa da pontuação: membros, congregados e visitantes já liberados
create or replace function public.membros_ids()
returns table(user_id uuid) language sql stable security definer set search_path = ''
as $$ select p.id from public.perfis p where exists (select 1 from public.acessos a where a.user_id = p.id and a.status in ('membro','congregado','visitante')) $$;
revoke all on function public.membros_ids() from public, anon, authenticated;

create or replace function public.participa()
returns boolean language sql stable security definer set search_path = ''
as $$ select public.aprovado() or exists (select 1 from public.acessos a where a.user_id = (select auth.uid()) and a.status in ('congregado','visitante')) $$;
grant execute on function public.participa() to authenticated;

-- ranking: igual ao de antes, mas visível também para congregados e visitantes
create or replace function public.ranking(periodo text)
returns table(pos int, user_id uuid, nome text, foto_url text, pontos int, total int)
language sql stable security definer set search_path = ''
as $$
  with base as (
    select m.user_id, p.nome, p.foto_url,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id
        and (periodo = 'legado' or x.criado_em >= public.inicio_mes())), 0)::int pts,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id), 0)::int tot
    from public.membros_ids() m join public.perfis p on p.id = m.user_id
  ), r as (select *, (rank() over (order by pts desc))::int ps from base)
  select ps, user_id, nome, foto_url, pts, tot from r
  where public.participa() and (public.is_admin() or public.is_pastor_oracao() or (ps <= 10 and pts > 0))
  order by ps, nome
$$;
revoke all on function public.ranking(text) from public, anon;
grant execute on function public.ranking(text) to authenticated;

-- ações avisadas pelo app (compartilhar, ouvir a rádio, ativar notificações)
create or replace function public.pontos_acao(a text)
returns int language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); hoje text := (now() at time zone 'America/Sao_Paulo')::date::text; pts int; r text := hoje;
begin
  if u is null or not exists (select 1 from public.perfis where id = u) then return 0; end if;
  pts := case a
    when 'app'          then 50   -- compartilhar o app (1x/dia)
    when 'plano'        then 50   -- convidar alguém para ler o plano (1x/dia)
    when 'versiculo'    then 20   -- compartilhar o versículo (1x/dia)
    when 'radio'        then 10   -- ouvir a rádio por 5 minutos (1x/dia)
    when 'notificacoes' then 10   -- ativar as notificações (1x na vida)
    else 0 end;
  if pts = 0 then return 0; end if;
  if a = 'notificacoes' then
    if not exists (select 1 from public.push_inscricoes where user_id = u) then return 0; end if;
    r := 'unica';
  end if;
  if exists (select 1 from public.pontos x where x.user_id = u and x.tipo = 'comp_' || a and x.ref = r) then return 0; end if;
  perform public.pontos_dar(u, 'comp_' || a, r, pts);
  return pts;
end $$;
revoke all on function public.pontos_acao(text) from public, anon;
grant execute on function public.pontos_acao(text) to authenticated;

-- ações contadas pelo próprio banco
create or replace function public.pontos_gatilho() returns trigger
language plpgsql security definer set search_path = '' as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date; u uuid; d date;
begin
  if tg_table_name in ('posts','stories','comentarios') then
    perform public.pontos_dar(new.autor_id, 'interagir', hoje::text, 10);               -- comentar/postar no feed ou story: 1x/dia
  elsif tg_table_name = 'plano_inscricoes' then
    perform public.pontos_dar(new.user_id, 'plano_entrar', hoje::text, 10);             -- entrar num plano: 1x/dia
  elsif tg_table_name = 'disponibilidade' then
    select user_id into u from public.ministerio_membros where id = new.membro_id;
    if u is not null then perform public.pontos_dar(u, 'disponibilidade', to_char(hoje, 'YYYY-MM'), 10); end if;  -- 1x/mês
  elsif tg_table_name = 'culto_presencas' then
    if new.data between hoje and hoje + 7 then                                          -- "Eu vou" num culto desta semana
      perform public.pontos_dar(new.user_id, 'eu_vou', new.data::text || '#c' || new.culto_id, 20); end if;
  elsif tg_table_name = 'evento_presencas' then
    select data into d from public.eventos where id = new.evento_id;
    if d between hoje and hoje + 7 then
      perform public.pontos_dar(new.user_id, 'eu_vou', 'e' || new.evento_id, 20); end if;
  elsif tg_table_name = 'pix_registros' then
    perform public.pontos_dar(new.user_id, 'pix', to_char(hoje, 'IYYY-IW'), 30);       -- registrar um PIX: 1x/semana
  end if;
  return new;
exception when others then return new;  -- ponto nunca pode impedir a ação principal
end $$;
do $$ declare t text; begin
  foreach t in array array['posts','stories','comentarios','plano_inscricoes','disponibilidade','culto_presencas','evento_presencas','pix_registros'] loop
    execute format('drop trigger if exists pontos_gatilho on public.%I', t);
    execute format('create trigger pontos_gatilho after insert on public.%I for each row execute function public.pontos_gatilho()', t);
  end loop;
end $$;

-- perfil completo (foto, telefone, nascimento, estado civil, bairro, cidade, profissão e um pouco sobre você): 1x na vida
create or replace function public.pontos_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(trim(new.nome),'') <> '' and coalesce(new.foto_url,'') <> '' and coalesce(trim(new.telefone),'') <> ''
     and new.data_nascimento is not null and coalesce(trim(new.estado_civil),'') <> '' and coalesce(trim(new.bairro),'') <> ''
     and coalesce(trim(new.cidade),'') <> '' and coalesce(trim(new.profissao),'') <> '' and coalesce(trim(new.bio),'') <> '' then
    perform public.pontos_dar(new.id, 'perfil_completo', 'unica', 10);
  end if;
  return new;
exception when others then return new;
end $$;
drop trigger if exists pontos_perfil on public.perfis;
create trigger pontos_perfil after insert or update on public.perfis for each row execute function public.pontos_perfil();

select 'pontos_ok' as status;

-- ===== sem competição (pedido da Dora): ninguém vê o ranking nem o nível dos outros =====
-- ranking: só pastores e administradores
create or replace function public.ranking(periodo text)
returns table(pos int, user_id uuid, nome text, foto_url text, pontos int, total int)
language sql stable security definer set search_path = ''
as $$
  with base as (
    select m.user_id, p.nome, p.foto_url,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id
        and (periodo = 'legado' or x.criado_em >= public.inicio_mes())), 0)::int pts,
      coalesce((select sum(x.pontos) from public.pontos x where x.user_id = m.user_id), 0)::int tot
    from public.membros_ids() m join public.perfis p on p.id = m.user_id
  ), r as (select *, (rank() over (order by pts desc))::int ps from base)
  select ps, user_id, nome, foto_url, pts, tot from r
  where public.is_admin() or public.is_pastor_oracao()
  order by ps, nome
$$;
-- pontos (anel de nível nas fotos): cada um só os próprios; pastores e administradores, todos
create or replace function public.pontos_todos()
returns table(user_id uuid, total int) language sql stable security definer set search_path = ''
as $$ select x.user_id, sum(x.pontos)::int from public.pontos x
      where public.participa() and (public.is_admin() or public.is_pastor_oracao() or x.user_id = (select auth.uid()))
      group by x.user_id $$;
-- fim do selo "Top 10 do mês"
do $$ begin perform cron.unschedule(jobid) from cron.job where command ilike '%selos_top10_mes%'; exception when others then null; end $$;
