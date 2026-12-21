// PUSH_1: envia os avisos do app para os aparelhos (Web Push). Chamada só pelo banco (private.push_tick).
// EMAIL_AVISOS_1: com {canal:'email'} envia o resumo dos avisos importantes não lidos (private.email_avisos_tick).
// As chaves VAPID são geradas aqui na primeira chamada e guardadas no Vault; ninguém precisa copiá-las.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const banco = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  db: { schema: "app" },
  auth: { persistSession: false },
});

async function rpc(nome: string, args: Record<string, unknown>) {
  const { data, error } = await banco.rpc(nome, args);
  if (error) throw new Error(`${nome}: ${error.message}`);
  return data;
}

type Envio = { id: string; endpoint: string; p256dh: string; auth: string; urgente: boolean; titulo: string; corpo: string };

const LINK = "https://2gather.app.br/app/";
const limpo = (t: string) => t.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));

async function resumoPorEmail() {
  const key = Deno.env.get("RESEND_API_KEY"), from = Deno.env.get("MAIL_FROM");
  if (!key || !from) return Response.json({ ok: true, emails: 0, configurado: false });
  const lista: { email: string; ids: string[]; total: number; titulos: string[] }[] = await rpc("v39_email_avisos_claim", { p_limite: 20 });
  let emails = 0, falhas = 0;
  for (const m of lista) {
    const assunto = m.total === 1 ? "Você tem 1 aviso importante no 2Gather" : `Você tem ${m.total} avisos importantes no 2Gather`;
    const resto = m.total - m.titulos.length;
    const linhas = [...m.titulos.map((t) => `- ${t}`), ...(resto > 0 ? [`- e mais ${resto}`] : [])];
    const rodape = "Para não receber estes e-mails, abra o app, toque em Avisos e desligue o e-mail de avisos.";
    const texto = `Olá! Há avisos sem leitura há mais de 24 horas:\n\n${linhas.join("\n")}\n\nAbra o 2Gather: ${LINK}\n\n${rodape}`;
    const html = `<p>Olá! Há avisos sem leitura há mais de 24 horas:</p><ul>${m.titulos.map((t) => `<li>${limpo(t)}</li>`).join("")}${resto > 0 ? `<li>e mais ${resto}</li>` : ""}</ul><p><a href="${LINK}">Abrir o 2Gather</a></p><p><small>${rodape}</small></p>`;
    let ok = false;
    try {
      const r = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { "Authorization": `Bearer ${key}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [m.email], subject: assunto, text: texto, html }),
        signal: AbortSignal.timeout(10000),
      });
      ok = r.ok;
      if (!ok) console.warn("[email] falha", r.status);
    } catch (e) { console.warn("[email] falha", (e as Error).message); }
    if (ok) emails++;
    else { falhas++; await rpc("v39_email_avisos_undo", { p_ids: m.ids }); }
    await new Promise((r) => setTimeout(r, 600)); // limite do Resend: poucos envios por segundo
  }
  return Response.json({ ok: true, emails, falhas });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("método não permitido", { status: 405 });
  try {
    const chave = req.headers.get("x-push-chave") || "";
    let w = await rpc("v39_push_worker", { p_chave: chave });
    if (!w?.ok) return new Response("não autorizado", { status: 401 });
    const pedido = await req.json().catch(() => ({}));
    if (pedido?.canal === "email") return await resumoPorEmail();
    if (!w.publicKey) {
      const k = webpush.generateVAPIDKeys();
      await rpc("v39_push_keys_set", { p_public: k.publicKey, p_private: k.privateKey });
      w = await rpc("v39_push_worker", { p_chave: chave });
    }
    webpush.setVapidDetails("https://2gather.app.br", w.publicKey, w.privateKey);

    const fila: Envio[] = await rpc("v39_push_claim", { p_limite: 100 });
    const mortos: string[] = [];
    let enviados = 0, falhas = 0;
    for (let i = 0; i < fila.length; i += 20) {
      await Promise.all(fila.slice(i, i + 20).map(async (e) => {
        try {
          await webpush.sendNotification(
            { endpoint: e.endpoint, keys: { p256dh: e.p256dh, auth: e.auth } },
            JSON.stringify({ id: e.id, titulo: e.titulo, corpo: e.corpo }),
            { TTL: 12 * 3600, urgency: e.urgente ? "high" : "normal", timeout: 10000 },
          );
          enviados++;
        } catch (err) {
          const st = (err as { statusCode?: number }).statusCode;
          if (st === 404 || st === 410) mortos.push(e.endpoint);
          else { falhas++; console.warn("[push] falha", st ?? (err as Error).message); }
        }
      }));
    }
    if (mortos.length) await rpc("v39_push_dead", { p_endpoints: mortos });
    return Response.json({ ok: true, enviados, falhas, removidos: mortos.length });
  } catch (e) {
    console.error("[push]", (e as Error).message);
    return new Response("erro", { status: 500 });
  }
});
