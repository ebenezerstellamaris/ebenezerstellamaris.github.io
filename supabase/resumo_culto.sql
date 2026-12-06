-- =====================================================================
--  Resumo do culto (dez/2026). Pode rodar mais de uma vez.
--  • O administrador publica o resumo de cada culto (manhã ou noite): título, pregador, versículo base,
--    versículos citados e o resumo. Aparece na Agenda, no próprio culto, como "📝 Resumo do culto".
--  • Cada membro pode escrever o seu estudo bíblico sobre aquela mensagem: fica só para ele,
--    ou ele marca para compartilhar com os irmãos.
-- =====================================================================
alter table public.mensagens_culto add column if not exists culto_id bigint references public.cultos(id) on delete set null;
alter table public.mensagens_culto add column if not exists versiculos text;
alter table public.mensagens_culto drop constraint if exists mc_versiculos_tam;
alter table public.mensagens_culto add constraint mc_versiculos_tam check (versiculos is null or char_length(versiculos) <= 1500);
create index if not exists mensagens_culto_dia on public.mensagens_culto(data, culto_id);

create table if not exists public.estudos_culto (
  id bigint generated always as identity primary key,
  mensagem_id bigint not null references public.mensagens_culto(id) on delete cascade,
  autor_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  texto text not null check (char_length(btrim(texto)) between 1 and 6000),
  publico boolean not null default false,
  criado_em timestamptz not null default now(),
  editado_em timestamptz
);
create index if not exists estudos_culto_msg on public.estudos_culto(mensagem_id);
alter table public.estudos_culto enable row level security;

drop policy if exists ec_ver on public.estudos_culto;
create policy ec_ver on public.estudos_culto for select to authenticated
  using (autor_id = (select auth.uid()) or (publico and (select public.aprovado())) or (select public.is_admin()));
drop policy if exists ec_inserir on public.estudos_culto;
create policy ec_inserir on public.estudos_culto for insert to authenticated
  with check (autor_id = (select auth.uid()) and (select public.aprovado()));
drop policy if exists ec_editar on public.estudos_culto;
create policy ec_editar on public.estudos_culto for update to authenticated
  using (autor_id = (select auth.uid())) with check (autor_id = (select auth.uid()));
drop policy if exists ec_apagar on public.estudos_culto;
create policy ec_apagar on public.estudos_culto for delete to authenticated
  using (autor_id = (select auth.uid()) or (select public.is_admin()));

revoke all on public.estudos_culto from anon, authenticated;
grant select, delete on public.estudos_culto to authenticated;
grant insert (mensagem_id, texto, publico), update (texto, publico) on public.estudos_culto to authenticated;
grant select, insert, update, delete on public.estudos_culto to service_role;

-- autor e datas sempre do servidor
create or replace function public.estudos_culto_antes()
returns trigger language plpgsql set search_path = ''
as $$ begin
  if tg_op = 'INSERT' then new.autor_id := (select auth.uid()); new.criado_em := now(); new.editado_em := null;
  else new.autor_id := old.autor_id; new.mensagem_id := old.mensagem_id; new.criado_em := old.criado_em; new.editado_em := now(); end if;
  return new;
end; $$;
drop trigger if exists estudos_culto_antes on public.estudos_culto;
create trigger estudos_culto_antes before insert or update on public.estudos_culto for each row execute function public.estudos_culto_antes();

-- estudos de uma mensagem com o nome e a foto de quem escreveu (os meus + os compartilhados)
create or replace function public.estudos_da_mensagem(p_msg bigint)
returns table (id bigint, texto text, publico boolean, criado_em timestamptz, editado_em timestamptz, autor_id uuid, autor_nome text, autor_foto text, meu boolean)
language sql stable security definer set search_path = ''
as $$
  select e.id, e.texto, e.publico, e.criado_em, e.editado_em, e.autor_id, p.nome, p.foto_url, e.autor_id = (select auth.uid())
  from public.estudos_culto e left join public.perfis p on p.id = e.autor_id
  where e.mensagem_id = p_msg and (select auth.uid()) is not null
    and (e.autor_id = (select auth.uid()) or (e.publico and public.aprovado()) or public.is_admin())
  order by (e.autor_id = (select auth.uid())) desc, e.criado_em;
$$;
revoke all on function public.estudos_da_mensagem(bigint) from public, anon;
grant execute on function public.estudos_da_mensagem(bigint) to authenticated;

select 'resumo_culto_ok' as status;
