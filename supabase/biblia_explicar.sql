-- =====================================================================
--  "✨ Explicar este versículo" (dez/2026). Pode rodar mais de uma vez.
--  Cada versículo é explicado UMA vez pela IA (função "explicar") e fica salvo:
--  depois todo mundo lê a mesma explicação. Pastor e admins podem corrigir.
-- =====================================================================
create table if not exists public.biblia_explicacoes (
  ref text primary key,                 -- ex.: "JHN 3:16"
  titulo text not null,                 -- ex.: "João 3:16"
  versiculo text not null,              -- texto que foi explicado
  o_que_diz text not null,
  contexto text not null,
  para_hoje text not null,
  ver_tambem text,                      -- outros versículos citados
  modelo text,
  pedido_por uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now(),
  revisado boolean not null default false,
  revisado_por uuid references auth.users(id) on delete set null,
  atualizado_em timestamptz
);
alter table public.biblia_explicacoes enable row level security;

drop policy if exists be_ler on public.biblia_explicacoes;
create policy be_ler on public.biblia_explicacoes for select to authenticated using (true);

-- só pastor e administradores corrigem; ninguém insere pelo app (só a função, com a chave do servidor)
drop policy if exists be_corrigir on public.biblia_explicacoes;
create policy be_corrigir on public.biblia_explicacoes for update to authenticated
  using (public.is_admin() or public.is_pastor_oracao())
  with check (public.is_admin() or public.is_pastor_oracao());
drop policy if exists be_apagar on public.biblia_explicacoes;
create policy be_apagar on public.biblia_explicacoes for delete to authenticated
  using (public.is_admin() or public.is_pastor_oracao());

grant select, update, delete on public.biblia_explicacoes to authenticated;

select 'biblia_explicar_ok' as status, (select count(*) from public.biblia_explicacoes) as explicacoes;
