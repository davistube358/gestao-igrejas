// ATEND_WA_1 - cerebro da IA do Atendimento WhatsApp. Adaptado do atendente-ia (mesmo dono).
// Le o contexto pelo banco (edge_atend_ai_context), chama o Claude com as ferramentas da igreja e grava a resposta
// em partes na fila (edge_atend_ai_reply). A IA e paga pela igreja (franquia em atend_settings; uso em atend_ai_usage).
// Nunca registra conteudo de mensagem em log (LGPD): so codigos de erro.
import Anthropic from "npm:@anthropic-ai/sdk@1.3.0";

export const MODELO = "claude-haiku-5-5";
const MAX_FERRAMENTAS = 5;
// US$ por milhao de tokens (Haiku 5.5, prompt ate 100 mil tokens); cache: leitura 0,1x e escrita 1,25x da entrada
const PRECO = { entrada: 0.1, saida: 0.5, cacheLeitura: 0.01, cacheEscrita: 0.125 };

export const MENSAGEM_FALHA = "Só um instante, vou pedir para alguém da equipe te responder por aqui, tá bom? 🙏";
const MENSAGEM_EQUIPE = "Vou passar sua mensagem para a equipe, que já te responde por aqui. 🙏";

/** "vou passar para a equipe", "alguem da equipe vai te responder"... (sem acentos) */
const PROMETE_EQUIPE =
  /\bvou (te )?(passar|encaminhar|repassar|levar|verificar|confirmar|checar|ver)\b[^.?!]{0,60}\b(equipe|pastor|lideranca|secretaria)\b|\b(alguem|pessoa) da (equipe|lideranca|secretaria) (ja )?(vai |vao )?(te )?(responde|responder|retorna|retornar|chamar|falar)/;

type Rpc = (fn: string, args: Record<string, unknown>) => Promise<{ data: any; code: string | null }>;
type Msg = { autor: string; tipo: string; texto: string | null };
type Ctx = {
  igreja: { id: string; nome: string; fuso: string; endereco: string | Record<string, string> | null };
  tom: string; agoraLocal: string;
  // ATEND_IA_2: perfil da atendente (Ajustes da IA) e se esta e a primeira resposta da conversa
  perfil?: { nome: string | null; saudacao: string | null; seApresentaComoIa: boolean; emojis: boolean; tamanho: string;
             horarioEquipe: string | null; regrasExtras: string | null };
  primeiraResposta?: boolean;
  conversa: { id: string; status: string; tema: string; sensivel: boolean; contexto: Record<string, unknown> | null };
  contato: { id: string; nome: string | null; conhecido: boolean; recusouAutomaticas: boolean };
  base: { tema: string | null; pergunta: string; resposta: string }[];
  eventos: { nome: string; tipo: string; inicio: string; fim: string | null; local: string | null; descricao: string | null }[];
  mensagens: Msg[];
  // COM_RESP_1: inscrição aberta por um comunicado que esta pessoa aceitou
  inscricao?: Inscricao | null;
  ofertas?: { id: string; titulo: string; mensagem: string }[];
};

type Inscricao = {
  titulo: string; mensagem: string; situacao: string; perguntarQuantidade: boolean; pedirConferencia: boolean;
  opcoes: { id: string; nome: string; valor: number; vagas: number | null }[];
  formasPagamento: string[]; chavePix: string | null; maxParcelas: number; pagarAte: string | null;
  perguntas: { id: string; texto: string; tipo: string; escolhas: string; obrigatoria: boolean }[];
  informacoes: string | null; jaRespondido: Record<string, unknown>;
  cadastro: { conhecido: boolean; pedir: string[] };
};

const MIDIA: Record<string, string> = {
  image: "uma imagem", audio: "um áudio", video: "um vídeo", document: "um documento", sticker: "uma figurinha",
  location: "uma localização", other: "um conteúdo",
};

const TEMAS = ["visitor", "event", "gc", "counseling", "prayer", "other_sensitive", "other"] as const;

const FERRAMENTAS: Anthropic.Tool[] = [
  {
    name: "chamar_equipe",
    description:
      "Passa a conversa para a equipe da igreja (secretaria/pastores), que responde pelo app. Use quando a pessoa pedir para falar " +
      "com alguém, quando a pergunta não estiver nas informações da igreja, para aconselhamento, luto, crise, conflito, assunto " +
      "financeiro pessoal ou qualquer tema delicado. Depois de chamar, avise a pessoa com uma frase curta e não continue o assunto.",
    input_schema: {
      type: "object",
      properties: {
        motivo: { type: "string", description: "Resumo curto e neutro para a equipe, sem detalhes íntimos (até 200 caracteres)." },
        tema: { type: "string", enum: [...TEMAS], description: "counseling/prayer/other_sensitive tornam a conversa sensível (só pastores veem)." },
      },
      required: ["motivo", "tema"],
    },
  },
  {
    name: "registrar_oracao",
    description:
      "Registra um pedido de oração privado para a equipe pastoral e passa a conversa para a equipe. Use quando a pessoa pedir oração. " +
      "Escreva o pedido com as palavras da pessoa, sem acrescentar diagnósticos ou detalhes que ela não deu.",
    input_schema: {
      type: "object",
      properties: { pedido: { type: "string", description: "O pedido de oração (até 1000 caracteres)." } },
      required: ["pedido"],
    },
  },
  {
    name: "salvar_nome",
    description: "Guarda como a pessoa quer ser chamada, quando ela disser o nome e ainda não for conhecida.",
    input_schema: { type: "object", properties: { nome: { type: "string" } }, required: ["nome"] },
  },
];

const FERRAMENTA_INSCRICAO: Anthropic.Tool = {
  name: "registrar_inscricao",
  description:
    "Grava o que a pessoa já respondeu sobre a inscrição em andamento. Chame a cada resposta nova. O sistema calcula o total, " +
    "confere as vagas e diz o que ainda falta. Use confirmar=true só depois que a pessoa disser que o resumo está certo.",
  input_schema: {
    type: "object",
    properties: {
      itens: { type: "array", description: "Lista COMPLETA das opções escolhidas.",
               items: { type: "object", properties: { id: { type: "string" }, qtd: { type: "integer" } }, required: ["id", "qtd"] } },
      respostas: { type: "object", description: "Respostas às perguntas, usando o id da pergunta como chave.", additionalProperties: { type: "string" } },
      pagamento: { type: "string", enum: ["pix", "dinheiro", "cartao", "link"] },
      parcelas: { type: "integer" },
      confirmar: { type: "boolean" },
      dados: { type: "object", description: "Dados de cadastro que a pessoa informou.",
               properties: { nome: { type: "string" }, nascimento: { type: "string", description: "AAAA-MM-DD" }, email: { type: "string" } } },
    },
  },
};

const FERRAMENTA_INICIAR: Anthropic.Tool = {
  name: "iniciar_inscricao",
  description: "Começa a inscrição quando a pessoa disser que quer participar de uma das ofertas abertas.",
  input_schema: { type: "object", properties: { id: { type: "string", description: "id da oferta" } }, required: ["id"] },
};

const PAGAMENTO: Record<string, string> = { pix: "Pix", dinheiro: "dinheiro na secretaria", cartao: "cartão na secretaria", link: "link de pagamento" };

/** COM_RESP_1: roteiro da inscrição. Vai no bloco variável (muda de pessoa para pessoa). */
function blocoInscricao(i: Inscricao): string {
  const reais = (v: number) => `R$ ${Number(v).toFixed(2).replace(".", ",")}`;
  if (i.situacao !== "talking") {
    return [`Inscrição desta pessoa em "${i.titulo}": já ${i.situacao === "waitlist" ? "está na lista de espera" : "foi registrada"}.`,
      `Dados gravados: ${JSON.stringify(i.jaRespondido)}`,
      "Se ela quiser mudar ou cancelar, use chamar_equipe. Nunca diga que o pagamento foi confirmado."].join("\n");
  }
  return [
    `INSCRIÇÃO EM ANDAMENTO: "${i.titulo}". A pessoa aceitou o comunicado; conduza a inscrição.`,
    `Comunicado enviado: ${i.mensagem}`,
    i.informacoes ? `Informações que você pode usar: ${i.informacoes}` : null,
    i.opcoes.length ? "Opções (use o id na ferramenta):\n" + i.opcoes.map((o) => `- id ${o.id}: ${o.nome}${Number(o.valor) > 0 ? `, ${reais(o.valor)}` : ", sem custo"}`).join("\n") : null,
    i.opcoes.length && !i.perguntarQuantidade ? "Não pergunte quantidade: cada opção escolhida vale 1." : null,
    i.perguntas.length ? "Perguntas (na ordem):\n" + i.perguntas.map((q) => `- id ${q.id}: ${q.texto}${q.tipo === "escolha" ? ` (opções: ${q.escolhas})` : ""}${q.tipo === "simnao" ? " (sim ou não)" : ""}${q.obrigatoria ? "" : " (opcional)"}`).join("\n") : null,
    i.formasPagamento.length ? `Formas de pagamento: ${i.formasPagamento.map((f) => PAGAMENTO[f] ?? f).join(", ")}. Até ${i.maxParcelas} parcela(s).${i.pagarAte ? ` Pagar até ${i.pagarAte.split("-").reverse().join("/")}.` : ""}` : null,
    `Já respondido: ${JSON.stringify(i.jaRespondido)}`,
    i.cadastro.pedir.length ? `Cadastro: peça também ${i.cadastro.pedir.join(", ")} e grave em "dados". Não peça CPF, documento nem endereço.`
      : "Cadastro: já está completo; não peça dados pessoais.",
    "Nunca repita para a pessoa dados do cadastro que ela não informou nesta conversa.",
    "Como conduzir: uma pergunta por vez; não repita o que já foi respondido; grave cada resposta com registrar_inscricao.",
    i.pedirConferencia ? "Quando nada faltar, mostre o resumo com o total que a ferramenta devolveu e peça para a pessoa confirmar; só então use confirmar=true."
      : "Quando nada faltar, use confirmar=true.",
    "O total vem da ferramenta: não faça contas, não dê desconto e não prometa vaga antes do registro.",
    "Só informe a chave Pix que a ferramenta devolver depois do registro. Nunca diga que o pagamento foi confirmado (a equipe confere) e nunca peça dados de cartão ou comprovante.",
    "Desconto, devolução, problema de pagamento ou assunto fora deste roteiro: use chamar_equipe.",
  ].filter((l) => l !== null).join("\n");
}

/** ATEND_IA_2: o endereco vem do cadastro da igreja como objeto (rua, numero, bairro...): vira uma linha. */
export function enderecoTexto(e: Ctx["igreja"]["endereco"]): string {
  if (!e) return "";
  if (typeof e === "string") return e.trim();
  const v = (k: string) => String(e[k] ?? "").trim();
  const rua = [v("rua"), v("numero")].filter(Boolean).join(", ");
  const partes = [rua, v("complemento"), v("bairro"), [v("cidade"), v("uf")].filter(Boolean).join("/")].filter(Boolean);
  const cep = v("cep");
  return partes.join(", ") + (cep ? ` (CEP ${cep})` : "");
}

function montarSistema(c: Ctx): Anthropic.TextBlockParam[] {
  const p = c.perfil ?? { nome: null, saudacao: null, seApresentaComoIa: false, emojis: true, tamanho: "curta", horarioEquipe: null, regrasExtras: null };
  const nome = (p.nome ?? "").trim();
  const paragrafos = p.tamanho === "media" ? "no máximo 5 parágrafos curtos" : "no máximo 3 parágrafos curtos";
  const emoji = p.emojis === false ? "não use emojis" : "no máximo um emoji quando fizer sentido";
  const identidade = p.seApresentaComoIa
    ? "Na sua primeira resposta de cada conversa, diga com naturalidade que você é a atendente automática da igreja e que a equipe acompanha as conversas."
    : "Não diga que é uma inteligência artificial a não ser que perguntem; se perguntarem, diga a verdade: é a atendente automática da igreja e a equipe acompanha as conversas.";
  const base = c.base.length
    ? c.base.map((b) => `- ${b.tema ? `[${b.tema}] ` : ""}${b.pergunta}\n  ${b.resposta}`).join("\n")
    : "(nenhuma informação cadastrada ainda)";
  const fmt = (iso: string) => {
    try {
      return new Intl.DateTimeFormat("pt-BR", { timeZone: c.igreja.fuso, weekday: "long", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" })
        .format(new Date(iso));
    } catch { return iso; }
  };
  const eventos = c.eventos.length
    ? c.eventos.map((e) => `- ${e.nome} (${fmt(e.inicio)})${e.local ? ` - ${e.local}` : ""}${e.descricao ? `: ${e.descricao}` : ""}`).join("\n")
    : "(nenhum evento marcado nos próximos 21 dias)";
  const fixo = [
    `Você é ${nome ? `${nome}, ` : ""}a atendente do WhatsApp da igreja ${c.igreja.nome}. Responda em português do Brasil, com tom ${c.tom}.`,
    nome ? `Seu nome é ${nome}. Se perguntarem quem está falando, diga seu nome.` : null,
    `Escreva como uma pessoa da secretaria escreveria no WhatsApp: mensagens curtas (${paragrafos}), sem markdown, ` +
      `sem listas longas, ${emoji}. ${identidade}`,
    p.horarioEquipe ? `Horário de atendimento da equipe: ${p.horarioEquipe}. Quando passar a conversa para a equipe fora desse horário, avise que a resposta vem no próximo horário de atendimento.` : null,
    "",
    "Regras:",
    "1. Use só as informações abaixo e a programação. Se não souber, não invente: diga que vai verificar e use chamar_equipe.",
    "2. Pedido de oração: acolha com uma frase e use registrar_oracao. Não faça aconselhamento.",
    "3. Aconselhamento, luto, crise, conflito familiar, abuso, dívida ou saúde: acolha em uma frase e use chamar_equipe com tema counseling. " +
      "Se houver risco de a pessoa se machucar, diga com carinho para ligar já para o CVV (188, 24 horas, gratuito) ou o SAMU (192) e use chamar_equipe.",
    "4. Nunca peça CPF, documentos, endereço completo, dados bancários, senha ou informação de saúde. Se a pessoa mandar, não repita.",
    "5. Não fale de valores de dízimo e oferta de ninguém, nem confirme se alguém é membro, participa de GC ou de qualquer lista.",
    "6. Visitante ou pessoa querendo conhecer a igreja: dê os horários e o endereço das informações e use chamar_equipe com tema visitor.",
    "7. Quem quiser participar de um GC (grupo nos lares): use chamar_equipe com tema gc.",
    "8. Se a pessoa escrever SAIR, ela deixa de receber mensagens automáticas (lembretes, avisos). Confirme isso em uma frase.",
    "9. Mensagens marcadas [resposta da equipe] foram escritas por uma pessoa da equipe: siga o que ela combinou.",
    "10. Áudio, imagem ou documento: você não consegue abrir; peça com gentileza que a pessoa escreva o que precisa.",
    "",
    `Endereço da igreja: ${enderecoTexto(c.igreja.endereco) || "(não cadastrado)"}`,
    "",
    "Informações da igreja (perguntas e respostas cadastradas pela equipe):",
    base,
    ...(p.regrasExtras ? ["", "Orientações da igreja (valem junto com as regras acima; se alguma entrar em conflito com as regras 1 a 10, valem as regras):", p.regrasExtras] : []),
  ].filter((l) => l !== null).join("\n");
  const variavel = [
    `Agora: ${c.agoraLocal} (fuso ${c.igreja.fuso}).`,
    "Programação dos próximos 21 dias:",
    eventos,
    "",
    c.contato.nome ? `A pessoa se chama ${c.contato.nome}.` : "Ainda não sabemos o nome da pessoa; se fizer sentido, pergunte.",
    c.contato.conhecido ? "A pessoa já está no cadastro da igreja." : "A pessoa não está no cadastro da igreja (pode ser visitante).",
    c.contato.recusouAutomaticas ? "A pessoa pediu para não receber mensagens automáticas." : "",
    c.primeiraResposta && p.saudacao ? `Esta é a sua primeira resposta nesta conversa: comece com a saudação da igreja, "${p.saudacao}", e depois responda o que a pessoa perguntou.` : "",
    c.inscricao ? "\n" + blocoInscricao(c.inscricao) : "",
    c.inscricao?.situacao !== "talking" && c.ofertas?.length
      ? "\nOfertas abertas (se a pessoa quiser participar, use iniciar_inscricao):\n" + c.ofertas.map((o) => `- id ${o.id}: ${o.titulo}. ${o.mensagem}`).join("\n") : "",
  ].filter((l) => l !== "").join("\n");
  // o bloco fixo (regras + base) fica em cache entre as mensagens da mesma igreja
  return [{ type: "text", text: fixo, cache_control: { type: "ephemeral" } }, { type: "text", text: variavel }];
}

/** Historico -> mensagens da API (contato = user; IA, equipe e sistema = assistant). */
function montarMensagens(h: Msg[]): Anthropic.MessageParam[] {
  const out: Anthropic.MessageParam[] = [];
  for (const m of h) {
    const papel = m.autor === "contact" ? "user" : "assistant";
    let corpo = (m.texto ?? "").trim();
    if (m.autor === "contact" && m.tipo !== "text") {
      const aviso = `[a pessoa enviou ${MIDIA[m.tipo] ?? "um conteúdo"}]`;
      corpo = corpo ? `${aviso} ${corpo}` : aviso;
    }
    if (!corpo) continue;
    if (m.autor === "human") corpo = `[resposta da equipe] ${corpo}`;
    if (m.autor === "system") corpo = `[mensagem automática] ${corpo}`;
    const ultima = out.at(-1);
    if (ultima && ultima.role === papel) ultima.content = `${ultima.content}\n${corpo}`;
    else out.push({ role: papel, content: corpo });
  }
  while (out[0]?.role === "assistant") out.shift();
  return out;
}

/** Divide uma resposta longa em ate 3 mensagens (por paragrafo), como uma pessoa faria. */
export function dividirEmPartes(texto: string, maximo = 3): string[] {
  const blocos = texto.split(/\n\s*\n/).map((b) => b.trim()).filter(Boolean);
  if (blocos.length <= 1 || texto.length < 160) return [texto.trim()];
  const partes: string[] = [];
  for (const b of blocos) {
    if (partes.length && (b.length < 60 || /^([-•*]|\d+[.)])\s/.test(b) || partes.length >= maximo)) partes[partes.length - 1] += `\n\n${b}`;
    else partes.push(b);
  }
  return partes;
}

const semAcento = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

/**
 * Gera e grava a resposta da IA. Quem chama ja reservou a vez (edge_atend_reserve_ai).
 * Acoes que tiram a conversa da IA (chamar_equipe, registrar_oracao) rodam DEPOIS de gravar a resposta:
 * a fila so aceita resposta da IA enquanto a conversa esta com ela.
 */
export async function responderConversa(rpc: Rpc, env: (n: string) => string, conversaId: string, igrejaId: string): Promise<string> {
  const r0 = await rpc("edge_atend_ai_context", { p_conversation_id: conversaId });
  const ctx = r0.data as Ctx | null;
  const liberar = () => rpc("edge_atend_ai_reply", { p_conversation_id: conversaId, p_parts: [], p_meta: {} });
  if (r0.code || !ctx) { await liberar(); return "sem_contexto"; }
  const mensagens = montarMensagens(ctx.mensagens ?? []);
  if (mensagens.at(-1)?.role !== "user") { await liberar(); return "sem_mensagem"; }

  const depois: { fn: string; args: Record<string, unknown> }[] = [];
  const usadas: string[] = [];
  let chamouEquipe = false;
  const usos: Anthropic.Usage[] = [];

  const executar = async (nome: string, input: unknown): Promise<Record<string, unknown>> => {
    const i = (input && typeof input === "object" ? input : {}) as Record<string, unknown>;
    usadas.push(nome);
    if (nome === "chamar_equipe") {
      const tema = TEMAS.includes(i.tema as typeof TEMAS[number]) ? String(i.tema) : "other";
      if (!chamouEquipe) depois.push({ fn: "edge_atend_need_human", args: { p_conversation_id: conversaId, p_reason: String(i.motivo ?? "").slice(0, 200), p_topic: tema } });
      chamouEquipe = true;
      return { ok: true, mensagem: "A equipe foi avisada. Diga à pessoa, em uma frase, que alguém da equipe responde por aqui." };
    }
    if (nome === "registrar_oracao") {
      const pedido = String(i.pedido ?? "").trim().slice(0, 1000);
      if (pedido.length < 3) return { erro: "pedido_vazio", mensagem: "Pergunte qual é o pedido de oração." };
      if (!chamouEquipe) depois.push({ fn: "edge_atend_prayer", args: { p_conversation_id: conversaId, p_text: pedido } });
      chamouEquipe = true;
      return { ok: true, mensagem: "Pedido registrado para a equipe pastoral. Diga que a equipe vai orar e pode falar com ela por aqui." };
    }
    if (nome === "salvar_nome") {
      const r = await rpc("edge_atend_contact_name", { p_conversation_id: conversaId, p_name: String(i.nome ?? "").slice(0, 120) });
      return r.code ? { erro: "nao_salvou" } : { ok: true };
    }
    if (nome === "iniciar_inscricao") {
      const r = await rpc("edge_atend_com_start", { p_conversation_id: conversaId, p_root: String(i.id ?? "") });
      return r.code ? { erro: r.code, mensagem: "Não foi possível começar. Use chamar_equipe." }
        : { ok: true, inscricao: blocoInscricao(r.data as Inscricao) };
    }
    if (nome === "registrar_inscricao") {
      const r = await rpc("edge_atend_com_register", { p_conversation_id: conversaId, p: i });
      return r.code ? { erro: r.code, mensagem: "Não foi gravado. Confira os dados com a pessoa ou use chamar_equipe." } : (r.data as Record<string, unknown>);
    }
    return { erro: "ferramenta_desconhecida" };
  };

  let partes: string[] = [];
  let falhou = false;
  try {
    const chave = env("ANTHROPIC_API_KEY");
    if (!chave) throw new Error("sem_chave");
    const cliente = new Anthropic({ apiKey: chave, maxRetries: 2, timeout: 45_000 });
    const system = montarSistema(ctx);
    let chamadas = 0;
    let resp: Anthropic.Message;
    for (;;) {
      resp = await cliente.messages.create({
        model: MODELO,
        max_tokens: 2048,
        system,
        tools: [...FERRAMENTAS, ...(ctx.ofertas?.length ? [FERRAMENTA_INICIAR] : []),
          ...(ctx.inscricao?.situacao === "talking" || ctx.ofertas?.length ? [FERRAMENTA_INSCRICAO] : [])],
        tool_choice: chamadas >= MAX_FERRAMENTAS ? { type: "none" } : { type: "auto" },
        output_config: { effort: "low" },
        messages: mensagens,
      });
      usos.push(resp.usage);
      if (resp.stop_reason === "refusal") throw new Error("recusa");
      if (resp.stop_reason !== "tool_use") break;
      // devolve a resposta inteira (inclusive blocos de raciocinio) sem alterar
      mensagens.push({ role: "assistant", content: resp.content });
      const resultados: Anthropic.ToolResultBlockParam[] = [];
      for (const b of resp.content) {
        if (b.type !== "tool_use") continue;
        chamadas++;
        const c = chamadas > MAX_FERRAMENTAS ? { erro: "limite_de_ferramentas", mensagem: "Responda com o que já tem." } : await executar(b.name, b.input);
        resultados.push({ type: "tool_result", tool_use_id: b.id, content: JSON.stringify(c), is_error: "erro" in c });
      }
      mensagens.push({ role: "user", content: resultados });
    }
    const texto = resp.content.filter((b): b is Anthropic.TextBlock => b.type === "text").map((b) => b.text).join("\n").trim();
    // trava: prometeu passar para a equipe sem chamar a ferramenta -> chama aqui
    if (!chamouEquipe && PROMETE_EQUIPE.test(semAcento(texto))) {
      depois.push({ fn: "edge_atend_need_human", args: { p_conversation_id: conversaId, p_reason: "A atendente disse que a equipe vai responder.", p_topic: "other" } });
      chamouEquipe = true;
    }
    partes = dividirEmPartes(texto || (chamouEquipe ? MENSAGEM_EQUIPE : ""));
  } catch (e) {
    falhou = true;
    console.error("atend ia: falha", e instanceof Anthropic.APIError ? `api_${e.status ?? "erro"}` : (e as Error).message);
    partes = [MENSAGEM_FALHA];
    depois.length = 0;
    depois.push({ fn: "edge_atend_need_human", args: { p_conversation_id: conversaId, p_reason: "A atendente automática não conseguiu responder.", p_topic: "other" } });
  }

  const meta = { modelo: MODELO, ferramentas: usadas, falhou, contexto: { ...(ctx.conversa.contexto ?? {}), ultimaIa: new Date().toISOString() } };
  const gravou = await rpc("edge_atend_ai_reply", { p_conversation_id: conversaId, p_parts: partes.filter(Boolean), p_meta: meta });
  if (gravou.code) console.error("atend ia: resposta nao gravada", gravou.code);
  for (const a of depois) {
    const r = await rpc(a.fn, a.args);
    if (r.code) console.error("atend ia:", a.fn, r.code);
  }
  if (usos.length) {
    const s = usos.reduce((t, u) => ({
      e: t.e + (u.input_tokens ?? 0), s: t.s + (u.output_tokens ?? 0),
      l: t.l + (u.cache_read_input_tokens ?? 0), w: t.w + (u.cache_creation_input_tokens ?? 0),
    }), { e: 0, s: 0, l: 0, w: 0 });
    const custo = (s.e * PRECO.entrada + s.s * PRECO.saida + s.l * PRECO.cacheLeitura + s.w * PRECO.cacheEscrita) / 1_000_000;
    const u = await rpc("edge_atend_ai_usage", { p_church_id: igrejaId, p_in: s.e + s.l + s.w, p_out: s.s, p_cost: Number(custo.toFixed(6)) });
    if (u.code) console.error("atend ia: uso nao registrado", u.code);
  }
  return falhou ? "falhou" : (chamouEquipe ? "respondeu_e_chamou_equipe" : "respondeu");
}
