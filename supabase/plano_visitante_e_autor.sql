-- 1) Visitantes e congregados (com conta) também veem e seguem os planos públicos da igreja.
--    Conversa do dia e "lendo juntos" continuam só para membros (o app esconde).
create or replace function public.plano_visivel(p bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.planos_leitura x where x.id = p
  and (x.autor_id = auth.uid() or public.is_admin() or x.publico
       or exists(select 1 from public.plano_inscricoes i where i.plano_id = p and i.user_id = auth.uid()))) $$;

drop policy if exists so_membros on public.planos_leitura;
create policy so_membros on public.planos_leitura as restrictive for all to authenticated
  using ((select public.aprovado()) or autor_id = (select auth.uid()) or publico)
  with check ((select public.aprovado()) or autor_id = (select auth.uid()));

-- 2) Só quem criou edita o plano. Administrador só põe/tira destaque (e pode apagar).
create or replace function public.planos_ao_salvar()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if tg_op = 'UPDATE' then
    new.autor_id := old.autor_id; new.criado_em := old.criado_em;
    if old.autor_id is distinct from auth.uid() then
      new := jsonb_populate_record(old, jsonb_build_object('destaque', new.destaque));
    end if;
  end if;
  if not public.is_admin() then new.destaque := case when tg_op = 'UPDATE' then old.destaque else false end; end if;
  if not public.aprovado() then new.publico := case when tg_op = 'UPDATE' then old.publico else false end; end if;
  return new; end; $$;

select 'ok' as plano_visitante_e_autor;
