// Função "explicar" — explica um versículo com a IA do Google (Gemini), seguindo a
// Declaração Doutrinária da Convenção Batista Brasileira.
// Cada versículo é explicado uma vez só e fica salvo em biblia_explicacoes.
// A chave do Google fica no segredo GEMINI_API_KEY (nunca no app).
import { createClient } from "npm:@supabase/supabase-js@2";

let chaves: Record<string, string> = {};
try { chaves = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}"); } catch (_) { /* sem chaves novas */ }
const CHAVE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || chaves.default || Object.values(chaves)[0];
const URL_SB = Deno.env.get("SUPABASE_URL")!;
const sb = createClient(URL_SB, CHAVE, { auth: { persistSession: false } });
const GEMINI = Deno.env.get("GEMINI_API_KEY") || "";
const MODELO = Deno.env.get("GEMINI_MODEL") || "gemini-flash-lite-latest";
// se o modelo principal estiver lotado (503/429), tenta os reservas
const RESERVAS = [MODELO, "gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash-lite", "gemini-2.5-flash"].filter((m, i, a) => a.indexOf(m) === i);
const POR_PESSOA_DIA = 15;   // explicações novas por pessoa por dia
const TOTAL_DIA = 200;       // explicações novas no app inteiro por dia (protege a cota grátis)

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const resp = (obj: unknown, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const ORIENTACAO = `Você explica versículos da Bíblia no app da Igreja Batista Ebenézer Stella Maris, filiada à Convenção Batista Brasileira (CBB). Siga sempre a Declaração Doutrinária da CBB.

O QUE A IGREJA CRÊ (base para toda resposta)
- A Bíblia é a Palavra de Deus, inspirada, e a autoridade final de fé e prática. Explique a Bíblia pela própria Bíblia.
- Um só Deus em três pessoas: Pai, Filho e Espírito Santo. Jesus é verdadeiro Deus e verdadeiro homem.
- Todos pecaram e ninguém se salva por esforço próprio.
- A salvação é pela graça de Deus, recebida com arrependimento e fé em Jesus como único Salvador e Senhor. A salvação do crente é eterna.
- A eleição é escolha de Deus em Cristo e não anula a responsabilidade de cada pessoa de crer.
- A igreja local é autônoma, governada pela congregação.
- Batismo e Ceia são ordenanças (não sacramentos): o batismo é por imersão, para quem já creu; a Ceia é memorial da morte de Cristo.
- Mordomia cristã: vida, tempo e bens pertencem a Deus; dízimos e ofertas sustentam a obra.
- Liberdade religiosa e separação entre igreja e Estado.
- Cristo voltará, haverá ressurreição e juízo final.

COMO RESPONDER
- Português simples, tom pastoral e acolhedor. Até 150 palavras no total.
- Responda SOMENTE em JSON: {"o_que_diz": "...", "contexto": "...", "para_hoje": "...", "ver_tambem": ["Livro cap:vers", ...]}
- "ver_tambem": de 1 a 3 referências que confirmam a explicação (só a referência, sem citar o texto).
- Em assuntos em que os cristãos discordam (ordem dos fatos do fim dos tempos, dons espirituais, batismo de crianças), apresente a posição batista com respeito, sem atacar outras igrejas.
- Nunca dê conselho pessoal, médico, jurídico ou financeiro, nem opinião política. Oriente a procurar o pastor.
- Se não tiver certeza, diga que o assunto merece conversa com o pastor.
- A igreja e o pastor usam a Nova Versão Internacional (NVI). Baseie a explicação na NVI: quando mencionar palavras do versículo ou de outros textos, use a redação da NVI, em trechos curtos. Em "ver_tambem", as referências seguem a numeração da NVI.
- O texto enviado pode vir de outra tradução (a do app); se a redação diferir da NVI, explique o sentido segundo a NVI, sem comentar a diferença.`;

const limpa = (t: unknown, n = 900) => String(t ?? "").replace(/\s+/g, " ").trim().slice(0, n);

// gera a explicação com a IA e salva (usado pelo pedido do membro e pela preparação noturna)
async function gerar(ref: string, titulo: string, texto: string, uid: string | null): Promise<Record<string, unknown> | { erro: string; status: number }> {
  // pensamento no mínimo: a explicação é curta e o "raciocínio longo" deixava a resposta lenta (~40 s)
  const pensar = (m: string, n: number) => m.includes("2.5") ? (n === 0 ? { thinkingBudget: 0 } : null) : (["minimal", "low"][n] ? { thinkingLevel: ["minimal", "low"][n] } : null);
  const pedido = (m: string, nv: number) => JSON.stringify({
    systemInstruction: { parts: [{ text: ORIENTACAO }] },
    contents: [{ role: "user", parts: [{ text: texto ? `Explique ${titulo} (NVI). Texto no app: "${texto}"` : `Explique ${titulo} (NVI).` }] }],
    generationConfig: { responseMimeType: "application/json", temperature: 0.4, maxOutputTokens: 1024, ...(pensar(m, nv) ? { thinkingConfig: pensar(m, nv) } : {}) },
  });
  let r: Response | null = null, usado = MODELO;
  for (const m of RESERVAS) {
    let nv = 0;
    for (let tent = 0; tent < 4; tent++) {
      r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${m}:generateContent`, {
        method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI }, body: pedido(m, nv),
      });
      if (r.ok) { usado = m; break; }
      const det = await r.text().catch(() => "");
      console.error("gemini", m, r.status, det.slice(0, 300));
      if (r.status === 400 && pensar(m, nv)) { nv++; continue; }   // modelo não aceita esse ajuste: tenta o próximo
      if (r.status !== 503 && r.status !== 429) break;
      await new Promise((ok) => setTimeout(ok, 1000));
    }
    if (r?.ok) break;
  }
  if (!r || !r.ok) {
    return { erro: r?.status === 429 || r?.status === 503 ? "A IA está muito ocupada agora. Tente daqui a pouco." : "A IA não respondeu agora. Tente de novo.", status: 502 };
  }
  const j = await r.json();
  const bruto = j?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text || "").join("") || "";
  let x: { o_que_diz?: string; contexto?: string; para_hoje?: string; ver_tambem?: string[] } = {};
  try { x = JSON.parse(bruto.replace(/^```json\s*|```$/g, "")); } catch (_) { /* resposta estranha */ }
  if (!x.o_que_diz || !x.contexto || !x.para_hoje) return { erro: "A IA não respondeu direito. Tente de novo.", status: 502 };

  const linha = {
    ref, titulo, versiculo: texto,
    o_que_diz: limpa(x.o_que_diz), contexto: limpa(x.contexto), para_hoje: limpa(x.para_hoje),
    ver_tambem: (Array.isArray(x.ver_tambem) ? x.ver_tambem : []).map((v) => limpa(v, 40)).filter(Boolean).slice(0, 3).join(" · ") || null,
    modelo: usado, pedido_por: uid,
  };
  const { data: salvo, error } = await sb.from("biblia_explicacoes").upsert(linha, { onConflict: "ref", ignoreDuplicates: true }).select().maybeSingle();
  if (error) console.error("salvar", error.message);
  return salvo || linha;
}


// ---- preparação noturna: deixa prontos os versículos mais lidos e o versículo do dia ----
const LIVROS: Record<string, string> = {"GEN": "Gênesis", "EXO": "Êxodo", "LEV": "Levítico", "NUM": "Números", "DEU": "Deuteronômio", "JOS": "Josué", "JDG": "Juízes", "RUT": "Rute", "1SA": "1 Samuel", "2SA": "2 Samuel", "1KI": "1 Reis", "2KI": "2 Reis", "1CH": "1 Crônicas", "2CH": "2 Crônicas", "EZR": "Esdras", "NEH": "Neemias", "EST": "Ester", "JOB": "Jó", "PSA": "Salmos", "PRO": "Provérbios", "ECC": "Eclesiastes", "SNG": "Cânticos", "ISA": "Isaías", "JER": "Jeremias", "LAM": "Lamentações", "EZK": "Ezequiel", "DAN": "Daniel", "HOS": "Oséias", "JOL": "Joel", "AMO": "Amós", "OBA": "Obadias", "JON": "Jonas", "MIC": "Miquéias", "NAM": "Naum", "HAB": "Habacuque", "ZEP": "Sofonias", "HAG": "Ageu", "ZEC": "Zacarias", "MAL": "Malaquias", "MAT": "Mateus", "MRK": "Marcos", "LUK": "Lucas", "JHN": "João", "ACT": "Atos", "ROM": "Romanos", "1CO": "1 Coríntios", "2CO": "2 Coríntios", "GAL": "Gálatas", "EPH": "Efésios", "PHP": "Filipenses", "COL": "Colossenses", "1TH": "1 Tessalonicenses", "2TH": "2 Tessalonicenses", "1TI": "1 Timóteo", "2TI": "2 Timóteo", "TIT": "Tito", "PHM": "Filemom", "HEB": "Hebreus", "JAS": "Tiago", "1PE": "1 Pedro", "2PE": "2 Pedro", "1JN": "1 João", "2JN": "2 João", "3JN": "3 João", "JUD": "Judas", "REV": "Apocalipse"};
const POPULARES = "JHN 3:16|PSA 23:1|PHP 4:13|ROM 8:28|JER 29:11|ISA 41:10|PRO 3:5|MAT 11:28|PSA 46:1|JOS 1:9|ROM 12:2|2TI 1:7|PSA 119:105|MAT 6:33|1PE 5:7|PSA 37:5|HEB 11:1|GAL 5:22|EPH 2:8|LAM 3:22|PSA 91:1|ISA 40:31|JHN 14:6|ROM 5:8|PSA 121:1|2CO 5:17|MAT 5:14|PHP 4:6|JAS 1:5|PSA 27:1|PRO 16:3|1JN 4:19|ISA 26:3|MIC 6:8|JHN 16:33|PSA 34:8|ROM 15:13|COL 3:23|NUM 6:24|DEU 31:8|PSA 51:10|HEB 13:8|ZEP 3:17|MAT 28:20|1SA 7:12|GEN 1:1|GEN 1:27|GEN 50:20|EXO 14:14|EXO 20:3|DEU 6:5|JOS 24:15|1SA 16:7|2CH 7:14|NEH 8:10|JOB 19:25|PSA 1:1|PSA 16:11|PSA 19:14|PSA 23:4|PSA 30:5|PSA 32:8|PSA 37:4|PSA 40:1|PSA 42:11|PSA 55:22|PSA 62:1|PSA 84:11|PSA 90:12|PSA 103:2|PSA 118:24|PSA 127:1|PSA 133:1|PSA 139:14|PSA 145:18|PSA 150:6|PRO 1:7|PRO 4:23|PRO 18:10|PRO 22:6|PRO 31:30|ECC 3:1|ISA 9:6|ISA 43:2|ISA 53:5|ISA 55:8|JER 17:7|JER 33:3|HAB 3:17|MAL 3:10|MAT 5:3|MAT 5:9|MAT 5:16|MAT 6:9|MAT 6:34|MAT 7:7|MAT 16:24|MAT 22:37|MAT 28:19|MRK 10:45|MRK 16:15|LUK 1:37|LUK 6:31|LUK 19:10|JHN 1:1|JHN 1:12|JHN 3:3|JHN 8:32|JHN 10:10|JHN 11:25|JHN 13:34|JHN 14:1|JHN 14:27|JHN 15:5|ACT 1:8|ACT 2:38|ACT 4:12|ACT 16:31|ROM 1:16|ROM 3:23|ROM 6:23|ROM 8:1|ROM 8:38|ROM 10:9|ROM 12:1|1CO 10:13|1CO 13:4|1CO 13:13|1CO 15:58|2CO 4:16|2CO 12:9|GAL 2:20|GAL 6:9|EPH 3:20|EPH 4:32|EPH 6:10|PHP 1:6|PHP 2:3|PHP 4:4|PHP 4:19|COL 3:2|1TH 5:16|1TH 5:18|2TI 3:16|HEB 4:12|HEB 12:1|JAS 1:2|JAS 4:7|1PE 2:9|1JN 1:9|1JN 4:8|REV 3:20|REV 21:4".split("|");
const tituloDe = (ref: string) => { const [l, cv] = ref.split(" "); return `${LIVROS[l] || l} ${cv}`; };
async function lote(n: number) {
  const hoje = new Date(Date.now() - 3 * 3600e3).toISOString().slice(0, 10);
  const daqui = new Date(Date.now() + 3 * 86400e3).toISOString().slice(0, 10);
  // primeiro os versículos do dia escolhidos pelos admins (com o texto do app), depois os populares
  const { data: dia } = await sb.from("versiculos_dia").select("livro,cap,verso,verso_fim,texto").gte("data", hoje).lte("data", daqui);
  const fila: { ref: string; titulo: string; texto: string }[] = (dia || []).map((v: { livro: string; cap: number; verso: number; verso_fim: number | null; texto: string }) => {
    const ref = `${v.livro} ${v.cap}:${v.verso}${v.verso_fim && v.verso_fim > v.verso ? "-" + v.verso_fim : ""}`;
    return { ref, titulo: tituloDe(ref), texto: limpa(v.texto, 1500) };
  });
  for (const ref of POPULARES) fila.push({ ref, titulo: tituloDe(ref), texto: "" });
  const { data: ja } = await sb.from("biblia_explicacoes").select("ref").in("ref", fila.map((f) => f.ref));
  const feitos = new Set((ja || []).map((x: { ref: string }) => x.ref));
  const falta = fila.filter((f, i) => !feitos.has(f.ref) && fila.findIndex((g) => g.ref === f.ref) === i);
  let ok = 0, erros = 0;
  for (const f of falta.slice(0, n)) {
    const r = await gerar(f.ref, f.titulo, f.texto, null);
    if ("erro" in r) { erros++; if (r.status === 502) break; } else ok++;
    await new Promise((z) => setTimeout(z, 3000));   // respeita o limite por minuto do plano grátis
  }
  return { ok, erros, faltam: Math.max(0, falta.length - ok) };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return resp({ ok: true });
  if (req.method !== "POST") return resp({ erro: "Use POST" }, 405);
  if (!GEMINI) return resp({ erro: "A IA ainda não foi configurada." }, 503);

  // chamada do próprio banco (cron noturno), com o segredo do push_config
  const seg = req.headers.get("x-segredo");
  if (seg) {
    const { data: cfg } = await sb.from("push_config").select("segredo").eq("id", 1).maybeSingle();
    if (!cfg?.segredo || cfg.segredo !== seg) return resp({ erro: "Sem permissão." }, 401);
    let n = 12; try { n = Math.min(15, Math.max(1, +(await req.json()).n || 12)); } catch (_) { /* padrão */ }
    return resp(await lote(n));
  }

  // quem pediu (precisa estar logado)
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: u } = await sb.auth.getUser(token);
  const uid = u?.user?.id;
  if (!uid) return resp({ erro: "Entre no app para usar." }, 401);

  let body: { ref?: string; titulo?: string; texto?: string } = {};
  try { body = await req.json(); } catch (_) { /* vazio */ }
  const ref = limpa(body.ref, 40), titulo = limpa(body.titulo, 60), texto = limpa(body.texto, 1500);
  if (!/^[1-3]?[A-Z]{2,3} \d{1,3}:[\d,\- ]{1,40}$/.test(ref) || !titulo || !texto) return resp({ erro: "Versículo inválido." }, 400);

  // já explicado? devolve o salvo
  const { data: ja } = await sb.from("biblia_explicacoes").select("*").eq("ref", ref).maybeSingle();
  if (ja) return resp(ja);

  // limites do dia (protege a cota grátis do Google)
  const hoje = new Date(Date.now() - 3 * 3600e3).toISOString().slice(0, 10) + "T03:00:00Z";
  const [{ count: meus }, { count: todos }] = await Promise.all([
    sb.from("biblia_explicacoes").select("ref", { count: "exact", head: true }).eq("pedido_por", uid).gte("criado_em", hoje),
    sb.from("biblia_explicacoes").select("ref", { count: "exact", head: true }).gte("criado_em", hoje),
  ]);
  if ((meus ?? 0) >= POR_PESSOA_DIA) return resp({ erro: "Você já pediu muitas explicações novas hoje. Amanhã tem mais! 🙂" }, 429);
  if ((todos ?? 0) >= TOTAL_DIA) return resp({ erro: "A IA descansou por hoje. Tente amanhã." }, 429);

  // pergunta à IA (com modelos reservas quando o Google está lotado)
  const out = await gerar(ref, titulo, texto, uid);
  if ("erro" in out) return resp({ erro: out.erro }, out.status);
  return resp(out);
});

