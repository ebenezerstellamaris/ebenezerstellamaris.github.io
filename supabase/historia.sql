-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Linha do tempo da igreja (Nossa história)
create table if not exists public.historia (
  id bigint generated always as identity primary key,
  ano int not null check (ano between 1900 and 2200),
  mes int check (mes between 1 and 12),
  titulo text not null check (char_length(trim(titulo)) between 1 and 160),
  texto text,
  foto_url text,
  criado_em timestamptz not null default now()
);
alter table public.historia enable row level security;
drop policy if exists historia_ver on public.historia;
create policy historia_ver on public.historia for select to anon, authenticated using (true);
drop policy if exists historia_admin on public.historia;
create policy historia_admin on public.historia for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select on public.historia to anon, authenticated;
grant insert, update, delete on public.historia to authenticated;

insert into public.historia (ano, titulo, texto, foto_url)
select 2024, 'Nosso primeiro espaço',
       'Em 2024 a Igreja Batista Ebenézer começou a se reunir no primeiro espaço alugado para sediar a nossa igreja.',
       'https://mxtraderx1-eng.github.io/ebenezer-app/galeria/historia-2024.jpg'
where not exists (select 1 from public.historia where ano = 2024 and titulo = 'Nosso primeiro espaço');

select count(*) as marcos from public.historia;
