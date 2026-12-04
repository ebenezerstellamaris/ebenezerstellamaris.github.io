-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Plano de leitura bíblica: o pastor/admin publica um plano em destaque; cada membro pode criar o seu.
-- Cada um segue no seu ritmo marcando os dias lidos; cada dia tem comentários (fórum) entre os participantes.

create table if not exists public.planos_leitura (
  id bigint generated always as identity primary key,
  titulo text not null check (char_length(btrim(titulo)) between 1 and 80),
  descricao text,
  dias jsonb not null check (jsonb_typeof(dias) = 'array' and jsonb_array_length(dias) between 1 and 800),
  autor_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  destaque boolean not null default false,
  publico boolean not null default true,
  criado_em timestamptz not null default now()
);
create table if not exists public.plano_inscricoes (
  plano_id bigint not null references public.planos_leitura(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  iniciado_em timestamptz not null default now(),
  primary key (plano_id, user_id)
);
create table if not exists public.plano_marcacoes (
  plano_id bigint not null references public.planos_leitura(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  dia int not null,
  feito_em timestamptz not null default now(),
  primary key (plano_id, user_id, dia)
);
create table if not exists public.plano_comentarios (
  id bigint generated always as identity primary key,
  plano_id bigint not null references public.planos_leitura(id) on delete cascade,
  dia int not null,
  autor_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  texto text not null check (char_length(texto) between 1 and 2000),
  criado_em timestamptz not null default now()
);
create index if not exists plano_coment_idx on public.plano_comentarios(plano_id, dia, criado_em);

alter table public.planos_leitura enable row level security;
alter table public.plano_inscricoes enable row level security;
alter table public.plano_marcacoes enable row level security;
alter table public.plano_comentarios enable row level security;

create or replace function public.plano_visivel(p bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.planos_leitura x where x.id = p
  and (x.publico or x.autor_id = auth.uid() or public.is_admin()
       or exists(select 1 from public.plano_inscricoes i where i.plano_id = p and i.user_id = auth.uid()))) $$;
revoke all on function public.plano_visivel(bigint) from public, anon;
grant execute on function public.plano_visivel(bigint) to authenticated;

drop policy if exists pl_ver on public.planos_leitura;
create policy pl_ver on public.planos_leitura for select to authenticated using ((select public.plano_visivel(id)));
drop policy if exists pl_criar on public.planos_leitura;
create policy pl_criar on public.planos_leitura for insert to authenticated with check (autor_id = (select auth.uid()));
drop policy if exists pl_editar on public.planos_leitura;
create policy pl_editar on public.planos_leitura for update to authenticated
  using (autor_id = (select auth.uid()) or (select public.is_admin())) with check (true);
drop policy if exists pl_apagar on public.planos_leitura;
create policy pl_apagar on public.planos_leitura for delete to authenticated
  using (autor_id = (select auth.uid()) or (select public.is_admin()));

-- só administrador põe/tira destaque; autor não muda
create or replace function public.planos_ao_salvar()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if tg_op = 'UPDATE' then new.autor_id := old.autor_id; new.criado_em := old.criado_em; end if;
  if not public.is_admin() then new.destaque := case when tg_op = 'UPDATE' then old.destaque else false end; end if;
  return new; end; $$;
drop trigger if exists planos_ao_salvar on public.planos_leitura;
create trigger planos_ao_salvar before insert or update on public.planos_leitura for each row execute function public.planos_ao_salvar();

drop policy if exists pi_meus on public.plano_inscricoes;
create policy pi_meus on public.plano_inscricoes for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and (select public.plano_visivel(plano_id)));
drop policy if exists pm_meus on public.plano_marcacoes;
create policy pm_meus on public.plano_marcacoes for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists pc_ver on public.plano_comentarios;
create policy pc_ver on public.plano_comentarios for select to authenticated using ((select public.plano_visivel(plano_id)));
drop policy if exists pc_criar on public.plano_comentarios;
create policy pc_criar on public.plano_comentarios for insert to authenticated
  with check (autor_id = (select auth.uid()) and (select public.plano_visivel(plano_id)));
drop policy if exists pc_apagar on public.plano_comentarios;
create policy pc_apagar on public.plano_comentarios for delete to authenticated
  using (autor_id = (select auth.uid()) or (select public.is_admin()));

do $$ declare t text; begin
  foreach t in array array['planos_leitura','plano_inscricoes','plano_marcacoes','plano_comentarios'] loop
    execute format('drop policy if exists so_membros on public.%I', t);
    execute format('create policy so_membros on public.%I as restrictive for all to authenticated using ((select public.aprovado())) with check ((select public.aprovado()))', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- lista de planos com autor, participantes e o meu progresso
create or replace function public.planos_lista()
returns table(id bigint, titulo text, descricao text, n_dias int, autor_id uuid, autor_nome text, autor_foto text,
              destaque boolean, publico boolean, criado_em timestamptz, n_participantes int, inscrito boolean, feitos int)
language sql stable security definer set search_path = ''
as $$
  select x.id, x.titulo, x.descricao, jsonb_array_length(x.dias), x.autor_id, p.nome, p.foto_url, x.destaque, x.publico, x.criado_em,
    (select count(*)::int from public.plano_inscricoes i where i.plano_id = x.id),
    exists(select 1 from public.plano_inscricoes i where i.plano_id = x.id and i.user_id = auth.uid()),
    (select count(*)::int from public.plano_marcacoes m where m.plano_id = x.id and m.user_id = auth.uid())
  from public.planos_leitura x left join public.perfis p on p.id = x.autor_id
  where public.aprovado() and public.plano_visivel(x.id)
  order by x.destaque desc, x.criado_em desc
$$;

create or replace function public.plano_comentarios_dia(p_plano bigint, p_dia int)
returns table(id bigint, dia int, autor_id uuid, nome text, foto_url text, texto text, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.dia, c.autor_id, p.nome, p.foto_url, c.texto, c.criado_em
  from public.plano_comentarios c left join public.perfis p on p.id = c.autor_id
  where c.plano_id = p_plano and (p_dia is null or c.dia = p_dia) and public.aprovado() and public.plano_visivel(p_plano)
  order by c.criado_em desc limit 200
$$;

do $$ declare f text; begin
  foreach f in array array['planos_lista()','plano_comentarios_dia(bigint,int)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
