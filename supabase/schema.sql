-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  App Igreja Batista Ebenézer em Stella Maris — banco de dados
--  Cole este arquivo inteiro no Supabase > SQL Editor > New query > Run
--
--  Segurança:
--   • Senhas ficam com o Supabase Auth (criptografadas). Nunca nesta base.
--   • Cada membro só vê os próprios dados e os próprios pedidos de oração.
--   • Administradores ficam numa tabela separada, que o app NÃO consegue
--     alterar. Só se vira admin rodando SQL aqui no painel.
-- =====================================================================

-- ---------- Administradores ----------
create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  criado_em timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (select 1 from public.admins where user_id = (select auth.uid()));
$$;

-- ---------- Perfis dos membros ----------
create table if not exists public.perfis (
  id uuid primary key references auth.users(id) on delete cascade,
  nome text not null default '',
  telefone text,
  data_nascimento date,
  criado_em timestamptz not null default now()
);

-- Cria o perfil automaticamente quando alguém se cadastra
create or replace function public.criar_perfil()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  insert into public.perfis (id, nome, telefone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'nome', new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''),
    new.raw_user_meta_data->>'telefone'
  );
  return new;
end;
$$;

drop trigger if exists ao_criar_usuario on auth.users;
create trigger ao_criar_usuario
  after insert on auth.users
  for each row execute function public.criar_perfil();

-- ---------- Configurações da igreja (1 linha só) ----------
create table if not exists public.configuracoes (
  id int primary key default 1 check (id = 1),
  nome_igreja text not null,
  endereco text,
  maps_url text,
  instagram text,
  whatsapp text,          -- só números, com DDI: 5571999999999
  pix_chave text,
  pix_nome text,          -- nome do recebedor (até 25 letras)
  pix_cidade text,        -- até 15 letras
  sobre text,
  missao text,
  foto_capa_url text,     -- foto da tela inicial
  atualizado_em timestamptz not null default now()
);

alter table public.configuracoes add column if not exists foto_capa_url text;

-- ---------- Cultos fixos da semana ----------
create table if not exists public.cultos (
  id bigint generated always as identity primary key,
  dia_semana smallint not null check (dia_semana between 0 and 6), -- 0 = domingo
  horario time not null,
  nome text not null
);

-- ---------- Avisos ----------
create table if not exists public.avisos (
  id bigint generated always as identity primary key,
  titulo text not null,
  texto text not null default '',
  fixado boolean not null default false,
  publicado_em timestamptz not null default now()
);

-- ---------- Eventos ----------
create table if not exists public.eventos (
  id bigint generated always as identity primary key,
  titulo text not null,
  descricao text not null default '',
  data date not null,
  horario time,
  local text
);

-- ---------- Células / pequenos grupos ----------
create table if not exists public.celulas (
  id bigint generated always as identity primary key,
  nome text not null,
  lider text,
  dia text,
  horario time,
  bairro text,
  contato text
);

-- ---------- Pedidos de oração (privados) ----------
create table if not exists public.pedidos_oracao (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  pedido text not null check (char_length(pedido) between 3 and 2000),
  status text not null default 'novo' check (status in ('novo', 'orando', 'respondido')),
  criado_em timestamptz not null default now()
);
create index if not exists pedidos_oracao_user_idx on public.pedidos_oracao(user_id);

-- =====================================================================
--  Regras de acesso (RLS)
-- =====================================================================
alter table public.admins          enable row level security;
alter table public.perfis          enable row level security;
alter table public.configuracoes   enable row level security;
alter table public.cultos          enable row level security;
alter table public.avisos          enable row level security;
alter table public.eventos         enable row level security;
alter table public.celulas         enable row level security;
alter table public.pedidos_oracao  enable row level security;

-- admins: cada um só consegue ver se ele mesmo é admin. Ninguém escreve pelo app.
drop policy if exists admins_ver_proprio on public.admins;
create policy admins_ver_proprio on public.admins
  for select to authenticated using (user_id = (select auth.uid()));

-- perfis: o membro vê e edita o seu; admin vê todos
drop policy if exists perfis_ver on public.perfis;
create policy perfis_ver on public.perfis
  for select to authenticated using (id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists perfis_editar on public.perfis;
create policy perfis_editar on public.perfis
  for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- conteúdo público: qualquer pessoa lê, só admin altera
do $$
declare t text;
begin
  foreach t in array array['configuracoes','cultos','avisos','eventos','celulas'] loop
    execute format('drop policy if exists %1$s_ler on public.%1$s', t);
    execute format('create policy %1$s_ler on public.%1$s for select to anon, authenticated using (true)', t);
    execute format('drop policy if exists %1$s_admin_inserir on public.%1$s', t);
    execute format('create policy %1$s_admin_inserir on public.%1$s for insert to authenticated with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_editar on public.%1$s', t);
    execute format('create policy %1$s_admin_editar on public.%1$s for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t);
    execute format('drop policy if exists %1$s_admin_apagar on public.%1$s', t);
    execute format('create policy %1$s_admin_apagar on public.%1$s for delete to authenticated using ((select public.is_admin()))', t);
  end loop;
end $$;

-- eventos: os marcados como 'admin' só a administração vê (ver agenda.sql)
alter table public.eventos add column if not exists visibilidade text not null default 'membros';
alter table public.eventos add column if not exists horario_fim time;
drop policy if exists eventos_ler on public.eventos;
drop policy if exists eventos_ler_anon on public.eventos;
drop policy if exists eventos_ler_logado on public.eventos;
create policy eventos_ler_anon on public.eventos for select to anon using (visibilidade = 'membros');
create policy eventos_ler_logado on public.eventos for select to authenticated using (visibilidade = 'membros' or (select public.is_admin()));

-- pedidos de oração: membro envia e vê os seus; admin vê todos e muda status
drop policy if exists pedidos_inserir on public.pedidos_oracao;
create policy pedidos_inserir on public.pedidos_oracao
  for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists pedidos_ver on public.pedidos_oracao;
create policy pedidos_ver on public.pedidos_oracao
  for select to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists pedidos_admin_editar on public.pedidos_oracao;
create policy pedidos_admin_editar on public.pedidos_oracao
  for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
drop policy if exists pedidos_apagar on public.pedidos_oracao;
create policy pedidos_apagar on public.pedidos_oracao
  for delete to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));

-- Membro comum não pode mudar o status nem o dono de um pedido
revoke update on public.pedidos_oracao from anon, authenticated;
grant update (status) on public.pedidos_oracao to authenticated;

-- =====================================================================
--  Permissões do app (projetos novos do Supabase vêm sem nenhuma).
--  As regras de RLS continuam decidindo QUEM vê/altera O QUÊ.
-- =====================================================================
grant usage on schema public to anon, authenticated;

-- Conteúdo público: todos leem; só admin altera (garantido pelo RLS)
grant select on public.configuracoes, public.cultos, public.avisos, public.eventos, public.celulas to anon, authenticated;
grant insert, update, delete on public.configuracoes, public.cultos, public.avisos, public.eventos, public.celulas to authenticated;

-- Membros
grant select, update on public.perfis to authenticated;
grant select on public.admins to authenticated;

-- Pedidos de oração (só o status pode ser alterado)
grant select, insert, delete on public.pedidos_oracao to authenticated;
grant update (status) on public.pedidos_oracao to authenticated;

grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.is_admin() to anon, authenticated;

-- =====================================================================
--  Dados iniciais da Ebenézer
-- =====================================================================
insert into public.configuracoes
  (id, nome_igreja, endereco, maps_url, instagram, whatsapp, pix_chave, pix_nome, pix_cidade, sobre, missao)
values (
  1,
  'Igreja Batista Ebenézer em Stella Maris',
  'Av. Mãe Stella de Oxóssi, 1681 — Stella Maris, Salvador - BA, 41620-395',
  'https://www.google.com/maps/search/?api=1&query=Igreja+Batista+Eben%C3%A9zer+Stella+Maris+Salvador',
  'ebenezerstellamaris',
  null,
  null,
  'IGREJA BATISTA EBENEZER',
  'SALVADOR',
  'Somos uma igreja batista em Stella Maris, Salvador. Um lugar acolhedor para você e sua família adorarem a Deus, crescerem na Palavra e viverem em comunhão.',
  '"Até aqui nos ajudou o Senhor." — 1 Samuel 7:12'
)
on conflict (id) do nothing;

insert into public.cultos (dia_semana, horario, nome)
select * from (values
  (0::smallint, '09:00'::time, 'Culto da manhã'),
  (0::smallint, '10:00'::time, 'EBD — Escola Bíblica Dominical'),
  (0::smallint, '18:00'::time, 'Culto da noite'),
  (3::smallint, '14:30'::time, 'Culto de quarta'),
  (4::smallint, '19:30'::time, 'Culto de quinta')
) v
where not exists (select 1 from public.cultos);

-- =====================================================================
--  COMO TORNAR ALGUÉM ADMINISTRADOR
--  1) A pessoa cria a conta no app normalmente.
--  2) Rode a linha abaixo trocando o e-mail:
--
--  insert into public.admins (user_id)
--  select id from auth.users where email = 'email@exemplo.com';
-- =====================================================================
