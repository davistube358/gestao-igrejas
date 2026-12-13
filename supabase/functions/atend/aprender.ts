// ATEND_IA_2 - aprendizado: le as conversas em que a EQUIPE respondeu e sugere perguntas e respostas para a base.
// Nada entra sozinho: as sugestoes ficam em atend_knowledge_suggestions ate alguem com Gestor do Atendimento aceitar.
// Conversas sensiveis (oracao, aconselhamento) nunca sao lidas aqui (o banco nem entrega). Nunca registra conteudo em log.
import Anthropic from "npm:@anthropic-ai/sdk@1.3.0";
import { MODELO } from "./ia.ts";

type Rpc = (fn: string, args: Record<string, unknown>) => Promise<{ data: any; code: string | null }>;
type Msg = { autor: string; tipo: string; texto: string | null };

// US$ por milhao de tokens (mesmos valores do ia.ts)
const PRECO = { entrada: 0.1, saida: 0.5 };

const FERRAMENTA: Anthropic.Tool = {
  name: "sugerir",
  description: "Entrega as perguntas e respostas genericas que a equipe respondeu nesta conversa (lista vazia se nada servir).",
  input_schema: {
    type: "object",
    properties: {
      itens: {
        type: "array",
        maxItems: 3,
        items: {
          type: "object",
          properties: {
            pergunta: { type: "string", description: "Pergunta como qualquer pessoa faria, sem nome nem dado pessoal (até 300 caracteres)." },
            resposta: { type: "string", description: "Resposta da equipe reescrita de forma geral, só com o que a equipe disse (até 800 caracteres)." },
            tema: { type: "string", description: "Assunto curto: Cultos, Endereço, Kids, GC, Eventos, Batismo, Contribuição, Ministérios, Outros..." },
          },
          required: ["pergunta", "resposta", "tema"],
        },
      },
    },
    required: ["itens"],
  },
};

const SISTEMA = [
  "Você ajuda a montar a base de perguntas e respostas da atendente do WhatsApp de uma igreja.",
  "Leia a conversa abaixo. Encontre as perguntas da pessoa que a EQUIPE (mensagens marcadas EQUIPE) respondeu com uma informação",
  "que serve para qualquer outra pessoa: horários, endereço, como participar de algo, como funciona um evento, documentos que precisa levar, etc.",
  "Regras:",
  "- Use só o que a EQUIPE escreveu. Não use as respostas da ATENDENTE AUTOMÁTICA e não invente nada.",
  "- Escreva de forma geral: sem nomes, telefones, endereços de pessoas, valores pessoais, situações pessoais ou de saúde.",
  "- Não inclua nada sobre oração, aconselhamento, luto, conflitos, dinheiro de alguém ou assuntos íntimos.",
  "- Não repita perguntas que já estão na base (lista abaixo).",
  "- Se a resposta da equipe for só combinação pessoal (\"te ligo amanhã\", \"vou ver para você\"), não serve.",
  "- No máximo 3 itens. Se nada servir, devolva a lista vazia.",
].join("\n");

const ROTULO: Record<string, string> = { contact: "PESSOA", human: "EQUIPE", ai: "ATENDENTE AUTOMÁTICA", system: "AVISO AUTOMÁTICO" };

/** Le uma conversa e grava ate 3 sugestoes. Devolve quantas foram gravadas. */
export async function aprenderConversa(rpc: Rpc, env: (n: string) => string, conversaId: string, igrejaId: string): Promise<number> {
  const chave = env("ANTHROPIC_API_KEY");
  if (!chave) return 0;
  const r0 = await rpc("edge_atend_ai_context", { p_conversation_id: conversaId });
  const ctx = r0.data as { conversa?: { sensivel?: boolean }; base?: { pergunta: string }[]; mensagens?: Msg[] } | null;
  if (r0.code || !ctx || ctx.conversa?.sensivel) return 0;
  const msgs = (ctx.mensagens ?? []).filter((m) => (m.texto ?? "").trim());
  if (!msgs.some((m) => m.autor === "human")) return 0;

  const conversa = msgs.map((m) => `${ROTULO[m.autor] ?? "OUTRO"}: ${(m.texto ?? "").trim().slice(0, 1500)}`).join("\n");
  const jaNaBase = (ctx.base ?? []).map((b) => `- ${b.pergunta}`).join("\n") || "(vazia)";

  const cliente = new Anthropic({ apiKey: chave, maxRetries: 2, timeout: 45_000 });
  let resp: Anthropic.Message;
  try {
    resp = await cliente.messages.create({
      model: MODELO,
      max_tokens: 1500,
      system: SISTEMA,
      tools: [FERRAMENTA],
      tool_choice: { type: "tool", name: "sugerir" },
      messages: [{ role: "user", content: `Perguntas que já estão na base:\n${jaNaBase}\n\nConversa:\n${conversa}` }],
    });
  } catch (e) {
    console.error("atend aprender: falha", e instanceof Anthropic.APIError ? `api_${e.status ?? "erro"}` : "erro");
    return 0;
  }

  const custo = ((resp.usage?.input_tokens ?? 0) * PRECO.entrada + (resp.usage?.output_tokens ?? 0) * PRECO.saida) / 1_000_000;
  const u = await rpc("edge_atend_ai_usage", {
    p_church_id: igrejaId, p_in: resp.usage?.input_tokens ?? 0, p_out: resp.usage?.output_tokens ?? 0, p_cost: Number(custo.toFixed(6)),
  });
  if (u.code) console.error("atend aprender: uso nao registrado", u.code);
  if (resp.stop_reason === "max_tokens" || resp.stop_reason === "refusal") return 0;

  const bloco = resp.content.find((b): b is Anthropic.ToolUseBlock => b.type === "tool_use" && b.name === "sugerir");
  const itens = (bloco?.input as { itens?: unknown })?.itens;
  if (!Array.isArray(itens)) return 0;
  const validos = itens
    .filter((i): i is { pergunta: string; resposta: string; tema?: string } =>
      !!i && typeof i === "object" && typeof (i as any).pergunta === "string" && typeof (i as any).resposta === "string")
    .map((i) => ({ pergunta: i.pergunta.trim().slice(0, 300), resposta: i.resposta.trim().slice(0, 800), tema: String(i.tema ?? "").trim().slice(0, 60) }))
    .filter((i) => i.pergunta.length >= 3 && i.resposta.length >= 1)
    .slice(0, 3);
  if (!validos.length) return 0;
  const g = await rpc("edge_atend_learn_save", { p_conversation_id: conversaId, p_items: validos });
  if (g.code) { console.error("atend aprender: nao gravou", g.code); return 0; }
  return Number(g.data ?? 0);
}

/** Chamado depois da fila (cron de 1 min): pega ate 2 conversas que ja esfriaram e aprende com elas. */
export async function aprenderPendentes(rpc: Rpc, env: (n: string) => string): Promise<number> {
  const r = await rpc("edge_atend_learn_claim", { p_limit: 2 });
  if (r.code) { if (r.code !== "RPC_MISSING") console.error("atend aprender: claim", r.code); return 0; }
  let n = 0;
  for (const c of (r.data ?? []) as { conversaId: string; igrejaId: string }[]) {
    n += await aprenderConversa(rpc, env, c.conversaId, c.igrejaId);
  }
  return n;
}
