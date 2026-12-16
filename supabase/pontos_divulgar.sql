-- =====================================================================
--  Pontos por divulgar a igreja (dez/2026), pedido da Dora:
--  quem leva a igreja para fora ganha mais do que quem só lê.
--  Compartilhar conta no toque do botão (o app não tem como saber se a pessoa
--  postou de fato), por isso vale 1 vez por dia em cada tipo.
--  Pode rodar mais de uma vez. Para mudar valores, edite a lista em pontos_acao.
-- =====================================================================

-- compartilhamentos (chamado pelo app quando a pessoa toca em Compartilhar)
create or replace function public.pontos_acao(a text)
returns int language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); hoje text := (now() at time zone 'America/Sao_Paulo')::date::text; pts int;
begin
  if u is null or not exists (select 1 from public.perfis where id = u) then return 0; end if;
  pts := case a
    when 'app'       then 30   -- compartilhar o app
    when 'versiculo' then 25   -- compartilhar o versículo do dia (status, Instagram…)
    when 'plano'     then 25   -- convidar alguém para ler o plano
    when 'aviso'     then 15   -- compartilhar um aviso ou evento da igreja
    when 'post'      then 15   -- compartilhar uma publicação do feed para fora
    when 'biblia'    then 10   -- compartilhar um trecho da Bíblia
    else 0 end;
  if pts = 0 then return 0; end if;
  if exists (select 1 from public.pontos where user_id = u and tipo = 'comp_' || a and ref = hoje) then return 0; end if;
  perform public.pontos_dar(u, 'comp_' || a, hoje, pts);
  return pts;
end $$;
revoke all on function public.pontos_acao(text) from public, anon;
grant execute on function public.pontos_acao(text) to authenticated;

-- interação interna, contada pelo próprio banco (não dá para burlar)
create or replace function public.pontos_interacao() returns trigger
language plpgsql security definer set search_path = '' as $$
declare hoje text := (new.criado_em at time zone 'America/Sao_Paulo')::date::text; n int;
begin
  if tg_table_name = 'posts' then
    perform public.pontos_dar(new.autor_id, 'publicar', hoje, 10);            -- publicar no feed: 1 vez por dia
  elsif tg_table_name = 'stories' then
    perform public.pontos_dar(new.autor_id, 'story', hoje, 10);               -- postar story: 1 vez por dia
  elsif tg_table_name = 'comentarios' then
    select count(*) into n from public.pontos where user_id = new.autor_id and tipo = 'comentar' and ref like hoje || '#%';
    if n < 5 then perform public.pontos_dar(new.autor_id, 'comentar', hoje || '#' || new.id, 3); end if;  -- comentar: até 5 por dia
  end if;
  return new;
end $$;
drop trigger if exists pontos_interacao on public.posts;
create trigger pontos_interacao after insert on public.posts for each row execute function public.pontos_interacao();
drop trigger if exists pontos_interacao on public.stories;
create trigger pontos_interacao after insert on public.stories for each row execute function public.pontos_interacao();
drop trigger if exists pontos_interacao on public.comentarios;
create trigger pontos_interacao after insert on public.comentarios for each row execute function public.pontos_interacao();

select 'pontos_divulgar_ok' as status;
