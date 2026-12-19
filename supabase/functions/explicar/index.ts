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
const MODELO = Deno.env.get("GEMINI_MODEL") || "gemini-flash-latest";
// se o modelo principal estiver lotado (503/429), tenta os reservas
const RESERVAS = [MODELO, "gemini-flash-lite-latest", "gemini-2.5-flash", "gemini-2.5-flash-lite"].filter((m, i, a) => a.indexOf(m) === i);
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return resp({ ok: true });
  if (req.method !== "POST") return resp({ erro: "Use POST" }, 405);
  if (!GEMINI) return resp({ erro: "A IA ainda não foi configurada." }, 503);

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
  // pensamento no mínimo: a explicação é curta e o "raciocínio longo" deixava a resposta lenta (~40 s)
  const pensar = (m: string) => m.includes("2.5") ? { thinkingBudget: 0 } : { thinkingLevel: "minimal" };
  const pedido = (m: string, comPensar: boolean) => JSON.stringify({
    systemInstruction: { parts: [{ text: ORIENTACAO }] },
    contents: [{ role: "user", parts: [{ text: `Explique ${titulo} (NVI). Texto no app: "${texto}"` }] }],
    generationConfig: { responseMimeType: "application/json", temperature: 0.4, maxOutputTokens: 1024, ...(comPensar ? { thinkingConfig: pensar(m) } : {}) },
  });
  let r: Response | null = null, usado = MODELO;
  for (const m of RESERVAS) {
    let comPensar = true;
    for (let tent = 0; tent < 3; tent++) {
      r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${m}:generateContent`, {
        method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI }, body: pedido(m, comPensar),
      });
      if (r.ok) { usado = m; break; }
      const det = await r.text().catch(() => "");
      console.error("gemini", m, r.status, det.slice(0, 300));
      if (r.status === 400 && comPensar) { comPensar = false; continue; }   // modelo não aceita esse ajuste: tenta sem
      if (r.status !== 503 && r.status !== 429) break;
      await new Promise((ok) => setTimeout(ok, 1000));
    }
    if (r?.ok) break;
  }
  if (!r || !r.ok) {
    return resp({ erro: r?.status === 429 || r?.status === 503 ? "A IA está muito ocupada agora. Tente daqui a pouco." : "A IA não respondeu agora. Tente de novo." }, 502);
  }
  const j = await r.json();
  const bruto = j?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text || "").join("") || "";
  let x: { o_que_diz?: string; contexto?: string; para_hoje?: string; ver_tambem?: string[] } = {};
  try { x = JSON.parse(bruto.replace(/^```json\s*|```$/g, "")); } catch (_) { /* resposta estranha */ }
  if (!x.o_que_diz || !x.contexto || !x.para_hoje) return resp({ erro: "A IA não respondeu direito. Tente de novo." }, 502);

  const linha = {
    ref, titulo, versiculo: texto,
    o_que_diz: limpa(x.o_que_diz), contexto: limpa(x.contexto), para_hoje: limpa(x.para_hoje),
    ver_tambem: (Array.isArray(x.ver_tambem) ? x.ver_tambem : []).map((v) => limpa(v, 40)).filter(Boolean).slice(0, 3).join(" · ") || null,
    modelo: usado, pedido_por: uid,
  };
  const { data: salvo, error } = await sb.from("biblia_explicacoes").upsert(linha, { onConflict: "ref", ignoreDuplicates: true }).select().maybeSingle();
  if (error) console.error("salvar", error.message);
  return resp(salvo || linha);
});
