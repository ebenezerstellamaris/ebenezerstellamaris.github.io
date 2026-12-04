-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Pedidos de oração: visíveis SOMENTE para os pastores Gabriel Bessa e Israel Oliveira.
-- O pedido nunca guarda quem pediu (user_id). Se o membro escolher partilhar o nome,
-- o nome e o WhatsApp dele são copiados do perfil pelo próprio banco; se escolher anonimato, nada vai junto.
create table if not exists public.pastores_oracao (user_id uuid primary key references public.perfis(id) on delete cascade);
alter table public.pastores_oracao enable row level security;
revoke all on public.pastores_oracao from anon, authenticated;
insert into public.pastores_oracao(user_id) values
  ('52c45425-89ba-41af-a697-8cfaa9d5507a'),  -- Pr. Gabriel Bessa Oliveira
  ('c47b7b47-5822-48cd-b5ee-b702a15e2c38')   -- Pr. Israel Oliveira
on conflict do nothing;

create or replace function public.is_pastor_oracao() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.pastores_oracao where user_id = auth.uid());
$$;
grant execute on function public.is_pastor_oracao() to authenticated;

alter table public.pedidos_oracao add column if not exists com_nome boolean not null default false;
alter table public.pedidos_oracao add column if not exists nome text;
alter table public.pedidos_oracao add column if not exists telefone text;

-- pedidos antigos: foram enviados com nome (a liderança via quem pediu), então mantém o nome e tira o vínculo
update public.pedidos_oracao o set com_nome = true, nome = p.nome, telefone = p.telefone
  from public.perfis p where p.id = o.user_id and o.nome is null;
alter table public.pedidos_oracao alter column user_id drop not null;
alter table public.pedidos_oracao alter column user_id set default null;
update public.pedidos_oracao set user_id = null where user_id is not null;

create or replace function public.pedido_oracao_preparar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.user_id := null;
  new.status := 'novo';
  if new.com_nome then
    select p.nome, p.telefone into new.nome, new.telefone from public.perfis p where p.id = auth.uid();
  else
    new.nome := null; new.telefone := null;
  end if;
  return new;
end $$;
drop trigger if exists pedido_oracao_preparar on public.pedidos_oracao;
create trigger pedido_oracao_preparar before insert on public.pedidos_oracao
  for each row execute function public.pedido_oracao_preparar();

drop policy if exists pedidos_inserir on public.pedidos_oracao;
create policy pedidos_inserir on public.pedidos_oracao
  for insert to authenticated with check (true);
drop policy if exists pedidos_ver on public.pedidos_oracao;
create policy pedidos_ver on public.pedidos_oracao
  for select to authenticated using ((select public.is_pastor_oracao()));
drop policy if exists pedidos_admin_editar on public.pedidos_oracao;
create policy pedidos_admin_editar on public.pedidos_oracao
  for update to authenticated using ((select public.is_pastor_oracao())) with check ((select public.is_pastor_oracao()));
drop policy if exists pedidos_apagar on public.pedidos_oracao;
create policy pedidos_apagar on public.pedidos_oracao
  for delete to authenticated using ((select public.is_pastor_oracao()));
grant select, insert, delete on public.pedidos_oracao to authenticated;
grant update (status) on public.pedidos_oracao to authenticated;
