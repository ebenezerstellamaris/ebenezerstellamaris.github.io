-- =====================================================================
--  Revisão — 5ª rodada (dez/2026). Pode rodar mais de uma vez.
-- =====================================================================

-- 1) Líder de ministério (não admin) pode enviar a foto de quem está na equipe
drop policy if exists fotos_lider_membros on storage.objects;
create policy fotos_lider_membros on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = 'membros' and (select public.lidera_algum()));

-- 2) Cadastro: tira do nome os símbolos que o banco não aceita (antes o cadastro inteiro falhava)
create or replace function public.criar_perfil()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  nasc date;
  vinc text;
begin
  begin
    nasc := nullif(m->>'data_nascimento','')::date;
    if nasc > current_date or nasc < date '1900-01-01' then nasc := null; end if;
  exception when others then nasc := null;
  end;
  vinc := case when m->>'vinculo' in ('membro','congregado','visitante') then m->>'vinculo' end;
  insert into public.perfis (id, nome, telefone, data_nascimento, vinculo)
  values (
    new.id,
    left(btrim(regexp_replace(coalesce(m->>'nome', m->>'full_name', m->>'name', ''), '[<>&"`\\{}]', '', 'g')), 120),
    left(m->>'telefone', 30),
    nasc,
    vinc
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

select 'revisao5_ok' as status;
