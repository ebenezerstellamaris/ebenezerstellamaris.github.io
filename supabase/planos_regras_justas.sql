-- Planos de leitura: regras justas para a caminhada (dez/2026)
-- 1) não dá para marcar dias futuros do plano (dia N libera N-1 dias depois do início)
create or replace function public.plano_marcacao_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$ declare ini date; hoje date := (now() at time zone 'America/Sao_Paulo')::date; begin
  select coalesce(p.data_inicio, (select (i.iniciado_em at time zone 'America/Sao_Paulo')::date from public.plano_inscricoes i where i.plano_id = new.plano_id and i.user_id = new.user_id), hoje)
    into ini from public.planos_leitura p where p.id = new.plano_id;
  if new.dia > (hoje - ini) + 1 then raise exception 'dia_futuro'; end if;
  return new; end; $$;
drop trigger if exists plano_marcacao_antes on public.plano_marcacoes;
create trigger plano_marcacao_antes before insert on public.plano_marcacoes for each row execute function public.plano_marcacao_antes();

-- 3) bônus de conclusão (+100) só no plano da igreja com 7+ dias, lido em dias diferentes (70% dos dias do plano)
create or replace function public.pontos_plano()
returns trigger language plpgsql security definer set search_path = ''
as $$ declare p record; feitos int; dias_reais int; begin
  if not exists (select 1 from public.perfis where id = new.user_id) then return new; end if;
  perform public.pontos_dar(new.user_id, 'plano_dia', ((now() at time zone 'America/Sao_Paulo')::date)::text, 15);
  select id, titulo, destaque, jsonb_array_length(dias) n into p from public.planos_leitura where id = new.plano_id;
  if p.destaque and p.n >= 7 then
    select count(*), count(distinct (feito_em at time zone 'America/Sao_Paulo')::date) into feitos, dias_reais
      from public.plano_marcacoes where plano_id = new.plano_id and user_id = new.user_id;
    if feitos >= p.n and dias_reais >= ceil(p.n * 0.7) then
      perform public.pontos_dar(new.user_id, 'plano_fim', p.id::text, 100);
      perform public.selo_dar(new.user_id, 'plano-'||p.id, '📖 '||p.titulo);
    end if;
  end if;
  return new; end; $$;

-- 4) ninguém coloca o próprio plano em destaque (outro administrador precisa fazer)
create or replace function public.planos_ao_salvar()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if tg_op = 'UPDATE' then
    new.autor_id := old.autor_id; new.criado_em := old.criado_em;
    if old.autor_id is distinct from auth.uid() then
      new := jsonb_populate_record(old, jsonb_build_object('destaque', new.destaque));
    end if;
  end if;
  if not public.is_admin() then new.destaque := case when tg_op = 'UPDATE' then old.destaque else false end; end if;
  if new.destaque and new.autor_id = (select auth.uid()) and (tg_op = 'INSERT' or not coalesce(old.destaque, false)) then
    if tg_op = 'INSERT' then new.destaque := false; else raise exception 'destaque_proprio'; end if;
  end if;
  if not public.aprovado() then new.publico := case when tg_op = 'UPDATE' then old.publico else false end; end if;
  return new; end; $$;
select 'ok' as planos_regras_justas;
