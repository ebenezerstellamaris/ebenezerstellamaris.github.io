-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Exceções dos cultos fixos: "neste dia específico não haverá este culto"
create table if not exists public.cultos_excecoes (
  id bigint generated always as identity primary key,
  culto_id bigint not null references public.cultos(id) on delete cascade,
  data date not null,
  unique (culto_id, data)
);
alter table public.cultos_excecoes enable row level security;
drop policy if exists cex_ler on public.cultos_excecoes;
create policy cex_ler on public.cultos_excecoes for select to anon, authenticated using (true);
drop policy if exists cex_admin on public.cultos_excecoes;
create policy cex_admin on public.cultos_excecoes for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select on public.cultos_excecoes to anon, authenticated;
grant insert, delete on public.cultos_excecoes to authenticated;
