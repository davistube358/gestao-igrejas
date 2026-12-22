// 2Gather - Edge "kids-confirma" (KIDS_23): o responsavel confirma autorizacao e foto, SEM login (verify_jwt = false).
// O codigo do link e a data de nascimento sao conferidos no banco a cada chamada (app.edge_kids_link_*, so service_role).
// Nunca devolve ids de pessoas. Nada de codigo, data ou foto vai para o log.
import { createClient } from "npm:@supabase/supabase-js@2";

const RE_TOKEN = /^[0-9a-f]{64}$/;
const MAX_CORPO = 6_000_000;
const env = (...n: string[]) => n.map((x) => Deno.env.get(x)).find(Boolean) || "";

function headers(origin: string | null): Record<string, string> {
  const lista = (env("ALLOWED_ORIGINS") || "https://2gather.app.br").split(",").map((x) => x.trim());
  const ok = !!origin && (lista.includes(origin) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin));
  return {
    "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "Vary": "Origin",
    ...(ok ? { "Access-Control-Allow-Origin": origin!, "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" } : {}),
  };
}

Deno.serve(async (req: Request) => {
  const h = headers(req.headers.get("origin"));
  const out = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: h });
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: h });
  if (req.method !== "POST") return out(405, { ok: false, erro: "Método não permitido." });
  try {
    const texto = await req.text();
    if (texto.length > MAX_CORPO) return out(200, { ok: false, motivo: "foto" });
    const b = JSON.parse(texto || "{}") as Record<string, any>;
    const token = String(b?.token ?? "");
    const nasc = String(b?.nasc ?? "");
    if (!RE_TOKEN.test(token)) return out(200, { ok: false, motivo: "invalido" });
    if (!/^\d{4}-\d{2}-\d{2}$/.test(nasc) || Number.isNaN(Date.parse(nasc))) return out(200, { ok: false, motivo: "formato" });
    const admin = createClient(env("SUPABASE_URL"), env("APP_SECRET_KEY", "SB_SECRET_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY"),
      { auth: { persistSession: false, autoRefreshToken: false }, db: { schema: "app" } });
    const r = b.acao === "enviar"
      ? await admin.rpc("edge_kids_link_send", { p_token: token, p_nasc: nasc, p_aceite: b.aceite === true, p_fotos: b.fotos && typeof b.fotos === "object" ? b.fotos : {} })
      : await admin.rpc("edge_kids_link_open", { p_token: token, p_nasc: nasc });
    return r.error ? out(500, { ok: false, erro: "Não foi possível concluir agora." }) : out(200, r.data);
  } catch (_e) {
    return out(500, { ok: false, erro: "Não foi possível concluir agora." });
  }
});
