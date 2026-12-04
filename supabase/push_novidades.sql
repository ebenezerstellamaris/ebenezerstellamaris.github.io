-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Notificações de tudo que é novo no app + lembretes (cadastro incompleto e disponibilidade do louvor)
-- feed, stories, canções e plano de leitura em destaque disparam a função "push"
drop trigger if exists push_posts on public.posts;
create trigger push_posts after insert on public.posts for each row execute function public.push_ao_inserir();
drop trigger if exists push_stories on public.stories;
create trigger push_stories after insert on public.stories for each row execute function public.push_ao_inserir();
drop trigger if exists push_musicas on public.musicas;
create trigger push_musicas after insert on public.musicas for each row execute function public.push_ao_inserir();

create or replace function public.push_plano_destaque()
returns trigger language plpgsql security definer set search_path = ''
as $$ begin
  if new.destaque and (tg_op = 'INSERT' or not coalesce(old.destaque, false)) then
    perform public.push_chamar('plano_destaque', new.id);
  end if;
  return new;
end; $$;
drop trigger if exists push_planos on public.planos_leitura;
create trigger push_planos after insert or update of destaque on public.planos_leitura for each row execute function public.push_plano_destaque();

-- lembretes: cadastro incompleto todo dia (19h) e disponibilidade do louvor todo dia (12h) até a pessoa marcar — horário de Brasília
do $$ begin
  perform cron.unschedule('push-lembrete-cadastro'); exception when others then null; end $$;
do $$ begin
  perform cron.unschedule('push-lembrete-escala'); exception when others then null; end $$;
select cron.schedule('push-lembrete-cadastro', '0 22 * * *', $c$ select public.push_chamar('lembrete_cadastro', 0) $c$);
select cron.schedule('push-lembrete-escala', '0 15 * * *', $c$ select public.push_chamar('lembrete_escala', 0) $c$);
