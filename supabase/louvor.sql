-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- =====================================================================
-- Ministério de Louvor: foto, líder, equipe e ligação automática
-- Quem se cadastrar com o primeiro nome de alguém da equipe (e ainda não
-- ligado) é colocado automaticamente no ministério com a sua conta.
-- =====================================================================
alter table public.ministerio_membros add column if not exists chave_nome text;

-- foto e líder
update public.ministerios
   set foto_url = 'https://images.unsplash.com/photo-1767376134382-2b60de8405bd?w=1200&h=760&fit=crop&crop=faces,edges&q=72&fm=jpg',
       lider = 'Glauber'
 where nome ilike '%louvor%';

-- equipe
do $$
declare mid bigint; r record;
begin
  select id into mid from public.ministerios where nome ilike '%louvor%' order by id limit 1;
  if mid is null then raise exception 'Ministério de Louvor não encontrado'; end if;
  for r in select * from (values
      (1, 'Glauber', 'Líder · Violão'),
      (2, 'Érica',   'Ministra de louvor · Vocal'),
      (3, 'Flávio',  'Guitarra'),
      (4, 'Miguel',  'Baixo'),
      (5, 'Veiga',   'Bateria'),
      (6, 'Elaine',  'Vocal'),
      (7, 'Silvana', 'Vocal'),
      (8, 'Dora',    'Técnica de mídia · Slides')
    ) as t(ordem, nome, funcao)
  loop
    if not exists (select 1 from public.ministerio_membros m where m.ministerio_id = mid and public.nome_chave(m.nome) = public.nome_chave(r.nome)) then
      insert into public.ministerio_membros(ministerio_id, nome, funcao, ordem, chave_nome)
      values (mid, r.nome, r.funcao, r.ordem, public.nome_chave(r.nome));
    else
      update public.ministerio_membros m set funcao = r.funcao, ordem = r.ordem, chave_nome = public.nome_chave(r.nome)
       where m.ministerio_id = mid and public.nome_chave(m.nome) = public.nome_chave(r.nome);
    end if;
  end loop;
end $$;

-- liga uma conta às vagas da equipe que esperam pelo primeiro nome dela
create or replace function public.vincular_equipes(u uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare p record; primeiro text; v record;
begin
  select pf.*, au.email_confirmed_at, au.last_sign_in_at into p
  from public.perfis pf join auth.users au on au.id = pf.id where pf.id = u;
  if p is null then return; end if;
  if p.foto_url is not null then update public.ministerio_membros set foto_url = p.foto_url where user_id = u; end if;
  primeiro := split_part(coalesce(public.nome_chave(p.nome),''), ' ', 1);
  if primeiro = '' then return; end if;
  for v in select m.* from public.ministerio_membros m
           where m.user_id is null and m.chave_nome = primeiro
             and not exists (select 1 from public.ministerio_membros o where o.ministerio_id = m.ministerio_id and o.user_id = u)
  loop
    -- só liga se não houver outra conta ativa com o mesmo primeiro nome esperando
    if (select count(*) from public.perfis q join auth.users a on a.id = q.id
         where split_part(coalesce(public.nome_chave(q.nome),''), ' ', 1) = primeiro
           and (a.email_confirmed_at is not null or a.last_sign_in_at is not null or q.id = u)
           and not exists (select 1 from public.ministerio_membros o where o.ministerio_id = v.ministerio_id and o.user_id = q.id)) = 1 then
      update public.ministerio_membros set user_id = u, foto_url = coalesce(p.foto_url, foto_url) where id = v.id;
      if coalesce(p.telefone,'') <> '' then
        insert into public.ministerio_membros_contato(membro_id, telefone)
        values (v.id, regexp_replace(p.telefone, '\D', '', 'g'))
        on conflict (membro_id) do update set telefone = excluded.telefone;
      end if;
    end if;
  end loop;
exception when others then null;  -- nunca atrapalhar o cadastro
end;
$$;
revoke all on function public.vincular_equipes(uuid) from public, anon, authenticated;

create or replace function public.vincular_equipes_gatilho()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin perform public.vincular_equipes(new.id); return new; end; $$;
drop trigger if exists vincular_equipes on public.perfis;
create trigger vincular_equipes after insert or update of nome, foto_url on public.perfis
  for each row execute function public.vincular_equipes_gatilho();

-- quem já tem conta (Elaine, Flávio, Silvana, Dora...) é ligado agora
do $$ declare r record; begin
  for r in select p.id from public.perfis p join auth.users a on a.id = p.id
           where a.email_confirmed_at is not null or a.last_sign_in_at is not null loop
    perform public.vincular_equipes(r.id);
  end loop;
end $$;

select m.ordem, m.nome, m.funcao, (m.user_id is not null) as tem_conta
from public.ministerio_membros m join public.ministerios mi on mi.id = m.ministerio_id
where mi.nome ilike '%louvor%' order by m.ordem;
