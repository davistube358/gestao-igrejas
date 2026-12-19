// ATEND_WA_1 - adaptador da Zapster (conexao nao oficial por QR). Unico arquivo que conhece a API da Zapster.
// Adaptado do projeto atendente-ia (mesmo dono). Documentacao: https://developer.zapsterapi.com/llms.txt
// O token (segredo ZAPSTER_API_TOKEN da Edge) nunca sai daqui: nao vai para o navegador, para URL nem para log.

const BASE = "https://api.zapsterapi.com/v1";

/** Eventos que a Edge pede para a Zapster entregar no webhook de cada instancia. */
export const EVENTOS_ASSINADOS = [
  "instance.qrcode", "instance.connected", "instance.disconnected", "instance.forbidden",
  "instance.restricted", "instance.restriction_lifted",
  "message.received", "message.sent", "message.delivered", "message.read",
] as const;

export class ErroZapster extends Error {
  constructor(public codigo: string, public status = 502) { super(codigo); }
}

export type Instancia = { id: string; name: string; status: "connected" | "disconnected" | "offline"; qrcode?: string | null };

export type Evento =
  | { classe: "conexao"; tipo: "qrcode" | "connected" | "disconnected" | "blocked" | "restricted" | "restriction_removed";
      idExterno: string | null; ocorridoEm: string; dados: Record<string, unknown> }
  | { classe: "mensagem"; evento: "recebida" | "enviada" | "entregue" | "lida"; idExterno: string; telefone: string;
      nome?: string; tipo: string; conteudo: string; midiaUrl?: string; origem?: "celular" | "api" }
  | { classe: "ignorado"; tipoOriginal: string };

const pausa = (ms: number) => new Promise((ok) => setTimeout(ok, ms));
const txt = (v: unknown) => (typeof v === "string" && v.length > 0 ? v : undefined);
const obj = (v: unknown): Record<string, unknown> => (v && typeof v === "object" ? (v as Record<string, unknown>) : {});

// A Zapster aceita 3 requisicoes por segundo por token.
let proximaChamada = 0;
async function respeitarLimite() {
  const agora = Date.now();
  const espera = Math.max(0, proximaChamada - agora);
  proximaChamada = Math.max(agora, proximaChamada) + 350;
  if (espera > 0) await pausa(espera);
}

// tipos do WhatsApp -> msg_type da tabela app.atend_messages
const TIPOS: Record<string, string> = {
  text: "text", image: "image", audio: "audio", ptt: "audio", voice: "audio", video: "video", gif: "video",
  document: "document", file: "document", location: "location", sticker: "sticker",
};

function ehGrupo(p: Record<string, unknown>) {
  const id = txt(p.id) ?? "";
  return p.type === "group" || id.startsWith("group") || id.includes("@g.us");
}

/** Evento da Zapster -> formato da Edge. Grupos e respostas a status sao ignorados. */
export function traduzirEvento(corpo: unknown, idNotificacao: string | null): Evento {
  const ev = obj(corpo);
  const tipo = txt(ev.type) ?? "";
  const d = obj(ev.data);
  const motivo = obj(d.reason);
  const base = { classe: "conexao" as const, idExterno: idNotificacao, ocorridoEm: txt(ev.created_at) ?? new Date().toISOString() };
  switch (tipo) {
    case "instance.qrcode": return { ...base, tipo: "qrcode", dados: { qrcode: txt(d.qrcode) } };
    case "instance.connected": return { ...base, tipo: "connected", dados: { numero: txt(d.phone_number) ?? txt(d.id) } };
    case "instance.disconnected": return { ...base, tipo: "disconnected", dados: { motivo: txt(motivo.code) } };
    case "instance.forbidden": return { ...base, tipo: "blocked", dados: { motivo: "forbidden" } };
    case "instance.restricted": return { ...base, tipo: "restricted", dados: { motivo: txt(motivo.code), ate: txt(d.until) ?? null } };
    case "instance.restriction_lifted": return { ...base, tipo: "restriction_removed", dados: {} };
    case "message.received": case "message.sent": case "message.delivered": case "message.read": break;
    default: return { classe: "ignorado", tipoOriginal: tipo };
  }
  const ignorar = { classe: "ignorado" as const, tipoOriginal: tipo };
  const dest = obj(d.recipient), rem = obj(d.sender);
  if (ehGrupo(dest) || ehGrupo(rem)) return ignorar;
  const c = obj(d.content);
  if (obj(obj(c.quoted).content).origin === "status") return ignorar;
  const evento = ({ "message.received": "recebida", "message.sent": "enviada", "message.delivered": "entregue", "message.read": "lida" } as const)[tipo];
  const pessoa = evento === "recebida" ? rem : dest;
  const telefone = (txt(pessoa.id) ?? "").replace(/\D/g, "");
  const idExterno = txt(d.id);
  if (!idExterno || telefone.length < 8) return ignorar;
  const botao = obj(c.button_reply ?? d.button_reply), opcao = obj(c.list_reply ?? d.list_reply), local = obj(c.location);
  const textoLocal = [txt(local.name), txt(local.address)].filter(Boolean).join(" - ");
  return {
    classe: "mensagem", evento, idExterno, telefone,
    nome: evento === "recebida" ? txt(rem.name) : undefined,
    tipo: TIPOS[txt(d.type) ?? ""] ?? "other",
    conteudo: txt(botao.label) ?? txt(opcao.title) ?? txt(c.text) ?? textoLocal,
    midiaUrl: txt(obj(c.media).url),
    origem: evento === "enviada" ? (d.origin === "whatsapp" ? "celular" : "api") : undefined,
  };
}

export class Zapster {
  constructor(private token: string) {}

  static doAmbiente(env: (n: string) => string): Zapster {
    const t = env("ZAPSTER_API_TOKEN");
    if (!t) throw new ErroZapster("token_ausente", 500);
    return new Zapster(t);
  }

  private async chamar<T>(metodo: string, caminho: string, corpo?: unknown): Promise<T> {
    for (let tentativa = 1; ; tentativa++) {
      await respeitarLimite();
      const r = await fetch(`${BASE}${caminho}`, {
        method: metodo,
        headers: { Authorization: `Bearer ${this.token}`, ...(corpo === undefined ? {} : { "Content-Type": "application/json" }) },
        body: corpo === undefined ? undefined : JSON.stringify(corpo),
        signal: AbortSignal.timeout(15_000),
      });
      if (r.status === 429 && tentativa < 4) {
        const espera = Number(r.headers.get("retry-after")) || 2 ** tentativa;
        await r.body?.cancel();
        await pausa(Math.min(espera, 10) * 1000);
        continue;
      }
      if (!r.ok) {
        // so o codigo do erro sobe; o corpo pode ter dados pessoais
        const e = obj(await r.json().catch(() => ({})));
        const p = obj(Array.isArray(e.errors) ? e.errors[0] : undefined);
        throw new ErroZapster(txt(e.code) ?? txt(p.code) ?? `http_${r.status}`, r.status === 404 ? 404 : 502);
      }
      const bruto = r.status === 204 ? "" : await r.text();
      if (!bruto.trim()) return undefined as T;
      try { return JSON.parse(bruto) as T; } catch { return undefined as T; }
    }
  }

  obterInstancia(id: string) { return this.chamar<Instancia>("GET", `/wa/instances/${encodeURIComponent(id)}`); }
  criarInstancia(nome: string, chave: string) {
    return this.chamar<Instancia>("POST", "/wa/instances", { name: nome.slice(0, 64), lookup_key: chave });
  }
  registrarWebhook(id: string, url: string) {
    return this.chamar<{ id: string }>("POST", `/wa/instances/${encodeURIComponent(id)}/webhooks`,
      { name: "2Gather Atendimento", url, events: EVENTOS_ASSINADOS, enabled: true });
  }
  async gerarCodigoPareamento(id: string, numero: string): Promise<string> {
    const r = await this.chamar<{ pairing_code: string }>("POST", `/wa/instances/${encodeURIComponent(id)}/pairing-code`, { phone_number: numero });
    if (!r?.pairing_code) throw new ErroZapster("resposta_vazia");
    return r.pairing_code;
  }
  /** Desconecta o numero (rota /disconnect conferida no atendente-ia em 2026-11-11). Ja desconectada = ok. */
  async desconectar(id: string): Promise<void> {
    try { await this.chamar("POST", `/wa/instances/${encodeURIComponent(id)}/disconnect`); }
    catch (e) { if (e instanceof ErroZapster && e.codigo === "instance_disconnected") return; throw e; }
  }
  /** Deixa a instancia pronta para conectar e devolve o QR atual (os seguintes chegam pelo webhook). */
  async iniciarConexao(id: string): Promise<{ conectado: boolean; qrcode: string | null }> {
    let i = await this.obterInstancia(id);
    if (i.status === "connected") return { conectado: true, qrcode: null };
    if (i.status === "offline") {
      await this.chamar("POST", `/wa/instances/${encodeURIComponent(id)}/power-on`);
      i = await this.obterInstancia(id);
    } else if (!i.qrcode) {
      await this.chamar("POST", `/wa/instances/${encodeURIComponent(id)}/restart`);
      i = await this.obterInstancia(id);
    }
    return { conectado: i.status === "connected", qrcode: i.qrcode ?? null };
  }
  async enviarTexto(instancia: string, destino: string, texto: string): Promise<string> {
    const r = await this.chamar<{ message_id: string }>("POST", "/wa/messages", { instance_id: instancia, recipient: destino, text: texto });
    if (!r?.message_id) throw new ErroZapster("resposta_vazia");
    return r.message_id;
  }
  async enviarImagem(instancia: string, destino: string, url: string, legenda?: string): Promise<string> {
    const r = await this.chamar<{ message_id: string }>("POST", "/wa/messages",
      { instance_id: instancia, recipient: destino, media: legenda ? { url, caption: legenda } : { url } });
    if (!r?.message_id) throw new ErroZapster("resposta_vazia");
    return r.message_id;
  }
  /**
   * WA_GRUPOS_1: grupos da instancia (GET /wa/instances/{id}/groups, conferido na OpenAPI em 2026-12-18).
   * So id, nome e total sobem; descricao, dono e convite ficam de fora. 403 not_allowed = plano sem API de grupos.
   * So serve para ENVIAR: o webhook continua ignorando tudo que vem de grupo.
   */
  async listarGrupos(instancia: string): Promise<{ id: string; nome: string; total: number; avisos: boolean }[]> {
    const r = await this.chamar<unknown>("GET", `/wa/instances/${encodeURIComponent(instancia)}/groups`);
    if (!Array.isArray(r)) return [];
    const lista: { id: string; nome: string; total: number; avisos: boolean }[] = [];
    for (const item of r) {
      const g = obj(item);
      const id = txt(g.id);
      if (!id) continue;
      lista.push({ id, nome: (txt(g.name) ?? "").slice(0, 120), total: Number(g.total_participants) || 0, avisos: g.is_announcement === true });
    }
    return lista;
  }
}
