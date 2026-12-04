-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Quem está numa equipe de ministério é membro da igreja (acesso completo)
create or replace function public.equipe_vira_membro()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.user_id is not null then
    insert into public.acessos(user_id, status, decidido_em) values (new.user_id, 'membro', now())
    on conflict (user_id) do update set status = 'membro', decidido_em = now()
      where public.acessos.status <> 'membro';
  end if;
  return new;
exception when others then return new;
end;
$$;
drop trigger if exists equipe_vira_membro on public.ministerio_membros;
create trigger equipe_vira_membro after insert or update of user_id on public.ministerio_membros
  for each row execute function public.equipe_vira_membro();

-- todos os cadastrados hoje: membros
update public.acessos set status = 'membro', decidido_em = now() where status <> 'membro';
insert into public.acessos(user_id, status, decidido_em)
select id, 'membro', now() from public.perfis on conflict (user_id) do nothing;

select (select string_agg(p.nome, ', ') from public.admins a join public.perfis p on p.id = a.user_id) as administradores,
       (select count(*) from public.acessos where status = 'membro') as membros,
       (select count(*) from public.acessos where status <> 'membro') as outros,
       (select string_agg(email, ', ') from public.lideres_convite) as lider_aguardando_cadastro;
