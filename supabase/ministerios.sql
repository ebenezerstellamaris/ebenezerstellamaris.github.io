-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Ministérios, membros dos ministérios, escalas e fotos
--  (rodar depois do schema.sql; pode rodar mais de uma vez)
--
--  Segurança:
--   • Qualquer pessoa vê ministérios e membros (nome, função, foto).
--   • As ESCALAS só os administradores veem; cada membro vê só a sua, pelo link.
--   • O TELEFONE dos membros fica numa tabela separada, só para admin.
--   • Cada escala tem um código secreto (token) usado no link do WhatsApp.
--     O token NÃO aparece nas consultas públicas: só o admin obtém o link.
--   • Quem recebe o link pode confirmar ou recusar APENAS aquela escala.
-- =====================================================================

create table if not exists public.ministerios (
  id bigint generated always as identity primary key,
  nome text not null,
  descricao text not null default '',   -- o que o ministério faz
  historico text not null default '',   -- o que já fez
  lider text,
  foto_url text,
  ordem int not null default 0
);

create table if not exists public.ministerio_membros (
  id bigint generated always as identity primary key,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  nome text not null,
  funcao text,
  foto_url text,
  ordem int not null default 0
);
create index if not exists ministerio_membros_min_idx on public.ministerio_membros(ministerio_id);

-- Telefone (WhatsApp) — privado, só admin
create table if not exists public.ministerio_membros_contato (
  membro_id bigint primary key references public.ministerio_membros(id) on delete cascade,
  telefone text not null
);

create table if not exists public.escalas (
  id bigint generated always as identity primary key,
  ministerio_id bigint not null references public.ministerios(id) on delete cascade,
  membro_id bigint not null references public.ministerio_membros(id) on delete cascade,
  data date not null,
  horario time,
  funcao text,
  observacao text,
  status text not null default 'pendente' check (status in ('pendente','confirmado','recusado')),
  respondido_em timestamptz,
  token uuid not null default gen_random_uuid() unique
);
create index if not exists escalas_data_idx on public.escalas(data);

alter table public.ministerios enable row level security;
alter table public.ministerio_membros enable row level security;
alter table public.ministerio_membros_contato enable row level security;
alter table public.escalas enable row level security;

-- Leitura pública e escrita só de admin
do $$
declare t text;
begin
  foreach t in array array['ministerios','ministerio_membros'] loop
    execute format('drop policy if exists %1$s_ler on public.%1$s', t);
    execute format('create policy %1$s_ler on public.%1$s for select to anon, authenticated using (true)', t);
  end loop;
  foreach t in array array['ministerios','ministerio_membros','ministerio_membros_contato','escalas'] loop
    execute format('drop policy if exists %1$s_admin_inserir on public.%1$s', t);
    execute format('create policy %1$s_admin_inserir on public.%1$s for insert to authenticated with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_editar on public.%1$s', t);
    execute format('create policy %1$s_admin_editar on public.%1$s for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_apagar on public.%1$s', t);
    execute format('create policy %1$s_admin_apagar on public.%1$s for delete to authenticated using ((select public.is_admin()))', t);
  end loop;
end $$;

drop policy if exists escalas_ler on public.escalas;
drop policy if exists escalas_admin_ler on public.escalas;
create policy escalas_admin_ler on public.escalas
  for select to authenticated using ((select public.is_admin()));

drop policy if exists contato_admin_ler on public.ministerio_membros_contato;
create policy contato_admin_ler on public.ministerio_membros_contato
  for select to authenticated using ((select public.is_admin()));

-- Permissões (projetos novos do Supabase vêm sem nenhuma)
grant select on public.ministerios, public.ministerio_membros to anon, authenticated;
grant insert, update, delete on public.ministerios, public.ministerio_membros to authenticated;
grant select, insert, update, delete on public.ministerio_membros_contato to authenticated;
-- escalas: só admin (logado) lê, e nunca a coluna do token
revoke all on public.escalas from anon;
revoke select on public.escalas from authenticated;
grant select (id, ministerio_id, membro_id, data, horario, funcao, observacao, status, respondido_em)
  on public.escalas to authenticated;
grant insert, update, delete on public.escalas to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- ---------- Funções ----------
-- Admin: tokens das escalas (para montar o link do WhatsApp)
create or replace function public.admin_escala_tokens()
returns table (id bigint, token uuid)
language sql stable security definer set search_path = ''
as $$
  select e.id, e.token from public.escalas e where (select public.is_admin());
$$;

-- Pública: dados de UMA escala pelo token do link
create or replace function public.escala_por_token(t uuid)
returns table (ministerio text, membro text, data date, horario time, funcao text, observacao text, status text)
language sql stable security definer set search_path = ''
as $$
  select m.nome, mm.nome, e.data, e.horario, e.funcao, e.observacao, e.status
  from public.escalas e
  join public.ministerios m on m.id = e.ministerio_id
  join public.ministerio_membros mm on mm.id = e.membro_id
  where e.token = t;
$$;

-- Pública: responder UMA escala pelo token do link
create or replace function public.responder_escala(t uuid, confirmar boolean)
returns text
language plpgsql volatile security definer set search_path = ''
as $$
declare novo text;
begin
  update public.escalas
     set status = case when confirmar then 'confirmado' else 'recusado' end,
         respondido_em = now()
   where token = t
  returning status into novo;
  if novo is null then raise exception 'escala_nao_encontrada'; end if;
  return novo;
end;
$$;

revoke all on function public.admin_escala_tokens() from public;
revoke all on function public.escala_por_token(uuid) from public;
revoke all on function public.responder_escala(uuid, boolean) from public;
grant execute on function public.admin_escala_tokens() to authenticated;
grant execute on function public.escala_por_token(uuid) to anon, authenticated;
grant execute on function public.responder_escala(uuid, boolean) to anon, authenticated;

-- ---------- Fotos (Supabase Storage) ----------
-- Pasta pública "fotos": qualquer pessoa vê; só admin envia/apaga.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists fotos_admin_inserir on storage.objects;
create policy fotos_admin_inserir on storage.objects
  for insert to authenticated with check (bucket_id = 'fotos' and (select public.is_admin()));
drop policy if exists fotos_admin_editar on storage.objects;
create policy fotos_admin_editar on storage.objects
  for update to authenticated using (bucket_id = 'fotos' and (select public.is_admin()));
drop policy if exists fotos_admin_apagar on storage.objects;
create policy fotos_admin_apagar on storage.objects
  for delete to authenticated using (bucket_id = 'fotos' and (select public.is_admin()));
