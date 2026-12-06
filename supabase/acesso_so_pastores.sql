-- =====================================================================
--  Acesso ao app: quem decide é só o pastor (dez/2026). Pode rodar mais de uma vez.
--  Aprovar, recusar, tornar membro ou remover alguém como membro: só os aprovadores (Pr. Gabriel, Pr. Israel e a secretária Dora Leão).
--  Os outros administradores continuam com os demais poderes (avisos, agenda, ministérios etc.).
-- =====================================================================
-- Dora Leão, secretária do pastor, também aprova membros
insert into public.aprovadores(user_id) values ('687e5f3c-cf26-40ea-9ad5-8029daf053bc') on conflict do nothing;

create or replace function public.admin_definir_acesso(u uuid, s text)
returns void language plpgsql volatile security definer set search_path = ''
as $$
declare antes text;
begin
  if not public.eh_aprovador() then raise exception 'so_aprovador'; end if;
  if s not in ('pendente','membro','visitante') then raise exception 'status_invalido'; end if;
  select status into antes from public.acessos where user_id = u;
  insert into public.acessos(user_id, status, decidido_por, decidido_em) values (u, s, (select auth.uid()), now())
  on conflict (user_id) do update set status = excluded.status, decidido_por = excluded.decidido_por, decidido_em = excluded.decidido_em;
  if s = 'membro' and coalesce(antes,'') <> 'membro' then perform public.push_chamar_ref('liberado', u::text); end if;
end;
$$;
revoke all on function public.admin_definir_acesso(uuid,text) from public, anon;
grant execute on function public.admin_definir_acesso(uuid,text) to authenticated;

-- colocar alguém numa equipe de ministério também deixa de aprovar sozinho: só vale se quem colocou for pastor aprovador
create or replace function public.equipe_vira_membro()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.user_id is not null and (select public.eh_aprovador()) then
    insert into public.acessos(user_id, status, decidido_em) values (new.user_id, 'membro', now())
    on conflict (user_id) do update set status = 'membro', decidido_em = now()
      where public.acessos.status <> 'membro';
  end if;
  return new;
exception when others then return new;
end;
$$;

-- (a tabela acessos não aceita escrita direta do app: só leitura para admins; quem muda é a função acima)
select (select count(*) from information_schema.role_table_grants where table_name='acessos' and grantee='authenticated' and privilege_type<>'SELECT') as escrita_direta,
       (select count(*) from public.aprovadores) as pastores_aprovadores;
