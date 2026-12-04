-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Galeria de eventos (banners na tela inicial) e QR Code do PIX
--  (rodar depois do ministerios.sql; pode rodar mais de uma vez)
--  Qualquer pessoa vê a galeria; só administradores publicam e apagam.
--  As imagens ficam na pasta "fotos" do Storage (criada no ministerios.sql).
-- =====================================================================

create table if not exists public.galeria (
  id bigint generated always as identity primary key,
  titulo text,
  data date,
  imagem_url text not null,
  ordem int not null default 0,
  criado_em timestamptz not null default now()
);
create index if not exists galeria_data_idx on public.galeria(data desc);

alter table public.galeria enable row level security;

drop policy if exists galeria_ler on public.galeria;
create policy galeria_ler on public.galeria for select to anon, authenticated using (true);
drop policy if exists galeria_admin_inserir on public.galeria;
create policy galeria_admin_inserir on public.galeria for insert to authenticated with check ((select public.is_admin()));
drop policy if exists galeria_admin_editar on public.galeria;
create policy galeria_admin_editar on public.galeria for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
drop policy if exists galeria_admin_apagar on public.galeria;
create policy galeria_admin_apagar on public.galeria for delete to authenticated using ((select public.is_admin()));

grant select on public.galeria to anon, authenticated;
grant insert, update, delete on public.galeria to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Imagem do QR Code do PIX (enviada pela administração)
alter table public.configuracoes add column if not exists pix_qr_url text;
