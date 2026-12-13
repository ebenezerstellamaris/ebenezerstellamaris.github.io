-- Editar a publicação inteira (dez/2026): o autor pode trocar fotos/vídeos (tirar, pôr, reordenar, cortar) e a música.
-- Antes de rodar: conferir a definição atual de public.posts_ao_editar (pode ter sido ajustada depois do feed_editar.sql).
create or replace function public.posts_ao_editar()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.autor_id := old.autor_id; new.oficial := old.oficial; new.criado_em := old.criado_em;
  if new.texto is distinct from old.texto or new.video_link is distinct from old.video_link
     or new.midia_url is distinct from old.midia_url or new.midia_tipo is distinct from old.midia_tipo
     or new.midias is distinct from old.midias then
    new.editado_em := now();
  else
    new.editado_em := old.editado_em;
  end if;
  return new;
end;
$$;
grant update (midia_url, midia_tipo, midias) on public.posts to authenticated;
select 'ok' as posts_editar_tudo;
