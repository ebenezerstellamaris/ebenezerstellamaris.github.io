-- =====================================================================
--  (dez/2026) Pode rodar mais de uma vez.
--  A função de notificações usa a chave de servidor (service_role), que só existe no Supabase e nunca vai para o app.
--  Ela estava sem permissão de leitura nas tabelas (só tinha em push_inscricoes) e por isso as notificações
--  saíam "vazias" (ninguém recebia). Aqui ela volta a poder ler e gravar as tabelas do app, como é o padrão do Supabase.
-- =====================================================================
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;

select string_agg(t||':'||has_table_privilege('service_role','public.'||t,'select')::text, ' ') as conferencia
from unnest(array['posts','avisos','perfis','admins','acessos','eventos','grupos']) t;
