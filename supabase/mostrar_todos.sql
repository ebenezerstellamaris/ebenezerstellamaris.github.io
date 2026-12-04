-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- WhatsApp e aniversário visíveis para todos os membros (obrigatório, sem opção de esconder)
update public.perfis set mostrar_whatsapp = true where mostrar_whatsapp is distinct from true;
update public.perfis set mostrar_aniversario = true where mostrar_aniversario is distinct from true;
alter table public.perfis alter column mostrar_whatsapp set default true;
alter table public.perfis alter column mostrar_aniversario set default true;

create or replace function public.perfis_mostrar_sempre()
returns trigger language plpgsql set search_path = ''
as $$ begin new.mostrar_whatsapp := true; new.mostrar_aniversario := true; return new; end; $$;
drop trigger if exists perfis_mostrar_sempre on public.perfis;
create trigger perfis_mostrar_sempre before insert or update on public.perfis
  for each row execute function public.perfis_mostrar_sempre();

select count(*) filter (where mostrar_whatsapp) as com_whatsapp_visivel,
       count(*) filter (where mostrar_aniversario) as nos_aniversariantes,
       count(*) filter (where coalesce(btrim(telefone),'') = '') as sem_whatsapp_cadastrado,
       count(*) filter (where data_nascimento is null) as sem_nascimento,
       count(*) as total
from public.perfis;
