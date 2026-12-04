-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Plano de leitura para todos: não membros também criam e seguem os PRÓPRIOS planos.
-- Os planos da igreja (do pastor) e os dos irmãos continuam só para membros aprovados.
create or replace function public.plano_visivel(p bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.planos_leitura x where x.id = p
  and (x.autor_id = auth.uid() or public.is_admin()
       or (public.aprovado() and (x.publico
            or exists(select 1 from public.plano_inscricoes i where i.plano_id = p and i.user_id = auth.uid()))))) $$;

-- troca a trava "só membros" por: membro aprovado OU a própria pessoa (dono da linha)
drop policy if exists so_membros on public.planos_leitura;
create policy so_membros on public.planos_leitura as restrictive for all to authenticated
  using ((select public.aprovado()) or autor_id = (select auth.uid())) with check ((select public.aprovado()) or autor_id = (select auth.uid()));
drop policy if exists so_membros on public.plano_inscricoes;
create policy so_membros on public.plano_inscricoes as restrictive for all to authenticated
  using ((select public.aprovado()) or user_id = (select auth.uid())) with check ((select public.aprovado()) or user_id = (select auth.uid()));
drop policy if exists so_membros on public.plano_marcacoes;
create policy so_membros on public.plano_marcacoes as restrictive for all to authenticated
  using ((select public.aprovado()) or user_id = (select auth.uid())) with check ((select public.aprovado()) or user_id = (select auth.uid()));
drop policy if exists so_membros on public.plano_comentarios;
create policy so_membros on public.plano_comentarios as restrictive for all to authenticated
  using ((select public.aprovado()) or autor_id = (select auth.uid())) with check ((select public.aprovado()) or autor_id = (select auth.uid()));

-- plano de quem não é membro fica sempre particular
create or replace function public.planos_ao_salvar()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if tg_op = 'UPDATE' then new.autor_id := old.autor_id; new.criado_em := old.criado_em; end if;
  if not public.is_admin() then new.destaque := case when tg_op = 'UPDATE' then old.destaque else false end; end if;
  if not public.aprovado() then new.publico := false; end if;
  return new; end; $$;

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
  where auth.uid() is not null and public.plano_visivel(x.id)
  order by x.destaque desc, x.criado_em desc
$$;
select count(*) as planos from public.planos_leitura;
