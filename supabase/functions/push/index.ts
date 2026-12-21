// PUSH_1: envia os avisos do app para os aparelhos (Web Push). Chamada só pelo banco (private.push_tick).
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

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("método não permitido", { status: 405 });
  try {
    const chave = req.headers.get("x-push-chave") || "";
    let w = await rpc("v39_push_worker", { p_chave: chave });
    if (!w?.ok) return new Response("não autorizado", { status: 401 });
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
