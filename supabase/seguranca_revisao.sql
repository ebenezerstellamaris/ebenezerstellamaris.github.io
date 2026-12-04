-- =====================================================================
--  Revisão de segurança (dez/2026) — pode rodar mais de uma vez
-- =====================================================================

-- 1) Nome e foto do perfil: sem caracteres que viram código; foto só https
alter table public.perfis drop constraint if exists perfis_nome_seguro;
alter table public.perfis add constraint perfis_nome_seguro
  check (nome is null or (char_length(nome) <= 120 and nome !~ '[<>&"`\\{}]'));
alter table public.perfis drop constraint if exists perfis_foto_https;
alter table public.perfis add constraint perfis_foto_https check (foto_url is null or foto_url ~* '^https://');

-- Links clicáveis só https
alter table public.posts drop constraint if exists posts_video_https;
alter table public.posts add constraint posts_video_https check (video_link is null or video_link ~* '^https://');
alter table public.materiais drop constraint if exists materiais_url_https;
alter table public.materiais add constraint materiais_url_https check (arquivo_url is null or arquivo_url ~* '^https://');
alter table public.ebd_aulas drop constraint if exists ebd_aulas_capa_https;
alter table public.ebd_aulas add constraint ebd_aulas_capa_https check (capa_url is null or capa_url ~* '^https://');
alter table public.configuracoes drop constraint if exists cfg_maps_https;
alter table public.configuracoes add constraint cfg_maps_https check (maps_url is null or maps_url = '' or maps_url ~* '^https://');

-- 2) Ninguém se aprova sozinho
--    a) a ligação automática pelo primeiro nome foi desligada: agora só sincroniza a foto
create or replace function public.vincular_equipes(u uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare f text;
begin
  select foto_url into f from public.perfis where id = u;
  if f is not null then update public.ministerio_membros set foto_url = f where user_id = u; end if;
exception when others then null;
end;
$$;
--    b) entrar numa equipe só aprova a conta quando quem liga é administrador
create or replace function public.equipe_vira_membro()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.user_id is not null and (select public.is_admin()) then
    insert into public.acessos(user_id, status, decidido_em) values (new.user_id, 'membro', now())
    on conflict (user_id) do update set status = 'membro', decidido_em = now()
      where public.acessos.status <> 'membro';
  end if;
  return new;
exception when others then return new;
end;
$$;
--    c) visitantes não veem a quem cada vaga da equipe pertence
revoke select on public.ministerio_membros from anon;
grant select (id, ministerio_id, nome, funcao, foto_url, ordem) on public.ministerio_membros to anon;

-- 3) Convite de líder só vale depois que o e-mail é confirmado
create or replace function public.aplicar_convite_lider()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.email_confirmed_at is null then return new; end if;
  insert into public.ministerio_lideres (ministerio_id, user_id)
  select c.ministerio_id, new.id from public.lideres_convite c
  where lower(c.email) = lower(new.email)
    and exists (select 1 from public.perfis p where p.id = new.id)
  on conflict do nothing;
  delete from public.lideres_convite where lower(email) = lower(new.email);
  return new;
exception when others then
  return new;
end;
$$;
drop trigger if exists ao_criar_usuario_z_lider on auth.users;
create trigger ao_criar_usuario_z_lider after insert on auth.users
  for each row execute function public.aplicar_convite_lider();
drop trigger if exists ao_confirmar_email_lider on auth.users;
create trigger ao_confirmar_email_lider after update of email_confirmed_at on auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.aplicar_convite_lider();

-- 4) "Já tem conta?" só responde quando telefone, nome E nascimento batem juntos
create or replace function public.verificar_cadastro(p_nome text, p_tel text, p_nasc date)
returns table (email text, google boolean)
language sql stable security definer set search_path = ''
as $$
  select public.mascarar_email(u.email), coalesce(u.raw_app_meta_data->>'provider','') = 'google'
  from public.perfis p join auth.users u on u.id = p.id
  where public.tel_chave(p_tel) is not null and p_nasc is not null and public.nome_chave(p_nome) is not null
    and (u.email_confirmed_at is not null or u.last_sign_in_at is not null)
    and public.tel_chave(p.telefone) = public.tel_chave(p_tel)
    and p.data_nascimento = p_nasc
    and public.nome_chave(p.nome) = public.nome_chave(p_nome)
  order by u.created_at
  limit 1;
$$;
revoke all on function public.verificar_cadastro(text,text,date) from public;
grant execute on function public.verificar_cadastro(text,text,date) to anon, authenticated;

-- 5) Plano de leitura: só marca dia existente de plano em que você está
revoke insert, update on public.plano_marcacoes from authenticated;
grant insert (plano_id, user_id, dia), update (plano_id, user_id, dia) on public.plano_marcacoes to authenticated;
create or replace function public.pode_marcar_plano(p bigint, d int)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.planos_leitura x
    where x.id = p and d between 1 and jsonb_array_length(x.dias)
      and (x.autor_id = (select auth.uid())
           or exists (select 1 from public.plano_inscricoes i where i.plano_id = p and i.user_id = (select auth.uid()))))
$$;
revoke all on function public.pode_marcar_plano(bigint,int) from public, anon;
grant execute on function public.pode_marcar_plano(bigint,int) to authenticated;
drop policy if exists pm_meus on public.plano_marcacoes;
drop policy if exists pm_ver on public.plano_marcacoes;
create policy pm_ver on public.plano_marcacoes for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists pm_apagar on public.plano_marcacoes;
create policy pm_apagar on public.plano_marcacoes for delete to authenticated using (user_id = (select auth.uid()));
drop policy if exists pm_inserir on public.plano_marcacoes;
create policy pm_inserir on public.plano_marcacoes for insert to authenticated
  with check (user_id = (select auth.uid()) and public.pode_marcar_plano(plano_id, dia));
drop policy if exists pm_atualizar on public.plano_marcacoes;
create policy pm_atualizar on public.plano_marcacoes for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and public.pode_marcar_plano(plano_id, dia));

-- 6) Voto de enquete dentro das opções; resposta sempre no mesmo post
create or replace function public.story_voto_valido()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if new.opcao < 0 or new.opcao >= (select jsonb_array_length(e.opcoes) from public.story_enquetes e where e.story_id = new.story_id) then
    raise exception 'opcao_invalida';
  end if;
  return new; end; $$;
drop trigger if exists story_voto_valido on public.story_votos;
create trigger story_voto_valido before insert on public.story_votos for each row execute function public.story_voto_valido();
create or replace function public.comentario_pai_valido()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if new.pai_id is not null and not exists (select 1 from public.comentarios c where c.id = new.pai_id and c.post_id = new.post_id) then
    new.pai_id := null;
  end if;
  return new; end; $$;
drop trigger if exists comentario_pai_valido on public.comentarios;
create trigger comentario_pai_valido before insert or update of pai_id on public.comentarios for each row execute function public.comentario_pai_valido();

-- 7) Arquivos: só membros aprovados enviam para o feed e para capas de planos/grupos
drop policy if exists feed_inserir on storage.objects;
create policy feed_inserir on storage.objects for insert to authenticated
  with check (bucket_id = 'feed' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.aprovado()));
drop policy if exists fotos_membros_planos_grupos on storage.objects;
create policy fotos_membros_planos_grupos on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = any (array['planos','grupos']) and (select public.aprovado()));

-- 8) Inscrição de notificação: não dá para "roubar" a de outra pessoa
create or replace function public.push_registrar(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = ''
as $$
declare eu uuid := (select auth.uid());
begin
  if eu is null then raise exception 'sem_login'; end if;
  -- o mesmo aparelho (mesmas chaves) pode passar de uma conta para outra; endpoint alheio com outras chaves, não
  delete from public.push_inscricoes where endpoint = p_endpoint and (user_id = eu or (p256dh = p_p256dh and auth = p_auth));
  if exists (select 1 from public.push_inscricoes where endpoint = p_endpoint) then raise exception 'inscricao_de_outra_conta'; end if;
  insert into public.push_inscricoes(user_id, endpoint, p256dh, auth) values (eu, p_endpoint, p_p256dh, p_auth);
end;
$$;

-- 9) "Quem vai" só para membros aprovados
create or replace function public.quem_vai(ini date, fim date)
returns table(tipo text, ref_id bigint, data date, total bigint, eu boolean, pessoas jsonb)
language sql stable security definer set search_path = ''
as $$
  select 'culto', p.culto_id, p.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id
  where p.data between ini and fim and public.aprovado()
  group by p.culto_id, p.data
  union all
  select 'evento', e.id, e.data, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         jsonb_agg(jsonb_build_object('id', pf.id, 'nome', pf.nome, 'foto', pf.foto_url) order by p.criado_em)
  from public.evento_presencas p join public.eventos e on e.id = p.evento_id join public.perfis pf on pf.id = p.user_id
  where e.data between ini and fim and public.aprovado()
  group by e.id, e.data;
$$;

-- 10) search_path fixo nas funções dos pastores
create or replace function public.is_pastor_oracao()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.pastores_oracao where user_id = (select auth.uid())); $$;
create or replace function public.pedido_oracao_preparar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.user_id := null;
  new.status := 'novo';
  if new.com_nome then
    select p.nome, p.telefone into new.nome, new.telefone from public.perfis p where p.id = (select auth.uid());
  else
    new.nome := null; new.telefone := null;
  end if;
  return new;
end $$;

-- 11) Ninguém precisa de TRUNCATE pela API
revoke truncate on all tables in schema public from anon, authenticated;

-- 12) Material da EBD: o líder só anexa em aula do próprio ministério
create or replace function public.material_da_aula_ok(m bigint, a bigint)
returns boolean language sql stable security definer set search_path = ''
as $$ select a is null or exists (select 1 from public.ebd_aulas x where x.id = a and x.ministerio_id = m) $$;
revoke all on function public.material_da_aula_ok(bigint,bigint) from public, anon;
grant execute on function public.material_da_aula_ok(bigint,bigint) to authenticated;
drop policy if exists materiais_inserir on public.materiais;
create policy materiais_inserir on public.materiais for insert to authenticated
  with check (public.eh_lider(ministerio_id) and public.material_da_aula_ok(ministerio_id, aula_id));

-- 13) Louvor: regras que já estavam no banco, agora registradas aqui (leitura pública, só admin altera)
do $$ declare t text; begin
  foreach t in array array['musicas','repertorios','repertorio_musicas'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t||'_ler', t);
    execute format('create policy %I on public.%I for select to anon, authenticated using (true)', t||'_ler', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_inserir', t);
    execute format('create policy %I on public.%I for insert to authenticated with check ((select public.is_admin()))', t||'_admin_inserir', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_editar', t);
    execute format('create policy %I on public.%I for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t||'_admin_editar', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_apagar', t);
    execute format('create policy %I on public.%I for delete to authenticated using ((select public.is_admin()))', t||'_admin_apagar', t);
  end loop; end $$;

select 'revisao_ok' as status;
