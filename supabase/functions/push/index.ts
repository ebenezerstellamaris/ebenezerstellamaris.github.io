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
const APP = "https://mxtraderx1-eng.github.io/ebenezer-app/";
const DIAS = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"];
const primeiro = (n?: string | null) => String(n || "").trim().split(/\s+/)[0] || "Um irmão";
const corta = (t: string, n = 140) => (t.length > n ? t.slice(0, n - 1) + "…" : t);

type Aviso = { title: string; body: string; url: string; tag: string };

async function enviar(alvos: string[] | null, msg: Aviso, excluir: string[] = []) {
  let q = sb.from("push_inscricoes").select("id,user_id,endpoint,p256dh,auth");
  if (alvos) q = q.in("user_id", alvos.length ? alvos : ["00000000-0000-0000-0000-000000000000"]);
  const { data: subs } = await q;
  const lista = (subs || []).filter((s) => !excluir.includes(s.user_id));
  const entregues = new Set<string>();
  await Promise.all(lista.map(async (s) => {
    try {
      await webpush.sendNotification(
        { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        JSON.stringify({ ...msg, url: APP + msg.url }),
        { TTL: 60 * 60 * 24, urgency: "high" },
      );
      entregues.add(s.user_id);
    } catch (e) {
      const st = (e as { statusCode?: number }).statusCode;
      if (st === 404 || st === 410) await sb.from("push_inscricoes").delete().eq("id", s.id); // celular desinstalou/desativou
    }
  }));
  return entregues;
}

Deno.serve(async (req) => {
  const { data: cfg } = await sb.from("push_config").select("*").eq("id", 1).single();
  if (!cfg || !cfg.vapid_privada || req.headers.get("x-segredo") !== cfg.segredo) {
    return new Response("negado", { status: 401 });
  }
  webpush.setVapidDetails("mailto:contato@ebenezer.app", cfg.vapid_publica, cfg.vapid_privada);
  const { tipo, id, ref } = await req.json();

  if (tipo === "mensagens") {
    const { data: m } = await sb.from("mensagens").select("id,de,para,texto").eq("id", id).single();
    if (!m) return new Response("ok");
    const { data: p } = await sb.from("perfis").select("nome").eq("id", m.de).single();
    const ok = await enviar([m.para], {
      title: p?.nome || "Nova mensagem",
      body: corta(m.texto),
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
    const alvos = (ms || []).map((x) => x.user_id).filter((u) => u !== m.de);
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
      await enviar(null, { title: "📢 " + a.titulo, body: corta([quando, a.texto || (quando ? "" : "Novo aviso da igreja")].filter(Boolean).join(" — ")), url: "#avisos", tag: "aviso" });
    }
  } else if (tipo === "ebd_aulas") {
    const { data: a } = await sb.from("ebd_aulas").select("id,titulo,descricao,autor_id").eq("id", id).single();
    if (a) await enviar(null, { title: "📖 Nova aula na EBD", body: corta(a.titulo + (a.descricao ? " — " + a.descricao : "")), url: "#ebd/" + a.id, tag: "ebd-" + a.id }, a.autor_id ? [a.autor_id] : []);
  } else if (tipo === "ebd_comentarios") {
    const { data: k } = await sb.from("ebd_comentarios").select("aula_id,autor_id,texto").eq("id", id).single();
    if (!k) return new Response("ok");
    const [{ data: a }, { data: p }] = await Promise.all([
      sb.from("ebd_aulas").select("id,titulo,autor_id").eq("id", k.aula_id).single(),
      sb.from("perfis").select("nome").eq("id", k.autor_id).single(),
    ]);
    if (!a) return new Response("ok");
    if (a.autor_id && a.autor_id !== k.autor_id) {
      await enviar([a.autor_id], { title: `❓ Nova dúvida em "${corta(a.titulo, 50)}"`, body: `${primeiro(p?.nome)}: ${corta(k.texto)}`, url: "#ebd/" + a.id, tag: "ebd-duv-" + a.id });
    } else {
      const { data: outros } = await sb.from("ebd_comentarios").select("autor_id").eq("aula_id", a.id).neq("autor_id", k.autor_id);
      const ids = [...new Set((outros || []).map((o) => o.autor_id))];
      if (ids.length) await enviar(ids, { title: `💬 O professor respondeu em "${corta(a.titulo, 50)}"`, body: corta(k.texto), url: "#ebd/" + a.id, tag: "ebd-duv-" + a.id });
    }
  } else if (tipo === "cadastro") {
    const { data: p } = await sb.from("perfis").select("nome").eq("id", ref).single();
    const { data: ads } = await sb.from("admins").select("user_id");
    await enviar((ads || []).map((a) => a.user_id), {
      title: "Novo cadastro no app 👋",
      body: `${p?.nome || "Uma pessoa"} se cadastrou. Toque para liberar o acesso de membro ou manter como visitante.`,
      url: "#admin/membros",
      tag: "cadastro",
    });
  } else if (tipo === "liberado") {
    const { data: p } = await sb.from("perfis").select("nome").eq("id", ref).single();
    await enviar([ref], {
      title: `Acesso liberado, ${primeiro(p?.nome)}! 🎉`,
      body: "Agora você vê o feed, os membros, as mensagens e a EBD da Igreja Ebenézer.",
      url: "#feed",
      tag: "liberado",
    });
  } else if (tipo === "aniversario") {
    const hoje = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date()).slice(5); // MM-DD
    const { data: ps } = await sb.from("perfis").select("id,nome,data_nascimento,mostrar_aniversario").not("data_nascimento", "is", null);
    const aniv = (ps || []).filter((p) => p.data_nascimento.slice(5, 10) === hoje && p.mostrar_aniversario !== false && p.nome);
    if (aniv.length) {
      const ids = aniv.map((p) => p.id);
      const nomes = aniv.map((p) => p.nome.split(/\s+/).slice(0, 2).join(" "));
      await enviar(null, {
        title: "🎂 Aniversariante" + (aniv.length > 1 ? "s" : "") + " do dia",
        body: `Hoje é aniversário de ${nomes.join(", ").replace(/, ([^,]*)$/, " e $1")}. Mande seus parabéns!`,
        url: "#aniversarios",
        tag: "aniversario",
      }, ids);
      for (const p of aniv) {
        await enviar([p.id], { title: `Feliz aniversário, ${primeiro(p.nome)}! 🎉`, body: "A Igreja Ebenézer celebra a sua vida hoje. Deus te abençoe!", url: "#aniversarios", tag: "meu-aniversario" });
      }
    }
  }
  return new Response("ok");
});
