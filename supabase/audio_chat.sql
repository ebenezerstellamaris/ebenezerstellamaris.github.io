-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Mensagens de voz no chat
-- Áudios ficam numa pasta PRIVADA: só quem enviou e quem recebeu conseguem ouvir.
alter table public.mensagens add column if not exists audio_path text;
alter table public.mensagens add column if not exists audio_seg int;
grant insert (audio_path, audio_seg) on public.mensagens to authenticated;
grant select (audio_path, audio_seg) on public.mensagens to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('audios', 'audios', false, 10485760,
        array['audio/mp4','audio/m4a','audio/x-m4a','audio/aac','audio/webm','audio/ogg','audio/mpeg','video/mp4','video/webm'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- caminho: <quem envia>/<quem recebe>/<arquivo>
drop policy if exists audios_enviar on storage.objects;
create policy audios_enviar on storage.objects for insert to authenticated
  with check (bucket_id = 'audios' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.aprovado()));
drop policy if exists audios_ouvir on storage.objects;
create policy audios_ouvir on storage.objects for select to authenticated
  using (bucket_id = 'audios' and ((storage.foldername(name))[1] = (select auth.uid())::text or (storage.foldername(name))[2] = (select auth.uid())::text));
drop policy if exists audios_apagar on storage.objects;
create policy audios_apagar on storage.objects for delete to authenticated
  using (bucket_id = 'audios' and (storage.foldername(name))[1] = (select auth.uid())::text);

select 'ok' as audio_chat;
