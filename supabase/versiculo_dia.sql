-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Versículo do dia: o pastor/admin pode escolher o versículo de cada data; sem escolha, o app usa a lista padrão.
create table if not exists public.versiculos_dia (
  data date primary key,
  livro text not null,
  cap int not null check (cap > 0),
  verso int not null check (verso > 0),
  verso_fim int check (verso_fim is null or verso_fim >= verso),
  texto text not null check (char_length(texto) between 1 and 1500),
  referencia text not null,
  definido_por uuid default auth.uid()
);
alter table public.versiculos_dia enable row level security;
drop policy if exists vd_ler on public.versiculos_dia;
create policy vd_ler on public.versiculos_dia for select to anon, authenticated using (true);
drop policy if exists vd_admin on public.versiculos_dia;
create policy vd_admin on public.versiculos_dia for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select on public.versiculos_dia to anon, authenticated;
grant insert, update, delete on public.versiculos_dia to authenticated;

-- "Amém" de cada membro no versículo do dia
create table if not exists public.versiculo_amem (
  data date not null,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (data, user_id)
);
alter table public.versiculo_amem enable row level security;
drop policy if exists va_meu on public.versiculo_amem;
create policy va_meu on public.versiculo_amem for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, delete on public.versiculo_amem to authenticated;

create or replace function public.versiculo_amens(d date)
returns table (total bigint, eu boolean)
language sql stable security definer set search_path = ''
as $$ select count(*), coalesce(bool_or(user_id = (select auth.uid())), false) from public.versiculo_amem where data = d; $$;
revoke all on function public.versiculo_amens(date) from public;
grant execute on function public.versiculo_amens(date) to anon, authenticated;

-- notificação todo dia às 6h30 (Brasília)
do $$ begin perform cron.unschedule('push-versiculo'); exception when others then null; end $$;
select cron.schedule('push-versiculo', '30 9 * * *', $c$ select public.push_chamar('versiculo', 0) $c$);
