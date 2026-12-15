// Função "push" — envia notificações para os celulares dos irmãos.
// Chamada pelo próprio banco (gatilhos em mensagens, escalas, avisos e pelo cron dos aniversários).
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

let chaves: Record<string, string> = {};
try { chaves = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}"); } catch (_) { /* sem chaves novas */ }
const CHAVE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || chaves.default || Object.values(chaves)[0];
const sb = createClient(Deno.env.get("SUPABASE_URL")!, CHAVE, {
  auth: { persistSession: false },
});
const APP = "https://ebenezerstellamaris.github.io/";
const DIAS = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"];
const primeiro = (n?: string | null) => String(n || "").trim().split(/\s+/)[0] || "Um irmão";
const corta = (t: string, n = 140) => (t.length > n ? t.slice(0, n - 1) + "…" : t);
// @[Nome](uuid) → @Nome  e a lista de quem foi marcado
const semMarcas = (t: string) => String(t || "").replace(/@\[([^\]]{1,60})\]\([0-9a-f-]{36}\)/g, "@$1");
const marcados = (t: string) => [...new Set([...String(t || "").matchAll(/@\[[^\]]{1,60}\]\(([0-9a-f-]{36})\)/g)].map((m) => m[1]))];

type Aviso = { title: string; body: string; url: string; tag: string };
const VDD: [string, number, number, string][] = [["JHN",3,16,"João 3:16"],["PSA",23,1,"Salmos 23:1"],["PHP",4,13,"Filipenses 4:13"],["ISA",41,10,"Isaías 41:10"],["ROM",8,28,"Romanos 8:28"],["JER",29,11,"Jeremias 29:11"],["PRO",3,5,"Provérbios 3:5"],["MAT",11,28,"Mateus 11:28"],["PSA",46,1,"Salmos 46:1"],["JOS",1,9,"Josué 1:9"],["1SA",7,12,"1 Samuel 7:12"],["ROM",12,2,"Romanos 12:2"],["2TI",1,7,"2 Timóteo 1:7"],["PSA",119,105,"Salmos 119:105"],["MAT",6,33,"Mateus 6:33"],["1PE",5,7,"1 Pedro 5:7"],["PSA",37,5,"Salmos 37:5"],["HEB",11,1,"Hebreus 11:1"],["GAL",5,22,"Gálatas 5:22"],["EPH",2,8,"Efésios 2:8"],["LAM",3,22,"Lamentações 3:22"],["PSA",91,1,"Salmos 91:1"],["ISA",40,31,"Isaías 40:31"],["JHN",14,6,"João 14:6"],["ROM",5,8,"Romanos 5:8"],["PSA",121,1,"Salmos 121:1"],["2CO",5,17,"2 Coríntios 5:17"],["MAT",5,14,"Mateus 5:14"],["PHP",4,6,"Filipenses 4:6"],["JAS",1,5,"Tiago 1:5"],["PSA",27,1,"Salmos 27:1"],["PRO",16,3,"Provérbios 16:3"],["1JN",4,19,"1 João 4:19"],["ISA",26,3,"Isaías 26:3"],["MIC",6,8,"Miquéias 6:8"],["JHN",16,33,"João 16:33"],["PSA",34,8,"Salmos 34:8"],["ROM",15,13,"Romanos 15:13"],["COL",3,23,"Colossenses 3:23"],["NUM",6,24,"Números 6:24"],["DEU",31,8,"Deuteronômio 31:8"],["PSA",51,10,"Salmos 51:10"],["HEB",13,8,"Hebreus 13:8"],["ZEP",3,17,"Sofonias 3:17"],["MAT",28,20,"Mateus 28:20"]];
const MESES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"];

// lê todas as linhas (o banco devolve no máximo 1000 por vez)
// deno-lint-ignore no-explicit-any
async function todas(fazer: () => any): Promise<any[]> {
  const out: unknown[] = [];
  for (let de = 0; ; de += 1000) {
    const { data, error } = await fazer().range(de, de + 999);
    if (error || !data?.length) break;
    out.push(...data);
    if (data.length < 1000) break;
  }
  return out;
}
// roda em paralelo, poucos por vez (não estoura o tempo nem o limite de conexões)
async function paralelo<T>(itens: T[], fn: (x: T) => Promise<unknown>, n = 15) {
  for (let i = 0; i < itens.length; i += n) await Promise.all(itens.slice(i, i + n).map((x) => fn(x).catch(() => null)));
}
// busca em pedaços para listas grandes de ids
// deno-lint-ignore no-explicit-any
async function emPedacos(ids: string[], fazer: (pedaco: string[]) => any): Promise<any[]> {
  const out: unknown[] = [];
  for (let i = 0; i < ids.length; i += 150) { const { data } = await fazer(ids.slice(i, i + 150)); out.push(...(data || [])); }
  return out;
}
const nomesDe = async (ids: string[]) =>
  Object.fromEntries((await emPedacos(ids, (p) => sb.from("perfis").select("id,nome").in("id", p))).map((x: { id: string; nome: string }) => [x.id, x.nome]));

// só membros aprovados (e administradores) recebem as novidades da igreja
async function membros(): Promise<string[]> {
  const [a, ad] = await Promise.all([
    todas(() => sb.from("acessos").select("user_id").eq("status", "membro").order("user_id")),
    todas(() => sb.from("admins").select("user_id").order("user_id")),
  ]);
  return [...new Set([...a, ...ad].map((x: { user_id: string }) => x.user_id))];
}
// EBD e louvor: membros e congregados
async function membrosECongregados(): Promise<string[]> {
  const [ms, cg] = await Promise.all([membros(), todas(() => sb.from("acessos").select("user_id").eq("status", "congregado").order("user_id"))]);
  return [...new Set([...ms, ...cg.map((x: { user_id: string }) => x.user_id)])];
}
// versículo, cultos e resumo: todo mundo que tem conta no app (membro, congregado, visitante)
async function todosCadastrados(): Promise<string[]> {
  return (await todas(() => sb.from("perfis").select("id").order("id"))).map((x: { id: string }) => x.id);
}
// o que falta no cadastro (a descrição e o Instagram são opcionais)
function faltaNoCadastro(p: Record<string, unknown>): boolean {
  const t = (k: string) => String(p[k] ?? "").trim();
  return !p.foto_url || !p.data_nascimento || !p.vinculo || !p.estado_civil || t("telefone").replace(/\D/g, "").length < 10 ||
    !t("profissao") || !t("empresa") || !t("bairro") || !t("cidade");
}

const ULTIMOS_ERROS: string[] = [];
type Sub = { id: number; user_id: string; endpoint: string; p256dh: string; auth: string };
async function enviar(alvos: string[] | null, msg: Aviso, excluir: string[] = []) {
  const COLS = "id,user_id,endpoint,p256dh,auth";
  const subs: Sub[] = alvos
    ? (alvos.length ? await emPedacos(alvos, (p) => sb.from("push_inscricoes").select(COLS).in("user_id", p)) : [])
    : await todas(() => sb.from("push_inscricoes").select(COLS).order("id"));
  const fora = new Set(excluir);
  const OFICIAL = /^https:\/\/(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)?push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)\//;
  const lista = subs.filter((s) => !fora.has(s.user_id) && OFICIAL.test(s.endpoint));
  const entregues = new Set<string>();
  await paralelo(lista, async (s) => {
    try {
      await webpush.sendNotification(
        { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        JSON.stringify({ ...msg, url: APP + msg.url }),
        { TTL: 60 * 60 * 24, urgency: "high", timeout: 10000 },
      );
      entregues.add(s.user_id);
    } catch (e) {
      const st = (e as { statusCode?: number }).statusCode;
      const corpo = String((e as { body?: string }).body || (e as Error).message || "").slice(0, 200);
      console.error("push falhou", st, s.endpoint.slice(0, 40), corpo);
      ULTIMOS_ERROS.push(`${st} ${s.endpoint.slice(8, 30)} ${corpo}`);
      if (ULTIMOS_ERROS.length > 50) ULTIMOS_ERROS.splice(0, ULTIMOS_ERROS.length - 50);
      if (st === 404 || st === 410) await sb.from("push_inscricoes").delete().eq("id", s.id); // celular desinstalou/desativou
    }
  }, 25);
  return entregues;
}

Deno.serve(async (req) => {
  const { data: cfg } = await sb.from("push_config").select("*").eq("id", 1).single();
  if (!cfg || !cfg.vapid_privada || req.headers.get("x-segredo") !== cfg.segredo) {
    return new Response("negado", { status: 401 });
  }
  webpush.setVapidDetails("mailto:contato@ebenezer.app", cfg.vapid_publica, cfg.vapid_privada);
  const corpo = await req.json();
  let tipo: string = corpo.tipo; const { id, ref } = corpo;
  // 6h35: se o versículo das 6h30 não terminou de sair, manda de novo
  if (tipo === "versiculo_garantia") {
    const hojeSP = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date());
    const { data: ja } = await sb.from("push_envios").select("data").eq("tipo", "versiculo").eq("data", hojeSP).maybeSingle();
    if (ja) return new Response("ja_enviado");
    tipo = "versiculo";
  }

  if (tipo === "limpar_stories") {
    // stories com mais de 2 dias: apaga o arquivo do armazenamento e depois o registro
    const { data: xs } = await sb.rpc("stories_para_limpar");
    const lista = (xs || []) as { id: number; autor_id: string; midia_url: string }[];
    const base = "/storage/v1/object/public/feed/";
    // só apaga arquivo que está na pasta do próprio autor do story
    const caminhos = lista.map((x) => { const u = String(x.midia_url || "").split("#")[0]; const i = u.indexOf(base); if (i < 0) return null;
        let c = ""; try { c = decodeURIComponent(u.slice(i + base.length)); } catch { return null; } return x.autor_id && c.startsWith(x.autor_id + "/") && !c.includes("..") ? c : null; })
      .filter((c): c is string => !!c);
    for (let i = 0; i < caminhos.length; i += 100) await sb.storage.from("feed").remove(caminhos.slice(i, i + 100));
    if (lista.length) await sb.from("stories").delete().in("id", lista.map((x) => x.id));
    return new Response(JSON.stringify({ apagados: lista.length }), { headers: { "content-type": "application/json" } });
  }
  if (tipo === "diagnostico" || tipo === "vigia") {
    // confere se a função consegue ler tudo o que as notificações usam (não envia nada para os membros)
    const TABELAS = ["acessos", "admins", "aprovadores", "avisos", "comentarios", "cultos", "cultos_excecoes", "curtidas", "disponibilidade",
      "ebd_aulas", "ebd_comentarios", "escala_prazos", "escalas", "eventos", "grupo_membros", "grupo_mensagens", "grupos", "mensagens",
      "mensagens_culto", "ministerio_lideres", "ministerio_membros", "ministerios", "musicas", "perfis", "planos_leitura", "posts",
      "push_envios", "push_inscricoes", "stories", "versiculo_leituras", "versiculos_dia"];
    const falhas: string[] = [];
    await Promise.all(TABELAS.map(async (t) => { const { error } = await sb.from(t).select("*", { head: true, count: "exact" }).limit(1); if (error) falhas.push(`${t}: ${error.message}`); }));
    for (const f of ["plano_lembrete_alvos", "sequencias_em_risco", "stories_para_limpar"]) { const { error } = await sb.rpc(f); if (error && !/argument|parameter/i.test(error.message)) falhas.push(`${f}(): ${error.message}`); }
    const ms = await membros(); if (!ms.length) falhas.push("nenhum membro encontrado (membros() vazio)");
    const { count: subs } = await sb.from("push_inscricoes").select("id", { head: true, count: "exact" });
    if (!subs) falhas.push("nenhum aparelho inscrito");
    if (tipo === "vigia" && falhas.length) {
      const ads = ((await sb.from("admins").select("user_id")).data || []).map((a) => a.user_id as string);
      await enviar(ads, { title: "⚠️ Notificações do app com problema", body: corta(falhas.join(" · "), 180), url: "#inicio", tag: "vigia" });
    }
    return new Response(JSON.stringify({ ok: !falhas.length, membros: ms.length, aparelhos: subs, falhas }), { headers: { "content-type": "application/json" } });
  }
  if (tipo === "teste") {
    // teste de diagnóstico: manda só para uma pessoa e devolve o resultado
    ULTIMOS_ERROS.length = 0;
    const ok = await enviar([ref], { title: "🔔 Teste do app Ebenézer", body: "Se você está vendo isto, as notificações estão chegando!", url: "#inicio", tag: "teste" });
    return new Response(JSON.stringify({ entregues: ok.size, erros: ULTIMOS_ERROS }), { headers: { "content-type": "application/json" } });
  }
  if (tipo === "mensagens") {
    const { data: m } = await sb.from("mensagens").select("id,de,para,texto").eq("id", id).single();
    if (!m) return new Response("ok");
    const { data: p } = await sb.from("perfis").select("nome").eq("id", m.de).single();
    const convite = /ler comigo o plano/.test(m.texto || "");
    const ok = await enviar([m.para], {
      title: convite ? `📖 ${primeiro(p?.nome)} te convidou para uma leitura bíblica` : (p?.nome || "Nova mensagem"),
      body: convite ? corta((m.texto.match(/o plano "([^"]+)"/)?.[1] || "Plano de leitura") + " — toque para ver o convite.") : corta(m.texto.replace(/\n?\[\[st:\d+\]\]/g, "")),
      url: "#mensagens/" + m.de,
      tag: "msg-" + m.de,
    });
    if (ok.size) await sb.from("mensagens").update({ entregue_em: new Date().toISOString() }).eq("id", m.id).is("entregue_em", null);
  } else if (tipo === "grupo_mensagens") {
    const { data: m } = await sb.from("grupo_mensagens").select("id,grupo_id,de,texto").eq("id", id).single();
    if (!m) return new Response("ok");
    const [{ data: g }, { data: ms }, { data: p }] = await Promise.all([
      sb.from("grupos").select("nome").eq("id", m.grupo_id).single(),
      sb.from("grupo_membros").select("user_id").eq("grupo_id", m.grupo_id),
      sb.from("perfis").select("nome").eq("id", m.de).single(),
    ]);
    const aprovados = new Set(await membros());
    const alvos = (ms || []).map((x) => x.user_id).filter((u) => u !== m.de && aprovados.has(u));
    if (alvos.length) {
      await enviar(alvos, {
        title: "👥 " + (g?.nome || "Grupo"),
        body: corta(primeiro(p?.nome) + ": " + m.texto),
        url: "#grupo/" + m.grupo_id,
        tag: "grupo-" + m.grupo_id,
      });
    }
  } else if (tipo === "escalas") {
    const { data: e } = await sb.from("escalas").select("data,horario,funcao,ministerio_id,membro_id").eq("id", id).single();
    if (!e) return new Response("ok");
    const [{ data: mm }, { data: mi }] = await Promise.all([
      sb.from("ministerio_membros").select("user_id").eq("id", e.membro_id).single(),
      sb.from("ministerios").select("nome").eq("id", e.ministerio_id).single(),
    ]);
    if (mm?.user_id) {
      const d = new Date(e.data + "T12:00:00");
      const quando = `${DIAS[d.getDay()]}, ${e.data.slice(8, 10)}/${e.data.slice(5, 7)}${e.horario ? (e.horario.slice(0, 5) === "00:01" ? " (ensaio)" : e.horario.slice(0, 5) < "13:00" ? " (manhã)" : " (noite)") : ""}`;
      await enviar([mm.user_id], {
        title: "Você foi escalado 🙌",
        body: `${mi?.nome || "Ministério"}${e.funcao ? " · " + e.funcao : ""} — ${quando}. Toque para confirmar.`,
        url: "#agenda",
        tag: "escala-" + e.ministerio_id,
      });
    }
  } else if (tipo === "avisos") {
    const { data: a } = await sb.from("avisos").select("titulo,texto,data_evento,hora_evento").eq("id", id).single();
    if (a) {
      const quando = [a.data_evento ? `📅 ${DIAS[new Date(a.data_evento + "T12:00:00").getDay()]}, ${a.data_evento.slice(8, 10)}/${a.data_evento.slice(5, 7)}` : "", a.hora_evento ? `🕖 ${a.hora_evento.slice(0, 5).replace(":00", "h").replace(":", "h")}` : ""].filter(Boolean).join(" · ");
      await enviar(null, { title: "📢 " + a.titulo, body: corta([quando, a.texto || (quando ? "" : "Novo aviso da igreja")].filter(Boolean).join(" — ")), url: "#avisos/" + id, tag: "aviso" });
    }
  } else if (tipo === "eventos") {
    // novo evento na agenda: todos os membros (evento só da administração → só admins)
    const { data: e } = await sb.from("eventos").select("titulo,descricao,data,horario,local,visibilidade").eq("id", id).single();
    if (e) {
      const hr = (x: string | null) => x ? String(x).slice(0, 5).replace(":00", "h").replace(":", "h") : "";
      const dt = new Date(e.data + "T12:00:00");
      const quando = [`${DIAS[dt.getDay()]}, ${e.data.slice(8, 10)}/${e.data.slice(5, 7)}`, hr(e.horario), e.local || ""].filter(Boolean).join(" · ");
      const alvo = e.visibilidade === "admin" ? ((await sb.from("admins").select("user_id")).data || []).map((a) => a.user_id as string) : null;
      await enviar(alvo, { title: `🗓️ Novo evento: ${corta(e.titulo, 60)}`, body: corta([quando, e.descricao].filter(Boolean).join(" — ")), url: "#agenda", tag: "evento-" + id });
    }
  } else if (tipo === "cultos" || tipo === "cultos_mudou") {
    // culto novo ou com dia/horário alterado: avisa a igreja toda
    const { data: c } = await sb.from("cultos").select("nome,dia_semana,horario").eq("id", id).single();
    if (c) {
      const hr = String(c.horario || "").slice(0, 5).replace(":00", "h").replace(":", "h");
      await enviar(null, {
        title: tipo === "cultos" ? `⛪ Novo culto: ${corta(c.nome, 60)}` : `⛪ Mudança no culto: ${corta(c.nome, 60)}`,
        body: `Agora ${c.dia_semana === 0 || c.dia_semana === 6 ? "todo" : "toda"} ${DIAS[c.dia_semana]}${hr ? " às " + hr : ""}. Toque para ver a agenda.`,
        url: "#agenda", tag: "culto-" + id,
      });
    }
  } else if (tipo === "cultos_excecoes") {
    // "não haverá culto" num dia específico
    const { data: x } = await sb.from("cultos_excecoes").select("data,culto_id").eq("id", id).single();
    if (x && x.data >= new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date())) {
      const { data: c } = await sb.from("cultos").select("nome").eq("id", x.culto_id).single();
      const dt = new Date(x.data + "T12:00:00");
      await enviar(null, { title: `⚠️ Não haverá ${corta(c?.nome || "culto", 60)}`, body: `No dia ${DIAS[dt.getDay()]}, ${x.data.slice(8, 10)}/${x.data.slice(5, 7)}. Fique atento à agenda da igreja.`, url: "#agenda", tag: "culto-exc-" + id });
    }
  } else if (tipo === "grupos_fim") {
    // véspera: avisa os participantes de grupos que acabam amanhã
    const amanha = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date(Date.now() + 864e5));
    const { data: gs } = await sb.from("grupos").select("id,nome").eq("encerra_em", amanha);
    for (const g of gs || []) {
      const { data: ms } = await sb.from("grupo_membros").select("user_id").eq("grupo_id", g.id);
      await enviar((ms || []).map((m) => m.user_id as string), { title: `⏳ O grupo "${corta(g.nome, 50)}" termina amanhã`, body: "Amanhã é o último dia. Depois disso o grupo e as mensagens serão apagados — salve o que for importante.", url: "#grupo/" + g.id, tag: "grupo-fim-" + g.id });
    }
  } else if (tipo === "lembrete_resumo") {
    // domingo 15h e segunda 10h: lembra os pastores de publicar o resumo dos cultos de domingo que ainda não têm
    const fmt = (d: Date) => new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(d);
    const agoraSP = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const dom = agoraSP.getDay() === 0 ? fmt(new Date()) : fmt(new Date(Date.now() - 864e5));   // domingo (hoje ou ontem)
    const hhmm = agoraSP.getDay() === 0 ? agoraSP.toTimeString().slice(0, 5) : "23:59";
    const [{ data: cs }, { data: exc }, { data: feitos }] = await Promise.all([
      sb.from("cultos").select("id,nome,horario").eq("dia_semana", 0),
      sb.from("cultos_excecoes").select("culto_id").eq("data", dom),
      sb.from("mensagens_culto").select("culto_id").eq("data", dom),
    ]);
    const cancel = new Set((exc || []).map((x) => x.culto_id)), feito = new Set((feitos || []).map((x) => x.culto_id));
    const algumSemCulto = (feitos || []).some((x) => !x.culto_id);
    const faltam = (cs || []).filter((c) => !cancel.has(c.id) && !feito.has(c.id) && String(c.horario || "00:00").slice(0, 5) < hhmm && !algumSemCulto);
    if (faltam.length) {
      const { data: ps } = await sb.from("aprovadores").select("user_id");
      await enviar((ps || []).map((p) => p.user_id as string), {
        title: "📝 Resumo do culto de domingo",
        body: corta(`Que tal publicar o resumo de ${faltam.map((c) => c.nome).join(" e ")}? Os irmãos vão poder ler e fazer o estudo. Toque para publicar.`),
        url: "#agenda", tag: "lembrete-resumo",
      });
    }
    return new Response(JSON.stringify({ domingo: dom, faltam: faltam.map((c) => c.nome) }), { headers: { "content-type": "application/json" } });
  } else if (tipo === "ebd_aulas") {
    const { data: a } = await sb.from("ebd_aulas").select("id,titulo,descricao,autor_id").eq("id", id).single();
    if (a) await enviar(await membrosECongregados(), { title: "📖 Nova aula na EBD", body: corta(a.titulo + (a.descricao ? " — " + a.descricao : "")), url: "#ebd/" + a.id, tag: "ebd-" + a.id }, a.autor_id ? [a.autor_id] : []);
  } else if (tipo === "ebd_comentarios") {
    const { data: k } = await sb.from("ebd_comentarios").select("aula_id,autor_id,texto").eq("id", id).single();
    if (!k) return new Response("ok");
    const [{ data: a }, { data: p }] = await Promise.all([
      sb.from("ebd_aulas").select("id,titulo,autor_id,ministerio_id").eq("id", k.aula_id).single(),
      sb.from("perfis").select("nome").eq("id", k.autor_id).single(),
    ]);
    if (!a) return new Response("ok");
    // professor = autor da aula ou líder do ministério da aula
    const { data: lids } = await sb.from("ministerio_lideres").select("user_id").eq("ministerio_id", a.ministerio_id);
    const lideres = (lids || []).map((l) => l.user_id as string);
    const ehProfessor = k.autor_id === a.autor_id || lideres.includes(k.autor_id);
    if (!ehProfessor) {
      const destino = a.autor_id ? [a.autor_id] : lideres;
      if (destino.length) await enviar(destino, { title: `❓ Nova dúvida em "${corta(a.titulo, 50)}"`, body: `${primeiro(p?.nome)}: ${corta(k.texto)}`, url: "#ebd/" + a.id, tag: "ebd-duv-" + a.id });
    } else {
      const { data: outros } = await sb.from("ebd_comentarios").select("autor_id").eq("aula_id", a.id).neq("autor_id", k.autor_id);
      const ids = [...new Set((outros || []).map((o) => o.autor_id))];
      if (ids.length) await enviar(ids, { title: `💬 O professor respondeu em "${corta(a.titulo, 50)}"`, body: corta(k.texto), url: "#ebd/" + a.id, tag: "ebd-duv-" + a.id });
    }
  } else if (tipo === "ministerio_pedidos") {
    // alguém pediu para entrar num ministério: avisa administradores e líderes daquele ministério
    const { data: x } = await sb.from("ministerio_pedidos").select("ministerio_id,user_id,texto").eq("id", id).single();
    if (x) {
      const [{ data: mi }, { data: p }, { data: ls }, { data: ads }, { data: aps }] = await Promise.all([
        sb.from("ministerios").select("nome").eq("id", x.ministerio_id).single(),
        sb.from("perfis").select("nome").eq("id", x.user_id).single(),
        sb.from("ministerio_lideres").select("user_id").eq("ministerio_id", x.ministerio_id),
        sb.from("admins").select("user_id"),
        sb.from("aprovadores").select("user_id"),
      ]);
      // pastores e Dora (aprovadores), administradores e líderes daquele ministério
      const alvos = [...new Set([...(ls || []), ...(ads || []), ...(aps || [])].map((a: { user_id: string }) => a.user_id))].filter((u) => u !== x.user_id);
      await enviar(alvos, { title: `🙋 ${primeiro(p?.nome)} quer entrar em ${corta(mi?.nome || "um ministério", 40)}`, body: corta(x.texto), url: "#ministerios/pedidos", tag: "minped-" + id });
    }
  } else if (tipo === "ministerio_aceito") {
    const { data: x } = await sb.from("ministerio_pedidos").select("ministerio_id,user_id").eq("id", Number(ref)).single();
    if (x) {
      const { data: mi } = await sb.from("ministerios").select("nome").eq("id", x.ministerio_id).single();
      await enviar([x.user_id], { title: `🎉 Bem-vindo(a) ao ${corta(mi?.nome || "ministério", 50)}!`, body: "Seu pedido foi aceito. Toque para ver a equipe.", url: "#ministerios/" + x.ministerio_id, tag: "minok-" + ref });
    }
  } else if (tipo === "batismo") {
    const { data: p } = await sb.from("perfis").select("nome").eq("id", ref).single();
    await enviar([ref], { title: `💧 Seu certificado de batismo, ${primeiro(p?.nome)}`, body: "Já está no app. Toque para ver e baixar em PDF.", url: "#batismo", tag: "batismo" });
  } else if (tipo === "inativos") {
    // membros que não abrem o app há mais de 2 dias: um lembrete no 3º dia (uma vez por ausência)
    const corte = new Date(Date.now() - 2 * 86400000).toISOString();
    const ms = new Set(await membros());
    const ps = await todas(() => sb.from("perfis").select("id,nome,ultimo_acesso,inativo_avisado_em").lt("ultimo_acesso", corte).order("id"));
    const alvo = ps.filter((p: { id: string; ultimo_acesso: string; inativo_avisado_em: string | null }) =>
      ms.has(p.id) && (!p.inativo_avisado_em || p.inativo_avisado_em < p.ultimo_acesso));
    let n = 0;
    for (const p of alvo) {
      await enviar([p.id], { title: `🙏 Sentimos sua falta, ${primeiro(p.nome)}!`, body: "Sua caminhada pela Palavra continua com a igreja. Abra o app e veja o versículo de hoje.", url: "#versiculo", tag: "saudade" });
      await sb.from("perfis").update({ inativo_avisado_em: new Date().toISOString() }).eq("id", p.id);
      n++;
    }
    return new Response(JSON.stringify({ avisados: n }), { headers: { "content-type": "application/json" } });
  } else if (tipo === "cadastro") {
    const { data: p } = await sb.from("perfis").select("nome").eq("id", ref).single();
    // quem aprova novos cadastros (pastores e Dora) e os administradores (acompanham se está tudo certo)
    const [{ data: aps }, { data: adms }] = await Promise.all([sb.from("aprovadores").select("user_id"), sb.from("admins").select("user_id")]);
    await enviar([...new Set([...(aps || []), ...(adms || [])].map((a) => a.user_id as string))], {
      title: "Novo cadastro no app 👋",
      body: `${p?.nome || "Uma pessoa"} se cadastrou. Toque para liberar o acesso de membro ou manter como visitante.`,
      url: "#admin/membros",
      tag: "cadastro",
    });
  } else if (tipo === "posts") {
    const { data: x } = await sb.from("posts").select("id,autor_id,texto,oficial").eq("id", id).single();
    if (x) {
      const { data: p } = await sb.from("perfis").select("nome").eq("id", x.autor_id).single();
      const aprov = new Set(await membros());
      const mk = marcados(x.texto).filter((u) => u !== x.autor_id && aprov.has(u));
      if (mk.length) await enviar(mk, {
        title: `📣 ${primeiro(p?.nome)} marcou você numa publicação`,
        body: corta(semMarcas(x.texto)), url: "#feed/p" + x.id, tag: "menc-p" + x.id,
      });
      await enviar([...aprov], {
        title: x.oficial ? "📸 Nova publicação da igreja" : `📸 ${primeiro(p?.nome)} publicou no feed`,
        body: corta(semMarcas(x.texto) || "Toque para ver a foto."),
        url: "#feed/p" + x.id, tag: "feed",
      }, [x.autor_id, ...mk]);
    }
  } else if (tipo === "comentarios") {
    // comentário novo: quem foi marcado, o autor do comentário respondido e o autor da publicação
    const { data: c } = await sb.from("comentarios").select("id,post_id,autor_id,texto,pai_id").eq("id", id).single();
    if (c) {
      const [{ data: po }, { data: eu }] = await Promise.all([
        sb.from("posts").select("autor_id").eq("id", c.post_id).single(),
        sb.from("perfis").select("nome").eq("id", c.autor_id).single(),
      ]);
      let pai: { autor_id: string } | null = null;
      if (c.pai_id) pai = (await sb.from("comentarios").select("autor_id").eq("id", c.pai_id).single()).data;
      const n = primeiro(eu?.nome), txt = corta(semMarcas(c.texto), 120), url = "#feed/c" + c.post_id, ja = new Set([c.autor_id]);
      const aprov = new Set(await membros());
      const mk = marcados(c.texto).filter((u) => !ja.has(u) && aprov.has(u));
      mk.forEach((u) => ja.add(u));
      if (mk.length) await enviar(mk, { title: `📣 ${n} marcou você num comentário`, body: txt, url, tag: "cm-" + c.post_id });
      if (pai?.autor_id && !ja.has(pai.autor_id)) {
        ja.add(pai.autor_id);
        await enviar([pai.autor_id], { title: `↩️ ${n} respondeu seu comentário`, body: txt, url, tag: "cm-" + c.post_id });
      }
      if (po?.autor_id && !ja.has(po.autor_id)) {
        await enviar([po.autor_id], { title: `💬 ${n} comentou na sua publicação`, body: txt, url, tag: "cm-" + c.post_id });
      }
    }
  } else if (tipo === "curtidas") {
    // agrupado: "❤️ Flávio e mais 4 curtiram sua publicação"
    const [{ data: po }, { data: cs }] = await Promise.all([
      sb.from("posts").select("id,autor_id,texto").eq("id", id).single(),
      sb.from("curtidas").select("user_id,criado_em").eq("post_id", id).order("criado_em", { ascending: false }),
    ]);
    const outros = (cs || []).filter((x) => x.user_id !== po?.autor_id);
    if (po && outros.length) {
      const { data: p } = await sb.from("perfis").select("nome").eq("id", outros[0].user_id).single();
      const mais = outros.length - 1;
      await enviar([po.autor_id], {
        title: `❤️ ${primeiro(p?.nome)}${mais ? ` e mais ${mais} ${mais === 1 ? "pessoa" : "pessoas"}` : ""} ${mais ? "curtiram" : "curtiu"} sua publicação`,
        body: po.texto ? `“${corta(semMarcas(po.texto), 90)}”` : "Toque para ver.",
        url: "#feed/p" + po.id, tag: "curt-" + po.id,
      });
    }
  } else if (tipo === "stories") {
    const { data: x } = await sb.from("stories").select("autor_id,legenda,oficial").eq("id", id).single();
    if (x && x.oficial) {
      // story da igreja: aparece em nome da igreja, abre o círculo da igreja
      await enviar(await membros(), { title: "✨ Novo story da Igreja Ebenézer", body: corta(x.legenda || "Toque para ver antes que ele suma em 24 horas."), url: "#feed/sigreja", tag: "story-igreja" }, [x.autor_id]);
    } else if (x) {
      const { data: p } = await sb.from("perfis").select("nome").eq("id", x.autor_id).single();
      await enviar(await membros(), { title: `✨ Novo story de ${primeiro(p?.nome)}`, body: corta(x.legenda || "Toque para ver antes que ele suma em 24 horas."), url: "#feed/s" + x.autor_id, tag: "story-" + x.autor_id }, [x.autor_id]);
    }
  } else if (tipo === "musicas") {
    const { data: x } = await sb.from("musicas").select("id,titulo").eq("id", id).single();
    if (x) await enviar(await membrosECongregados(), { title: "🎵 Nova canção no app", body: corta(x.titulo) + " — toque para ver a letra.", url: "#louvor/musica/" + x.id, tag: "musica-" + x.id });
  } else if (tipo === "plano_destaque") {
    const { data: x } = await sb.from("planos_leitura").select("id,titulo,autor_id").eq("id", id).single();
    if (x) await enviar(await membros(), { title: "📖 Novo plano de leitura da igreja", body: `"${corta(x.titulo, 80)}" — vamos ler juntos? Toque para começar.`, url: "#leitura/" + x.id, tag: "plano-" + x.id }, [x.autor_id]);
  } else if (tipo === "lembrete_cadastro") {
    const ids = await membros();
    const ps = await emPedacos(ids, (p) => sb.from("perfis").select("*").in("id", p));
    await paralelo(ps.filter(faltaNoCadastro), (p: { id: string; nome: string }) =>
      enviar([p.id], { title: `${primeiro(p.nome)}, falta pouco! 📝`, body: "Seu cadastro no app da Ebenézer está incompleto. Toque para colocar sua foto e seus dados.", url: "#perfil", tag: "lembrete-cadastro" }));
  } else if (tipo === "lembrete_escala") {
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const hojeISO = `${agora.getFullYear()}-${String(agora.getMonth() + 1).padStart(2, "0")}-${String(agora.getDate()).padStart(2, "0")}`;
    const prox = new Date(agora.getFullYear(), agora.getMonth() + 1, 1);
    const mesProx = `${prox.getFullYear()}-${String(prox.getMonth() + 1).padStart(2, "0")}`;
    const { data: mins } = await sb.from("ministerios").select("id,nome").ilike("nome", "%louvor%");
    for (const mi of mins || []) {
      // mês cobrado: o que tem prazo ainda aberto; sem prazo, o próximo mês a partir do dia 20
      const { data: prazos } = await sb.from("escala_prazos").select("mes,prazo").eq("ministerio_id", mi.id).gte("prazo", hojeISO).order("mes").limit(1);
      const mes = prazos?.[0]?.mes || (agora.getDate() >= 20 ? mesProx : null);
      if (!mes) continue;
      const prazo = prazos?.[0]?.prazo as string | undefined;
      const { data: equipe } = await sb.from("ministerio_membros").select("id,user_id").eq("ministerio_id", mi.id).not("user_id", "is", null);
      if (!equipe?.length) continue;
      const fim = new Date(+mes.slice(0, 4), +mes.slice(5, 7), 0).getDate();
      const { data: disp } = await sb.from("disponibilidade").select("membro_id").in("membro_id", (equipe || []).map((e) => e.id)).gte("data", mes + "-01").lte("data", `${mes}-${fim}`);
      const marcaram = new Set((disp || []).map((d) => d.membro_id));
      const faltam = [...new Set((equipe || []).filter((e) => !marcaram.has(e.id)).map((e) => e.user_id as string))];
      if (faltam.length) {
        await enviar(faltam, {
          title: "🎸 Marque sua disponibilidade",
          body: `Falta você marcar os domingos que pode servir em ${MESES[+mes.slice(5, 7) - 1]}${prazo ? ` — prazo até ${prazo.slice(8, 10)}/${prazo.slice(5, 7)}` : ""}. Toque para marcar.`,
          url: "#servir", tag: "lembrete-escala",
        });
      }
    }
  } else if (tipo === "versiculo") {
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const data = `${agora.getFullYear()}-${String(agora.getMonth() + 1).padStart(2, "0")}-${String(agora.getDate()).padStart(2, "0")}`;
    let v: { texto: string; referencia: string } | null = null;
    const { data: esc } = await sb.from("versiculos_dia").select("texto,referencia").eq("data", data).maybeSingle();
    if (esc) v = esc;
    else {
      // mesma lista padrão do app (versiculoDoDia), pelo dia do ano
      const dia = Math.floor((+agora - +new Date(agora.getFullYear(), 0, 0)) / 864e5);
      const [id, cap, vs, ref] = VDD[dia % VDD.length];
      try {
        // se o site da Bíblia demorar, não segura a notificação de todo mundo
        const r = await fetch(`https://bible-api.com/data/blivre/${id}/${cap}`, { signal: AbortSignal.timeout(8000) });
        const j = await r.json();
        const t = (j.verses || []).find((x: { verse: number }) => x.verse === vs)?.text;
        if (t) v = { texto: String(t).trim(), referencia: ref as string };
      } catch (_) { /* sem texto hoje */ }
    }
    // sem o texto (site fora do ar), manda mesmo assim só com a referência
    if (!v) { const dia = Math.floor((+agora - +new Date(agora.getFullYear(), 0, 0)) / 864e5); v = { texto: "Toque para ler a Palavra de hoje", referencia: VDD[dia % VDD.length][3] as string }; }
    if (v) {
      // "Bom dia, Fulano!" — uma notificação com o nome de cada pessoa
      const subs = await todas(() => sb.from("push_inscricoes").select("user_id").order("id"));
      const aprov = new Set(await todosCadastrados());
      const ids = [...new Set(subs.map((x: { user_id: string }) => x.user_id))].filter((u) => aprov.has(u as string)) as string[];
      const nomes = await nomesDe(ids);
      let entregues = 0;
      for (let i = 0; i < ids.length; i += 20) {
        const r = await Promise.all(ids.slice(i, i + 20).map((u) => {
          const n = String(nomes[u] || "").trim().split(/\s+/)[0];
          return enviar([u], { title: `☀️ Bom dia${n ? ", " + n : ""}!`, body: corta(`Versículo do dia · ${v!.referencia} — “${v!.texto}”`, 180), url: "#versiculo", tag: "versiculo" });
        }));
        entregues += r.reduce((t, x) => t + x.size, 0);
      }
      // marca que o versículo de hoje saiu (a checagem das 6h35 usa isso) — só se chegou em alguém
      if (entregues > 0) await sb.from("push_envios").upsert({ tipo: "versiculo", data, enviado_em: new Date().toISOString() });
      return new Response(JSON.stringify({ versiculo_entregues: entregues, inscritos_membros: ids.length }), { headers: { "content-type": "application/json" } });
    }
  } else if (tipo === "sequencia") {
    // 20h: todo membro que ainda não abriu o versículo de hoje recebe um lembrete
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const data = `${agora.getFullYear()}-${String(agora.getMonth() + 1).padStart(2, "0")}-${String(agora.getDate()).padStart(2, "0")}`;
    const [ids, { data: lidos }, { data: risco }] = await Promise.all([
      membros(),
      sb.from("versiculo_leituras").select("user_id").eq("data", data),
      sb.rpc("sequencias_em_risco", { hoje: data }),
    ]);
    const jaLeu = new Set((lidos || []).map((x) => x.user_id));
    const seq = Object.fromEntries(((risco || []) as { user_id: string; sequencia: number }[]).map((x) => [x.user_id, x.sequencia]));
    const faltam = ids.filter((u) => !jaLeu.has(u));
    const nomes = await nomesDe(faltam);
    const FRASES = [
      "A Palavra de hoje ainda está te esperando. Leva menos de um minuto! 🙏",
      "Não deixe o dia terminar sem a bênção de hoje. Toque e leia o versículo. ✨",
      "Ainda dá tempo! Deus tem uma palavra para você hoje. 📖",
    ];
    await paralelo(faltam, (u) => {
      const n = primeiro(nomes[u]), s = seq[u] || 0;
      return enviar([u], {
        title: s >= 2 ? `🔥 ${n}, não perca sua sequência de ${s} dias!` : `🙏 ${n}, não perca a bênção de hoje!`,
        body: s >= 2 ? "Você ainda não leu o versículo de hoje. Toque e mantenha sua chama acesa!" : FRASES[agora.getDate() % FRASES.length],
        url: "#versiculo", tag: "sequencia",
      });
    });
  } else if (tipo === "plano_lembrete") {
    // 18h: quem participa do plano da igreja e ainda não leu hoje
    const { data: xs } = await sb.rpc("plano_lembrete_alvos");
    const alvos = (xs || []) as { user_id: string; plano_id: number; titulo: string; proximo: number; n: number }[];
    const nomes = await nomesDe(alvos.map((a) => a.user_id));
    await paralelo(alvos, (a) => enviar([a.user_id], {
        title: `📖 ${primeiro(nomes[a.user_id])}, sua leitura de hoje te espera`,
        body: `${a.titulo} · dia ${a.proximo} de ${a.n}. Leia e some +15 pontos no seu legado!`,
        url: `#leitura/${a.plano_id}`, tag: "plano_lembrete",
      }));
  } else if (tipo === "minha_escala") {
    // véspera: lembra cada pessoa escalada amanhã, em qualquer ministério
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const am = new Date(agora); am.setDate(am.getDate() + 1);
    const data = `${am.getFullYear()}-${String(am.getMonth() + 1).padStart(2, "0")}-${String(am.getDate()).padStart(2, "0")}`;
    const { data: es } = await sb.from("escalas").select("ministerio_id,membro_id,horario,funcao,status").eq("data", data).neq("status", "recusado");
    if (es?.length) {
      const [{ data: mms }, { data: mis }] = await Promise.all([
        sb.from("ministerio_membros").select("id,user_id").in("id", [...new Set(es.map((e) => e.membro_id))]),
        sb.from("ministerios").select("id,nome").in("id", [...new Set(es.map((e) => e.ministerio_id))]),
      ]);
      const dono = new Map((mms || []).filter((m) => m.user_id).map((m) => [m.id, m.user_id as string]));
      const nomeMin = new Map((mis || []).map((m) => [m.id, String(m.nome).replace(/^Minist[ée]rio d[eao]s? /i, "")]));
      const porPessoa = new Map<string, string[]>();
      for (const e of es) {
        const u = dono.get(e.membro_id); if (!u) continue;
        const h = e.horario && String(e.horario).slice(0, 5) !== "00:01" ? " às " + String(e.horario).slice(0, 5).replace(":00", "h").replace(":", "h") : "";
        const t = `${nomeMin.get(e.ministerio_id) || "Ministério"}${e.funcao ? " (" + e.funcao + ")" : ""}${h}`;
        porPessoa.set(u, [...(porPessoa.get(u) || []), t]);
      }
      const ids = [...porPessoa.keys()];
      const nomes = await nomesDe(ids);
      await paralelo(ids, (u) => enviar([u], {
        title: `🙌 Amanhã você está escalado(a), ${primeiro(nomes[u])}!`,
        body: corta([...new Set(porPessoa.get(u))].join(" · ") + ". Conte com Deus e com a igreja! 🙏", 180),
        url: "#agenda", tag: "minha-escala",
      }));
    }
  } else if (tipo === "amanha") {
    // um dia antes de todo culto e evento: "Amanhã tem…  Você vai?"
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const am = new Date(agora); am.setDate(am.getDate() + 1);
    const data = `${am.getFullYear()}-${String(am.getMonth() + 1).padStart(2, "0")}-${String(am.getDate()).padStart(2, "0")}`;
    const [{ data: cs }, { data: exc }, { data: evs }] = await Promise.all([
      sb.from("cultos").select("id,nome,horario").eq("dia_semana", am.getDay()).order("horario"),
      sb.from("cultos_excecoes").select("culto_id").eq("data", data),
      sb.from("eventos").select("titulo,horario").eq("data", data).neq("visibilidade", "admin"),
    ]);
    const fora = new Set((exc || []).map((x) => x.culto_id));
    const h = (x: string | null) => x ? String(x).slice(0, 5).replace(":00", "h").replace(":", "h") : "";
    const itens = [...(cs || []).filter((c) => !fora.has(c.id)).map((c) => ({ t: c.nome as string, h: c.horario as string, culto: true })),
      ...(evs || []).map((e) => ({ t: e.titulo as string, h: e.horario as string, culto: /culto/i.test(e.titulo) }))]
      .sort((a, b) => String(a.h || "99").localeCompare(String(b.h || "99")));
    if (itens.length) {
      const texto = itens.map((x) => (x.h ? h(x.h) + " " : "") + x.t).join(" · ");
      const soCulto = itens.every((x) => x.culto);
      const ids = await todosCadastrados();
      const nomes = await nomesDe(ids);
      await paralelo(ids, (u) => enviar([u], {
        title: soCulto ? `🙌 Amanhã tem culto, ${primeiro(nomes[u])}!` : `📅 Amanhã tem programação, ${primeiro(nomes[u])}!`,
        body: corta(`${texto}. Você vai? Toque em "Eu vou" 🙋`, 180), url: "#euvou", tag: "amanha",
      }));
    }
  } else if (tipo === "hoje") {
    // às 10h, no dia de todo culto e evento: convite caloroso para ir
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const data = `${agora.getFullYear()}-${String(agora.getMonth() + 1).padStart(2, "0")}-${String(agora.getDate()).padStart(2, "0")}`;
    const [{ data: cs }, { data: exc }, { data: evs }, { data: avs }] = await Promise.all([
      sb.from("cultos").select("id,nome,horario").eq("dia_semana", agora.getDay()).order("horario"),
      sb.from("cultos_excecoes").select("culto_id").eq("data", data),
      sb.from("eventos").select("titulo,horario,local").eq("data", data).neq("visibilidade", "admin"),
      sb.from("avisos").select("titulo,hora_evento,local").eq("data_evento", data),
    ]);
    const fora = new Set((exc || []).map((x) => x.culto_id));
    const h = (x: string | null) => x ? String(x).slice(0, 5).replace(":00", "h").replace(":", "h") : "";
    const norm = (t: string) => String(t || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/\s+/g, " ").trim();
    const itens: { t: string; h: string; culto: boolean }[] = [];
    const ja = new Set<string>();
    const por = (t: string, hh: string | null, culto: boolean) => { const k = norm(t); if (!k || ja.has(k)) return; ja.add(k); itens.push({ t, h: hh || "", culto }); };
    (evs || []).forEach((e) => por(e.titulo, e.horario, /culto/i.test(e.titulo)));
    (avs || []).forEach((a) => por(a.titulo, a.hora_evento, /culto/i.test(a.titulo)));
    (cs || []).filter((c) => !fora.has(c.id)).forEach((c) => {
      // culto fixo no mesmo horário de um evento especial (ex.: Culto de Batismo às 9h): fica só o especial
      if (itens.some((x) => x.h && c.horario && x.h.slice(0, 5) === String(c.horario).slice(0, 5))) return;
      por(c.nome, c.horario, true);
    });
    itens.sort((a, b) => String(a.h || "99").localeCompare(String(b.h || "99")));
    // sai às 10h: o que já começou (ex.: culto das 9h) fica de fora; só chama para o que ainda vem
    const agoraHM = `${String(agora.getHours()).padStart(2, "0")}:${String(agora.getMinutes()).padStart(2, "0")}`;
    const vem = itens.filter((x) => !x.h || String(x.h).slice(0, 5) > agoraHM);
    itens.splice(0, itens.length, ...vem);
    if (itens.length) {
      const lista = itens.map((x) => x.t + (x.h ? " às " + h(x.h) : "")).join(" · ");
      const soCulto = itens.every((x) => x.culto);
      const CHAMADAS = [
        "Sua presença faz diferença, a família da fé te espera de braços abertos! 🤗",
        "Vamos juntos adorar ao Senhor! Traga alguém com você 🙌",
        "Que alegria será te ver lá hoje! Separe esse tempo com Deus 💛",
        "Hoje é dia de estar na casa do Pai. Te esperamos! 🙏",
        "\"Alegrei-me quando me disseram: Vamos à casa do Senhor\" (Sl 122:1). Te vemos lá! 😊",
      ];
      const ch = CHAMADAS[(agora.getDate() + agora.getMonth()) % CHAMADAS.length];
      const ids = await todosCadastrados();
      const nomes = await nomesDe(ids);
      await paralelo(ids, (u) => enviar([u], {
        title: soCulto ? `☀️ Bom dia, ${primeiro(nomes[u])}! Hoje tem culto` : `☀️ Bom dia, ${primeiro(nomes[u])}! Hoje tem programação`,
        body: corta(`${lista}. ${ch}`, 180), url: "#euvou", tag: "hoje",
      }));
    }
  } else if (tipo === "domingo") {
    const agora = new Date(new Date().toLocaleString("en-US", { timeZone: "America/Sao_Paulo" }));
    const am = new Date(agora); am.setDate(am.getDate() + 1);
    const data = `${am.getFullYear()}-${String(am.getMonth() + 1).padStart(2, "0")}-${String(am.getDate()).padStart(2, "0")}`;
    const [{ data: cs }, { data: exc }] = await Promise.all([
      sb.from("cultos").select("id,nome,horario").eq("dia_semana", am.getDay()).order("horario"),
      sb.from("cultos_excecoes").select("culto_id").eq("data", data),
    ]);
    const fora = new Set((exc || []).map((x) => x.culto_id));
    const lista = (cs || []).filter((c) => !fora.has(c.id));
    const { data: evs } = await sb.from("eventos").select("titulo,horario").eq("data", data).neq("visibilidade", "admin");
    const itens = [...lista.map((c) => ({ t: c.nome, h: c.horario })), ...(evs || []).filter((e) => /culto/i.test(e.titulo)).map((e) => ({ t: e.titulo, h: e.horario }))]
      .filter((x) => !/ebd|escola/i.test(x.t)).sort((a, b) => String(a.h).localeCompare(String(b.h)));
    if (itens.length) {
      const hs = itens.map((x) => x.h ? String(x.h).slice(0, 5).replace(":00", "h").replace(":", "h") : "").filter(Boolean);
      const quando = hs.length > 1 ? hs.slice(0, -1).join(", ") + " e " + hs.at(-1) : hs[0] || "";
      const ids = await todosCadastrados();
      const nomes = await nomesDe(ids);
      await paralelo(ids, (u) =>
        enviar([u], { title: `🙌 Amanhã tem culto, ${primeiro(nomes[u])}!`, body: `${itens.length === 1 ? itens[0].t : "Cultos"} às ${quando}. Você vai? Toque em "Eu vou" 🙋`, url: "#domingo", tag: "domingo" }));
    }
  } else if (tipo === "mensagens_culto") {
    const { data: m } = await sb.from("mensagens_culto").select("id,titulo,pregador,versiculo_base,autor_id").eq("id", id).single();
    if (m) await enviar(await todosCadastrados(), { title: "📝 Resumo do culto: " + corta(m.titulo, 60), body: corta([[m.pregador, m.versiculo_base].filter(Boolean).join(" · "), "Toque para ler e fazer o seu estudo."].filter(Boolean).join(" — ")), url: "#resumo/" + m.id, tag: "mensagem-culto-" + m.id }, m.autor_id ? [m.autor_id] : []);
  } else if (tipo === "liberado") {
    const { data: p } = await sb.from("perfis").select("nome").eq("id", ref).single();
    await enviar((await membros()).filter((u) => u !== ref), {
      title: "👋 Novo membro no app",
      body: `${String(p?.nome || "Um irmão").split(/\s+/).slice(0, 2).join(" ")} agora faz parte da família Ebenézer no app. Dê as boas-vindas!`,
      url: "#membros", tag: "novo-membro",
    });
    await enviar([ref], {
      title: `Acesso liberado, ${primeiro(p?.nome)}! 🎉`,
      body: "Agora você vê o feed, os membros, as mensagens e a EBD da Igreja Ebenézer.",
      url: "#feed",
      tag: "liberado",
    });
  } else if (tipo === "aniversario") {
    const hoje = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date()).slice(5); // MM-DD
    const ps = await todas(() => sb.from("perfis").select("id,nome,data_nascimento,mostrar_aniversario").not("data_nascimento", "is", null).order("id"));
    // só anuncia quem já é membro liberado (cadastro novo ainda não aprovado não aparece para a igreja)
    const todosMembros = await membros();
    const aprov = new Set(todosMembros);
    const aniv = ps.filter((p: { id: string; data_nascimento: string; mostrar_aniversario: boolean; nome: string }) => aprov.has(p.id) && p.data_nascimento.slice(5, 10) === hoje && p.mostrar_aniversario !== false && p.nome);
    if (aniv.length) {
      const ids = aniv.map((p: { id: string }) => p.id);
      const nomes = aniv.map((p: { nome: string }) => p.nome.split(/\s+/).slice(0, 2).join(" "));
      await enviar(todosMembros, {
        title: "🎂 Aniversariante" + (aniv.length > 1 ? "s" : "") + " do dia",
        body: `Hoje é aniversário de ${nomes.join(", ").replace(/, ([^,]*)$/, " e $1")}. Mande seus parabéns!`,
        url: "#aniversarios",
        tag: "aniversario",
      }, ids);
      await paralelo(aniv, (p: { id: string; nome: string }) =>
        enviar([p.id], { title: `Feliz aniversário, ${primeiro(p.nome)}! 🎉`, body: "A Igreja Ebenézer celebra a sua vida hoje. Deus te abençoe!", url: "#aniversarios", tag: "meu-aniversario" }));
    }
  }
  return new Response("ok");
});
