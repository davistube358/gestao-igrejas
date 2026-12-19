// 2Gather - Edge Function "atend" (ATEND_WA_1): Atendimento WhatsApp + IA, adaptado do atendente-ia.
// Implantar com "Verify JWT" DESLIGADO: o webhook da Zapster nao manda JWT; cada rota confere o que precisa aqui.
// Segredos da Edge (nunca em arquivo): ZAPSTER_API_TOKEN, ANTHROPIC_API_KEY, APP_SECRET_KEY (ou SUPABASE_SERVICE_ROLE_KEY).
// Nunca registre em log o corpo das requisicoes nem conteudo de mensagens (LGPD): so codigos.
//
// Rotas:
//   POST /atend/wh/<segredo>        webhook da Zapster. O segredo (32 bytes aleatorios) so existe na URL registrada na Zapster;
//                                   o banco guarda o sha256 (edge_atend_channel_by_hash). Confere tambem o X-Instance-ID.
//   POST /atend {acao:"processarFila"}   pg_cron (private.atend_tick) com o cabecalho x-atend-chave (conferido no Vault).
//   POST /atend {acao, igrejaId, ...}    tela do app, com o JWT do usuario; a permissao e conferida pelas RPCs app.atend_*.
//     canalConectar {nome, termoVersao}  cria o canal (se preciso), a instancia na Zapster e o webhook; devolve o QR.
//     canalQr                            QR atual (o seguinte chega pelo webhook e aparece em atend_channel_manage).
//     canalCodigo {numero}               codigo de pareamento (alternativa ao QR).
//     canalDesconectar                   desconecta o numero (o canal continua, pode conectar de novo).
//     canalEncerrar {motivo}             inativa o canal (com motivo) e desconecta o numero. Nada e apagado.
//     iaRetomar {conversaId}             devolve a conversa para a IA e responde se a pessoa ficou sem resposta.
//     empurrarFila                       envia ja o que a equipe respondeu (sem esperar o minuto do cron).
// ATEND_IA_2: o cron tambem dispara o aprendizado (aprender.ts): respostas da equipe viram sugestoes para a base.
import { createClient } from "npm:@supabase/supabase-js@2";
import { Zapster, ErroZapster, traduzirEvento } from "./zapster.ts";
import { responderConversa } from "./ia.ts";
import { aprenderPendentes } from "./aprender.ts";

type Json = Record<string, unknown>;
const env = (n: string) => Deno.env.get(n) ?? "";
const first = (...n: string[]) => { for (const x of n) { const v = env(x); if (v) return v; } return ""; };
const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ESPERA_AGRUPAMENTO_MS = 6_000; // a pessoa costuma mandar varias mensagens seguidas: responde a ultima
const pausa = (ms: number) => new Promise((ok) => setTimeout(ok, ms));
declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined;
const emSegundoPlano = (p: Promise<unknown>) => {
  const seguro = p.catch((e) => console.error("atend: segundo plano", (e as Error)?.message ?? "erro"));
  if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(seguro);
};

// ---------- CORS (mesma regra da Edge auth) ----------
function allowedOrigin(origin: string | null): string {
  if (!origin) return "";
  const lista = (first("ALLOWED_ORIGINS") || "https://2gather-e1f.pages.dev").split(",").map((x) => x.trim()).filter(Boolean);
  if (lista.includes(origin)) return origin;
  if (/^https:\/\/[a-z0-9-]+\.2gather-e1f\.pages\.dev$/.test(origin)) return origin;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return origin;
  return "";
}
function headers(origin: string | null): Record<string, string> {
  const h: Record<string, string> = { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "Vary": "Origin" };
  const o = allowedOrigin(origin);
  if (o) {
    h["Access-Control-Allow-Origin"] = o;
    h["Access-Control-Allow-Headers"] = "authorization, x-client-info, apikey, content-type";
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  return h;
}
const out = (status: number, body: Json, origin: string | null = null) => new Response(JSON.stringify(body), { status, headers: headers(origin) });
const fail = (status: number, erro: string, origin: string | null = null) => out(status, { ok: false, erro }, origin);

async function sha256hex(t: string): Promise<string> {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(t));
  return Array.from(new Uint8Array(b)).map((x) => x.toString(16).padStart(2, "0")).join("");
}
function segredoAleatorio(): string {
  const b = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// ---------- clientes ----------
const URL_SB = first("SUPABASE_URL");
const OPT = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
function adminClient() {
  const secret = first("APP_SECRET_KEY", "SB_SECRET_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY");
  if (!URL_SB || !secret) throw new Error("CONFIG_INCOMPLETA");
  return createClient(URL_SB, secret, { ...OPT, db: { schema: "app" } });
}
function userClient(jwt: string) {
  const pub = first("APP_PUBLISHABLE_KEY", "SB_PUBLISHABLE_KEY", "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY");
  return createClient(URL_SB, pub, { ...OPT, db: { schema: "app" }, global: { headers: { Authorization: `Bearer ${jwt}` } } });
}
// erro de dominio do banco: raise_domain_error usa P0001 com message = codigo
// deno-lint-ignore no-explicit-any
function rpcDe(cli: any) {
  return async (fn: string, args: Json): Promise<{ data: any; code: string | null }> => {
    const { data, error } = await cli.rpc(fn, args);
    if (!error) return { data, code: null };
    return { data: null, code: error.code === "P0001" ? String(error.message || "DB_ERROR") : (error.code === "PGRST202" || error.code === "42883" ? "RPC_MISSING" : "DB_ERROR") };
  };
}

// ---------- fila de envio ----------
let filaRodando = false;
/** Envia o que esta pendente, respeitando o ritmo de cada canal (o banco calcula next_send_at com ate 50% aleatorio). */
async function processarFila(limiteMs = 22_000): Promise<{ enviadas: number; falhas: number }> {
  if (filaRodando) return { enviadas: 0, falhas: 0 };
  filaRodando = true;
  const admin = adminClient();
  const rpc = rpcDe(admin);
  const t0 = Date.now();
  let enviadas = 0, falhas = 0, vazias = 0;
  // ATEND_WA_4: imagem do comunicado vem como "sto:<bucket>/<caminho>"; a Zapster precisa de um link https (assinado, 1 h)
  const midiaUrl = async (ref: string | null): Promise<string | null> => {
    if (!ref) return null;
    if (/^https:\/\//.test(ref)) return ref;
    // só a pasta de imagens dos eventos (2gather-media) e a pasta dos comunicados (COM_REC_1: imagem, vídeo, PDF)
    const m = /^sto:(2gather-media)\/([0-9a-f-]{36}\/eventos\/[0-9a-f-]{36}\/[A-Za-z0-9._-]{1,80})$/.exec(ref)
      ?? /^sto:(2gather-comunicados)\/([0-9a-f-]{36}\/[0-9a-f-]{36}\/[A-Za-z0-9._-]{1,80})$/.exec(ref);
    if (!m) return null;
    const { data, error } = await admin.storage.from(m[1]).createSignedUrl(m[2], 3600);
    if (error || !data?.signedUrl) throw new ErroZapster("midia_indisponivel", 400);
    return data.signedUrl;
  };
  try {
    const z = Zapster.doAmbiente(env);
    while (Date.now() - t0 < limiteMs) {
      // WA_GRUPOS_2: os grupos são pegos antes, senão a fila 1:1 ocupa o ritmo do canal e eles não saem
      const g = await rpc("edge_atend_claim_group_outbound", { p_limit: 10 });
      if (g.code) console.error("atend fila: claim grupos", g.code);
      const r = await rpc("edge_atend_claim_outbound", { p_limit: 10 });
      if (r.code) console.error("atend fila: claim", r.code);
      type Item = { id: string; instancia: string | null; telefone?: string; grupo?: string; texto: string | null; midia: string | null };
      const itens = [...(g.code ? [] : (g.data ?? []) as Item[]), ...(r.code ? [] : (r.data ?? []) as Item[])];
      if (r.code && !itens.length) break;
      if (!itens.length) {
        if (++vazias >= 4) break;      // ~6 s sem nada liberado: o proximo minuto do cron continua
        await pausa(1_500);
        continue;
      }
      vazias = 0;
      for (const m of itens) {
        const destino = m.grupo ? `group:${m.grupo}` : m.telefone ?? "";
        const marcar = (res: Record<string, unknown>) =>
          rpc(m.grupo ? "edge_atend_mark_group_outbound" : "edge_atend_mark_outbound", { [m.grupo ? "p_send_id" : "p_message_id"]: m.id, ...res });
        try {
          if (!m.instancia) throw new ErroZapster("sem_instancia", 400);
          const url = await midiaUrl(m.midia);
          const id = url
            ? await z.enviarImagem(m.instancia, destino, url, m.texto ?? undefined)
            : await z.enviarTexto(m.instancia, destino, m.texto ?? "");
          await marcar({ p_ok: true, p_external_id: id });
          enviadas++;
        } catch (e) {
          const codigo = e instanceof ErroZapster ? e.codigo : "falha_envio";
          await marcar({ p_ok: false, p_error: codigo });
          falhas++;
        }
      }
    }
  } finally {
    filaRodando = false;
  }
  return { enviadas, falhas };
}

// ---------- IA ----------
async function acionarIa(conversaId: string, igrejaId: string, ultimaEntrada: string | null, esperar = true) {
  if (esperar) await pausa(ESPERA_AGRUPAMENTO_MS);
  const rpc = rpcDe(adminClient());
  const vez = await rpc("edge_atend_reserve_ai", { p_conversation_id: conversaId, p_last_inbound: ultimaEntrada });
  if (vez.code || vez.data !== true) return; // chegou mensagem mais nova (ela responde) ou ja ha resposta em andamento
  await responderConversa(rpc, env, conversaId, igrejaId);
  await processarFila(15_000);
}

// ---------- webhook da Zapster ----------
const TIPO_CONEXAO = new Set(["qrcode", "connected", "disconnected", "blocked", "restricted", "restriction_removed"]);
async function webhook(req: Request, segredo: string): Promise<Response> {
  let corpo: unknown;
  try { corpo = await req.json(); } catch { return fail(400, "corpo_invalido"); }
  const rpc = rpcDe(adminClient());
  const k = await rpc("edge_atend_channel_by_hash", { p_hash: await sha256hex(segredo) });
  const canal = k.data as { id: string; igrejaId: string; instancia: string | null } | null;
  if (k.code || !canal) return fail(401, "nao_autorizado");
  const inst = req.headers.get("x-instance-id");
  if (inst && canal.instancia && inst !== canal.instancia) return fail(401, "nao_autorizado");

  const ev = traduzirEvento(corpo, req.headers.get("x-message-id"));
  if (ev.classe === "ignorado") return out(200, { ok: true, ignorado: true });

  if (ev.classe === "conexao") {
    if (!TIPO_CONEXAO.has(ev.tipo)) return out(200, { ok: true, ignorado: true });
    const r = await rpc("edge_atend_channel_event", {
      p_channel_id: canal.id, p_type: ev.tipo, p_external_id: ev.idExterno, p_occurred_at: ev.ocorridoEm, p_data: ev.dados,
    });
    if (r.code) console.error("atend wh: evento", r.code);
    return out(200, { ok: !r.code, resultado: r.data ?? r.code });
  }

  if (ev.evento === "recebida") {
    const r = await rpc("edge_atend_inbound", {
      p_channel_id: canal.id, p_phone: ev.telefone, p_name: ev.nome ?? null, p_external_id: ev.idExterno,
      p_type: ev.tipo, p_body: ev.conteudo ?? "", p_media_ref: ev.midiaUrl ?? null,
    });
    if (r.code) { console.error("atend wh: entrada", r.code); return out(200, { ok: false }); }
    const d = r.data as { duplicada: boolean; conversaId?: string; iaPode?: boolean; ultimaEntrada?: string } | null;
    if (d && !d.duplicada && d.iaPode && d.conversaId) emSegundoPlano(acionarIa(d.conversaId, canal.igrejaId, d.ultimaEntrada ?? null));
    return out(200, { ok: true });
  }

  if (ev.evento === "enviada") {
    const r = await rpc("edge_atend_phone_echo", {
      p_channel_id: canal.id, p_phone: ev.telefone, p_external_id: ev.idExterno, p_body: ev.conteudo ?? "", p_from_phone: ev.origem === "celular",
    });
    if (r.code) console.error("atend wh: eco", r.code);
    return out(200, { ok: !r.code });
  }

  const r = await rpc("edge_atend_delivery", { p_channel_id: canal.id, p_external_id: ev.idExterno, p_status: ev.evento === "lida" ? "read" : "delivered" });
  if (r.code) console.error("atend wh: entrega", r.code);
  return out(200, { ok: !r.code });
}

// ---------- acoes da tela ----------
async function acaoApp(req: Request, b: Json, origin: string | null): Promise<Response> {
  const m = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") || "");
  if (!m) return fail(401, "SESSAO", origin);
  const admin = adminClient();
  const { data: u, error } = await admin.auth.getUser(m[1]);
  if (error || !u?.user) return fail(401, "SESSAO", origin);
  const igrejaId = String(b.igrejaId ?? "");
  if (!RE_UUID.test(igrejaId)) return fail(400, "IGREJA_INVALIDA", origin);
  const comoUsuario = rpcDe(userClient(m[1]));
  const servico = rpcDe(admin);
  const acao = String(b.acao ?? "");

  // erros de permissao/regra vem do banco (FORBIDDEN, NOT_FOUND...); erros da Zapster viram ZAPSTER_<codigo>
  try {
    if (acao === "empurrarFila") {
      const s = await comoUsuario("atend_channel_status", { p_church_id: igrejaId });
      if (s.code) return fail(403, s.code, origin);
      emSegundoPlano(processarFila(15_000));
      return out(200, { ok: true }, origin);
    }

    if (acao === "iaRetomar") {
      const conversaId = String(b.conversaId ?? "");
      if (!RE_UUID.test(conversaId)) return fail(400, "CONVERSA_INVALIDA", origin);
      const r = await comoUsuario("atend_return_to_ai", { p_church_id: igrejaId, p_conversation_id: conversaId });
      if (r.code) return fail(400, r.code, origin);
      // a pessoa ficou sem resposta? a IA continua de onde parou (a reserva garante uma resposta por vez)
      const ctx = await servico("edge_atend_ai_context", { p_conversation_id: conversaId });
      const msgs = ((ctx.data as { mensagens?: { autor: string }[] } | null)?.mensagens ?? []);
      if (msgs.at(-1)?.autor === "contact") emSegundoPlano(acionarIa(conversaId, igrejaId, null, false));
      return out(200, { ok: true }, origin);
    }

    // WA_GRUPOS_1: lista os grupos do numero para a tela escolher; so leitura na Zapster, nada e gravado aqui.
    if (acao === "gruposListar") {
      const g = await comoUsuario("atend_channel_manage", { p_church_id: igrejaId }); // confere conta, igreja e permissao
      if (g.code) return fail(403, g.code, origin);
      const canal = g.data as { instancia: string | null; status: string } | null;
      if (!canal) return fail(404, "SEM_CANAL", origin);
      if (!canal.instancia) return fail(409, "CANAL_SEM_INSTANCIA", origin);
      const grupos = await Zapster.doAmbiente(env).listarGrupos(canal.instancia);
      return out(200, { ok: true, grupos }, origin);
    }

    // WA_GRUPOS_1: libera os grupos escolhidos. A lista e buscada de novo na Zapster (o navegador so manda os ids),
    // e a RPC confere que quem chama e Master/Pastor da igreja.
    if (acao === "gruposLiberar") {
      const ids = (Array.isArray(b.ids) ? b.ids : []).map((x) => String(x).replace(/^group:/, "")).filter((x) => x.length > 0).slice(0, 50);
      if (ids.length === 0) return fail(400, "GRUPOS_VAZIO", origin);
      const g = await comoUsuario("atend_channel_manage", { p_church_id: igrejaId });
      if (g.code) return fail(403, g.code, origin);
      const canal = g.data as { instancia: string | null } | null;
      if (!canal) return fail(404, "SEM_CANAL", origin);
      if (!canal.instancia) return fail(409, "CANAL_SEM_INSTANCIA", origin);
      const todos = await Zapster.doAmbiente(env).listarGrupos(canal.instancia);
      const escolhidos = todos.filter((x) => ids.includes(x.id.replace(/^group:/, "")));
      if (escolhidos.length === 0) return fail(404, "GRUPO_NAO_ENCONTRADO", origin);
      const r = await comoUsuario("atend_wa_group_release", { p_church_id: igrejaId, p: { grupos: escolhidos } });
      if (r.code) return fail(r.code === "PERMISSION_DENIED" ? 403 : 400, r.code, origin);
      return out(200, { ok: true, ...(r.data as Record<string, unknown>) }, origin);
    }

    if (acao === "canalEncerrar") {
      const r = await comoUsuario("atend_channel_deactivate", { p_church_id: igrejaId, p_reason: String(b.motivo ?? "") });
      if (r.code) return fail(400, r.code, origin);
      const inst = (r.data as { instancia?: string | null })?.instancia;
      if (inst) await Zapster.doAmbiente(env).desconectar(inst).catch((e) => console.error("atend: desconectar", (e as Error).message));
      return out(200, { ok: true }, origin);
    }

    if (acao === "canalConectar") {
      const c = await comoUsuario("atend_channel_create", { p_church_id: igrejaId, p_name: String(b.nome ?? ""), p_terms_version: String(b.termoVersao ?? "") });
      if (c.code) return fail(400, c.code, origin);
    } else if (!["canalQr", "canalCodigo", "canalDesconectar"].includes(acao)) {
      return fail(400, "ACAO_DESCONHECIDA", origin);
    }

    const g = await comoUsuario("atend_channel_manage", { p_church_id: igrejaId });
    if (g.code) return fail(403, g.code, origin);
    const canal = g.data as { id: string; instancia: string | null; status: string; webhookOk: boolean } | null;
    if (!canal) return fail(404, "SEM_CANAL", origin);
    const z = Zapster.doAmbiente(env);
    let instancia = canal.instancia;

    // ATEND-CONEXAO-1: canal criado antes dos segredos (ou com falha na Zapster) fica sem instancia/webhook;
    // Gerar QR e Gerar codigo tambem preparam o numero, senao a tela pedia "Conectar WhatsApp" sem ter o botao.
    if (acao === "canalConectar" || (acao !== "canalDesconectar" && (!instancia || !canal.webhookOk))) {
      if (!instancia) {
        const i = await z.criarInstancia(`2gather-${igrejaId.slice(0, 8)}`, canal.id);
        instancia = i.id;
      }
      if (!instancia) return fail(502, "ZAPSTER_SEM_INSTANCIA", origin);
      if (!canal.instancia || !canal.webhookOk) {
        // segredo novo a cada registro: a URL so fica na Zapster; o banco guarda o hash
        const segredo = segredoAleatorio();
        await z.registrarWebhook(instancia, `${URL_SB.replace(/\/$/, "")}/functions/v1/atend/wh/${segredo}`);
        const a = await servico("edge_atend_channel_attach", { p_channel_id: canal.id, p_instance_id: instancia, p_webhook_hash: await sha256hex(segredo) });
        if (a.code) return fail(500, a.code, origin);
      }
    }
    if (!instancia) return fail(409, "CANAL_SEM_INSTANCIA", origin);

    if (acao === "canalDesconectar") {
      await z.desconectar(instancia);
      return out(200, { ok: true }, origin);
    }
    if (acao === "canalCodigo") {
      const numero = String(b.numero ?? "").replace(/\D/g, "");
      if (numero.length < 12 || numero.length > 13) return fail(400, "NUMERO_INVALIDO", origin); // 55 + DDD + numero
      return out(200, { ok: true, codigo: await z.gerarCodigoPareamento(instancia, numero) }, origin);
    }
    const e = await z.iniciarConexao(instancia);
    return out(200, { ok: true, conectado: e.conectado, qrcode: e.qrcode }, origin);
  } catch (e) {
    if (e instanceof ErroZapster) return fail(502, `ZAPSTER_${e.codigo}`, origin);
    console.error("atend app:", acao, (e as Error)?.message ?? "erro");
    return fail(500, "ERRO", origin);
  }
}

// ---------- entrada ----------
Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: headers(origin) });
  if (req.method !== "POST") return fail(405, "METODO", origin);
  try {
    const wh = /\/wh\/([A-Za-z0-9_-]{32,128})\/?$/.exec(new URL(req.url).pathname);
    if (wh) return await webhook(req, wh[1]);

    let b: Json;
    try { b = await req.json(); } catch { return fail(400, "CORPO", origin); }
    if (b.acao === "processarFila") {
      const ok = await rpcDe(adminClient())("edge_atend_check_key", { p_key: req.headers.get("x-atend-chave") ?? "" });
      if (ok.code || ok.data !== true) return fail(401, "nao_autorizado");
      const fila = await processarFila();
      // ATEND_IA_2: depois da fila, aprende com as conversas que a equipe respondeu (vira sugestao para a base, nunca direto)
      emSegundoPlano(aprenderPendentes(rpcDe(adminClient()), env));
      return out(200, { ok: true, ...fila });
    }
    return await acaoApp(req, b, origin);
  } catch (e) {
    console.error("atend:", (e as Error)?.message ?? "erro");
    return fail(500, "ERRO", origin);
  }
});
