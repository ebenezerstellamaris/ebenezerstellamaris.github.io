// Função "biblia" — busca um capítulo da NVI (ou NVT) no api.bible, com licença Express.
// A chave fica no segredo NVI_API_KEY (nunca no app).
// Regras da licença: só exibir para leitura. Nada de guardar o texto, baixar ou passar por IA.
const CHAVE = Deno.env.get("NVI_API_KEY") || "";
const BASES = ["https://rest.api.bible/v1", "https://api.scripture.api.bible/v1"];

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const resp = (obj: unknown, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { ...CORS, "Content-Type": "application/json" } });

let base = "";
let biblias: { id: string; abbreviation?: string; abbreviationLocal?: string; name?: string; nameLocal?: string }[] | null = null;

async function api(caminho: string) {
  const lista = base ? [base] : BASES;
  let ultimo = "";
  for (const b of lista) {
    try {
      const r = await fetch(b + caminho, { headers: { "api-key": CHAVE } });
      if (r.ok) { base = b; return await r.json(); }
      ultimo = `${r.status} ${(await r.text()).slice(0, 200)}`;
      if (r.status === 401 || r.status === 403 || r.status === 404) { if (base) break; }
    } catch (e) { ultimo = String(e); }
  }
  throw new Error(ultimo || "api.bible sem resposta");
}

let listaEm = 0;
async function idDa(versao: string, nova = false) {
  if (!biblias || nova || Date.now() - listaEm > 10 * 60 * 1000) { biblias = (await api("/bibles")).data || []; listaEm = Date.now(); }
  const v = versao.toUpperCase();
  const nome = v === "NVT" ? /transformadora/i : /internacional/i;
  // só português (a lista completa tem a NVI em espanhol com a mesma sigla)
  const pt = biblias!.filter((b: any) => /^por/i.test(b.language?.id || "") || /portugu/i.test(b.language?.name || ""));
  const achou = pt.find(b => [b.abbreviation, b.abbreviationLocal].some(a => (a || "").toUpperCase().startsWith(v)))
    || pt.find(b => nome.test(b.nameLocal || "") || nome.test(b.name || ""));
  if (!achou && !nova) return idDa(versao, true);   // versão liberada há pouco: busca a lista de novo
  return achou?.id || "";
}

// "[1] No princípio... [2] Era a terra..." -> [[1,"No princípio..."],[2,"Era a terra..."]]
function versos(txt: string) {
  const out: [number, string][] = [];
  const partes = txt.split(/\[(\d+)\]/);
  for (let i = 1; i < partes.length; i += 2) {
    const t = (partes[i + 1] || "").replace(/\s+/g, " ").trim();
    if (t) out.push([+partes[i], t]);
  }
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (!CHAVE) return resp({ erro: "Falta o segredo NVI_API_KEY no Supabase." }, 500);
  try {
    const { versao = "NVI", livro = "", cap = 0, listar = false } = await req.json().catch(() => ({}));
    if (listar) {   // só para conferir quais Bíblias a chave liberou
      biblias = (await api("/bibles")).data || []; listaEm = Date.now();
      const pt = biblias!.filter((b: any) => /^por|^pt/i.test(b.language?.id || "") || /portugu/i.test(b.language?.name || "") || /transformadora|internacional/i.test(b.nameLocal || b.name || ""));
      return resp({ base, total: biblias!.length, biblias: pt.map((b: any) => ({ id: b.id, sigla: b.abbreviationLocal || b.abbreviation, nome: b.nameLocal || b.name, idioma: b.language?.id })) });
    }
    if (!/^[1-3A-Z]{3}$/.test(livro) || !(cap > 0 && cap <= 150)) return resp({ erro: "livro/capítulo inválido" }, 400);
    const id = await idDa(String(versao));
    if (!id) return resp({ erro: `A ${versao} não está liberada nesta chave do api.bible.` }, 404);
    const q = "content-type=text&include-notes=false&include-titles=false&include-chapter-numbers=false&include-verse-numbers=true&include-verse-spans=false";
    const r = await api(`/bibles/${id}/chapters/${livro}.${cap}?${q}`);
    const d = r.data || {};
    return resp({ versao, versos: versos(d.content || ""), copyright: d.copyright || "", fums: r.meta?.fumsToken || r.meta?.fumsId || "" });
  } catch (e) {
    return resp({ erro: String((e as Error).message || e).slice(0, 300) }, 502);
  }
});
