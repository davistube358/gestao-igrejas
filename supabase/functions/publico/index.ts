// 2Gather - Edge "publico" (PUBLICO-1): pagina publica da igreja, SEM login (verify_jwt = false).
// So leitura. Recebe {slug}; a lista fechada de campos vem de app.edge_public_page (so service_role).
// Logo e capa saem como links assinados de 1 hora (bucket privado). Nunca devolve ids de pessoas.
import { createClient } from "npm:@supabase/supabase-js@2";

const BUCKET = "2gather-media";
const RE_SLUG = /^[a-z0-9][a-z0-9-]{1,79}$/;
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
    const slug = String((await req.json().catch(() => ({})))?.slug ?? "").trim().toLowerCase();
    if (!RE_SLUG.test(slug)) return out(200, { ok: true, existe: false });
    const admin = createClient(env("SUPABASE_URL"), env("APP_SECRET_KEY", "SB_SECRET_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY"),
      { auth: { persistSession: false, autoRefreshToken: false }, db: { schema: "app" } });
    const { data, error } = await admin.rpc("edge_public_page", { p_slug: slug });
    if (error) return out(500, { ok: false, erro: "Não foi possível carregar agora." });
    const d = data as Record<string, any>;
    const church = String(d.churchId ?? "");
    delete d.churchId;
    const assinar = async (p: unknown) => {
      const s = String(p ?? "");
      if (!s || !church || !s.startsWith(church + "/branding/") || s.includes("..")) return "";
      const u = await admin.storage.from(BUCKET).createSignedUrl(s, 3600);
      return u.error ? "" : String(u.data?.signedUrl ?? "");
    };
    if (d.ativa) {
      d.logo = await assinar(d.logoPath);
      d.capa = await assinar(d.capaPath);
      delete d.logoPath; delete d.capaPath;
    }
    return out(200, d);
  } catch (_e) {
    return out(500, { ok: false, erro: "Não foi possível carregar agora." });
  }
});
