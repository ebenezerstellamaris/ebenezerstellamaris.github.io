-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Aniversariantes e mensagens privadas entre membros
--  (rodar depois de stories.sql; pode rodar mais de uma vez)
--
--  • Aniversários: só quem está logado vê; mostra dia e mês (nunca o ano/idade).
--    Cada pessoa pode desligar em "Minha conta".
--  • Mensagens: só quem enviou e quem recebeu leem. Nem a administração vê.
-- =====================================================================

alter table public.perfis add column if not exists mostrar_aniversario boolean not null default true;

create or replace function public.aniversariantes()
returns table (id uuid, nome text, foto_url text, dia int, mes int)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, extract(day from p.data_nascimento)::int, extract(month from p.data_nascimento)::int
  from public.perfis p
  where (select auth.uid()) is not null
    and p.data_nascimento is not null and p.mostrar_aniversario
    and coalesce(trim(p.nome),'') <> ''
  order by 5, 4, lower(p.nome);
$$;
revoke all on function public.aniversariantes() from public;
grant execute on function public.aniversariantes() to authenticated;

-- ---------- Mensagens privadas ----------
create table if not exists public.mensagens (
  id bigint generated always as identity primary key,
  de uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  para uuid not null references public.perfis(id) on delete cascade,
  texto text not null check (char_length(trim(texto)) between 1 and 2000),
  criado_em timestamptz not null default now(),
  lida_em timestamptz
);
create index if not exists mensagens_para_idx on public.mensagens(para, criado_em desc);
create index if not exists mensagens_de_idx on public.mensagens(de, criado_em desc);

create or replace function public.mensagens_antes()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.de := (select auth.uid()); new.criado_em := now(); new.lida_em := null;
  if new.para = new.de then raise exception 'mensagem_para_si'; end if;
  return new;
end;
$$;
drop trigger if exists mensagens_antes on public.mensagens;
create trigger mensagens_antes before insert on public.mensagens for each row execute function public.mensagens_antes();

alter table public.mensagens enable row level security;
drop policy if exists msg_inserir on public.mensagens;
create policy msg_inserir on public.mensagens for insert to authenticated with check (de = (select auth.uid()));
drop policy if exists msg_ver on public.mensagens;
create policy msg_ver on public.mensagens for select to authenticated using (de = (select auth.uid()) or para = (select auth.uid()));
drop policy if exists msg_apagar on public.mensagens;
create policy msg_apagar on public.mensagens for delete to authenticated using (de = (select auth.uid()));
revoke all on public.mensagens from anon, authenticated;
grant insert (para, texto) on public.mensagens to authenticated;
grant select (id, de, para, texto, criado_em, lida_em) on public.mensagens to authenticated;
grant delete on public.mensagens to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Lista de conversas com nome e foto do outro lado
create or replace function public.minhas_conversas()
returns table (outro uuid, nome text, foto_url text, ultima text, quando timestamptz, eu_enviei boolean, nao_lidas bigint)
language sql stable security definer set search_path = ''
as $$
  with eu as (select (select auth.uid()) as id),
  m as (
    select case when x.de = eu.id then x.para else x.de end as outro, x.*
    from public.mensagens x, eu where x.de = eu.id or x.para = eu.id
  ),
  ult as (select distinct on (outro) outro, texto, criado_em, de from m order by outro, criado_em desc)
  select u.outro, p.nome, p.foto_url, u.texto, u.criado_em, u.de = (select auth.uid()),
         (select count(*) from m where m.outro = u.outro and m.para = (select auth.uid()) and m.lida_em is null)
  from ult u join public.perfis p on p.id = u.outro
  order by u.criado_em desc;
$$;
revoke all on function public.minhas_conversas() from public;
grant execute on function public.minhas_conversas() to authenticated;

create or replace function public.perfil_basico(u uuid)
returns table (id uuid, nome text, foto_url text)
language sql stable security definer set search_path = ''
as $$ select p.id, p.nome, p.foto_url from public.perfis p where (select auth.uid()) is not null and p.id = u; $$;
revoke all on function public.perfil_basico(uuid) from public;
grant execute on function public.perfil_basico(uuid) to authenticated;

create or replace function public.marcar_lidas(outro uuid)
returns void language sql volatile security definer set search_path = ''
as $$ update public.mensagens set lida_em = now() where para = (select auth.uid()) and de = outro and lida_em is null; $$;
revoke all on function public.marcar_lidas(uuid) from public;
grant execute on function public.marcar_lidas(uuid) to authenticated;
