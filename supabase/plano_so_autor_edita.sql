-- Só quem criou o plano edita (nome, leituras, notas, capa...). Administrador só põe/tira destaque e pode apagar.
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
  if not public.aprovado() then new.publico := false; end if;
  return new; end; $$;
select 'ok' as plano_so_autor_edita;
