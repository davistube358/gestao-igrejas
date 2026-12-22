// 2Gather - Edge "publico" (PUBLICO-1): pagina publica da igreja, SEM login (verify_jwt = false).
// Recebe {slug}: a lista fechada de campos vem de app.edge_public_page (so service_role).
// PUBLICO-2: {acao:"gcs"} devolve os GCs por distancia (a posicao nao e guardada); {acao:"conhecer"} grava o pedido e avisa o lider.
// PUBLICO-5: {acao:"membro"} grava o "Quero ser membro" e avisa secretaria, pastor e master.
// PUBLICO-7: o "membro" agora manda a ficha completa (app.edge_public_member_full), que vai para a aprovacao da secretaria.
// PUBLICO-8: {acao:"reagir"} "Eu vou"/"Amem" (codigo do aparelho, sem dado pessoal), "oracao" e "servir".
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
    const b = (await req.json().catch(() => ({}))) as Record<string, any>;
    const slug = String(b?.slug ?? "").trim().toLowerCase();
    if (!RE_SLUG.test(slug)) return out(200, { ok: true, existe: false });
    const admin = createClient(env("SUPABASE_URL"), env("APP_SECRET_KEY", "SB_SECRET_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY"),
      { auth: { persistSession: false, autoRefreshToken: false }, db: { schema: "app" } });
    const num = (x: unknown) => (typeof x === "number" && Number.isFinite(x) ? x : null);
    if (b.acao === "gcs") {
      const r = await admin.rpc("edge_public_gcs", { p_slug: slug, p_lat: num(b.lat), p_lng: num(b.lng) });
      return r.error ? out(500, { ok: false, erro: "Não foi possível carregar agora." }) : out(200, r.data);
    }
    if (["conhecer", "membro", "reagir", "oracao", "servir"].includes(b.acao)) {
      if (String(b.site ?? "")) return out(200, { ok: true });   // campo armadilha: robo preenche, pessoa nao ve
      const uuid = (x: unknown) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(String(x ?? ""));
      const ip = String(req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim();
      const sal = env("SUPABASE_URL") + env("SUPABASE_SERVICE_ROLE_KEY", "APP_SECRET_KEY");
      const h256 = ip ? Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(sal + ip)))).map((x) => x.toString(16).padStart(2, "0")).join("") : null;
      const comum = { p_slug: slug, p_nome: String(b.nome ?? "").slice(0, 120), p_fone: String(b.celular ?? "").slice(0, 30), p_bairro: String(b.bairro ?? "").slice(0, 80), p_aceite: b.aceite === true, p_ip_hash: h256 };
      let r;
      if (b.acao === "reagir") {
        if (!uuid(b.alvo) || !["vou", "amem"].includes(b.tipo)) return out(200, { ok: false, erro: "Este item não está mais disponível." });
        r = await admin.rpc("edge_public_react", { p_slug: slug, p_kind: b.tipo, p_target: b.alvo, p_device: String(b.aparelho ?? "").slice(0, 64), p_on: b.marcado !== false, p_ip_hash: h256 });
      } else if (b.acao === "oracao") {
        r = await admin.rpc("edge_public_prayer", { p_slug: slug, p_texto: String(b.texto ?? "").slice(0, 700), p_nome: comum.p_nome, p_ip_hash: h256 });
      } else if (b.acao === "servir") {
        if (!uuid(b.ministerioId)) return out(200, { ok: false, erro: "Este ministério não está disponível." });
        r = await admin.rpc("edge_public_serve", { p_slug: slug, p_ministry: b.ministerioId, p_nome: comum.p_nome, p_fone: comum.p_fone, p_aceite: comum.p_aceite, p_ip_hash: h256 });
      } else if (b.acao === "membro" && b.ficha && typeof b.ficha === "object" && !Array.isArray(b.ficha)) {
        // PUBLICO-7: ficha completa; o banco só lê os campos da lista dele e limita cada um
        const ficha = { ...b.ficha, nome: comum.p_nome, fone: comum.p_fone };
        if (JSON.stringify(ficha).length > 4000) return out(200, { ok: false, erro: "Texto grande demais. Resuma as observações." });
        r = await admin.rpc("edge_public_member_full", { p_slug: slug, p: ficha, p_aceite: comum.p_aceite, p_ip_hash: h256 });
      } else if (b.acao === "membro") {
        const nasc = String(b.nasc ?? "");
        r = await admin.rpc("edge_public_member_request", { ...comum, p_nasc: /^\d{4}-\d{2}-\d{2}$/.test(nasc) && !Number.isNaN(Date.parse(nasc)) ? nasc : null });
      } else {
        if (!/^[0-9a-f-]{36}$/.test(String(b.gcId ?? ""))) return out(200, { ok: false, erro: "Este GC não está disponível." });
        r = await admin.rpc("edge_public_gc_request", { ...comum, p_gc: b.gcId });
      }
      return r.error ? out(500, { ok: false, erro: "Não foi possível enviar agora." }) : out(200, r.data);
    }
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
      // PALAVRA-IMG-1: imagem da Palavra do pastor (link de 1 hora); o caminho nao sai
      for (const w of (Array.isArray(d.palavras) ? d.palavras : [])) {
        const s = String(w.imagemPath ?? "");
        delete w.imagemPath;
        if (!church || !s.startsWith(church + "/palavra/") || s.includes("..")) continue;
        const u = await admin.storage.from(BUCKET).createSignedUrl(s, 3600);
        if (!u.error) w.imagem = String(u.data?.signedUrl ?? "");
      }
      // EVENTO-IMG-1: imagem da mensagem do evento (o banco so manda as marcadas para a igreja toda)
      for (const e of (Array.isArray(d.eventos) ? d.eventos : [])) {
        const s = String(e.imagemPath ?? "");
        delete e.imagemPath;
        if (!church || !s.startsWith(church + "/eventos/") || s.includes("..")) continue;
        const u = await admin.storage.from(BUCKET).createSignedUrl(s, 3600);
        if (!u.error) e.imagem = String(u.data?.signedUrl ?? "");
      }
      // PUBLICO-10: imagem dos comunicados para a igreja toda (bucket privado -> link de 1 hora); o caminho nao sai
      for (const c of (Array.isArray(d.comunicados) ? d.comunicados : [])) {
        const s = String(c.imagemPath ?? ""), bk = String(c.bucket ?? "");
        delete c.imagemPath; delete c.bucket;
        if (!church || !s.startsWith(church + "/") || s.includes("..") || ![BUCKET, "2gather-comunicados"].includes(bk)) continue;
        const u = await admin.storage.from(bk).createSignedUrl(s, 3600);
        if (!u.error) c.imagem = String(u.data?.signedUrl ?? "");
      }
    }
    return out(200, d);
  } catch (_e) {
    return out(500, { ok: false, erro: "Não foi possível carregar agora." });
  }
});
