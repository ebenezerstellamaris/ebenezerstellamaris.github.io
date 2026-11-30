-- Grifos por trecho (letra por letra): guarda as partes grifadas de cada versículo
alter table public.biblia_grifos add column if not exists trechos jsonb;
select count(*) as grifos_existentes from public.biblia_grifos;

-- Plano de leitura: nota do pastor/autor em cada dia
alter table public.planos_leitura add column if not exists notas jsonb not null default '{}'::jsonb;
select count(*) as planos from public.planos_leitura;
