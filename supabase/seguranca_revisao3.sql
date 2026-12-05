-- =====================================================================
--  Revisão de segurança — 3ª rodada (dez/2026). Pode rodar mais de uma vez.
-- =====================================================================

-- 1) Plano de leitura: cada dia é um texto livre (até 2000 caracteres) ou uma lista de trechos
--    {l:'GEN', a:1, b:3} com sigla de livro válida e capítulos numéricos
create or replace function public.plano_dias_ok(d jsonb)
returns boolean language sql immutable set search_path = ''
as $$
  select jsonb_typeof(d) = 'array' and not exists (
    select 1 from jsonb_array_elements(d) dia
    where not (
      (jsonb_typeof(dia) = 'string' and length(dia #>> '{}') <= 2000)
      or (jsonb_typeof(dia) = 'array' and jsonb_array_length(dia) between 1 and 100 and not exists (
            select 1 from jsonb_array_elements(dia) t
            where not (jsonb_typeof(t) = 'object'
                       and coalesce(t->>'l','') ~ '^[1-3A-Z]{3}$'
                       and jsonb_typeof(t->'a') = 'number' and (t->>'a')::numeric between 1 and 150
                       and (t->'b' is null or jsonb_typeof(t->'b') = 'null'
                            or (jsonb_typeof(t->'b') = 'number' and (t->>'b')::numeric between 1 and 150))))))
  )
$$;
alter table public.planos_leitura drop constraint if exists planos_dias_ok;
alter table public.planos_leitura add constraint planos_dias_ok check (public.plano_dias_ok(dias));

-- 2) Story só pode apontar para arquivo na pasta do próprio autor
alter table public.stories drop constraint if exists stories_midia_dono;
alter table public.stories add constraint stories_midia_dono check (
  midia_url like 'https://jrkeqwldnsaadhbyjidi.supabase.co/storage/v1/object/public/feed/' || autor_id::text || '/%');

-- 3) A limpeza recebe o autor para só apagar arquivo da pasta dele
drop function if exists public.stories_para_limpar();
create function public.stories_para_limpar()
returns table (id bigint, autor_id uuid, midia_url text)
language sql stable security definer set search_path = ''
as $$ select s.id, s.autor_id, s.midia_url from public.stories s where s.criado_em < now() - interval '7 days' order by s.id limit 200 $$;
revoke all on function public.stories_para_limpar() from public, anon, authenticated;
grant execute on function public.stories_para_limpar() to service_role;

select 'revisao3_ok' as status;
