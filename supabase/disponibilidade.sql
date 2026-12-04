-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Líderes de ministério, disponibilidade dos membros e escala do mês
--  (rodar depois de feed_editar.sql; pode rodar mais de uma vez)
--
--  • O administrador define quem lidera cada ministério (ex.: Glauber no Louvor).
--  • O líder liga cada pessoa da equipe à conta dela no app, monta a escala
--    e vê quem está disponível. Ele só mexe no(s) ministério(s) que lidera.
--  • Cada membro marca os cultos em que pode servir e vê a escala do seu ministério.
-- =====================================================================

-- Equipe ligada à conta do app
alter table public.ministerio_membros add column if not exists user_id uuid references public.perfis(id) on delete set null;
create unique index if not exists ministerio_membros_user_uniq on public.ministerio_membros(ministerio_id, user_id) where user_id is not null;

create table if not exists public.ministerio_lideres (
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  user_id uuid not null references public.perfis(id) on delete cascade,
  primary key (ministerio_id, user_id)
);

create table if not exists public.disponibilidade (
  id bigint generated always as identity primary key,
  membro_id bigint not null references public.ministerio_membros(id) on delete cascade,
  data date not null,
  horario time not null,
  criado_em timestamptz not null default now(),
  unique (membro_id, data, horario)
);
create index if not exists disponibilidade_data_idx on public.disponibilidade(data);

-- ---------- Funções de apoio (evitam recursão nas regras) ----------
create or replace function public.eh_lider(m bigint)
returns boolean language sql stable security definer set search_path = ''
as $$
  select (select public.is_admin())
      or exists (select 1 from public.ministerio_lideres l where l.ministerio_id = m and l.user_id = (select auth.uid()));
$$;

create or replace function public.lidera_algum()
returns boolean language sql stable security definer set search_path = ''
as $$
  select (select public.is_admin())
      or exists (select 1 from public.ministerio_lideres l where l.user_id = (select auth.uid()));
$$;

create or replace function public.sou_do_ministerio(m bigint)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.ministerio_membros mm where mm.ministerio_id = m and mm.user_id = (select auth.uid()));
$$;

create or replace function public.membro_e_meu(mid bigint)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.ministerio_membros mm where mm.id = mid and mm.user_id = (select auth.uid()));
$$;

create or replace function public.lider_do_membro(mid bigint)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.ministerio_membros mm where mm.id = mid and public.eh_lider(mm.ministerio_id));
$$;

revoke all on function public.eh_lider(bigint), public.lidera_algum(), public.sou_do_ministerio(bigint),
  public.membro_e_meu(bigint), public.lider_do_membro(bigint) from public;
grant execute on function public.eh_lider(bigint), public.lidera_algum(), public.sou_do_ministerio(bigint),
  public.membro_e_meu(bigint), public.lider_do_membro(bigint) to anon, authenticated;

-- ---------- Líderes: admin define; cada um vê se é líder ----------
alter table public.ministerio_lideres enable row level security;
drop policy if exists lideres_ver on public.ministerio_lideres;
create policy lideres_ver on public.ministerio_lideres for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists lideres_admin_inserir on public.ministerio_lideres;
create policy lideres_admin_inserir on public.ministerio_lideres for insert to authenticated with check ((select public.is_admin()));
drop policy if exists lideres_admin_apagar on public.ministerio_lideres;
create policy lideres_admin_apagar on public.ministerio_lideres for delete to authenticated using ((select public.is_admin()));
grant select, insert, delete on public.ministerio_lideres to authenticated;

-- ---------- Equipe: líder do ministério também gerencia ----------
drop policy if exists ministerio_membros_admin_inserir on public.ministerio_membros;
create policy ministerio_membros_admin_inserir on public.ministerio_membros for insert to authenticated with check (public.eh_lider(ministerio_id));
drop policy if exists ministerio_membros_admin_editar on public.ministerio_membros;
create policy ministerio_membros_admin_editar on public.ministerio_membros for update to authenticated using (public.eh_lider(ministerio_id)) with check (public.eh_lider(ministerio_id));
drop policy if exists ministerio_membros_admin_apagar on public.ministerio_membros;
create policy ministerio_membros_admin_apagar on public.ministerio_membros for delete to authenticated using (public.eh_lider(ministerio_id));

drop policy if exists contato_admin_ler on public.ministerio_membros_contato;
create policy contato_admin_ler on public.ministerio_membros_contato for select to authenticated using (public.lider_do_membro(membro_id));
drop policy if exists ministerio_membros_contato_admin_inserir on public.ministerio_membros_contato;
create policy ministerio_membros_contato_admin_inserir on public.ministerio_membros_contato for insert to authenticated with check (public.lider_do_membro(membro_id));
drop policy if exists ministerio_membros_contato_admin_editar on public.ministerio_membros_contato;
create policy ministerio_membros_contato_admin_editar on public.ministerio_membros_contato for update to authenticated using (public.lider_do_membro(membro_id)) with check (public.lider_do_membro(membro_id));
drop policy if exists ministerio_membros_contato_admin_apagar on public.ministerio_membros_contato;
create policy ministerio_membros_contato_admin_apagar on public.ministerio_membros_contato for delete to authenticated using (public.lider_do_membro(membro_id));

-- ---------- Escalas: líder monta; todo o ministério vê ----------
drop policy if exists escalas_admin_ler on public.escalas;
create policy escalas_admin_ler on public.escalas for select to authenticated
  using (public.eh_lider(ministerio_id) or public.sou_do_ministerio(ministerio_id));
drop policy if exists escalas_admin_inserir on public.escalas;
create policy escalas_admin_inserir on public.escalas for insert to authenticated with check (public.eh_lider(ministerio_id));
drop policy if exists escalas_admin_editar on public.escalas;
create policy escalas_admin_editar on public.escalas for update to authenticated using (public.eh_lider(ministerio_id)) with check (public.eh_lider(ministerio_id));
drop policy if exists escalas_admin_apagar on public.escalas;
create policy escalas_admin_apagar on public.escalas for delete to authenticated using (public.eh_lider(ministerio_id));

create or replace function public.admin_escala_tokens()
returns table (id bigint, token uuid)
language sql stable security definer set search_path = ''
as $$
  select e.id, e.token from public.escalas e where public.eh_lider(e.ministerio_id);
$$;

-- Membro confirma a própria escala pelo app (sem precisar do link)
create or replace function public.responder_minha_escala(eid bigint, confirmar boolean)
returns text language plpgsql volatile security definer set search_path = ''
as $$
declare novo text;
begin
  update public.escalas e
     set status = case when confirmar then 'confirmado' else 'recusado' end, respondido_em = now()
   where e.id = eid and exists (select 1 from public.ministerio_membros mm where mm.id = e.membro_id and mm.user_id = (select auth.uid()))
  returning status into novo;
  if novo is null then raise exception 'escala_nao_encontrada'; end if;
  return novo;
end;
$$;
revoke all on function public.responder_minha_escala(bigint, boolean) from public;
grant execute on function public.responder_minha_escala(bigint, boolean) to authenticated;

-- ---------- Disponibilidade ----------
alter table public.disponibilidade enable row level security;
drop policy if exists disp_ver on public.disponibilidade;
create policy disp_ver on public.disponibilidade for select to authenticated
  using (public.membro_e_meu(membro_id) or public.lider_do_membro(membro_id));
drop policy if exists disp_inserir on public.disponibilidade;
create policy disp_inserir on public.disponibilidade for insert to authenticated with check (public.membro_e_meu(membro_id));
drop policy if exists disp_apagar on public.disponibilidade;
create policy disp_apagar on public.disponibilidade for delete to authenticated using (public.membro_e_meu(membro_id));
grant select, insert, delete on public.disponibilidade to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- ---------- Líderes e admin escolhem a conta do app de cada pessoa ----------
create or replace function public.usuarios_app()
returns table (id uuid, nome text, foto_url text, telefone text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.telefone from public.perfis p
  where (select public.lidera_algum()) and coalesce(trim(p.nome),'') <> ''
  order by lower(p.nome);
$$;
revoke all on function public.usuarios_app() from public;
grant execute on function public.usuarios_app() to authenticated;
