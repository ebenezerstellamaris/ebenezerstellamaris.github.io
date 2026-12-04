-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Todos os cadastrados aparecem em Membros (sem precisar marcar opção).
-- O WhatsApp continua aparecendo só para quem liberou no perfil.
alter table public.perfis alter column no_diretorio set default true;
update public.perfis set no_diretorio = true where not no_diretorio;

create or replace function public.diretorio()
returns table (id uuid, nome text, foto_url text, profissao text, empresa text, bio text,
               bairro text, cidade text, instagram text, whatsapp text, vinculo text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.nome, p.foto_url, p.profissao, p.empresa, p.bio, p.bairro, p.cidade, p.instagram,
         case when p.mostrar_whatsapp then p.telefone end, p.vinculo
  from public.perfis p
  where (select auth.uid()) is not null
    and coalesce(trim(p.nome),'') <> ''
  order by lower(p.nome);
$$;
revoke all on function public.diretorio() from public;
grant execute on function public.diretorio() to authenticated;
select count(*) as total_em_membros from public.perfis where coalesce(trim(nome),'') <> '';
