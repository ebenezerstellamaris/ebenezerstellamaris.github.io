-- =====================================================================
--  Visitantes e congregados (já liberados) participam de verdade (dez/2026).
--  Pode rodar mais de uma vez.
--  1) Plano de leitura: além de ver e seguir os planos, entram na conversa do dia
--     e no "lendo juntos".
--  2) Aniversariantes: aparecem na lista e veem a lista.
--  3) "Eu vou": visitante e congregado veem quem vai e também aparecem para todos.
--  Quem ainda está "pendente" continua de fora.
-- =====================================================================

-- quem participa: membro liberado, congregado ou visitante
create or replace function public.participa()
returns boolean language sql stable security definer set search_path = ''
as $$ select public.aprovado() or exists (select 1 from public.acessos a where a.user_id = (select auth.uid()) and a.status in ('congregado','visitante')) $$;
grant execute on function public.participa() to authenticated;

-- ---------- 1) Plano de leitura ----------
create or replace function public.plano_participantes(p_plano bigint)
returns table(user_id uuid, nome text, foto_url text, feitos int, ultimo_dia int, ultima_leitura timestamptz)
language sql stable security definer set search_path = ''
as $$
  select i.user_id, p.nome, p.foto_url,
    (select count(*)::int from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id),
    (select max(m.dia) from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id),
    (select max(m.feito_em) from public.plano_marcacoes m where m.plano_id = p_plano and m.user_id = i.user_id)
  from public.plano_inscricoes i left join public.perfis p on p.id = i.user_id
  where i.plano_id = p_plano and public.participa() and public.plano_visivel(p_plano)
  order by 4 desc, p.nome
$$;

create or replace function public.plano_leitores_dia(p_plano bigint, p_dia int)
returns table(user_id uuid, nome text, foto_url text, feito_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select m.user_id, p.nome, p.foto_url, m.feito_em
  from public.plano_marcacoes m left join public.perfis p on p.id = m.user_id
  where m.plano_id = p_plano and m.dia = p_dia and public.participa() and public.plano_visivel(p_plano)
  order by m.feito_em
$$;

create or replace function public.plano_comentarios_dia(p_plano bigint, p_dia int)
returns table(id bigint, dia int, autor_id uuid, nome text, foto_url text, texto text, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.dia, c.autor_id, p.nome, p.foto_url, c.texto, c.criado_em
  from public.plano_comentarios c left join public.perfis p on p.id = c.autor_id
  where c.plano_id = p_plano and (p_dia is null or c.dia = p_dia) and public.participa() and public.plano_visivel(p_plano)
  order by c.criado_em desc limit 200
$$;

do $$ declare f text; begin
  foreach f in array array['plano_participantes(bigint)','plano_leitores_dia(bigint,int)','plano_comentarios_dia(bigint,int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

drop policy if exists so_membros on public.plano_comentarios;
create policy so_membros on public.plano_comentarios as restrictive for all to authenticated
  using ((select public.participa()) or autor_id = (select auth.uid()))
  with check ((select public.participa()) or autor_id = (select auth.uid()));

-- ---------- 2) Aniversariantes ----------
create or replace function public.aniversariantes_base()
returns table (id uuid, nome text, foto_url text, dia integer, mes integer)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, extract(day from p.data_nascimento)::int, extract(month from p.data_nascimento)::int
  from public.perfis p
  left join public.acessos a on a.user_id = p.id
  where (select auth.uid()) is not null
    and p.data_nascimento is not null and p.mostrar_aniversario
    and coalesce(trim(p.nome),'') <> ''
    and (public.liberado(p.id) or a.status in ('congregado','visitante'))
  order by 5, 4, lower(p.nome);
$$;
revoke all on function public.aniversariantes_base() from public, anon, authenticated;

create or replace function public.aniversariantes()
returns table (id uuid, nome text, foto_url text, dia integer, mes integer)
language sql stable security definer set search_path = ''
as $$ select * from public.aniversariantes_base() where public.participa() $$;
revoke all on function public.aniversariantes() from public;
grant execute on function public.aniversariantes() to authenticated;

-- ---------- 3) "Eu vou": todos que participam veem e são vistos ----------
create or replace function public.quem_vai(ini date, fim date)
returns table(tipo text, ref_id bigint, data date, total bigint, eu boolean, pessoas jsonb)
language sql stable security definer set search_path = ''
as $$
  select 'culto', p.culto_id, p.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         coalesce(jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
                  filter (where pf.id = (select auth.uid()) or (public.participa() and (public.liberado(pf.id) or a.status in ('congregado','visitante')))), '[]'::jsonb)
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id left join public.acessos a on a.user_id = p.user_id
  where p.data between ini and fim and (select auth.uid()) is not null
  group by p.culto_id, p.data
  union all
  select 'evento', e.id, e.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         coalesce(jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
                  filter (where pf.id = (select auth.uid()) or (public.participa() and (public.liberado(pf.id) or a.status in ('congregado','visitante')))), '[]'::jsonb)
  from public.evento_presencas p join public.eventos e on e.id = p.evento_id join public.perfis pf on pf.id = p.user_id left join public.acessos a on a.user_id = p.user_id
  where e.data between ini and fim and (select auth.uid()) is not null
    and (coalesce(e.visibilidade, 'membros') <> 'admin' or public.is_admin())
  group by e.id, e.data;
$$;
revoke all on function public.quem_vai(date,date) from public, anon;
grant execute on function public.quem_vai(date,date) to authenticated;

select 'visitante_plano_aniversario_ok' as status,
  (select count(*) from public.acessos where status = 'visitante') as visitantes,
  (select count(*) from public.acessos where status = 'congregado') as congregados;
