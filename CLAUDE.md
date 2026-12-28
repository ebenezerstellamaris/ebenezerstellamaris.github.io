# App da Igreja Batista Ebenézer Stella Maris

PWA da igreja, no ar em https://ebenezerstellamaris.github.io/ (GitHub Pages, publica sozinho a cada push na `main`).
Dono e administrador: Max. Responda sempre em português, de forma direta.

## Regras que não podem ser quebradas
- **Nunca** mexer em nada da MX Trader (repositório `mx360-plataforma`, GitHub da MX, contas da MX). Este repositório é só da igreja.
- Supabase da igreja: projeto `jrkeqwldnsaadhbyjidi`. **Não** usar o conector/MCP do Supabase da conta da MX. Usar só a CLI do Supabase com o token da conta da igreja (variável `SUPABASE_ACCESS_TOKEN`, nunca escrita em arquivo do repositório).
- Notificação (push) para **todos** os membros só com aprovação explícita do Max. Escalas e avisos individuais não precisam.
- Quando o Max pedir "me mostre antes de criar", mostrar o desenho/plano e esperar o ok.
- Quando ele disser "só me diga", responder sem alterar arquivo.
- Pontos da Caminhada **nunca diminuem**.
- **Sem ranking, pódio ou classificação para membros** (pedido da Dora): cada um vê só o próprio avanço. Ranking só para admin/pastor.
- Ser crítico e decisivo: apontar erro e recomendar um caminho, não uma lista de "ou isso ou aquilo".
- Textos/mensagens para enviar a alguém: entregar prontos para copiar.

## Como o app é feito
- Tudo em `index.html` (HTML + CSS + JS num arquivo só, roteador por hash no objeto `ROTAS`). `sw.js` guarda o cache.
- **A cada mudança no app, subir a versão do cache** em `sw.js`: `sed -i 's/ebenezer-vN/ebenezer-vN+1/' sw.js` e conferir `wc -c sw.js` (o tamanho não muda).
- Conferir o JS antes de enviar:
  `python3 -c "import re;s=open('index.html').read();b=max(re.findall(r'<script>(.*?)</script>',s,re.S),key=len);open('/tmp/a.js','w').write(b)" && node --check /tmp/a.js`
  (isso não pega reatribuição de `const`; cuidado).
- Modo demonstração para testar sem banco: trocar `SUPABASE_URL` por `""` numa cópia e servir com `python3 -m http.server`; entrar com `demoLogin(false)` (membro) ou `demoLogin(true)` (admin).
- Banco: arquivos em `supabase/*.sql` (rodar mais de uma vez sem quebrar). Função de push em `supabase/functions/push/index.ts`.
- Depois do push, acompanhar a publicação: `gh run list -L 1`.

## Níveis de acesso
- `ehMembro()` = membro liberado. `participa()` = membro, congregado ou visitante já liberado. Pendente fica de fora.
- No app, rotas liberadas para quem `participa()` estão em `DE_TODOS` (caminhada, rádio, eu vou, aniversários). Plano de leitura também.
- Chat (mensagens), carteira, ministérios e células: só membros.
- Ministérios: escala, roteiro e mural de cada ministério só para a equipe, líderes e admins (`minDaEquipe`).

## Pendências (dez/2026)
1. Aplicar no banco `supabase/pontos_divulgar.sql` (novos pontos da Caminhada pedidos pela Dora). Depois testar: `pontos_acao` funciona, ranking vazio para não-staff, gatilhos criados.
2. Aplicar `supabase/visitante_plano_aniversario.sql` (visitante na conversa do plano, aniversariantes e "Eu vou" visível).
3. Louvor › Histórico: o Glauber viu vazio. Corrigido no app (busca em páginas de 1000, v338) — confirmar com dados reais.
4. Rádio "Tocando agora" não aparece para o Max — aguardando print.
5. Notificação da Elaine — conferir `push_inscricoes` se continuar.
6. Fotos do versículo (`versiculo/foto-01..20.jpg`): nas de mar/areia vistas de cima ficou uma mancha onde estava o texto original; trocar se a Dora mandar as fotos sem texto.

7. "Explicar" (IA) removido do app (v368) e cron `ia-explicar-lote` desligado (28/12).
8. Bíblia: o pastor usa a NVT, liberada no api.bible em 28/12 e já no app (NVI saiu da chave; se voltar, é reserva). NVI no app desde v371: função `biblia` (api.bible, segredo NVI_API_KEY, Verify JWT desligado), só exibir, nunca guardar no aparelho; Bíblia Livre só como reserva sem internet; relatório FUMS obrigatório. Nada de NVI passando por IA. Áudio NVI liberado no api.bible (Biblica Global Audio Bundle), ainda não usado no app.
9. Supabase da igreja: login maxwell1492@gmail.com (NÃO é a conta da MX). Cached Egress estourou em dez/2026 (12,8 GB de 5 GB), carência até 19/01/2027; v370 tirou autoplay dos vídeos do Feed. Conferir o consumo no ciclo que começa em 29/12.

## Pessoas
- Dora: dá as ideias e pedidos do app (pontuação, visual do versículo, regras de visitante).
- Glauber: louvor. Elaine: líder da limpeza. Pastor pediu a Rede 3.16 como rádio principal.
