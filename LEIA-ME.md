# App da Igreja Batista Ebenézer em Stella Maris

Conteúdo do pacote:
- `app/`: o aplicativo (index.html, manifest, ícones, sw.js)
- `schema.sql`: o banco de dados com todas as regras de segurança

Sem configuração, o app abre em **modo demonstração**: mostra os dados reais da igreja, mas não salva nada.

---

## 1. Criar o banco (Supabase)
1. Crie a conta nova em supabase.com e depois um projeto (**New project**).
   - Nome: `ebenezer-stella-maris`
   - Região: **South America (São Paulo)**
   - Guarde a senha do banco num lugar seguro.
2. No projeto, abra **SQL Editor → New query**, cole o conteúdo inteiro de `schema.sql` e clique em **Run**.
3. Abra **Project Settings → API** e copie:
   - **Project URL**
   - **Publishable key** (ou a chave `anon`). **Nunca** use a `service_role`.

### 1b. Louvor
No SQL Editor, rode também `supabase/louvor.sql` (músicas e repertórios).

## 2. Ligar o app no banco
Abra `app/index.html` num editor de texto e preencha no topo do arquivo:
```js
SUPABASE_URL: "https://xxxx.supabase.co",
SUPABASE_KEY: "sb_publishable_..."
```

## 3. Colocar no ar
O app precisa de **https** pra poder ser instalado no celular. A forma mais simples e gratuita é o Netlify:
1. Acesse app.netlify.com/drop.
2. Arraste a pasta `app` inteira.
3. Você recebe um link (dá pra trocar o nome em *Site settings*).

Outra opção é a sua hospedagem HostGator, num subdomínio com SSL ativo: envie os arquivos da pasta `app`.

Depois, volte no Supabase em **Authentication → URL Configuration** e coloque o link do app em **Site URL**. Isso faz os e-mails de confirmação e de "esqueci a senha" abrirem o app.

## 4. Tornar alguém administrador
1. A pessoa cria a conta normalmente no app.
2. No Supabase, em **SQL Editor**, rode trocando o e-mail:
```sql
insert into public.admins (user_id)
select id from auth.users where email = 'email@exemplo.com';
```
3. A pessoa sai da conta e entra de novo. Vai aparecer **Administração** no menu "Mais".

Na Administração dá pra: ver e responder pedidos de oração, publicar avisos e eventos, editar cultos e células, ver membros e configurar o **PIX, o WhatsApp e o texto "Quem somos"**.

## 5. Pendências antes de divulgar
- Cadastrar a **chave PIX**, o **nome do recebedor** e a **cidade**, exatamente como estão no banco (Administração → Igreja e PIX). Depois, faça um PIX de teste de R$ 1.
- Cadastrar o **WhatsApp** da igreja.
- Foto da tela inicial: em Administração → Igreja e PIX, cole o link de uma foto do templo ou de um culto. Sem foto, aparece a ilustração padrão.
- Confirmar os nomes dos cultos. Eu usei nomes genéricos ("Culto de quarta"…). Dá pra trocar em Administração → Cultos.
- E-mails de confirmação: o envio de e-mail padrão do Supabase tem limite baixo por hora. Se muita gente se cadastrar no mesmo dia, configure um SMTP próprio (Authentication → SMTP) ou desligue a confirmação de e-mail.

## Segurança (o que foi corrigido em relação ao app da Videira)
- As senhas ficam no Supabase Auth, criptografadas, e não numa tabela.
- O login nunca baixa dados de outros membros.
- Ninguém vira administrador pelo app: a tabela `admins` só é alterada pelo painel do Supabase.
- Cada pedido de oração só é visto pelo autor e pela liderança.
- Visitantes sem conta veem só o conteúdo público: cultos, avisos, eventos, células e PIX.
