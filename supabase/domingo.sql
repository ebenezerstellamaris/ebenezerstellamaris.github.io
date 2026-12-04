-- ARQUIVO_JA_APLICADO: este script já foi rodado no banco. Rodar de novo pode desfazer correções
-- de segurança feitas depois (ver seguranca_revisao.sql). Para mudar algo, crie um arquivo novo.
do $$ begin raise exception 'Arquivo antigo (%): já aplicado. Não rode de novo; crie um arquivo novo para mudanças.', 'ARQUIVO_JA_APLICADO'; end $$;

-- Domingo: "Eu vou" nos cultos + resumo da mensagem pregada
create table if not exists public.culto_presencas (
  data date not null,
  culto_id bigint not null references public.cultos(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.perfis(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (data, culto_id, user_id)
);
alter table public.culto_presencas enable row level security;
drop policy if exists cp_meu on public.culto_presencas;
create policy cp_meu on public.culto_presencas for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, delete on public.culto_presencas to authenticated;

-- quantos vão em cada culto da data (e se eu vou); admin recebe também os nomes
create or replace function public.presencas_do_dia(d date)
returns table (culto_id bigint, total bigint, eu boolean, nomes text[])
language sql stable security definer set search_path = ''
as $$
  select p.culto_id, count(*), coalesce(bool_or(p.user_id = (select auth.uid())), false),
         case when (select public.is_admin()) then array_agg(pf.nome order by pf.nome) else null end
  from public.culto_presencas p join public.perfis pf on pf.id = p.user_id
  where p.data = d group by p.culto_id;
$$;
revoke all on function public.presencas_do_dia(date) from public;
grant execute on function public.presencas_do_dia(date) to authenticated;

create table if not exists public.mensagens_culto (
  id bigint generated always as identity primary key,
  data date not null default current_date,
  titulo text not null check (char_length(btrim(titulo)) between 1 and 120),
  pregador text,
  versiculo_base text,
  resumo text not null check (char_length(resumo) between 1 and 6000),
  autor_id uuid default auth.uid(),
  criado_em timestamptz not null default now()
);
alter table public.mensagens_culto enable row level security;
drop policy if exists mc_ler on public.mensagens_culto;
create policy mc_ler on public.mensagens_culto for select to authenticated using (true);
drop policy if exists mc_admin on public.mensagens_culto;
create policy mc_admin on public.mensagens_culto for all to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, insert, update, delete on public.mensagens_culto to authenticated;

drop trigger if exists push_mensagens_culto on public.mensagens_culto;
create trigger push_mensagens_culto after insert on public.mensagens_culto for each row execute function public.push_ao_inserir();

-- sábado às 19h (Brasília): "Amanhã tem culto!"
do $$ begin perform cron.unschedule('push-domingo'); exception when others then null; end $$;
select cron.schedule('push-domingo', '0 22 * * 6', $c$ select public.push_chamar('domingo', 0) $c$);
