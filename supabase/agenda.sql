-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Agenda: eventos para membros e eventos só da administração
--  (pode rodar mais de uma vez)
--  • visibilidade = 'membros' → todo mundo vê
--  • visibilidade = 'admin'   → só administradores veem (reuniões, ensaios…)
-- =====================================================================
alter table public.eventos add column if not exists visibilidade text not null default 'membros';
alter table public.eventos drop constraint if exists eventos_visibilidade_chk;
alter table public.eventos add constraint eventos_visibilidade_chk check (visibilidade in ('membros','admin'));
alter table public.eventos add column if not exists horario_fim time;

drop policy if exists eventos_ler on public.eventos;
drop policy if exists eventos_ler_anon on public.eventos;
drop policy if exists eventos_ler_logado on public.eventos;
create policy eventos_ler_anon on public.eventos
  for select to anon using (visibilidade = 'membros');
create policy eventos_ler_logado on public.eventos
  for select to authenticated using (visibilidade = 'membros' or (select public.is_admin()));
