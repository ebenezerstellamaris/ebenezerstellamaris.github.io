-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Grifos da Bíblia: cada pessoa marca versículos com cores (só ela vê os seus)
create table if not exists public.biblia_grifos (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  livro text not null,
  cap int not null,
  verso int not null,
  cor text not null check (cor in ('am','vd','az','rs','lj','rx')),
  criado_em timestamptz not null default now(),
  primary key (user_id, livro, cap, verso)
);
alter table public.biblia_grifos enable row level security;
drop policy if exists grifos_meus on public.biblia_grifos;
create policy grifos_meus on public.biblia_grifos for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, update, delete on public.biblia_grifos to authenticated;
