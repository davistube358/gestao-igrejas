// 2Gather - Edge Function "auth": login por usuario, cadastro, senha e sessoes.
// Implantar com "Verify JWT" DESLIGADO. As acoes publicas nao trazem JWT e as protegidas sao conferidas aqui.
// Nunca registre em log o corpo da requisicao nem a resposta: ha senhas.
// B63 (LGPD-1): acao publica "politica"; cadastro grava o aceite na mesma transacao
//   (edge_create_access_request_with_consent, D1b); acao protegida "anonimizarConta" (D9/D10).
// CONFIG_1: acao publica "configPublica" (nome, cor e imagens da igreja para a tela de login).
// PERFIS_1: acao publica "perfisCadastro" (lista do cadastro definida pelo master); "cadastro" aceita perfilExtra (ministerio/funcao).
// CAD_IGREJA_1: acao publica "igrejasCadastro" (igrejas que aceitam cadastro). cadastro, gcsPublico, politica, perfisCadastro e
//   configPublica aceitam igrejaId; sem igrejaId, a igreja configurada (DEFAULT_CHURCH_ID), como antes. igrejaId diferente so vale
//   se o banco confirmar (edge_signup_church_ok: ativa, marcada pelo master e com politica publicada).
// PERFIS_2: perfisCadastro devolve tambem niveis, perfis (com escopo) e listaMinisterios; cadastro aceita perfis[]
//   ({codigo, ministerioId}) e grava por edge_create_access_request_with_consent_v3. Sem o PERFIS_2 no banco, como antes.
// MULTI-1: configPublica aceita "igreja" (slug do link da igreja) e devolve igrejaId. Sem slug, como antes.
// EMAIL-1: cadastro cria a conta com e-mail NAO confirmado e envia o e-mail de confirmacao (Supabase Auth); login de quem
//   nao confirmou devolve EMAIL_NAO_CONFIRMADO; acoes publicas "usuarioDisponivel" (com sugestoes livres),
//   "reenviarConfirmacao" (usuario + senha) e "despacharEmails" (envia a fila app.outbound_messages pela API do Resend:
//   segredos RESEND_API_KEY e MAIL_FROM); "recuperar" tambem manda o link de nova senha (e-mail ou usuario).
//   APP_URL (opcional): endereco do app nos links (padrao https://2gather.app.br/app/).
// CAD_MIN_1: perfisCadastro devolve porMinisterio; cadastro aceita ministerios[] ({ministerioId, lider}) e grava pela _v4.
// CAD_LIDER_1: cadastro aceita gcLider (true/false: lider ou participante do GC pedido) e grava pela _v5; sem ela, pela _v4.
// CAD-EMAIL-1: cadastro com e-mail que ja tem conta de login devolve EMAIL_IN_USE com mensagem clara.
// CAD_RECUSA_1: se essa conta e de um pedido recusado/cancelado (sem conta no app), e reaproveitada (edge_signup_reuse_auth).
// LV_VISITA_1: acao protegida "geoLV" (igrejaId, pessoaId): posicao da casa do Lar de Vida pelo OpenStreetMap (Nominatim, gratis,
//   sem chave). O banco confere, com o JWT de quem chamou, se a pessoa pode registrar visitas da casa (v39_lv_endereco_geo) e
//   devolve o endereco vigente; a coordenada e gravada so pela chave secreta (edge_lv_geo_salvar), uma vez por endereco.
//   Vai ao OSM so o endereco (rua, numero, cidade, UF, CEP), nunca o nome. Politica do Nominatim: User-Agent proprio, 1 por vez.
// USU_GESTAO_1: acoes protegidas "pedidoEmail", "pedidoReenviar" (cadastro aguardando: troca o e-mail e reenvia a confirmacao),
//   "identidadeUsuario" (usuario e e-mail de login) e "excluirUsuario" (revoga a conta e libera o e-mail; nada e apagado).
// LOGIN-GOOGLE-1: acoes "googleEntrar" e "cadastroGoogle", com o JWT da sessao do Google (Supabase Auth, provider google).
//   Conta que ja existe e vinculou o Google no app (linkIdentity) entra pelo googleEntrar, mesmo com outro e-mail.
//   Conta ativa entra; sem conta, o front abre o Solicitar acesso e o pedido vai para a aprovacao, sem senha e sem e-mail de
//   confirmacao. O cadastro com senha (acao "cadastro") continua igual; a gravacao do pedido virou gravarPedido (comum aos dois).
// LOGIN_GOOGLE_1 (banco): a situacao do pedido da conta Google vem de app.edge_google_pedido (a Edge nao tem SELECT na tabela).
// ESQUECI-USUARIO-1: "recuperar" manda pelo Resend um e-mail com o usuario de login e o link de nova senha (generateLink);
//   sem Resend, conta nao ativa ou falha, volta ao e-mail padrao do Supabase. Limite: 1 e-mail a cada 2 min por conta.
// GOOGLE-VINCULAR-1: acao "googleVincular" (JWT do Google + usuario e senha): conta Google de outro e-mail passa para a
//   conta que ja existe; o usuario Auth vazio que o Google criou e apagado (so ele). Ver aGoogleVincular.
// SENHA-TEMP-1: "redefinirSenha" aceita enviarEmail (true): manda a senha temporaria direto pelo Resend para o e-mail de login
//   (a senha nao passa pela fila app.outbound_messages, para nao ficar gravada no banco). Devolve usuario, email e emailEnviado.
//   Falha no e-mail nao desfaz a troca: a senha continua na resposta para o gestor enviar por WhatsApp.
// CONVITE_APP_1: acoes publicas "conviteVer" (token do link: primeiro nome, igreja e nivel) e "conviteAceitar" (token +
//   usuario, e-mail, senha e aceite da politica): cria a conta de login e o banco liga a conta a pessoa JA cadastrada
//   (app.edge_invite_accept), aprovada por quem convidou. O token so trafega aqui; o banco guarda o hash SHA-256.
//   E-mail digitado pela pessoa: conta com e-mail NAO confirmado + e-mail de confirmacao (mesma regra do cadastro, EMAIL-1).
import { createClient } from "npm:@supabase/supabase-js@2";

type Json = Record<string, unknown>;
type Dep = { createClient: typeof createClient; env: (n: string) => string };

const dep: Dep = {
  createClient,
  env: (n: string) => (typeof Deno !== "undefined" ? (Deno.env.get(n) ?? "") : ((globalThis as any).__env?.[n] ?? "")),
};
export function __setDeps(d: Partial<Dep>) { Object.assign(dep, d); }

const first = (...names: string[]) => { for (const n of names) { const v = dep.env(n); if (v) return v; } return ""; };

// ---------- mensagens (as do v38, quando existem) ----------
const M = {
  informe: "Informe usuário e senha.",
  bloqueioTotal: "Conta bloqueada por muitas senhas erradas. Toque em “Esqueci minha senha” ou fale com o Master da sua igreja.",
  muitas: "Muitas tentativas. Aguarde alguns minutos e tente de novo.",
  tempVencida: "Sua senha temporária venceu. Toque em “Esqueci a senha ou o usuário” ou peça outra à liderança.",
  bloqueio: "Muitas tentativas. Aguarde 10 minutos e tente de novo.",
  invalido: "Usuário ou senha incorretos.",
  pendente: "Seu cadastro ainda está aguardando aprovação.",
  recusado: "Seu cadastro não foi aprovado. Fale com a liderança.",
  bloqueado: "Usuário bloqueado. Fale com a liderança.",
  usuarioFormato: "Usuário deve ter de 3 a 30 caracteres: letras, números, ponto, hífen ou _.",
  nome: "Informe o nome completo.",
  senhaMin: "A senha precisa ter pelo menos 8 caracteres.",
  aceite: "Para se cadastrar é preciso ler e aceitar a Política de Privacidade.",
  email: "Informe um e-mail válido — ele é usado para recuperar a senha.",
  usuarioExiste: "Este usuário já existe. Escolha outro.",
  muitosPendentes: "Muitos cadastros pendentes. Tente mais tarde.",
  cadastroGenerico: "Não foi possível concluir o cadastro. Se você já se cadastrou, aguarde a aprovação ou procure a liderança.",
  semPermissao: "Sem permissão.",
  naoEncontrado: "Usuário não encontrado.",
  outraIgreja: "Esta pessoa também tem acesso a outra igreja. Peça para ela usar “Esqueci minha senha” na tela de entrada.",
  masterReset: "Somente o master redefine a senha de outro master.",
  masterSessoes: "Somente o master encerra sessões de outro master.",
  masterCorrigir: "Somente o master corrige o cadastro de outro master.",
  loginCorrecao: "Usuário de acesso: 3 a 30 caracteres, sem espaços ou acentos.",
  emailEmUso: "Este e-mail já está em uso por outra conta.",
  emailJaCadastrado: "Este e-mail já tem um cadastro no 2Gather. Use outro e-mail ou, se o cadastro for seu, entre com seu usuário ou toque em “Esqueci a senha ou o usuário”.",
  emailGoogleSemPedido: "Este e-mail já entrou com o Google, mas o pedido de acesso não foi concluído. Volte ao login, toque em “Entrar com Google” e preencha o “Solicitar acesso”.",
  senhaAtual: "Senha atual incorreta.",
  senhaNova: "Nova senha inválida. Use pelo menos 8 caracteres.",
  esqueci: "Se houver cadastro com esse e-mail ou usuário, enviamos um link para o e-mail cadastrado criar uma senha nova (confira também o spam). O pedido também foi registrado para a liderança.",
  emailNaoConfirmado: "Confirme seu e-mail para entrar: abra a mensagem que enviamos no cadastro e toque no link. Não encontrou? Use o botão para reenviar.",
  identificador: "Informe o e-mail ou o usuário.",
  erroGeral: "Não foi possível concluir agora. Tente novamente.",
  config: "Serviço indisponível no momento.",
  instavel: "O sistema está instável agora. Sua senha não foi recusada: tente de novo em 1 minuto.",
  politicaAtualizada: "A Política de Privacidade foi atualizada. Abra a política, leia a versão atual e aceite de novo para concluir o cadastro.",
  politicaAusente: "O cadastro está temporariamente indisponível: a Política de Privacidade ainda não foi publicada. Tente mais tarde.",
  anonNaoAtivo: "A anonimização da conta ainda não está ativada no servidor.",
  pedidoNaoEncontrado: "Pedido de anonimização concluído não encontrado.",
  igrejaIndisponivel: "Esta igreja não está recebendo cadastros pelo app. Escolha outra ou fale com a liderança.",
};

const RE_USER = /^[a-z0-9._-]{3,30}$/;
const RE_MAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const RE_CODIGO = /^[a-z][a-z0-9_]{0,39}$/; // PERFIS_1: codigo de perfil (access_profiles.code)
const RE_SLUG = /^[a-z0-9][a-z0-9-]{1,79}$/; // MULTI-1: slug da igreja (app.churches.slug)
const RE_VERSAO = /^\S[\s\S]{0,39}$/; // mesma faixa da coluna version (1 a 40 caracteres)
const RE_TOKEN = /^[0-9a-f]{64}$/; // CONVITE_APP_1: token do link do convite
const BUCKET_FOTOS = "person-photos";
const BUCKET_MEDIA = "2gather-media"; // CONFIG_1: logo, ícone e favicon da igreja em <igreja>/branding/
const BAN_DURACAO = "876000h"; // ~100 anos: a conta Auth fica banida, nao e apagada (D10)

// ---------- utilitarios ----------
function allowedOrigin(origin: string | null): string {
  if (!origin) return "";
  const lista = (first("ALLOWED_ORIGINS") || "https://2gather-e1f.pages.dev").split(",").map((x) => x.trim()).filter(Boolean);
  if (lista.includes(origin)) return origin;
  if (/^https:\/\/[a-z0-9-]+\.2gather-e1f\.pages\.dev$/.test(origin)) return origin;
  if (/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return origin;
  return "";
}
function corsHeaders(origin: string | null): Record<string, string> {
  const o = allowedOrigin(origin);
  const h: Record<string, string> = {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "Vary": "Origin",
  };
  if (o) {
    h["Access-Control-Allow-Origin"] = o;
    h["Access-Control-Allow-Headers"] = "authorization, x-client-info, apikey, content-type";
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  return h;
}
const out = (status: number, body: Json, origin: string | null) => new Response(JSON.stringify(body), { status, headers: corsHeaders(origin) });
const fail = (status: number, erro: string, origin: string | null, extra: Json = {}) => out(status, { ok: false, erro, ...extra }, origin);

async function sha256hex(txt: string): Promise<string> {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(txt));
  return Array.from(new Uint8Array(b)).map((x) => x.toString(16).padStart(2, "0")).join("");
}
async function fingerprint(req: Request): Promise<string> {
  const ip = (req.headers.get("x-forwarded-for") || "").split(",")[0].trim();
  return (await sha256hex(ip + "|" + (req.headers.get("user-agent") || ""))).slice(0, 32);
}
const norm = (s: unknown) => String(s ?? "").toLowerCase().trim();

// SENHA_BANCO_1: limite de tentativas por IP e por identificador (contagem no banco, so hash). Sem a funcao no banco
//   ou com erro, deixa passar (o login nao pode parar por causa do contador).
async function ipHash(req: Request): Promise<string> {
  const ip = (req.headers.get("cf-connecting-ip") || (req.headers.get("x-forwarded-for") || "").split(",")[0]).trim();
  return (await sha256hex("ip|" + ip)).slice(0, 32);
}
async function dentroDoLimite(c: Clients, bucket: string, max: number, segundos: number, registrar: boolean): Promise<boolean> {
  const r = await rpc(c.admin, "edge_rate_check", { p_bucket: bucket, p_max: max, p_window: segundos, p_hit: registrar });
  return r.code ? true : r.data !== false;
}
// senha errada: conta no IP e no usuario informado (inclui cadastro pendente, que nao tem bloqueio de conta)
async function chavesLogin(req: Request, usuario: string): Promise<[string, string]> {
  return ["login:ip:" + await ipHash(req), "login:id:" + (await sha256hex(usuario)).slice(0, 32)];
}
// por IP vale para todos; por usuario so para quem ainda nao tem conta (cadastro pendente): a conta tem o bloqueio proprio
async function loginPermitido(c: Clients, k: [string, string]): Promise<boolean> {
  return await dentroDoLimite(c, k[0], 60, 900, false);
}
async function semContaPermitido(c: Clients, k: [string, string]): Promise<boolean> {
  return await dentroDoLimite(c, k[1], 5, 600, false);
}
async function loginErrou(c: Clients, k: [string, string]) {
  await dentroDoLimite(c, k[0], 60, 900, true);
  await dentroDoLimite(c, k[1], 5, 600, true);
}

function tempPassword(): string {
  const abc = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"; // sem 0 O 1 l I
  for (;;) {
    const bytes = crypto.getRandomValues(new Uint8Array(40));
    let p = "";
    for (const b of bytes) { if (b < 224 && p.length < 10) p += abc[b % abc.length]; }
    if (p.length === 10 && /[a-z]/.test(p) && /[A-Z]/.test(p) && /[0-9]/.test(p)) return p;
  }
}

// ---------- LOGIN_AVISO_1: aviso de quantas tentativas faltam e ate quando fica bloqueado ----------
const horaBR = (iso: unknown) => new Date(String(iso)).toLocaleTimeString("pt-BR", { timeZone: "America/Sao_Paulo", hour: "2-digit", minute: "2-digit" });
function msgBloqueado(ate: unknown): string {
  return "Acesso bloqueado por 10 minutos após 5 senhas erradas." + (ate ? " Tente de novo depois das " + horaBR(ate) + "." : "")
    + " Se não lembra a senha, toque em “Esqueci a senha ou o usuário”.";
}
function msgRestam(restam: number, semVolta: boolean): string {
  const fim = semVolta ? "a conta ser bloqueada (só libera trocando a senha ou pelo Master)" : "o acesso ser bloqueado por 10 minutos";
  return M.invalido + (restam === 1 ? " Atenção: você tem só mais 1 tentativa antes de " : " Você tem mais " + restam + " tentativas antes de ") + fim + ".";
}
// o codigo e os numeros vao junto para a tela montar o painel (tentativas e contador)
function recusaBloqueio(ate: unknown, origin: string | null) {
  const segundos = ate ? Math.max(1, Math.ceil((new Date(String(ate)).getTime() - Date.now()) / 1000)) : 600;
  return fail(429, ate ? msgBloqueado(ate) : M.bloqueio, origin, { codigo: "BLOQUEIO_TEMPO", segundos });
}
function recusaTentativa(restam: number, semVolta: boolean, origin: string | null) {
  return fail(401, msgRestam(restam, semVolta), origin, { codigo: "TENTATIVAS", restam, semVolta });
}
const recusaTotal = (origin: string | null) => fail(429, M.bloqueioTotal, origin, { codigo: "BLOQUEIO_TOTAL" });
// sem a funcao no banco (LOGIN_AVISO_1 nao aplicado) devolve null e a mensagem fica como antes
async function tentativasDaConta(c: Clients, id: unknown): Promise<Json | null> {
  const r = await rpc(c.admin, "edge_login_attempts", { p_user_account_id: id });
  return r.code || !r.data ? null : r.data as Json;
}
// usuario sem conta: mesma contagem (5 em 10 min), para a mensagem nao revelar quem existe
async function restamSemConta(c: Clients, k: [string, string]): Promise<number> {
  for (let feitas = 1; feitas <= 5; feitas++) if (await dentroDoLimite(c, k[1], feitas + 1, 600, false)) return 5 - feitas;
  return 0;
}

// ---------- clientes ----------
function makeClients() {
  const url = first("SUPABASE_URL");
  const secret = first("APP_SECRET_KEY", "SB_SECRET_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY");
  const pub = first("APP_PUBLISHABLE_KEY", "SB_PUBLISHABLE_KEY", "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY");
  if (!url || !secret || !pub) throw new Error("CONFIG_INCOMPLETA");
  const opt = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
  const admin = dep.createClient(url, secret, { ...opt, db: { schema: "app" } });
  const anon = () => dep.createClient(url, pub, opt);
  // cliente com o JWT de quem chamou: as RPCs app.v39_* conferem permissao e igreja como esse usuario
  const asUser = (jwt: string) => dep.createClient(url, pub, { ...opt, db: { schema: "app" }, global: { headers: { Authorization: `Bearer ${jwt}` } } });
  return { admin, anon, asUser };
}
type Clients = ReturnType<typeof makeClients>;

// codigo de dominio vindo do banco: raise_domain_error usa errcode P0001 e message = codigo
async function rpc(admin: any, fn: string, args: Json): Promise<{ data: any; code: string | null }> {
  const { data, error } = await admin.rpc(fn, args);
  if (!error) return { data, code: null };
  const code = error.code === "P0001" ? String(error.message || "DB_ERROR") : (error.code === "PGRST202" || error.code === "42883" ? "RPC_MISSING" : "DB_ERROR");
  return { data: null, code };
}

// CAD_IGREJA_1: igreja do pedido. Sem igrejaId (ou igual a configurada): a configurada. Outra: so se o banco confirmar.
//   null = indisponivel (id invalido, igreja nao marcada pelo master, sem politica, ou banco sem CAD_IGREJA_1).
async function igrejaDe(c: Clients, b: Json): Promise<string | null> {
  const padrao = first("DEFAULT_CHURCH_ID");
  const pedida = String(b.igrejaId ?? "").trim();
  if (!pedida || pedida === padrao) return RE_UUID.test(padrao) ? padrao : null;
  if (!RE_UUID.test(pedida)) return null;
  const r = await rpc(c.admin, "edge_signup_church_ok", { p_church_id: pedida });
  return !r.code && r.data === true ? pedida : null;
}

async function callerOf(admin: any, req: Request) {
  const m = /^Bearer\s+(.+)$/i.exec(req.headers.get("authorization") || "");
  if (!m) return null;
  const { data, error } = await admin.auth.getUser(m[1]);
  if (error || !data?.user) return null;
  return { ...(data.user as { id: string; email?: string }), jwt: m[1] };
}

// LOG-1C: recusa de login sem senha errada vai para a lista Acessos e erros (app.edge_login_register_event).
//   Usuario inexistente fica na igreja configurada (DEFAULT_CHURCH_ID), mascarado pelo banco. Nunca atrapalha o login:
//   sem a funcao no banco (LOG_1C nao aplicado) ou com erro, segue igual.
async function logRecusa(c: Clients, usuario: string, motivo: string) {
  const padrao = first("DEFAULT_CHURCH_ID");
  await rpc(c.admin, "edge_login_register_event", {
    p_username: usuario, p_motivo: motivo, p_church_id: RE_UUID.test(padrao) ? padrao : null,
  }).catch(() => {});
}

// LOGIN-ERROS-1: falha do servidor ao conferir a senha nao e senha errada (nao conta tentativa nem bloqueia).
//   Senha recusada pelo Auth vem como 4xx; 408, 429, 5xx, sem status ou sem sessao e sem erro sao falha do servidor.
// deno-lint-ignore no-explicit-any
function servidorFalhou(data: any, error: any): boolean {
  if (!error) return !data?.session;
  const s = Number(error.status ?? 0);
  return !(s >= 400 && s < 500) || s === 408 || s === 429;
}
// Registra em "Acessos e erros" (motivo servidor_instavel, SQL LOGIN_ERROS_1) e no log da funcao. Espera no maximo 3s.
async function instavel(c: Clients, usuario: string, origin: string | null) {
  console.error("auth: servidor instavel ao conferir o login");
  await Promise.race([logRecusa(c, usuario, "servidor_instavel"), new Promise((ok) => setTimeout(ok, 3000))]);
  return fail(503, M.instavel, origin, { codigo: "SERVIDOR_INSTAVEL" });
}

// ---------- acoes ----------
async function aLogin(c: Clients, b: Json, req: Request, origin: string | null) {
  const usuario = norm(b.usuario), senha = String(b.senha ?? "");
  if (!usuario || !senha) return fail(400, M.informe, origin);
  const lim = await chavesLogin(req, usuario);
  if (!await loginPermitido(c, lim)) return fail(429, M.muitas, origin);

  const pre = await rpc(c.admin, "edge_login_precheck", { p_username: usuario });
  if (pre.code) return instavel(c, usuario, origin);
  const st = pre.data?.state as string;
  const fp = await fingerprint(req);

  if (st === "locked") {
    await logRecusa(c, usuario, "conta_travada");
    if (pre.data?.permanent) return recusaTotal(origin);
    const t = await tentativasDaConta(c, pre.data?.user_account_id);
    return recusaBloqueio(t?.locked_until, origin);
  }
  if (!pre.data?.user_account_id && !await semContaPermitido(c, lim)) return recusaBloqueio(null, origin);
  if (st === "unknown" || !pre.data?.login_email) {
    await loginErrou(c, lim);
    if (st === "unknown") await logRecusa(c, usuario, "usuario_inexistente");
    const restam = await restamSemConta(c, lim);
    return restam > 0 ? recusaTentativa(restam, false, origin) : recusaBloqueio(null, origin);
  }

  const { data, error } = await c.anon().auth.signInWithPassword({ email: pre.data.login_email, password: senha });
  if (servidorFalhou(data, error) && !emailNaoConfirmado(error)) return instavel(c, usuario, origin);
  // EMAIL-1: senha certa, mas e-mail ainda nao confirmado (o Auth so diz isso com a senha correta)
  if (error && emailNaoConfirmado(error)) {
    await logRecusa(c, usuario, "email_nao_confirmado");
    return fail(403, M.emailNaoConfirmado, origin, { codigo: "EMAIL_NAO_CONFIRMADO" });
  }
  if (error || !data?.session) {
    await loginErrou(c, lim);
    if (pre.data.user_account_id) {
      await rpc(c.admin, "edge_login_register_failure", { p_user_account_id: pre.data.user_account_id, p_request_fingerprint: fp });
      if (st === "active") {
        const t = await tentativasDaConta(c, pre.data.user_account_id);
        if (t?.permanent) return recusaTotal(origin);
        if (t?.locked_until) return recusaBloqueio(t.locked_until, origin);
        if (t) return recusaTentativa(Math.max(1, 5 - Number(t.failed || 0)), Number(t.lock_count || 0) >= 1, origin);
      }
    } else {
      const restam = await restamSemConta(c, lim);
      return restam > 0 ? recusaTentativa(restam, false, origin) : recusaBloqueio(null, origin);
    }
    return fail(401, M.invalido, origin);
  }

  // senha correta: so agora revela a situacao do cadastro (como no v38)
  if (st !== "active") {
    await c.admin.auth.admin.signOut(data.session.access_token).catch(() => {});
    await logRecusa(c, usuario, st === "pending" ? "cadastro_pendente" : st === "refused" ? "cadastro_recusado" : "conta_bloqueada");
    if (st === "pending") return fail(403, M.pendente, origin);
    if (st === "refused") return fail(403, M.recusado, origin);
    return fail(403, M.bloqueado, origin);
  }

  // SENHA_BANCO_1: senha temporaria vale 72h
  if (pre.data.temp_expired) {
    await c.admin.auth.admin.signOut(data.session.access_token).catch(() => {});
    await logRecusa(c, usuario, "senha_temp_vencida");
    return fail(403, M.tempVencida, origin, { codigo: "TEMP_PASSWORD_EXPIRED" });
  }
  await rpc(c.admin, "edge_login_register_success", { p_user_account_id: pre.data.user_account_id, p_request_fingerprint: fp });
  const s = data.session;
  return out(200, {
    ok: true,
    must_change_password: !!pre.data.must_change_password,
    session: { access_token: s.access_token, refresh_token: s.refresh_token, expires_in: s.expires_in, expires_at: s.expires_at, token_type: s.token_type },
  }, origin);
}

async function aRegister(c: Clients, b: Json, req: Request, origin: string | null) {
  const usuario = norm(b.usuario), nome = String(b.nome ?? "").trim().slice(0, 80);
  const senha = String(b.senha ?? ""), email = norm(b.email);
  if (!RE_USER.test(usuario)) return fail(400, M.usuarioFormato, origin);
  if (!nome) return fail(400, M.nome, origin);
  if (senha.length < 8) return fail(400, M.senhaMin, origin);
  if (b.aceite !== true) return fail(400, M.aceite, origin);
  if (!RE_MAIL.test(email)) return fail(400, M.email, origin);
  const church = await igrejaDe(c, b);
  if (!church) return b.igrejaId ? fail(400, M.igrejaIndisponivel, origin, { codigo: "CHURCH_SIGNUP_UNAVAILABLE" }) : fail(503, M.config, origin);
  const gc = b.gcId && RE_UUID.test(String(b.gcId)) ? String(b.gcId) : null;

  // B63/D1b: o aceite precisa citar a versao exibida. Sem versao (front antigo em cache), nada e criado.
  const politicaV = String(b.politicaV ?? "").trim();
  if (!RE_VERSAO.test(politicaV)) {
    const pol = await rpc(c.admin, "edge_privacy_policy_public", { p_church_id: church });
    if (pol.code === "RPC_MISSING") return fail(503, M.config, origin);
    if (pol.code) return fail(500, M.erroGeral, origin);
    if (!pol.data?.versao) return fail(503, M.politicaAusente, origin, { codigo: "PRIVACY_POLICY_MISSING" });
    return fail(409, M.politicaAtualizada, origin, { codigo: "PRIVACY_VERSION_NOT_CURRENT" });
  }

  const av = await rpc(c.admin, "edge_username_available", { p_username: usuario });
  if (av.code) return fail(500, M.erroGeral, origin);
  if (av.data !== true) return fail(409, M.usuarioExiste, origin, { codigo: "USERNAME_TAKEN", sugestoes: await sugerirUsuarios(c, usuario, nome) });

  // SENHA_BANCO_1: ate 20 cadastros por hora no mesmo IP (folga para o Wi-Fi da igreja)
  if (!await dentroDoLimite(c, "cad:ip:" + await ipHash(req), 20, 3600, true)) return fail(429, M.muitas, origin);

  // EMAIL-1: conta com e-mail NAO confirmado; o e-mail de confirmacao sai depois que o pedido estiver gravado
  const created = await c.admin.auth.admin.createUser({ email, password: senha, email_confirm: false });
  let uid = "", reaproveitada = false;
  if (created.error && emailJaExiste(created.error)) {
    // CAD_RECUSA_1: conta de login de pedido recusado/cancelado (sem conta no app) e reaproveitada: senha nova e o
    //   e-mail volta a "nao confirmado" (o banco faz). Qualquer outro caso: CAD-EMAIL-1, mensagem clara.
    const re = await rpc(c.admin, "edge_signup_reuse_auth", { p_email: email });
    if (re.code || !RE_UUID.test(String(re.data ?? ""))) return await emailJaExisteResp(c, email, origin);
    const up = await c.admin.auth.admin.updateUserById(String(re.data), { password: senha });
    if (up.error) return fail(500, M.cadastroGenerico, origin);
    uid = String(re.data); reaproveitada = true;
  } else {
    if (created.error || !created.data?.user) return fail(409, M.cadastroGenerico, origin);
    uid = created.data.user.id;
  }

  const erro = await gravarPedido(c, b, req, origin, { uid, usuario, email, church, nome, politicaV, gc }, !reaproveitada);
  if (erro) return erro;
  const env = await c.anon().auth.resend({ type: "signup", email, options: { emailRedirectTo: appUrl() } }).catch((e: unknown) => ({ error: e }));
  return out(200, { ok: true, confirmarEmail: true, emailEnviado: !(env as any)?.error }, origin);
}

// GOOGLE_ORFAO_1: e-mail ja tem conta de login. Se for conta so-Google, sem usuario e sem pedido (a pessoa abandonou o
//   "Solicitar acesso"), a resposta manda de volta ao Google; senao, a mensagem de sempre. Sem a funcao no banco: a de sempre.
async function emailJaExisteResp(c: Clients, email: string, origin: string | null) {
  const og = await rpc(c.admin, "edge_email_google_orfao", { p_email: email });
  if (!og.code && og.data === true) return fail(409, M.emailGoogleSemPedido, origin, { codigo: "EMAIL_GOOGLE_SEM_PEDIDO" });
  return fail(409, M.emailJaCadastrado, origin, { codigo: "EMAIL_IN_USE" });
}

// LOGIN-GOOGLE-1: pedido de acesso + aceite (o mesmo do cadastro com senha). null = gravado; senao, a resposta de erro.
//   apagarSeFalhar: so a conta Auth criada agora pelo cadastro com senha e apagada (a do Google e a reaproveitada ficam).
async function gravarPedido(c: Clients, b: Json, req: Request, origin: string | null,
  d: { uid: string; usuario: string; email: string; church: string; nome: string; politicaV: string; gc: string | null },
  apagarSeFalhar: boolean): Promise<Response | null> {
  const { uid, usuario, email, church, nome, politicaV, gc } = d;
  // pedido de acesso + aceite da politica numa transacao so (se o aceite falhar, o pedido e desfeito no banco)
  // PERFIS_1: ministerio/funcao informado no cadastro (opcional). So com ele a Edge usa a funcao _v2 (o banco confere a lista do master).
  const extra = String(b.perfilExtra ?? "").trim().toLowerCase();
  const args: Json = {
    p_auth_user_id: uid, p_username: usuario, p_email: email, p_church_id: church, p_full_name: nome,
    p_term_version: politicaV,
    p_whatsapp: String(b.fone ?? "").slice(0, 20) || null, p_preferred_name: null,
    p_requested_profile_code: String(b.perfil ?? "") || null, p_requested_gc_id: gc, p_notes: String(b.obs ?? "").slice(0, 300) || null,
    p_fingerprint: await fingerprint(req),
  };
  if (RE_CODIGO.test(extra)) args.p_requested_extra_profile_code = extra;
  // PERFIS_2: perfis pedidos (codigo + ministerio opcional). O banco confere cada um contra a lista do cadastro da igreja.
  //   Sem a funcao _v3 no banco (PERFIS_2 nao aplicado), o cadastro segue como antes, sem os perfis.
  const perfis = (Array.isArray(b.perfis) ? b.perfis : []).slice(0, 20)
    .map((p: any) => ({ codigo: String(p?.codigo ?? "").trim().toLowerCase(), ministerioId: RE_UUID.test(String(p?.ministerioId ?? "")) ? String(p.ministerioId) : null }))
    .filter((p: { codigo: string }) => RE_CODIGO.test(p.codigo));
  // CAD_MIN_1: ministerios em que a pessoa serve ({ministerioId, lider}). O banco confere cada um (ativo, da igreja).
  //   Com eles, a gravacao vai pela _v4 (perfis + ministerios). Sem a _v4 no banco, segue como antes.
  const ministerios = (Array.isArray(b.ministerios) ? b.ministerios : []).slice(0, 20)
    .filter((m: any) => RE_UUID.test(String(m?.ministerioId ?? "")))
    .map((m: any) => ({ ministerioId: String(m.ministerioId), lider: m?.lider === true }));
  // CAD_LIDER_1: "sou lider deste GC" (so com GC). O banco so aceita para nivel que lidera; sem a _v5 no banco, segue pela _v4.
  const gcLider = gc && typeof b.gcLider === "boolean" ? b.gcLider : null;
  let r: { data: any; code: string | null } = { data: null, code: "RPC_MISSING" };
  if ((ministerios.length || gcLider !== null) && !args.p_requested_extra_profile_code) {
    r = await rpc(c.admin, "edge_create_access_request_with_consent_v5", { ...args, p_perfis: perfis, p_ministerios: ministerios, p_gc_lider: gcLider });
  }
  if (r.code === "RPC_MISSING" && ministerios.length && !args.p_requested_extra_profile_code) {
    r = await rpc(c.admin, "edge_create_access_request_with_consent_v4", { ...args, p_perfis: perfis, p_ministerios: ministerios });
  }
  if (r.code === "RPC_MISSING" && perfis.length && !args.p_requested_extra_profile_code) {
    r = await rpc(c.admin, "edge_create_access_request_with_consent_v3", { ...args, p_perfis: perfis });
  }
  if (r.code === "RPC_MISSING") {
    r = await rpc(c.admin, args.p_requested_extra_profile_code ? "edge_create_access_request_with_consent_v2" : "edge_create_access_request_with_consent", args);
  }
  if (r.code) {
    if (apagarSeFalhar) await c.admin.auth.admin.deleteUser(uid).catch(() => {}); // nao deixa conta Auth orfa (a reaproveitada ja existia: fica)
    if (r.code === "USERNAME_UNAVAILABLE") return fail(409, M.usuarioExiste, origin);
    if (r.code === "TOO_MANY_PENDING_REQUESTS") return fail(429, M.muitosPendentes, origin);
    if (r.code === "USERNAME_INVALID") return fail(400, M.usuarioFormato, origin);
    if (r.code === "PERSON_NAME_REQUIRED") return fail(400, M.nome, origin);
    if (r.code === "GC_SCOPE_INVALID") return fail(400, "GC inválido.", origin);
    if (r.code === "PRIVACY_VERSION_NOT_CURRENT") return fail(409, M.politicaAtualizada, origin, { codigo: r.code });
    if (r.code === "PRIVACY_POLICY_MISSING") return fail(503, M.politicaAusente, origin, { codigo: r.code });
    if (r.code === "RPC_MISSING") return fail(503, M.config, origin); // banco sem B63_1: nao cria conta sem aceite
    return fail(500, M.cadastroGenerico, origin);
  }
  return null;
}

// ---------- LOGIN-GOOGLE-1: entrar e cadastrar com a conta Google ----------
// O front faz o login no Google pelo Supabase Auth (signInWithOAuth) e chama estas acoes com o JWT da sessao.
//   googleEntrar: conta ativa -> entra (mesmas travas do login: travada, pendente, recusada, bloqueada);
//                 sem conta (ou pedido recusado/cancelado, como no CAD_RECUSA_1) -> "novo": o front abre o Solicitar acesso.
//   cadastroGoogle: grava o pedido de acesso com o usuario Auth do Google. Sem senha e sem e-mail de confirmacao
//                   (o Google ja confirmou o e-mail). Depois vai para a aprovacao da lideranca, como qualquer cadastro.
type Chamador = { id: string; jwt: string; email?: string; email_confirmed_at?: string | null; app_metadata?: any; user_metadata?: any };
function ehGoogle(u: Chamador): boolean {
  const am = u.app_metadata || {};
  return am.provider === "google" || (Array.isArray(am.providers) && am.providers.includes("google"));
}
async function estadoGoogle(c: Clients, u: Chamador): Promise<{ estado: string; conta?: { id: string; username: string }; pre?: any }> {
  const ua = await c.admin.from("user_accounts").select("id,username,status").eq("auth_user_id", u.id).maybeSingle();
  if (ua.error) return { estado: "erro" };
  if (ua.data) {
    const pre = await rpc(c.admin, "edge_login_precheck", { p_username: ua.data.username });
    if (pre.code) return { estado: "erro" };
    return { estado: String(pre.data?.state || "blocked"), conta: ua.data, pre: pre.data };
  }
  // LOGIN_GOOGLE_1: a chave secreta nao le app.access_requests; a situacao do pedido vem pela funcao do banco
  const rq = await rpc(c.admin, "edge_google_pedido", { p_auth_user_id: u.id });
  if (rq.code) return { estado: "erro" };
  const st = String(rq.data ?? "");
  if (["pending", "under_review", "correction_requested"].includes(st)) return { estado: "pending" };
  if (st === "approved") return { estado: "blocked" };   // aprovado sem conta: nao deveria existir; nao abre outro pedido
  return { estado: "novo" };                              // sem pedido, ou recusado/cancelado (recadastro)
}
async function aGoogleEntrar(c: Clients, user: Chamador, req: Request, origin: string | null) {
  if (!ehGoogle(user)) return fail(403, "Este acesso é só para quem entrou com o Google.", origin);
  const st = await estadoGoogle(c, user);
  const usuario = st.conta?.username || norm(user.email);
  if (st.estado === "erro") return fail(500, M.erroGeral, origin);
  // conta que ja existe e vinculou o Google (menu "Conta Google"): a identidade Google basta, mesmo com o e-mail da conta
  //   ainda sem confirmar. So o cadastro novo exige o e-mail confirmado pelo Google.
  if (st.estado === "novo" && (!user.email || !user.email_confirmed_at)) {
    await c.admin.auth.admin.signOut(user.jwt).catch(() => {});
    return fail(403, "O Google não confirmou o seu e-mail. Use o cadastro com usuário e senha.", origin);
  }
  if (st.estado === "novo") {
    const md = user.user_metadata || {};
    return out(200, { ok: true, estado: "novo", email: norm(user.email), nome: String(md.full_name || md.name || "").trim().slice(0, 80) }, origin);
  }
  if (st.estado === "active") {
    await rpc(c.admin, "edge_login_register_success", { p_user_account_id: st.conta!.id, p_request_fingerprint: await fingerprint(req) });
    const pg = await rpc(c.admin, "edge_login_precheck", { p_username: st.conta!.username });
    return out(200, { ok: true, estado: "ativo", usuario: st.conta!.username, must_change_password: !!pg.data?.must_change_password }, origin);
  }
  // pendente, recusado, travado ou bloqueado: a sessao do Google nao fica valendo
  await c.admin.auth.admin.signOut(user.jwt).catch(() => {});
  if (st.estado === "locked") { await logRecusa(c, usuario, "conta_travada"); return fail(429, st.pre?.permanent ? M.bloqueioTotal : M.bloqueio, origin); }
  await logRecusa(c, usuario, st.estado === "pending" ? "cadastro_pendente" : st.estado === "refused" ? "cadastro_recusado" : "conta_bloqueada");
  if (st.estado === "pending") return fail(403, M.pendente, origin, { codigo: "PENDENTE" });
  if (st.estado === "refused") return fail(403, M.recusado, origin, { codigo: "RECUSADO" });
  return fail(403, M.bloqueado, origin, { codigo: "BLOQUEADO" });
}
// PASSKEY-1: depois do signInWithPasskey (Face ID / digital) no front. O JWT ja e da conta dona da chave;
//   aqui valem as mesmas travas do login com senha (travada, pendente, recusada, bloqueada).
async function aPasskeyEntrar(c: Clients, user: Chamador, req: Request, origin: string | null) {
  const ua = await c.admin.from("user_accounts").select("id,username").eq("auth_user_id", user.id).maybeSingle();
  if (ua.error) return fail(500, M.erroGeral, origin);
  if (!ua.data) {
    await c.admin.auth.admin.signOut(user.jwt).catch(() => {});
    return fail(403, M.bloqueado, origin, { codigo: "BLOQUEADO" });
  }
  const pre = await rpc(c.admin, "edge_login_precheck", { p_username: ua.data.username });
  if (pre.code) return fail(500, M.erroGeral, origin);
  const st = String(pre.data?.state || "blocked");
  if (st === "active") {
    await rpc(c.admin, "edge_login_register_success", { p_user_account_id: ua.data.id, p_request_fingerprint: await fingerprint(req) });
    return out(200, { ok: true, usuario: ua.data.username, must_change_password: !!pre.data?.must_change_password }, origin);
  }
  await c.admin.auth.admin.signOut(user.jwt).catch(() => {});
  if (st === "locked") { await logRecusa(c, ua.data.username, "conta_travada"); return fail(429, pre.data?.permanent ? M.bloqueioTotal : M.bloqueio, origin); }
  await logRecusa(c, ua.data.username, st === "pending" ? "cadastro_pendente" : st === "refused" ? "cadastro_recusado" : "conta_bloqueada");
  if (st === "pending") return fail(403, M.pendente, origin, { codigo: "PENDENTE" });
  if (st === "refused") return fail(403, M.recusado, origin, { codigo: "RECUSADO" });
  return fail(403, M.bloqueado, origin, { codigo: "BLOQUEADO" });
}

async function aGoogleCadastro(c: Clients, b: Json, user: Chamador, req: Request, origin: string | null) {
  if (!ehGoogle(user)) return fail(403, "Este cadastro é só para quem entrou com o Google.", origin);
  const email = norm(user.email);   // o e-mail e o da conta Google (o do corpo e ignorado)
  if (!RE_MAIL.test(email) || !user.email_confirmed_at) return fail(403, "O Google não confirmou o seu e-mail. Use o cadastro com usuário e senha.", origin);
  const usuario = norm(b.usuario), nome = String(b.nome ?? "").trim().slice(0, 80);
  if (!RE_USER.test(usuario)) return fail(400, M.usuarioFormato, origin);
  if (!nome) return fail(400, M.nome, origin);
  if (b.aceite !== true) return fail(400, M.aceite, origin);
  const st = await estadoGoogle(c, user);
  if (st.estado === "erro") return fail(500, M.erroGeral, origin);
  if (st.estado === "pending") return fail(409, M.pendente, origin, { codigo: "PENDENTE" });
  if (st.estado !== "novo") return fail(409, "Esta conta Google já tem cadastro no 2Gather. Volte ao login e toque em “Entrar com Google”.", origin, { codigo: "JA_CADASTRADO" });
  const church = await igrejaDe(c, b);
  if (!church) return b.igrejaId ? fail(400, M.igrejaIndisponivel, origin, { codigo: "CHURCH_SIGNUP_UNAVAILABLE" }) : fail(503, M.config, origin);
  const gc = b.gcId && RE_UUID.test(String(b.gcId)) ? String(b.gcId) : null;
  const politicaV = String(b.politicaV ?? "").trim();
  if (!RE_VERSAO.test(politicaV)) return fail(409, M.politicaAtualizada, origin, { codigo: "PRIVACY_VERSION_NOT_CURRENT" });
  const av = await rpc(c.admin, "edge_username_available", { p_username: usuario });
  if (av.code) return fail(500, M.erroGeral, origin);
  if (av.data !== true) return fail(409, M.usuarioExiste, origin, { codigo: "USERNAME_TAKEN", sugestoes: await sugerirUsuarios(c, usuario, nome) });
  const erro = await gravarPedido(c, b, req, origin, { uid: user.id, usuario, email, church, nome, politicaV, gc }, false);
  if (erro) return erro;
  await c.admin.auth.admin.signOut(user.jwt).catch(() => {});   // so entra depois da aprovacao
  return out(200, { ok: true, confirmarEmail: false, google: true }, origin);
}

// GOOGLE-VINCULAR-1: "Ja tenho usuario e senha" depois do Google (conta Google com outro e-mail, ainda solta).
//   O Supabase criou sozinho um usuario Auth vazio (B) para essa conta Google. Com usuario e senha corretos da conta real (A),
//   B e apagado e a Edge devolve a sessao de A; o front liga o Google em A (linkIdentity) e entra. Nada de A muda: pessoa,
//   perfis, GC, ministerios e historico ficam no usuario do app de A. B so e apagado se: entrou so pelo Google, nao tem conta
//   no app e nunca fez pedido de acesso (o banco tambem impede: user_accounts e access_requests tem FK RESTRICT para auth.users).
async function aGoogleVincular(c: Clients, b: Json, user: Chamador, req: Request, origin: string | null) {
  if (!ehGoogle(user)) return fail(403, "Este vínculo é só para quem entrou com o Google.", origin);
  const usuario = norm(b.usuario), senha = String(b.senha ?? "");
  if (!usuario || !senha) return fail(400, M.informe, origin);
  const st = await estadoGoogle(c, user);
  if (st.estado === "erro") return fail(500, M.erroGeral, origin);
  if (st.estado !== "novo") return fail(409, "Esta conta Google já tem cadastro no 2Gather. Volte ao login e toque em “Entrar com Google”.", origin, { codigo: "JA_CADASTRADO" });
  const rq = await rpc(c.admin, "edge_google_pedido", { p_auth_user_id: user.id });
  if (rq.code) return fail(500, M.erroGeral, origin);
  if (rq.data) return fail(409, "Esta conta Google já teve um pedido de acesso. Entre com usuário e senha e vincule o Google no menu “Meus dados”, em “Formas de entrar”.", origin, { codigo: "GOOGLE_COM_PEDIDO" });
  const bu = await c.admin.auth.admin.getUserById(user.id);
  const ids = (bu.data?.user?.identities ?? []) as Array<{ provider: string }>;
  if (bu.error || !ids.length || ids.some((x) => x.provider !== "google")) {
    return fail(409, "Não foi possível vincular esta conta Google. Entre com usuário e senha e use o menu “Meus dados”, em “Formas de entrar”.", origin, { codigo: "GOOGLE_NAO_SOLTA" });
  }

  // conta real (A): as mesmas travas do login com senha
  const pre = await rpc(c.admin, "edge_login_precheck", { p_username: usuario });
  if (pre.code) return instavel(c, usuario, origin);
  const pst = pre.data?.state as string;
  const fp = await fingerprint(req);
  if (pst === "locked") { await logRecusa(c, usuario, "conta_travada"); return fail(429, pre.data?.permanent ? M.bloqueioTotal : M.bloqueio, origin); }
  if (pst === "unknown" || !pre.data?.login_email) {
    if (pst === "unknown") await logRecusa(c, usuario, "usuario_inexistente");
    return fail(401, M.invalido, origin);
  }
  const { data, error } = await c.anon().auth.signInWithPassword({ email: pre.data.login_email, password: senha });
  if (servidorFalhou(data, error) && !emailNaoConfirmado(error)) return instavel(c, usuario, origin);
  if (error && emailNaoConfirmado(error)) {
    await logRecusa(c, usuario, "email_nao_confirmado");
    return fail(403, M.emailNaoConfirmado, origin, { codigo: "EMAIL_NAO_CONFIRMADO" });
  }
  if (error || !data?.session || !data.user) {
    if (pre.data.user_account_id) await rpc(c.admin, "edge_login_register_failure", { p_user_account_id: pre.data.user_account_id, p_request_fingerprint: fp });
    return fail(401, M.invalido, origin);
  }
  const s = data.session;
  if (pst !== "active" || data.user.id === user.id) {
    await c.admin.auth.admin.signOut(s.access_token).catch(() => {});
    if (pst === "pending") return fail(403, M.pendente, origin);
    if (pst === "refused") return fail(403, M.recusado, origin);
    if (pst !== "active") return fail(403, M.bloqueado, origin);
    return fail(409, M.erroGeral, origin);
  }

  // solta a conta Google do usuario vazio (B); se nao der, nada muda e a conta real sai da sessao
  const del = await c.admin.auth.admin.deleteUser(user.id);
  if (del.error) {
    await c.admin.auth.admin.signOut(s.access_token).catch(() => {});
    console.error("[auth] googleVincular deleteUser", del.error.message);
    return fail(500, "Não foi possível vincular agora. Entre com usuário e senha e use o menu “Meus dados”, em “Formas de entrar”.", origin, { codigo: "GOOGLE_VINCULO_FALHOU" });
  }
  await rpc(c.admin, "edge_login_register_success", { p_user_account_id: pre.data.user_account_id, p_request_fingerprint: fp });
  return out(200, {
    ok: true, usuario, emailGoogle: norm(user.email),
    session: { access_token: s.access_token, refresh_token: s.refresh_token, expires_in: s.expires_in, expires_at: s.expires_at, token_type: s.token_type },
  }, origin);
}

function emailJaExiste(error: any): boolean {
  return ["email_exists", "user_already_exists"].includes(String(error?.code ?? "")) || /already (been )?registered|already exists/i.test(String(error?.message ?? ""));
}
// EMAIL-1: o Auth informa "email not confirmed" so quando a senha confere
function emailNaoConfirmado(error: any): boolean {
  return String(error?.code ?? "") === "email_not_confirmed" || /email not confirmed/i.test(String(error?.message ?? ""));
}
function appUrl(): string {
  const u = first("APP_URL") || "https://2gather.app.br/app/";
  return /^https:\/\/[^\s]+$/.test(u) ? u : "https://2gather.app.br/app/";
}

// EMAIL-1: sugestoes de usuario livre a partir do pedido e do nome (no maximo 12 consultas, ate 3 sugestoes)
async function sugerirUsuarios(c: Clients, usuario: string, nome: string): Promise<string[]> {
  const limpa = (s: string) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
  const partes = limpa(nome).split(" ").filter((p) => p.length > 1 && !["de", "da", "do", "das", "dos", "e"].includes(p));
  const base = usuario.replace(/[^a-z0-9._-]/g, "").slice(0, 26) || (partes[0] ?? "");
  const cands: string[] = [];
  const add = (x: string) => { const s = x.slice(0, 30); if (RE_USER.test(s) && s !== usuario && !cands.includes(s)) cands.push(s); };
  if (partes.length >= 2) {
    const [p1, ult] = [partes[0], partes[partes.length - 1]];
    add(`${p1}.${ult}`); add(`${p1}${ult}`); add(`${p1}.${partes[1]}`); add(`${p1}_${ult}`); add(`${p1[0]}${ult}`);
  }
  for (let i = 2; i <= 9; i++) add(`${base}${i}`);
  add(`${base}.${new Date().getFullYear() % 100}`);
  const livres: string[] = [];
  for (const s of cands.slice(0, 12)) {
    if (livres.length >= 3) break;
    const r = await rpc(c.admin, "edge_username_available", { p_username: s });
    if (!r.code && r.data === true) livres.push(s);
  }
  return livres;
}

async function aUsernameCheck(c: Clients, b: Json, origin: string | null) {
  const usuario = norm(b.usuario), nome = String(b.nome ?? "").slice(0, 80);
  if (!RE_USER.test(usuario)) return out(200, { ok: true, valido: false }, origin);
  const av = await rpc(c.admin, "edge_username_available", { p_username: usuario });
  if (av.code) return fail(500, M.erroGeral, origin);
  if (av.data === true) return out(200, { ok: true, valido: true, disponivel: true }, origin);
  return out(200, { ok: true, valido: true, disponivel: false, sugestoes: await sugerirUsuarios(c, usuario, nome) }, origin);
}

// EMAIL-1: reenviar o e-mail de confirmacao. Exige usuario e senha (nao confirma nada para quem nao tem a senha).
async function aResendConfirm(c: Clients, b: Json, req: Request, origin: string | null) {
  const usuario = norm(b.usuario), senha = String(b.senha ?? "");
  if (!usuario || !senha) return fail(400, M.informe, origin);
  const lim = await chavesLogin(req, usuario);
  if (!await loginPermitido(c, lim)) return fail(429, M.muitas, origin);
  const pre = await rpc(c.admin, "edge_login_precheck", { p_username: usuario });
  if (pre.code) return instavel(c, usuario, origin);
  if (pre.data?.state === "locked") return fail(429, pre.data?.permanent ? M.bloqueioTotal : M.bloqueio, origin);
  if (!pre.data?.user_account_id && !await semContaPermitido(c, lim)) return fail(429, M.muitas, origin);
  if (!pre.data?.login_email) { await loginErrou(c, lim); return fail(401, M.invalido, origin); }
  const { data, error } = await c.anon().auth.signInWithPassword({ email: pre.data.login_email, password: senha });
  if (servidorFalhou(data, error) && !emailNaoConfirmado(error)) return instavel(c, usuario, origin);
  if (!error && data?.session) {
    await c.admin.auth.admin.signOut(data.session.access_token).catch(() => {});
    return out(200, { ok: true, jaConfirmado: true }, origin);
  }
  if (error && emailNaoConfirmado(error)) {
    const env = await c.anon().auth.resend({ type: "signup", email: pre.data.login_email, options: { emailRedirectTo: appUrl() } }).catch((e: unknown) => ({ error: e }));
    if ((env as any)?.error) return fail(429, "Aguarde um minuto e tente reenviar de novo.", origin);
    return out(200, { ok: true, enviado: true }, origin);
  }
  await loginErrou(c, lim);
  if (pre.data.user_account_id) await rpc(c.admin, "edge_login_register_failure", { p_user_account_id: pre.data.user_account_id, p_request_fingerprint: await fingerprint(req) });
  return fail(401, M.invalido, origin);
}

async function aForgot(c: Clients, b: Json, req: Request, origin: string | null) {
  const chave = norm(b.chave);
  if (chave.length < 3) return fail(400, M.identificador, origin);
  if (!await dentroDoLimite(c, "rec:ip:" + await ipHash(req), 10, 900, true)) return fail(429, M.muitas, origin);
  const r = await rpc(c.admin, "edge_request_password_reset", { p_identifier: chave, p_fingerprint: await fingerprint(req) });
  if (r.code && r.code !== "IDENTIFIER_REQUIRED") return fail(500, M.erroGeral, origin);
  // EMAIL-1: link de nova senha pelo Supabase Auth. Por usuario, o e-mail vem do banco (so conta ativa).
  //   Nenhum erro sai daqui: a resposta e sempre igual, para nao revelar se o cadastro existe.
  let email = RE_MAIL.test(chave) ? chave : "";
  if (!email && RE_USER.test(chave)) {
    const pre = await rpc(c.admin, "edge_login_precheck", { p_username: chave });
    if (!pre.code && pre.data?.state === "active" && RE_MAIL.test(String(pre.data?.login_email ?? ""))) email = String(pre.data.login_email);
  }
  // ESQUECI-USUARIO-1: o e-mail traz o link E o usuario de login. Link gerado aqui (generateLink) e enviado pelo Resend.
  //   Sem Resend, conta nao ativa ou falha: volta ao e-mail padrao do Supabase (so o link), como antes.
  // SENHA_BANCO_1: a trava de 2 min vale ANTES de gerar o link (gerar de novo invalida o anterior). Resposta igual.
  if (email && !await dentroDoLimite(c, "rec:id:" + (await sha256hex(norm(email))).slice(0, 32), 1, 120, true)) email = "";
  if (email && !(await enviarLinkComUsuario(c, email))) await c.anon().auth.resetPasswordForEmail(email, { redirectTo: appUrl() }).catch(() => {});
  return out(200, { ok: true, msg: M.esqueci, link: true }, origin); // resposta sempre igual
}

// ESQUECI-USUARIO-1 (13/12/2026): link de nova senha + usuario de login no mesmo e-mail.
//   true = enviado ou segurado pelo limite (1 a cada 2 min por conta); false = o chamador manda o e-mail padrao do Supabase.
//   A senha nunca vai no e-mail; o link e o mesmo do Supabase (tela "Definir nova senha").
async function enviarLinkComUsuario(c: Clients, email: string): Promise<boolean> {
  const key = first("RESEND_API_KEY"), from = first("MAIL_FROM");
  if (!key || !from) return false;
  try {
    const g = await c.admin.auth.admin.generateLink({ type: "recovery", email, options: { redirectTo: appUrl() } });
    const link = String(g?.data?.properties?.action_link ?? ""), uid = String(g?.data?.user?.id ?? "");
    if (g.error || !/^https:\/\//.test(link) || !RE_UUID.test(uid)) return false; // sem cadastro ou erro: o e-mail padrao do Supabase decide (resposta igual)
    const ua = await c.admin.from("user_accounts").select("username,status,suspended_at,revoked_at").eq("auth_user_id", uid).maybeSingle();
    const conta = ua.data;
    if (ua.error || !conta || conta.status !== "active" || conta.suspended_at || conta.revoked_at || !RE_USER.test(String(conta.username ?? ""))) return false;
    const meta = (g.data.user.app_metadata ?? {}) as Json;
    const ultimo = Date.parse(String(meta.esqueci_em ?? ""));
    if (ultimo && Date.now() - ultimo < 120000) return true; // pedido repetido em menos de 2 min: nao reenvia
    await c.admin.auth.admin.updateUserById(uid, { app_metadata: { ...meta, esqueci_em: new Date().toISOString() } }).catch(() => {});
    const texto = "Olá! Recebemos um pedido para recuperar o seu acesso ao 2Gather.\n\n" +
      `Seu usuário para entrar: ${conta.username}\n\n` +
      "Para criar uma senha nova, abra o link abaixo (ele vale por pouco tempo):\n" + link + "\n\n" +
      "Se você só esqueceu o usuário, pode ignorar o link e entrar com a sua senha de sempre. Se não foi você que pediu, ignore este e-mail.";
    const r = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { "Authorization": `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [email], subject: "Seu acesso ao 2Gather: usuário e nova senha", text: texto, html: emailHtml(texto, [link]) }),
    });
    return r.ok;
  } catch { return false; }
}

// EMAIL-1: envia os e-mails da fila (app.outbound_messages) pela API do Resend. Sem RESEND_API_KEY/MAIL_FROM nao pega nada.
//   Publica de proposito: so envia o que o banco ja colocou na fila (ex.: acesso liberado); nao recebe destinatario nem texto.
async function aDispatch(c: Clients, origin: string | null) {
  const key = first("RESEND_API_KEY"), from = first("MAIL_FROM");
  if (!key || !from) return out(200, { ok: true, enviados: 0, configurado: false }, origin);
  const cl = await rpc(c.admin, "edge_outbound_claim", { p_limit: 10 });
  if (cl.code === "RPC_MISSING") return out(200, { ok: true, enviados: 0, em_preparacao: true }, origin);
  if (cl.code) return fail(500, M.erroGeral, origin);
  const lista = Array.isArray(cl.data) ? cl.data : [];
  let enviados = 0, falhas = 0;
  for (const m of lista) {
    const id = String(m?.id ?? ""), para = String(m?.para ?? "");
    if (!RE_UUID.test(id)) continue;
    if (!RE_MAIL.test(para)) { await rpc(c.admin, "edge_outbound_mark", { p_id: id, p_status: "failed", p_error: "destinatario invalido" }); falhas++; continue; }
    try {
      const r = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { "Authorization": `Bearer ${key}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [para], subject: String(m?.assunto ?? "2Gather"), text: String(m?.texto ?? ""), html: emailHtml(String(m?.texto ?? "")) }),
      });
      const j = await r.json().catch(() => ({}));
      if (r.ok) { await rpc(c.admin, "edge_outbound_mark", { p_id: id, p_status: "sent", p_provider_id: String((j as any)?.id ?? "") }); enviados++; }
      else if (r.status === 429 || r.status >= 500) { await rpc(c.admin, "edge_outbound_mark", { p_id: id, p_status: "queued", p_error: `HTTP ${r.status}` }); falhas++; }
      else { await rpc(c.admin, "edge_outbound_mark", { p_id: id, p_status: "failed", p_error: `HTTP ${r.status}: ${String((j as any)?.message ?? "").slice(0, 200)}` }); falhas++; }
    } catch {
      await rpc(c.admin, "edge_outbound_mark", { p_id: id, p_status: "queued", p_error: "falha de rede" }); falhas++;
    }
  }
  return out(200, { ok: true, enviados, falhas }, origin);
}
function emailHtml(texto: string, links: string[] = []): string {
  const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const url = appUrl();
  let corpo = esc(texto);
  // ESQUECI-USUARIO-1: links clicaveis; marcadores evitam trocar o endereco do app dentro do link de nova senha (redirect_to)
  const todos = [...links, url].filter((l) => l);
  todos.forEach((l, i) => { corpo = corpo.split(esc(l)).join(`\u0000${i}\u0000`); });
  todos.forEach((l, i) => { corpo = corpo.split(`\u0000${i}\u0000`).join(`<a href="${esc(l)}">${esc(l)}</a>`); });
  corpo = corpo.replace(/\n/g, "<br>");
  // DS-8 (Design Kit Ink + Coral): e-mail não lê variáveis CSS, então as cores vão escritas; cada linha leva ds-exception.
  // Cores = valores de --g-ink, --g-coral (texto Ink sobre Coral), --g-graphite e --g-muted. Fonte: Inter, com reservas do sistema.
  return `<div style="font-family:Inter,Arial,Helvetica,sans-serif;font-size:15px;line-height:1.6;color:#2B2A33;max-width:560px">` + // ds-exception: HTML de e-mail não lê var(--g-*)
    `<div style="font-family:Manrope,Inter,Arial,Helvetica,sans-serif;font-weight:800;font-size:20px;letter-spacing:-.02em;color:#1B1F3B;margin-bottom:12px">2Gather</div>${corpo}` + // ds-exception: HTML de e-mail não lê var(--g-*)
    `<div style="margin:22px 0"><a href="${url}" style="background:#FF6B4A;color:#1B1F3B;text-decoration:none;font-weight:600;padding:12px 22px;border-radius:12px;display:inline-block">Entrar no app</a></div>` + // ds-exception: HTML de e-mail não lê var(--g-*)
    `<div style="font-size:12px;color:#6B6A75">Mensagem automática do 2Gather. Não responda a este e-mail.</div></div>`; // ds-exception: HTML de e-mail não lê var(--g-*)
}

async function aGcs(c: Clients, b: Json, origin: string | null) {
  const church = await igrejaDe(c, b);
  if (!church) return out(200, { ok: true, gcs: [], igrejaIndisponivel: !!b.igrejaId }, origin);
  // funcao da v3: devolve id, church_id e name. Aqui so saem id e nome, sempre da igreja configurada.
  const r = await rpc(c.admin, "edge_list_public_growth_groups", { p_church_id: church });
  if (r.code === "RPC_MISSING") return out(200, { ok: true, gcs: [], em_preparacao: true }, origin);
  if (r.code) return fail(500, M.erroGeral, origin);
  const lista = (Array.isArray(r.data) ? r.data : []).map((g: any) => ({ id: g.id, nome: g.name }));
  return out(200, { ok: true, gcs: lista }, origin);
}

// B63: texto vigente da politica para quem ainda nao entrou (tela de login e cadastro). Sempre da igreja configurada.
async function aPolicy(c: Clients, b: Json, origin: string | null) {
  const church = await igrejaDe(c, b);
  if (!church) return out(200, { ok: true, texto: "", versao: null, em_preparacao: true }, origin);
  const r = await rpc(c.admin, "edge_privacy_policy_public", { p_church_id: church });
  if (r.code === "RPC_MISSING") return out(200, { ok: true, texto: "", versao: null, em_preparacao: true }, origin);
  if (r.code) return fail(500, M.erroGeral, origin);
  return out(200, { ok: true, texto: String(r.data?.texto ?? ""), versao: r.data?.versao ?? null }, origin);
}

// PERFIS_1: lista "Funcao" e "Serve em algum ministerio/funcao?" da tela Solicitar acesso, como o master definiu.
//   Sempre da igreja configurada. Sem a funcao no banco (PERFIS_1 nao aplicado), devolve em_preparacao e o front fica com a lista fixa.
async function aSignupProfiles(c: Clients, b: Json, origin: string | null) {
  const church = await igrejaDe(c, b);
  if (!church) return out(200, { ok: true, principais: [], ministerios: [], em_preparacao: true }, origin);
  const r = await rpc(c.admin, "edge_signup_profiles", { p_church_id: church });
  if (r.code === "RPC_MISSING") return out(200, { ok: true, principais: [], ministerios: [], em_preparacao: true }, origin);
  if (r.code) return fail(500, M.erroGeral, origin);
  const lim = (x: unknown, n: number) => String(x ?? "").slice(0, n);
  const principais = (Array.isArray(r.data?.principais) ? r.data.principais : [])
    .map((p: any) => ({ codigo: lim(p.codigo, 40), nome: lim(p.nome, 80), explicacao: lim(p.explicacao, 200), pedeGc: p.pedeGc !== false }));
  const ministerios = (Array.isArray(r.data?.ministerios) ? r.data.ministerios : [])
    .map((p: any) => ({ codigo: lim(p.codigo, 40), nome: lim(p.nome, 80), explicacao: lim(p.explicacao, 200) }));
  // PERFIS_2: nivel (um), perfis (varios, com escopo) e ministerios ativos. Sem o PERFIS_2 no banco, nao vem nada disso.
  const arr = (x: unknown) => (Array.isArray(x) ? x : []);
  const ESC = ["church", "ministry", "both", "gc"];
  const niveis = arr(r.data?.niveis)
    .map((p: any) => ({ codigo: lim(p.codigo, 40), nome: lim(p.nome, 80), explicacao: lim(p.explicacao, 200), pedeGc: p.pedeGc !== false }));
  const perfis = arr(r.data?.perfis)
    .map((p: any) => ({ codigo: lim(p.codigo, 40), nome: lim(p.nome, 80), explicacao: lim(p.explicacao, 200), escopo: ESC.includes(String(p.escopo)) ? String(p.escopo) : "church" }));
  const listaMinisterios = arr(r.data?.listaMinisterios)
    .filter((m: any) => RE_UUID.test(String(m?.id ?? ""))).map((m: any) => ({ id: String(m.id), nome: lim(m.nome, 80) }));
  const extra = niveis.length ? { niveis, perfis, listaMinisterios } : {};
  // CAD_MIN_1: cadastro por ministerio (a pessoa marca onde serve e se e lider; os perfis vem do ministerio)
  const porMinisterio = r.data?.porMinisterio === true && listaMinisterios.length > 0 ? { porMinisterio: true } : {};
  return out(200, { ok: true, principais, ministerios, ...extra, ...porMinisterio }, origin);
}

// CAD_IGREJA_1: igrejas que aceitam cadastro (id e nome). "padrao" marca a igreja configurada na Edge.
//   Sem a funcao no banco: so a configurada (o front esconde o campo com uma igreja so).
async function aSignupChurches(c: Clients, origin: string | null) {
  const padrao = first("DEFAULT_CHURCH_ID");
  const r = await rpc(c.admin, "edge_signup_churches", {});
  if (r.code === "RPC_MISSING") return out(200, { ok: true, igrejas: [], em_preparacao: true }, origin);
  if (r.code) return fail(500, M.erroGeral, origin);
  const igrejas = (Array.isArray(r.data) ? r.data : []).filter((x: any) => RE_UUID.test(String(x?.id ?? "")))
    .map((x: any) => ({ id: String(x.id), nome: String(x.nome ?? "").slice(0, 120), padrao: String(x.id) === padrao }));
  return out(200, { ok: true, igrejas }, origin);
}

// CONFIG_1: nome, cor e imagens da igreja para a tela de login (antes de entrar). Sempre da igreja configurada.
//   Imagens saem como links assinados de 1 hora (o bucket é privado). Sem configuração salva pelo Supabase,
//   devolve config null e o front segue com a fonte antiga.
// MULTI-1: link da igreja (?igreja=<slug> no app). Slug -> id da igreja ativa. Depois passa pelo igrejaDe, que so aceita
//   a igreja configurada ou uma que o banco confirme (edge_signup_church_ok). Leitura com a chave secreta, so do id.
async function igrejaPorSlug(c: Clients, slug: unknown): Promise<string | null> {
  const s = String(slug ?? "").trim().toLowerCase();
  if (!RE_SLUG.test(s)) return null;
  const { data, error } = await c.admin.from("churches").select("id").eq("slug", s).eq("status", "active").maybeSingle();
  if (error || !data?.id || !RE_UUID.test(String(data.id))) return null;
  return String(data.id);
}

async function aConfigPublic(c: Clients, b: Json, origin: string | null) {
  // MULTI-1: com "igreja" (slug), a resposta traz igrejaId para o front marcar a igreja no Solicitar acesso.
  //   Slug desconhecido ou igreja sem cadastro liberado: igrejaIndisponivel (o front fica com a tela neutra do 2Gather).
  const temSlug = String(b.igreja ?? "").trim() !== "";
  if (temSlug) {
    const id = await igrejaPorSlug(c, b.igreja);
    if (!id) return out(200, { ok: true, config: null, igrejaIndisponivel: true }, origin);
    b = { ...b, igrejaId: id };
  }
  const church = await igrejaDe(c, b);
  if (!church) return out(200, { ok: true, config: null, ...(temSlug ? { igrejaIndisponivel: true } : { em_preparacao: true }) }, origin);
  const idOut = temSlug ? { igrejaId: church } : {};
  const r = await rpc(c.admin, "edge_config_public", { p_church_id: church });
  if (r.code === "RPC_MISSING") return out(200, { ok: true, config: null, em_preparacao: true, ...idOut }, origin);
  if (r.code) return fail(500, M.erroGeral, origin);
  const d = r.data ?? {};
  if (!d.salvoEm) return out(200, { ok: true, config: null, semConfig: true, ...idOut }, origin);
  const pref = church + "/branding/";
  const assinar = async (p: unknown) => {
    const s = String(p ?? "");
    if (!s || !s.startsWith(pref) || s.includes("..")) return "";
    const u = await c.admin.storage.from(BUCKET_MEDIA).createSignedUrl(s, 3600);
    return u.error ? "" : String(u.data?.signedUrl ?? "");
  };
  return out(200, {
    ok: true,
    config: { nome: String(d.nome ?? ""), cor: String(d.cor ?? ""), logoV: String(d.logoPath ?? ""), iconeV: String(d.iconePath ?? ""), faviconV: String(d.faviconPath ?? "") },
    logo: await assinar(d.logoPath), icone: await assinar(d.iconePath), favicon: await assinar(d.faviconPath),
    ...idOut,
  }, origin);
}

// B63 (D9/D10): chamada pelo front logo depois de app.v39_privacy_anonymize_execute.
// O navegador manda so a igreja e o pedido. A autorizacao e a pessoa vem do banco, consultado COM O JWT
// de quem chamou (v39_privacy_requests_list exige privacy.requests.manage e acesso ativo a igreja).
// Para cada conta Auth da pessoa: bane (nao apaga), revoga sessoes e, se anonimizada, troca o e-mail.
// Se anonimizada: apaga do bucket privado as fotos da pessoa (app.files ja ficou "archived" no banco).
// Restringida (prontuario/receita, D7): so bane e revoga; dados e foto ficam sob guarda legal.
// Repetir a chamada e seguro (idempotente).
async function aAnonymizeAccount(c: Clients, b: Json, user: { id: string; jwt: string }, origin: string | null) {
  const church = String(b.igrejaId ?? ""), pedido = String(b.pedidoId ?? "");
  if (!RE_UUID.test(church) || !RE_UUID.test(pedido)) return fail(400, M.pedidoNaoEncontrado, origin);

  const lst = await rpc(c.asUser(user.jwt), "v39_privacy_requests_list", { p_church_id: church, p_status: "completed" });
  if (lst.code === "RPC_MISSING") return fail(503, M.anonNaoAtivo, origin, { codigo: "RPC_MISSING" });
  if (lst.code === "PERMISSION_DENIED" || lst.code === "ACCESS_DENIED") return fail(403, M.semPermissao, origin);
  if (lst.code) return fail(500, M.erroGeral, origin);
  const d = (Array.isArray(lst.data) ? lst.data : []).find((x: any) => x && x.id === pedido && x.tipo === "anonymization");
  if (!d || !RE_UUID.test(String(d.pessoaId ?? ""))) return fail(404, M.pedidoNaoEncontrado, origin);
  const anonimizado = d.resultado === "anonymized";
  if (!anonimizado && d.resultado !== "restricted_health_retention") return fail(404, M.pedidoNaoEncontrado, origin);
  const pessoa = String(d.pessoaId);

  const contas = await c.admin.from("user_accounts").select("auth_user_id").eq("person_id", pessoa);
  if (contas.error) return fail(500, M.erroGeral, origin);
  const ids = [...new Set<string>((contas.data || []).map((x: any) => String(x.auth_user_id ?? "")))]
    .filter((x) => RE_UUID.test(x) && x !== user.id);

  let contasOk = 0, contasFalha = 0;
  for (const uid of ids) {
    const patch: Record<string, unknown> = { ban_duration: BAN_DURACAO };
    if (anonimizado) { patch.email = `anon-${uid}@anonimizado.invalid`; patch.email_confirm = true; }
    const up = await c.admin.auth.admin.updateUserById(uid, patch);
    const rv = await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: uid });
    if (up.error || rv.code) contasFalha++; else contasOk++;
  }

  let fotos = 0, fotosFalha = 0;
  if (anonimizado) {
    // caminhos usados pelo front v39: <igreja>/people/<pessoa>/<arquivo> e <igreja>/<pessoa>/<arquivo>
    for (const pasta of [`${church}/people/${pessoa}`, `${church}/${pessoa}`]) {
      const ls = await c.admin.storage.from(BUCKET_FOTOS).list(pasta, { limit: 1000 });
      if (ls.error) { fotosFalha++; continue; }
      const nomes = (ls.data || []).filter((o: any) => o && o.name && o.id).map((o: any) => `${pasta}/${o.name}`);
      if (!nomes.length) continue;
      const rm = await c.admin.storage.from(BUCKET_FOTOS).remove(nomes);
      if (rm.error) fotosFalha += nomes.length; else fotos += nomes.length;
    }
  }
  const ok = contasFalha === 0 && fotosFalha === 0;
  const resumo: Json = { ok, resultado: anonimizado ? "anonimizado" : "restringido", contas: contasOk, contasFalha, fotos, fotosFalha };
  if (!ok) resumo.erro = "Parte da desativação da conta não foi concluída. Tente de novo pelo mesmo botão.";
  return out(ok ? 200 : 207, resumo, origin);
}

async function authorize(c: Clients, actorId: string, target: string, perm: string) {
  const r = await rpc(c.admin, "edge_authorize_admin_action", { p_actor_auth_user_id: actorId, p_target_user_account_id: target, p_permission_code: perm });
  return r;
}
function authErr(code: string, masterMsg: string, origin: string | null) {
  if (code === "OTHER_CHURCH") return fail(403, M.outraIgreja, origin);
  if (code === "MASTER_ONLY") return fail(403, masterMsg, origin);
  if (code === "USER_ACCOUNT_NOT_FOUND") return fail(404, M.naoEncontrado, origin);
  if (code === "PERMISSION_DENIED") return fail(403, M.semPermissao, origin);
  return fail(500, M.erroGeral, origin);
}

async function aAdminReset(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const target = String(b.user_account_id ?? "");
  if (!RE_UUID.test(target)) return fail(400, M.naoEncontrado, origin);
  const a = await authorize(c, user.id, target, "auth.user.reset_password");
  if (a.code) return authErr(a.code, M.masterReset, origin);
  const { actor_user_account_id, target_auth_user_id } = a.data;

  // 1) marca a troca obrigatoria (se o passo seguinte falhar, o usuario so e obrigado a trocar)
  const mk = await rpc(c.admin, "edge_mark_password_reset", { p_user_account_id: target, p_actor_user_account_id: actor_user_account_id });
  if (mk.code) return fail(500, M.erroGeral, origin);
  // 2) define a senha temporaria na conta Auth
  const temp = tempPassword();
  const up = await c.admin.auth.admin.updateUserById(target_auth_user_id, { password: temp });
  if (up.error) return fail(500, M.erroGeral, origin);
  // 3) derruba as sessoes abertas e fecha os pedidos de "esqueci"
  if (target_auth_user_id !== user.id) await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: target_auth_user_id });
  await rpc(c.admin, "edge_close_password_reset_requests", { p_user_account_id: target, p_actor_user_account_id: actor_user_account_id });
  // SENHA-TEMP-1: usuario e e-mail de login para a mensagem; envio opcional por e-mail
  const idn = await rpc(c.admin, "edge_get_login_identity", { p_user_account_id: target });
  const usuario = idn.code || !idn.data ? "" : String(idn.data.username ?? "");
  const email = idn.code || !idn.data ? "" : norm(idn.data.email);
  const emailValido = RE_MAIL.test(email) && !/\.invalid$/.test(email);
  let emailEnviado = false;
  if (b.enviarEmail === true && emailValido) emailEnviado = await enviarSenhaTemp(email, usuario, temp);
  return out(200, { ok: true, senha_temporaria: temp, usuario, email: emailValido ? email : "", emailEnviado }, origin);
}
// SENHA-TEMP-1: e-mail com a senha temporaria (Resend). Sem RESEND_API_KEY/MAIL_FROM devolve false.
async function enviarSenhaTemp(para: string, usuario: string, senha: string): Promise<boolean> {
  const key = first("RESEND_API_KEY"), from = first("MAIL_FROM");
  if (!key || !from) return false;
  const texto = "Olá! A liderança da sua igreja gerou uma senha temporária para você entrar no 2Gather.\n\n" +
    (usuario ? `Usuário: ${usuario}\n` : "") + `Senha temporária: ${senha}\n\n` +
    "No primeiro acesso o app pede para você criar uma senha nova. Se você não pediu, avise a liderança da sua igreja.\n\n" + appUrl();
  try {
    const r = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { "Authorization": `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [para], subject: "Sua senha temporária do 2Gather", text: texto, html: emailHtml(texto) }),
    });
    return r.ok;
  } catch { return false; }
}

async function aAdminRevoke(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const target = String(b.user_account_id ?? "");
  if (!RE_UUID.test(target)) return fail(400, M.naoEncontrado, origin);
  const a = await authorize(c, user.id, target, "auth.user.reset_password");
  if (a.code) return authErr(a.code, M.masterSessoes, origin);
  const r = await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: a.data.target_auth_user_id });
  if (r.code) return fail(500, M.erroGeral, origin);
  return out(200, { ok: true }, origin);
}

async function aAdminCorrect(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const target = String(b.user_account_id ?? "");
  if (!RE_UUID.test(target)) return fail(400, M.naoEncontrado, origin);
  const novoUser = norm(b.usuario), novoMail = norm(b.email);
  if (!RE_USER.test(novoUser)) return fail(400, M.loginCorrecao, origin);
  if (!RE_MAIL.test(novoMail)) return fail(400, M.email, origin);
  const a = await authorize(c, user.id, target, "auth.user.correct_login");
  if (a.code) return authErr(a.code, M.masterCorrigir, origin);
  const { actor_user_account_id, target_auth_user_id } = a.data;

  const idn = await rpc(c.admin, "edge_get_login_identity", { p_user_account_id: target });
  if (idn.code || !idn.data) return fail(500, M.erroGeral, origin);
  const oldUser = String(idn.data.username ?? ""), oldMail = norm(idn.data.email);
  const trocouLogin = novoUser !== oldUser, trocouEmail = novoMail !== oldMail;
  if (!trocouLogin && !trocouEmail) return out(200, { ok: true, trocouLogin: false }, origin);

  if (trocouEmail) {
    const u = await c.admin.auth.admin.updateUserById(target_auth_user_id, { email: novoMail, email_confirm: true });
    if (u.error) return fail(409, M.emailEmUso, origin);
  }
  const r = await rpc(c.admin, "edge_correct_login_identity", { p_user_account_id: target, p_username: novoUser, p_email_changed: trocouEmail, p_actor_user_account_id: actor_user_account_id });
  if (r.code) {
    if (trocouEmail) await c.admin.auth.admin.updateUserById(target_auth_user_id, { email: oldMail, email_confirm: true }).catch(() => {});
    if (r.code === "USERNAME_UNAVAILABLE") return fail(409, "Já existe outro usuário com esse acesso.", origin);
    if (r.code === "USERNAME_INVALID") return fail(400, M.loginCorrecao, origin);
    return fail(500, M.erroGeral, origin);
  }
  if (trocouLogin && target_auth_user_id !== user.id) await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: target_auth_user_id });
  return out(200, { ok: true, trocouLogin }, origin);
}

// USU_GESTAO_1: gestao de usuarios pelo master/aprovador (todas protegidas; o banco confere a permissao do ator).
//   pedidoEmail / pedidoReenviar: cadastro aguardando liberacao (access.request.approve) — troca o e-mail e reenvia a confirmacao.
//   identidadeUsuario: usuario e e-mail de login de um usuario (auth.user.correct_login), para a tela de correcao.
//   excluirUsuario: revoga a conta (so master; nunca a propria nem o ultimo master). Nada e apagado: a conta Auth fica banida
//   e o e-mail vai para excluido-<id>@excluido.invalid, para a pessoa poder se cadastrar de novo com o mesmo e-mail.
const MU: Record<string, string> = {
  PERMISSION_DENIED: M.semPermissao,
  ACCESS_REQUEST_NOT_FOUND: "Cadastro não encontrado.",
  ACCESS_REQUEST_NOT_PENDING: "Este cadastro não está mais aguardando liberação.",
  ACCESS_REQUEST_NO_LOGIN: "Cadastro antigo, sem conta de login: peça para a pessoa se cadastrar de novo.",
  EMAIL_INVALID: M.email,
  EMAIL_IN_USE: M.emailEmUso,
  REASON_REQUIRED: "Informe o motivo (mínimo de 10 caracteres).",
  USER_ACCOUNT_NOT_FOUND: M.naoEncontrado,
  SELF_ACTION_FORBIDDEN: "Você não pode excluir o próprio usuário.",
  ACCOUNT_ALREADY_REVOKED: "Este usuário já foi excluído.",
  MASTER_ONLY: "Somente o master exclui usuários.",
  LAST_MASTER_PROTECTED: "Não é possível excluir o único master ativo da igreja.",
  RPC_MISSING: "Função ainda não ativada no servidor (USU_GESTAO_1).",
  MASTER_ONLY_CONFIRM: "Somente o master confirma o e-mail na mão.",
  EMAIL_MISMATCH: "O e-mail deste cadastro mudou. Feche e abra o pedido de novo.",
  EMAIL_NOT_CONFIRMED: "Não foi possível confirmar o e-mail. Tente de novo.",
};
function failU(code: string, origin: string | null) {
  const st = code === "PERMISSION_DENIED" || code === "MASTER_ONLY" || code === "MASTER_ONLY_CONFIRM" ? 403 : code === "RPC_MISSING" ? 503 : code.endsWith("NOT_FOUND") ? 404 : code === "DB_ERROR" ? 500 : 409;
  return fail(st, MU[code] ?? M.erroGeral, origin, { codigo: code });
}

// CONF_EMAIL_1: o master confirma na mao o e-mail de um cadastro aguardando (pessoa conferida pessoalmente), com motivo.
//   1) banco confere (so master, pedido aguardando, e-mail igual ao da tela, motivo >= 10); 2) Auth marca o e-mail como confirmado;
//   3) banco grava historico do pedido e auditoria. Se o passo 3 falhar, o e-mail ja ficou confirmado: responde ok com aviso.
async function aPedidoConfirmarEmail(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const pedido = String(b.pedidoId ?? ""), email = norm(b.email), motivo = String(b.motivo ?? "").trim().slice(0, 500);
  if (!RE_UUID.test(pedido)) return failU("ACCESS_REQUEST_NOT_FOUND", origin);
  if (motivo.length < 10) return failU("REASON_REQUIRED", origin);
  const args = { p_actor_auth_user_id: user.id, p_request_id: pedido, p_email: email, p_motivo: motivo };
  const r = await rpc(c.admin, "edge_usu_pedido_confirmar_email", { ...args, p_registrar: false });
  if (r.code) return r.code === "RPC_MISSING" ? fail(503, "Função ainda não ativada no servidor (CONF_EMAIL_1).", origin) : failU(r.code, origin);
  if (r.data?.confirmado) return out(200, { ok: true, jaConfirmado: true }, origin);
  const up = await c.admin.auth.admin.updateUserById(String(r.data.auth_user_id), { email_confirm: true });
  if (up.error) return failU("DB_ERROR", origin);
  const g = await rpc(c.admin, "edge_usu_pedido_confirmar_email", { ...args, p_registrar: true });
  return out(200, { ok: true, confirmado: true, registrado: !g.code }, origin);
}

async function aPedidoReenviar(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const pedido = String(b.pedidoId ?? "");
  if (!RE_UUID.test(pedido)) return failU("ACCESS_REQUEST_NOT_FOUND", origin);
  const r = await rpc(c.admin, "edge_usu_pedido", { p_actor_auth_user_id: user.id, p_request_id: pedido, p_registrar_reenvio: false });
  if (r.code) return failU(r.code, origin);
  if (r.data?.confirmado) return out(200, { ok: true, jaConfirmado: true }, origin);
  const env = await c.anon().auth.resend({ type: "signup", email: String(r.data.email), options: { emailRedirectTo: appUrl() } }).catch((e: unknown) => ({ error: e }));
  if ((env as any)?.error) return fail(429, "Aguarde um minuto e tente reenviar de novo.", origin);
  await rpc(c.admin, "edge_usu_pedido", { p_actor_auth_user_id: user.id, p_request_id: pedido, p_registrar_reenvio: true });
  return out(200, { ok: true, enviado: true }, origin);
}

async function aPedidoEmail(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const pedido = String(b.pedidoId ?? ""), novo = norm(b.email);
  if (!RE_UUID.test(pedido)) return failU("ACCESS_REQUEST_NOT_FOUND", origin);
  if (!RE_MAIL.test(novo)) return failU("EMAIL_INVALID", origin);
  const r = await rpc(c.admin, "edge_usu_pedido", { p_actor_auth_user_id: user.id, p_request_id: pedido, p_registrar_reenvio: false });
  if (r.code) return failU(r.code, origin);
  const uid = String(r.data.auth_user_id), antigo = norm(r.data.email);
  if (novo === antigo) return out(200, { ok: true, mudou: false }, origin);
  // 1) Auth; 2) banco (grava e volta a "nao confirmado"); se o banco recusar, o Auth volta ao e-mail anterior
  const up = await c.admin.auth.admin.updateUserById(uid, { email: novo });
  if (up.error) return failU(emailJaExiste(up.error) ? "EMAIL_IN_USE" : "DB_ERROR", origin);
  const g = await rpc(c.admin, "edge_usu_pedido_email", { p_actor_auth_user_id: user.id, p_request_id: pedido, p_email: novo });
  if (g.code) {
    await c.admin.auth.admin.updateUserById(uid, { email: antigo }).catch(() => {});
    return failU(g.code, origin);
  }
  const env = await c.anon().auth.resend({ type: "signup", email: novo, options: { emailRedirectTo: appUrl() } }).catch((e: unknown) => ({ error: e }));
  return out(200, { ok: true, mudou: true, emailEnviado: !(env as any)?.error }, origin);
}

async function aIdentidade(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const target = String(b.user_account_id ?? "");
  if (!RE_UUID.test(target)) return fail(400, M.naoEncontrado, origin);
  const a = await authorize(c, user.id, target, "auth.user.correct_login");
  if (a.code) return authErr(a.code, M.masterCorrigir, origin);
  const idn = await rpc(c.admin, "edge_get_login_identity", { p_user_account_id: target });
  if (idn.code || !idn.data) return fail(500, M.erroGeral, origin);
  return out(200, { ok: true, usuario: String(idn.data.username ?? ""), email: String(idn.data.email ?? "") }, origin);
}

async function aExcluirUsuario(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const target = String(b.user_account_id ?? ""), motivo = String(b.motivo ?? "").trim().slice(0, 500);
  if (!RE_UUID.test(target)) return failU("USER_ACCOUNT_NOT_FOUND", origin);
  if (motivo.length < 10) return failU("REASON_REQUIRED", origin);
  const r = await rpc(c.admin, "edge_usu_excluir", { p_actor_auth_user_id: user.id, p_user_account_id: target, p_reason: motivo });
  if (r.code) return failU(r.code, origin);
  const uid = String(r.data?.auth_user_id ?? "");
  let authOk = true;
  if (RE_UUID.test(uid)) {
    const up = await c.admin.auth.admin.updateUserById(uid, { email: `excluido-${uid}@excluido.invalid`, email_confirm: true, ban_duration: BAN_DURACAO });
    const rv = await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: uid });
    authOk = !up.error && !rv.code;
  }
  // a conta ja esta revogada no banco (o login recusa); so o e-mail pode nao ter sido liberado
  return out(authOk ? 200 : 207, { ok: true, usuario: r.data?.usuario ?? "", emailLiberado: authOk,
    ...(authOk ? {} : { aviso: "Usuário excluído, mas o e-mail ainda não foi liberado para um novo cadastro. Tente excluir de novo mais tarde ou avise o suporte." }) }, origin);
}

// CONTA_EXCLUIR_1: a propria pessoa exclui a conta (Apple 5.1.1(v) / Google Play). O banco revoga e anonimiza; aqui saem as fotos
// e o login (exclusao "soft" do Auth: apaga e-mail, telefone, identidades e sessoes; a linha fica por causa do historico).
async function aExcluirMinhaConta(c: Clients, b: Json, user: { id: string }, origin: string | null) {
  const r = await rpc(c.admin, "edge_account_delete", {
    p_auth_user_id: user.id, p_confirm: String(b.confirmacao ?? ""), p_cancelar_igreja: b.cancelarIgreja === true,
  });
  if (r.code === "RPC_MISSING") return fail(503, "A exclusão de conta ainda não está ativa no servidor.", origin);
  if (r.code === "CONFIRMATION_REQUIRED") return fail(400, "Digite EXCLUIR para confirmar.", origin);
  if (r.code === "SOLE_MASTER") return fail(409, "Você é o único Master. Marque o cancelamento da igreja ou nomeie outro Master.", origin, { codigo: r.code });
  if (r.code) return fail(500, M.erroGeral, origin);

  let fotosFalha = 0;
  for (const f of (Array.isArray(r.data?.fotos) ? r.data.fotos : [])) {
    for (const pasta of [`${f.igreja}/people/${f.pessoa}`, `${f.igreja}/${f.pessoa}`]) {
      const ls = await c.admin.storage.from(BUCKET_FOTOS).list(pasta, { limit: 1000 });
      if (ls.error) { fotosFalha++; continue; }
      const nomes = (ls.data || []).filter((o: any) => o && o.name && o.id).map((o: any) => `${pasta}/${o.name}`);
      if (nomes.length && (await c.admin.storage.from(BUCKET_FOTOS).remove(nomes)).error) fotosFalha += nomes.length;
    }
  }

  const del = await c.admin.auth.admin.deleteUser(user.id, true);
  if (del.error) {   // reserva: libera o e-mail e bloqueia o login
    const up = await c.admin.auth.admin.updateUserById(user.id, { email: `excluido-${user.id}@excluido.invalid`, email_confirm: true, ban_duration: BAN_DURACAO });
    await rpc(c.admin, "edge_revoke_sessions", { p_auth_user_id: user.id });
    if (up.error) return fail(500, "Seu acesso foi removido, mas o login não foi apagado. Fale com o suporte: garcia.a.diogo@outlook.com.", origin);
  }
  return out(200, { ok: true, resultado: r.data?.resultado ?? "", fotosFalha }, origin);
}

async function aChangePassword(c: Clients, b: Json, user: { id: string; email?: string }, origin: string | null) {
  const atual = String(b.atual ?? ""), nova = String(b.nova ?? "");
  if (nova.length < 8) return fail(400, M.senhaNova, origin);
  const acc = await rpc(c.admin, "edge_account_by_auth_user", { p_auth_user_id: user.id });
  if (acc.code || !acc.data) return fail(404, M.naoEncontrado, origin);
  if (acc.data.status !== "active") return fail(403, M.bloqueado, origin);
  // v38: quem entrou com a senha temporaria nao precisa informar a atual
  if (!acc.data.must_change_password) {
    if (!user.email) return fail(500, M.erroGeral, origin);
    const t = await c.anon().auth.signInWithPassword({ email: user.email, password: atual });
    if (servidorFalhou(t.data, t.error)) return instavel(c, user.email ?? "", origin);
    if (t.error || !t.data?.session) return fail(403, M.senhaAtual, origin);
    await c.admin.auth.admin.signOut(t.data.session.access_token).catch(() => {}); // descarta a sessao de teste
  }
  const up = await c.admin.auth.admin.updateUserById(user.id, { password: nova });
  if (up.error) return fail(500, M.erroGeral, origin);
  const done = await rpc(c.admin, "edge_complete_password_change", { p_user_account_id: acc.data.user_account_id });
  if (done.code) return fail(500, M.erroGeral, origin);
  return out(200, { ok: true }, origin);
}

// LV_VISITA_1: geocodificacao do endereco da casa (OpenStreetMap / Nominatim)
const UF_NOME: Record<string, string> = {
  AC: "Acre", AL: "Alagoas", AP: "Amapá", AM: "Amazonas", BA: "Bahia", CE: "Ceará", DF: "Distrito Federal", ES: "Espírito Santo",
  GO: "Goiás", MA: "Maranhão", MT: "Mato Grosso", MS: "Mato Grosso do Sul", MG: "Minas Gerais", PA: "Pará", PB: "Paraíba", PR: "Paraná",
  PE: "Pernambuco", PI: "Piauí", RJ: "Rio de Janeiro", RN: "Rio Grande do Norte", RS: "Rio Grande do Sul", RO: "Rondônia", RR: "Roraima",
  SC: "Santa Catarina", SP: "São Paulo", SE: "Sergipe", TO: "Tocantins",
};
// LV-GEO-2: o Nominatim recusa pedidos vindos dos servidores do Supabase (nenhum endereco ganhou coordenada). Agora:
//   - falha do servico (HTTP/rede) e diferente de "nao encontrado" e NAO e gravada como osm:nao_encontrado;
//   - com o Nominatim fora, tenta o Photon (komoot), com os mesmos dados do OpenStreetMap, aceitando so resultado
//     da MESMA cidade (sem isso "Rua Sete de Setembro, Matao" caia em Timburi) e do tipo pedido.
const UA_OSM = { "User-Agent": "2Gather/1.0 (gestao de igrejas; https://2gather.app.br)", "Accept-Language": "pt-BR" };
const semAcento = (t: string) => t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
type Busca = { a: { lat: number; lng: number; tipo: string } | null; falhou: boolean };
async function nominatimB(params: Record<string, string>): Promise<Busca> {
  const qs = new URLSearchParams({ ...params, format: "jsonv2", limit: "1", addressdetails: "0", countrycodes: "br" });
  if (!params.q) qs.set("country", "Brasil");
  const r = await fetch("https://nominatim.openstreetmap.org/search?" + qs.toString(), { headers: UA_OSM }).catch(() => null);
  if (!r || !r.ok) return { a: null, falhou: true };
  const j = await r.json().catch(() => null);
  if (!Array.isArray(j)) return { a: null, falhou: true };
  const x = j[0], lat = x ? Number(x.lat) : NaN, lng = x ? Number(x.lon) : NaN;
  if (!x || !isFinite(lat) || !isFinite(lng)) return { a: null, falhou: false };
  return { a: { lat, lng, tipo: String(x.addresstype ?? x.type ?? "") }, falhou: false };
}
async function photonB(texto: string, cidade: string, tipos: string[]): Promise<Busca> {
  const qs = new URLSearchParams({ q: texto.slice(0, 200), limit: "8", bbox: "-74,-34,-34,6" });
  const r = await fetch("https://photon.komoot.io/api/?" + qs.toString(), { headers: UA_OSM }).catch(() => null);
  if (!r || !r.ok) return { a: null, falhou: true };
  const j = await r.json().catch(() => null);
  if (!j || !Array.isArray(j.features)) return { a: null, falhou: true };
  const c = semAcento(cidade);
  const f = j.features.find((x: any) => {
    const p = x?.properties ?? {};
    return p.countrycode === "BR" && tipos.includes(String(p.type ?? "")) && semAcento(String(p.city ?? p.county ?? "")) === c;
  });
  const co = f?.geometry?.coordinates, lat = co ? Number(co[1]) : NaN, lng = co ? Number(co[0]) : NaN;
  if (!f || !isFinite(lat) || !isFinite(lng)) return { a: null, falhou: false };
  return { a: { lat, lng, tipo: String(f.properties.type) }, falhou: false };
}
async function aGeoLV(c: Clients, b: Json, user: { id: string; jwt: string }, origin: string | null) {
  const church = String(b.igrejaId ?? ""), pessoa = String(b.pessoaId ?? "");
  if (!RE_UUID.test(church) || !RE_UUID.test(pessoa)) return fail(400, "Requisição inválida.", origin);
  const e = await rpc(c.asUser(user.jwt), "v39_lv_endereco_geo", { p_church_id: church, p_person_id: pessoa });
  if (e.code === "RPC_MISSING") return out(200, { ok: true, em_preparacao: true }, origin);
  if (e.code === "PERMISSION_DENIED") return fail(403, M.semPermissao, origin);
  if (e.code) return fail(500, M.erroGeral, origin);
  const d = e.data ?? {};
  if (d.semEndereco) return out(200, { ok: true, semEndereco: true }, origin);
  if (d.temCoordenada) return out(200, { ok: true, temCoordenada: true, fonte: d.fonte }, origin);
  if (!d.tentar || !RE_UUID.test(String(d.enderecoId ?? ""))) return out(200, { ok: true, naoEncontrado: true }, origin);
  // cidade no cadastro vem como "Matão/SP": separa a UF
  let cidade = String(d.cidade ?? "").trim(), uf = String(d.uf ?? "").trim().toUpperCase();
  const m = /^(.*?)\s*[\/,-]\s*([A-Za-z]{2})$/.exec(cidade);
  if (m) { cidade = m[1].trim(); uf = uf || m[2].toUpperCase(); }
  const rua = String(d.rua ?? "").trim().slice(0, 120), num = String(d.numero ?? "").trim().slice(0, 12);
  const cep = String(d.cep ?? "").replace(/\D/g, "");
  if (!rua || !cidade) return out(200, { ok: true, naoEncontrado: true }, origin);
  const base: Record<string, string> = { city: cidade.slice(0, 80) };
  if (UF_NOME[uf]) base.state = UF_NOME[uf];
  let fonte = "", achou: { lat: number; lng: number; tipo: string } | null = null, falhas = 0;   // LV-GEO-2
  if (num) {
    const r1 = await nominatimB({ ...base, street: `${num} ${rua}`, ...(cep.length === 8 ? { postalcode: `${cep.slice(0, 5)}-${cep.slice(5)}` } : {}) });
    if (r1.falhou) falhas++;
    achou = r1.a;
    if (achou) fonte = ["house", "building", "residential", "place"].includes(achou.tipo) ? "osm:endereco" : "osm:rua";
  }
  if (!achou) { const r2 = await nominatimB({ ...base, street: rua }); if (r2.falhou) falhas++; achou = r2.a; if (achou) fonte = "osm:rua"; }
  if (!achou && falhas) {
    const ph = await photonB(`${rua}${num ? " " + num : ""}, ${cidade}${UF_NOME[uf] ? ", " + UF_NOME[uf] : ""}`, cidade, ["house", "street"]);
    if (ph.falhou) return out(200, { ok: true, osmIndisponivel: true }, origin);   // servico fora: nao grava "nao encontrado"
    achou = ph.a; if (achou) fonte = achou.tipo === "house" ? "osm:endereco" : "osm:rua";
  }
  const lat = achou ? achou.lat : NaN, lng = achou ? achou.lng : NaN;
  if (!achou || !isFinite(lat) || !isFinite(lng)) {
    await rpc(c.admin, "edge_lv_geo_salvar", { p_address_id: d.enderecoId, p_lat: null, p_lng: null, p_fonte: "osm:nao_encontrado" });
    return out(200, { ok: true, naoEncontrado: true }, origin);
  }
  const s = await rpc(c.admin, "edge_lv_geo_salvar", { p_address_id: d.enderecoId, p_lat: lat, p_lng: lng, p_fonte: fonte });
  if (s.code) return fail(500, M.erroGeral, origin);
  return out(200, { ok: true, temCoordenada: true, fonte }, origin);
}

// MAPA-GEO-1: posicao dos bairros para o mapa de distribuicao (Relatorios). Na v39 a acao "bairros" caia no Apps Script
// (bloqueado) e o mapa ficava sem pontos. So bairro e cidade vao ao OpenStreetMap (nunca nome ou dado da pessoa);
// ate 20 por chamada, 1 consulta por segundo (regra de uso do Nominatim); conta ativa obrigatoria.
async function aGeoBairros(c: Clients, b: Json, user: { id: string; jwt: string }, origin: string | null) {
  const acc = await rpc(c.admin, "edge_account_by_auth_user", { p_auth_user_id: user.id });
  if (acc.code || !acc.data) return fail(404, M.naoEncontrado, origin);
  if (acc.data.status !== "active") return fail(403, M.bloqueado, origin);
  const itens = Array.isArray(b.itens) ? (b.itens as any[]).slice(0, 20) : [];
  const pontos: { chave: string; lat: number | null; lng: number | null }[] = [];
  for (let i = 0; i < itens.length; i++) {
    const it = itens[i] ?? {};
    const chave = String(it.chave ?? "").slice(0, 200), bairro = String(it.bairro ?? "").trim().slice(0, 100);
    let cidade = String(it.cidade ?? "").trim().slice(0, 80), uf = "";
    const m = /^(.*?)\s*[\/,-]\s*([A-Za-z]{2})$/.exec(cidade);
    if (m) { cidade = m[1].trim(); uf = m[2].toUpperCase(); }
    if (!chave || !bairro || !cidade) continue;
    if (i > 0) await new Promise((ok) => setTimeout(ok, 1100));
    const texto = [bairro, cidade, UF_NOME[uf] || "", "Brasil"].filter(Boolean).join(", ");
    let b1 = await nominatimB({ q: texto });   // LV-GEO-2: com o Nominatim fora, Photon (mesma cidade)
    if (b1.falhou) b1 = await photonB(texto, cidade, ["district", "locality", "neighbourhood", "suburb", "quarter", "street"]);
    if (b1.falhou) continue;   // servico fora: nao grava "nao encontrado"; o app tenta de novo depois
    pontos.push({ chave, lat: b1.a ? b1.a.lat : null, lng: b1.a ? b1.a.lng : null });
  }
  return out(200, { ok: true, pontos }, origin);
}

// ---------- CONVITE_APP_1: convite pela ficha da pessoa ----------
const M_CONVITE: Record<string, string> = {
  INVITE_INVALID: "Este convite não vale mais. Peça um convite novo à liderança.",
  INVITE_USED: "Este convite já foi usado. Entre com o usuário e a senha que você criou (ou toque em “Esqueci a senha ou o usuário”).",
  INVITE_EXPIRED: "Este convite venceu (vale 72 horas). Peça um convite novo à liderança.",
  INVITE_BLOCKED: "Este convite não pode ser usado. Fale com a liderança.",
};
async function conviteHash(b: Json): Promise<string | null> {
  const t = String(b.token ?? "").trim().toLowerCase();
  return RE_TOKEN.test(t) ? await sha256hex(t) : null;
}
async function aConviteVer(c: Clients, b: Json, origin: string | null) {
  const h = await conviteHash(b);
  if (!h) return fail(400, M_CONVITE.INVITE_INVALID, origin, { codigo: "INVITE_INVALID" });
  const r = await rpc(c.admin, "edge_invite_check", { p_token_hash: h });
  if (r.code === "RPC_MISSING") return fail(503, M.config, origin);
  if (r.code) return fail(M_CONVITE[r.code] ? 410 : 500, M_CONVITE[r.code] || M.erroGeral, origin, { codigo: r.code });
  return out(200, { ok: true, nome: r.data?.nome ?? "", igreja: r.data?.igreja ?? "", igrejaId: r.data?.igrejaId ?? "",
                    nivel: r.data?.nivel ?? "", expira: r.data?.expira ?? null }, origin);
}
async function aConviteAceitar(c: Clients, b: Json, req: Request, origin: string | null) {
  const h = await conviteHash(b);
  if (!h) return fail(400, M_CONVITE.INVITE_INVALID, origin, { codigo: "INVITE_INVALID" });
  const usuario = norm(b.usuario), senha = String(b.senha ?? ""), email = norm(b.email), politicaV = String(b.politicaV ?? "").trim();
  if (!RE_USER.test(usuario)) return fail(400, M.usuarioFormato, origin);
  if (senha.length < 8) return fail(400, M.senhaMin, origin);
  if (!RE_MAIL.test(email)) return fail(400, M.email, origin);
  if (b.aceite !== true) return fail(400, M.aceite, origin);
  if (!RE_VERSAO.test(politicaV)) return fail(409, M.politicaAtualizada, origin, { codigo: "PRIVACY_VERSION_NOT_CURRENT" });

  const ck = await rpc(c.admin, "edge_invite_check", { p_token_hash: h });   // antes de criar qualquer conta
  if (ck.code === "RPC_MISSING") return fail(503, M.config, origin);
  if (ck.code) return fail(M_CONVITE[ck.code] ? 410 : 500, M_CONVITE[ck.code] || M.erroGeral, origin, { codigo: ck.code });
  const av = await rpc(c.admin, "edge_username_available", { p_username: usuario });
  if (av.code) return fail(500, M.erroGeral, origin);
  if (av.data !== true) return fail(409, M.usuarioExiste, origin, { codigo: "USERNAME_TAKEN", sugestoes: await sugerirUsuarios(c, usuario, String(ck.data?.nome ?? "")) });

  const created = await c.admin.auth.admin.createUser({ email, password: senha, email_confirm: false });
  if (created.error && emailJaExiste(created.error)) return await emailJaExisteResp(c, email, origin);
  if (created.error || !created.data?.user) return fail(500, M.cadastroGenerico, origin);
  const uid = created.data.user.id;

  const r = await rpc(c.admin, "edge_invite_accept", {
    p_token_hash: h, p_auth_user_id: uid, p_username: usuario, p_email: email, p_term_version: politicaV, p_fingerprint: await fingerprint(req),
  });
  if (r.code) {
    await c.admin.auth.admin.deleteUser(uid).catch(() => {});   // nao deixa conta Auth orfa
    if (M_CONVITE[r.code]) return fail(410, M_CONVITE[r.code], origin, { codigo: r.code });
    if (r.code === "USERNAME_UNAVAILABLE") return fail(409, M.usuarioExiste, origin, { codigo: "USERNAME_TAKEN" });
    if (r.code === "USERNAME_INVALID") return fail(400, M.usuarioFormato, origin);
    if (r.code === "EMAIL_INVALID") return fail(400, M.email, origin);
    if (r.code === "PRIVACY_VERSION_NOT_CURRENT") return fail(409, M.politicaAtualizada, origin, { codigo: r.code });
    if (r.code === "PRIVACY_POLICY_MISSING") return fail(503, M.politicaAusente, origin, { codigo: r.code });
    if (r.code === "RPC_MISSING") return fail(503, M.config, origin);
    return fail(500, M.cadastroGenerico, origin);
  }
  const env = await c.anon().auth.resend({ type: "signup", email, options: { emailRedirectTo: appUrl() } }).catch((e: unknown) => ({ error: e }));
  return out(200, { ok: true, usuario, confirmarEmail: true, emailEnviado: !(env as any)?.error }, origin);
}

// ---------- entrada ----------
export async function handle(req: Request): Promise<Response> {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders(origin) });
  if (req.method !== "POST") return fail(405, "Método não permitido.", origin);
  if (Number(req.headers.get("content-length") || 0) > 20000) return fail(413, "Requisição muito grande.", origin);

  let b: Json;
  try { b = await req.json(); } catch { return fail(400, "Requisição inválida.", origin); }

  let c: Clients;
  try { c = makeClients(); } catch { return fail(503, M.config, origin); }

  try {
    const acao = String(b.acao ?? "");
    switch (acao) {
      case "login": return await aLogin(c, b, req, origin);
      case "cadastro": return await aRegister(c, b, req, origin);
      case "recuperar": return await aForgot(c, b, req, origin);
      case "gcsPublico": return await aGcs(c, b, origin);
      case "politica": return await aPolicy(c, b, origin);
      case "configPublica": return await aConfigPublic(c, b, origin);
      case "perfisCadastro": return await aSignupProfiles(c, b, origin);
      case "igrejasCadastro": return await aSignupChurches(c, origin);
      case "usuarioDisponivel": return await aUsernameCheck(c, b, origin);
      case "reenviarConfirmacao": return await aResendConfirm(c, b, req, origin);
      case "despacharEmails": return await aDispatch(c, origin);
      case "conviteVer": return await aConviteVer(c, b, origin);                 // CONVITE_APP_1
      case "conviteAceitar": return await aConviteAceitar(c, b, req, origin);
    }
    if (acao === "passkeyEntrar") {   // PASSKEY-1: com a sessao aberta pelo passkey
      const user = await callerOf(c.admin, req);
      if (!user) return fail(401, "Sessão expirada. Entre com Face ID / digital de novo.", origin, { sessao: false });
      return await aPasskeyEntrar(c, user as Chamador, req, origin);
    }
    if (acao === "googleEntrar" || acao === "cadastroGoogle" || acao === "googleVincular") {   // LOGIN-GOOGLE-1: com a sessao do Google
      const user = await callerOf(c.admin, req);
      if (!user) return fail(401, "Sessão do Google expirada. Toque em “Entrar com Google” de novo.", origin, { sessao: false });
      if (acao === "googleVincular") return await aGoogleVincular(c, b, user as Chamador, req, origin);
      return acao === "googleEntrar" ? await aGoogleEntrar(c, user as Chamador, req, origin) : await aGoogleCadastro(c, b, user as Chamador, req, origin);
    }
    if (["trocarSenha", "redefinirSenha", "encerrarSessoes", "corrigirUsuario", "anonimizarConta", "geoLV", "geoBairros",
         "pedidoEmail", "pedidoReenviar", "pedidoConfirmarEmail", "identidadeUsuario", "excluirUsuario", "excluirMinhaConta"].includes(acao)) {
      const user = await callerOf(c.admin, req);
      if (!user) return fail(401, "Sessão expirada. Entre novamente.", origin, { sessao: false });
      if (acao === "trocarSenha") return await aChangePassword(c, b, user, origin);
      if (acao === "redefinirSenha") return await aAdminReset(c, b, user, origin);
      if (acao === "encerrarSessoes") return await aAdminRevoke(c, b, user, origin);
      if (acao === "anonimizarConta") return await aAnonymizeAccount(c, b, user, origin);
      if (acao === "geoLV") return await aGeoLV(c, b, user, origin);
      if (acao === "geoBairros") return await aGeoBairros(c, b, user, origin);
      if (acao === "pedidoEmail") return await aPedidoEmail(c, b, user, origin);        // USU_GESTAO_1
      if (acao === "pedidoReenviar") return await aPedidoReenviar(c, b, user, origin);
      if (acao === "pedidoConfirmarEmail") return await aPedidoConfirmarEmail(c, b, user, origin);   // CONF_EMAIL_1
      if (acao === "identidadeUsuario") return await aIdentidade(c, b, user, origin);
      if (acao === "excluirUsuario") return await aExcluirUsuario(c, b, user, origin);
      if (acao === "excluirMinhaConta") return await aExcluirMinhaConta(c, b, user, origin);   // CONTA_EXCLUIR_1
      return await aAdminCorrect(c, b, user, origin);
    }
    return fail(400, "Ação desconhecida.", origin);
  } catch {
    return fail(500, M.erroGeral, origin); // sem detalhes: nada de segredo na resposta
  }
}

if (typeof Deno !== "undefined" && (Deno as any).serve) (Deno as any).serve(handle);
