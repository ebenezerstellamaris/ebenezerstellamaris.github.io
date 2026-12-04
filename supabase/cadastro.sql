-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
--  Cadastro por e-mail: data de nascimento e vínculo com a igreja
--  (pode rodar mais de uma vez)
-- =====================================================================
alter table public.perfis add column if not exists vinculo text;
alter table public.perfis drop constraint if exists perfis_vinculo_chk;
alter table public.perfis add constraint perfis_vinculo_chk
  check (vinculo is null or vinculo in ('membro','congregado','visitante'));

-- Cria o perfil automaticamente quando alguém se cadastra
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
    left(coalesce(m->>'nome', m->>'full_name', m->>'name', ''), 120),
    left(m->>'telefone', 30),
    nasc,
    vinc
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
