-- =====================================================================
--  Escala de limpeza 2027 entra no sistema de escalas (dez/2026)
--  - liga a equipe do Departamento de Organização e Limpeza às contas do app
--  - cria a escala fixa do ano: sábado, domingo (após os cultos da manhã e da noite)
--    e a quinta seguinte, já confirmada (não pede confirmação nem manda push agora)
--  - lembrete na véspera, às 18h, para quem estiver escalado em QUALQUER ministério
--  Pode rodar mais de uma vez: apaga e recria só as escalas de limpeza de 2027.
-- =====================================================================
do $$
declare mid bigint; g int; k int := 0; d date; mem bigint;
begin
  select id into mid from public.ministerios where nome ilike '%limpeza%' order by id limit 1;
  if mid is null then raise exception 'ministério de limpeza não encontrado'; end if;

  -- Izabel e Osvaldo (Grupo 2) ainda não estavam na equipe
  if not exists (select 1 from public.ministerio_membros where ministerio_id = mid and nome ~* 'i[sz]abel') then
    insert into public.ministerio_membros(ministerio_id, nome, funcao) values (mid, 'Izabel', 'Faxineira'); end if;
  if not exists (select 1 from public.ministerio_membros where ministerio_id = mid and nome ~* 'osvaldo') then
    insert into public.ministerio_membros(ministerio_id, nome, funcao) values (mid, 'Osvaldo', 'Faxineiro'); end if;

  -- liga à conta do app quem tem nome único e claro no cadastro (só onde ainda não está ligado)
  update public.ministerio_membros mm set user_id = p.id from public.perfis p
   where mm.ministerio_id = mid and mm.user_id is null and (
     (mm.nome ~* 'elaine' and p.nome ~* '^elaine veiga') or
     (mm.nome ~* 'evandro' and p.nome ~* 'evandro') or
     (mm.nome ~* 'dora le' and p.nome ~* '^dora le') or
     (mm.nome ~* 'gabriel' and p.nome ~* '^gabriel bessa') or
     (mm.nome ~* 'm.rcia costa' and p.nome ~* '^m.rcia costa') or
     (mm.nome ~* 'luciana' and p.nome ~* '^luciana nogueira') or
     (mm.nome ~* 'denis' and p.nome ~* '^denis carlos') or
     (mm.nome ~* 'dorinha' and p.nome ~* '^doralice almeida'));

  -- recria a escala fixa de 2027 sem disparar "Você foi escalado" para 150 linhas
  alter table public.escalas disable trigger user;
  delete from public.escalas where ministerio_id = mid and data between '2027-01-01' and '2027-12-31';
  d := date '2027-01-02';
  while d <= date '2027-12-25' loop
    g := (k % 4) + 1;
    for mem in select mm.id from public.ministerio_membros mm where mm.ministerio_id = mid and (
        (g = 1 and (mm.nome ~* 'elaine' or mm.nome ~* 'evandro' or mm.nome ~* 'dora le')) or
        (g = 2 and (mm.nome ~* 'i[sz]abel' or mm.nome ~* 'osvaldo')) or
        (g = 3 and (mm.nome ~* 'gabriel' or mm.nome ~* 'm.rcia costa' or mm.nome ~* 'dorinha|doralice' or mm.nome ~* 'iraildes|^ir[aá]\M')) or
        (g = 4 and (mm.nome ~* 'luciana' or mm.nome ~* 'denis'))) loop
      insert into public.escalas(ministerio_id, membro_id, data, horario, funcao, observacao, status, respondido_em) values
        (mid, mem, d,     null, 'Limpeza · Grupo ' || g, 'Limpeza da igreja (sábado)', 'confirmado', now()),
        (mid, mem, d + 1, null, 'Limpeza · Grupo ' || g, 'Após o culto da manhã e o da noite', 'confirmado', now()),
        (mid, mem, d + 5, null, 'Limpeza · Grupo ' || g, 'Após o culto de quinta', 'confirmado', now());
    end loop;
    d := d + 7; k := k + 1;
  end loop;
  alter table public.escalas enable trigger user;
end $$;

-- lembrete na véspera (18h de Salvador = 21h UTC) para todas as escalas
do $$ begin perform cron.unschedule('push-minha-escala'); exception when others then null; end $$;
select cron.schedule('push-minha-escala', '0 21 * * *', $c$ select public.push_chamar('minha_escala', 0) $c$);

select 'limpeza_ok' as status,
  (select count(*) from public.escalas e join public.ministerios m on m.id = e.ministerio_id where m.nome ilike '%limpeza%' and e.data >= '2027-01-01') as escalas,
  (select string_agg(mm.nome || case when mm.user_id is null then ' (sem conta)' else '' end, ', ') from public.ministerio_membros mm join public.ministerios m on m.id = mm.ministerio_id where m.nome ilike '%limpeza%') as equipe;
