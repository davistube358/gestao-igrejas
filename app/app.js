
/* ═══════════════════════════════════════════════════════════════
   2GATHER · App (PWA)
   ═══════════════════════════════════════════════════════════════ */
function mostrarErro(msg, origem, arquivo) {
  try { if (window.g2LogEvento) window.g2LogEvento('erro', msg + (origem ? ' (' + origem + ')' : '') + (arquivo ? ' · ' + String(arquivo).split('?')[0].split('/').pop() : '')); } catch (e) {}   // LOG_1
  var el = document.getElementById('erro'); if (!el) return;
  el.style.display = 'block'; el.innerHTML = '';
  var t = document.createElement('div'); t.textContent = 'Erro no app: ' + msg + (origem ? ' (' + origem + ')' : ''); el.appendChild(t);
  var b = document.createElement('button'); b.textContent = 'Fechar'; b.onclick = function () { el.style.display = 'none'; }; el.appendChild(b);
}
window.onerror = function (m, u, l, c) { mostrarErro(m, 'linha ' + l, u); return false; };

(function () {
try {

var APP = window.APP_CONFIG || {};
var URL_PADRAO = APP.apiUrl || 'https://script.google.com/macros/s/AKfycbxKyZ1pzhXbWCK-6vtO2av2ip08yxSY8QbyYWfrTyvpRzoU52Rqj1z9jZ1o3o4xKaJYPA/exec';
var MODO_PWA = !!APP.apiUrl || !!window.V39_CONFIG;   // app instalado (Cloudflare Pages). RAIZ-1: a v39 é sempre PWA hospedado (nunca roda dentro do Apps Script); antes dependia do apiUrl da v38 e por isso o service worker, o ícone padrão e as notificações pelo service worker não ligavam na v39. A comunicação com o servidor não muda: na v39 o chamarBruto vai à Edge (APPS-SCRIPT-0).
var ICONE_2G = 'icons/icon-192.png';
// padrão antes da 1ª configuração: no app instalado (PWA) é o 2Gather; na página antiga, o logo embutido
var LOGO_PADRAO = (window.APP_CONFIG && (window.APP_CONFIG.apiUrl || window.V39_CONFIG)) ? ICONE_2G : document.getElementById('h-img').getAttribute('src');   // MULTI-1: na v39 o padrão é o 2Gather (antes caía no logo embutido)
var LOGO = LOGO_PADRAO;        // ícone usado na barra superior e nas telas internas
var VERSAO_APP = 38;
var SERVIDOR_ESPERADO = 33;      // versão do Código.gs que acompanha este app
var EXIGE_HOSPEDADO = true;      // segurança: o app só funciona pelo endereço oficial (dados nunca trafegam pela URL)

/* ───────── armazenamento ───────── */
var STORE_OK = true, MEM = {}, servidorV = null;
try { localStorage.setItem('__t', '1'); localStorage.removeItem('__t'); } catch (e) { STORE_OK = false; }
function lsGet(k) { try { return STORE_OK ? localStorage.getItem(k) : (MEM[k] || null); } catch (e) { return MEM[k] || null; } }
function lsSet(k, v) {
  try { if (STORE_OK) localStorage.setItem(k, v); else MEM[k] = v; }
  catch (e) {
    /* MEMBROS-SESSAO-1: aparelho sem espaço. Antes a gravação falhava calada e, ao reabrir o app, voltava uma lista antiga ou vazia.
       O cache de fotos (o app baixa de novo do servidor) sai primeiro para os dados (cadastros, configuração) caberem. */
    MEM[k] = v;
    if (STORE_OK && k !== 'gcbv5_fotosp' && k !== 'gcbv5_fotos') {
      try { localStorage.removeItem('gcbv5_fotosp'); localStorage.removeItem('gcbv5_fotos'); localStorage.setItem(k, v); delete MEM[k]; console.warn('[2Gather] armazenamento cheio: cache de fotos liberado para gravar', k); }
      catch (e2) { console.warn('[2Gather] armazenamento cheio: não gravou', k, e2); }
    }
  }
}
function lsDel(k) { try { if (STORE_OK) localStorage.removeItem(k); delete MEM[k]; } catch (e) {} }
function lerJSON(k, def) { var v = lsGet(k); if (!v) return def; try { return JSON.parse(v); } catch (e) { return def; } }

/** DS-1: valor de um token do Design Kit (para canvas/Leaflet, que não leem var(--g-*)) */
/** DS-1: classe de badge do kit a partir da cor de status usada pelos módulos (DESIGN.md §8) */
function gBadgeCls(cor) {
  var c = String(cor || '');
  if (/danger|vermelho/.test(c)) return 'g-badge--danger';
  if (/warning|amarelo/.test(c)) return 'g-badge--warning';
  if (/success|verde/.test(c)) return 'g-badge--success';
  if (/lavender/.test(c)) return 'g-badge--lavender';
  if (/coral|--pri/.test(c)) return 'g-badge--coral';
  return 'g-badge--neutral';
}
function gTok(n) { try { return getComputedStyle(document.documentElement).getPropertyValue(n).trim(); } catch (e) { return ''; } }
/* DS-HOTFIX-1: o app.js roda dentro de uma função; os módulos app_v39_* (Ministérios, Kids, Escala) usam estes dois, então ficam no window */
window.gBadgeCls = gBadgeCls; window.gTok = gTok;
var K_CFG = 'gcbv5_cfg', K_DB = 'gcbv5_db', K_FOTOS = 'gcbv5_fotos';
var cfg = lerJSON(K_CFG, {});
cfg.url = MODO_PWA ? URL_PADRAO : (cfg.url || URL_PADRAO);
var db = lerJSON(K_DB, null) || { pessoas: [], encontros: [], gcs: [], equipe: [], pendentes: 0 };
var fotos = lerJSON(K_FOTOS, {});
function salvarCfg() { lsSet(K_CFG, JSON.stringify(cfg)); }
function salvarDB() { lsSet(K_DB, JSON.stringify(db)); }
function salvarFotos() { lsSet(K_FOTOS, JSON.stringify(fotos)); }

var MODO_SCRIPT = !!(typeof google !== 'undefined' && google.script && google.script.run);

/* ───────── utilidades ───────── */
function $(id) { return document.getElementById(id); }
function esc(s) { return String(s == null ? '' : s).replace(/[<>&"']/g, function (c) { return { '<': '&lt;', '>': '&gt;', '&': '&amp;', '"': '&quot;', "'": '&#39;' }[c]; }); }
function pad(n) { return ('0' + n).slice(-2); }
function isoData(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
function hoje() { return isoData(new Date()); }
function agora() { return new Date().toISOString(); }
function parseData(s) { var p = String(s || '').split('-'); return p.length === 3 ? new Date(+p[0], +p[1] - 1, +p[2]) : null; }
function br(s) { return s ? s.slice(8, 10) + '/' + s.slice(5, 7) : ''; }
function brCompleto(s) { return s ? s.slice(8, 10) + '/' + s.slice(5, 7) + '/' + s.slice(0, 4) : ''; }
function horaLocal(iso) { var d = new Date(iso); return isNaN(d) ? '' : pad(d.getHours()) + ':' + pad(d.getMinutes()); }
function dataHoraLocal(iso) { var d = new Date(iso); return isNaN(d) ? '' : pad(d.getDate()) + '/' + pad(d.getMonth() + 1) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes()); }
function diasEntre(a, b) { return Math.round((b - a) / 86400000); }
function pri(n) { return String(n || '').trim().split(' ')[0]; }
function ini(n) { return String(n || '?').trim().split(' ').filter(Boolean).slice(0, 2).map(function (x) { return x[0]; }).join('').toUpperCase(); }
function fone(f) { return String(f || '').replace(/\D/g, ''); }
function pct(x) { return Math.round(x * 100) + '%'; }
function valor(v) {
  var t = String(v == null ? '' : v).trim().replace(/[^\d,.-]/g, '');
  if (!t) return 0;
  if (t.indexOf(',') >= 0) t = t.replace(/\./g, '').replace(',', '.');
  else if (/^-?\d{1,3}(\.\d{3})+$/.test(t)) t = t.replace(/\./g, '');   // 1.080 = mil e oitenta
  var n = parseFloat(t); return isNaN(n) ? 0 : Math.round(n * 100) / 100;
}
function moeda(n) {
  n = Math.round((+n || 0) * 100) / 100;
  var p = n.toFixed(2).split('.'), i = p[0].replace(/\B(?=(\d{3})+(?!\d))/g, '.');
  return 'R$ ' + i + ',' + p[1];
}
function moedaCurta(n) { return n >= 10000 ? 'R$ ' + num1(n / 1000) + ' mil' : moeda(n).replace(/,00$/, ''); }
function campoMoeda(v) { var n = valor(v); return n ? n.toFixed(2).replace('.', ',') : ''; }
function nomeChamado(p) { return String(p.apelido || '').trim() || pri(p.nome); }
function num1(x) { return (Math.round(x * 10) / 10).toFixed(1).replace('.', ','); }
var toastT;
function toast(msg, ms) { var t = $('toast'); t.textContent = msg; t.style.display = 'block'; clearTimeout(toastT); toastT = setTimeout(function () { t.style.display = 'none'; }, ms || 2800); }
/* PROMPT-1: janela própria no lugar da caixa nativa window.prompt. O app instalado (PWA) no Android/Chrome lançou o erro "...is not supported"
   (log de 04/12/2026) e travava motivo da falta, justificativa do Lar de Vida, recusas etc. Mesmo texto, mesmo valor inicial;
   Cancelar (botão, X do POPUP-4 ou Esc) devolve null, como a caixa nativa. o.erro(valor) devolve a mensagem de validação: a janela
   continua aberta com a mensagem e o texto digitado (antes o fluxo parava com um toast). Devolve uma Promise<string|null>. */
function gPedirTexto(o) {
  o = o || {};
  return new Promise(function (resolve) {
    var ant = $('g-pedir-texto'); if (ant && ant._g2fim) ant._g2fim(null);
    var foco = document.activeElement, ov = document.createElement('div');
    ov.id = 'g-pedir-texto'; ov.className = 'g-overlay g-overlay--sheet';
    ov.setAttribute('role', 'dialog'); ov.setAttribute('aria-modal', 'true'); ov.setAttribute('aria-labelledby', 'gpt-msg');
    ov.style.zIndex = '10050';   // acima das janelas dos módulos (z 10000)
    ov.innerHTML = '<div class="g-modal">' + (o.titulo ? '<div class="g-modal__head"><h3 class="g-h3" id="gpt-tit"></h3></div>' : '') +
      '<div class="g-modal__body"><div class="g-field" id="gpt-f" style="margin-bottom:0"><label class="g-label" for="gpt-v" id="gpt-msg" style="white-space:pre-line;padding-right:36px"></label>' +
      '<input id="gpt-v" class="g-input" type="' + (o.senha ? 'password' : 'text') + '" autocomplete="' + (o.senha ? 'new-password' : 'off') + '" enterkeyhint="done">' +
      '<div class="g-help" id="gpt-err" role="alert" hidden></div></div></div>' +
      '<div class="g-modal__foot"><button type="button" class="g-btn g-btn--outline" data-fechar="1" id="gpt-cancelar">Cancelar</button>' +
      '<button type="button" class="g-btn g-btn--primary" id="gpt-ok">' + esc(o.ok || 'OK') + '</button></div></div>';
    if (o.titulo) ov.querySelector('#gpt-tit').textContent = o.titulo;
    ov.querySelector('#gpt-msg').textContent = o.texto == null ? '' : String(o.texto);
    var inp = ov.querySelector('#gpt-v'), err = ov.querySelector('#gpt-err'), fld = ov.querySelector('#gpt-f'), feito = false;
    inp.value = o.valor == null ? '' : String(o.valor);
    function fim(v) {
      if (feito) return; feito = true; ov._g2fim = null;
      if (ov.parentNode) ov.parentNode.removeChild(ov);
      try { if (foco && foco.focus && foco.isConnected) foco.focus(); } catch (x) { /* foco perdido */ }
      resolve(v);
    }
    function ok() {
      var v = inp.value, m = typeof o.erro === 'function' ? o.erro(v) : '';
      if (m) { err.textContent = m; err.hidden = false; fld.classList.add('is-error'); inp.focus(); return; }
      fim(v);
    }
    ov._g2fim = fim;
    ov.querySelector('#gpt-ok').addEventListener('click', ok);
    ov.querySelector('#gpt-cancelar').addEventListener('click', function () { fim(null); });
    inp.addEventListener('input', function () { if (!err.hidden) { err.hidden = true; fld.classList.remove('is-error'); } });
    ov.addEventListener('keydown', function (ev) {
      if (ev.key === 'Escape') { ev.stopPropagation(); ev.preventDefault(); fim(null); }
      else if (ev.key === 'Enter' && ev.target === inp) { ev.preventDefault(); ok(); }
    });
    document.body.appendChild(ov);
    try { inp.focus(); if (inp.value) inp.select(); } catch (x) { /* sem foco */ }
  });
}
window.gPedirTexto = gPedirTexto;
function carregando(on, txt) { $('carregando').classList.toggle('on', !!on); $('carregando-txt').textContent = txt || 'Carregando...'; }

var DIAS = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'];
var PAPEL_NOME = { master: 'Master', pastor: 'Pastor(a)', supervisor: 'Supervisor', lider: 'Líder', discipulo: 'Discípulo', secretaria: 'Secretaria', tesouraria: 'Tesouraria', voluntario: 'Voluntário', voluntarioLV: 'Voluntário Lar de Vida', voluntarioInst: 'Voluntário Instituto', profissional: 'Profissional de saúde', voluntarioNivel: 'Voluntário' };
var ETAPAS = ['1. Visitou', '2. Frequentando', '3. Membro da igreja', '4. Batizado', '5. Em discipulado', '6. Em formação de líder', 'Instituto'];
/* SYNC-V39-22: FOTO. (1) Foto de pessoa (Pessoas): o arquivo agora é enviado no caminho que o banco exige (<igreja>/people/<pessoa>/<uuid>.jpg). Antes ia para <igreja>/<pessoa>/<hora>.jpg,
     o registro oficial era recusado em silêncio e a foto não ficava gravada no cadastro; agora, se o registro falhar, o app avisa. (2) Instituto: a foto do atendido aparece na ficha do médico e em
     Pacientes e prontuários (requer app_v39_instituto.js INST-8 e INST_S20).
   SYNC-V39-21: Instituto — telefone/WhatsApp do paciente na ficha do médico (INST_S19), código do paciente na agenda da secretaria e aviso de privacidade atualizado. Sem o S19 a ficha continua igual (sem telefone).
   SYNC-V39-20: Instituto — documentos (receita, orientações, prontuário) com a identidade do INSTITUTO (logo, CNPJ, endereço), registro profissional (CRM/CRP), 2ª via com registro de cada impressão e tela "Pacientes e prontuários". Requer app_v39_inst_prontuario.js (PRONT-2) e INST_S18.
   SYNC-V39-19: Instituto — ficha do atendimento com prontuário (anamnese, conduta, receita), histórico compartilhado entre profissionais de saúde, impressão/PDF; "Novo atendido" some para o profissional. Requer app_v39_inst_prontuario.js (PRONT-1) e INST_S15 v2.
   SYNC-V39-18: Instituto — agendas e atendimentos no Supabase (profissional = pessoa com acesso; prontuário cifrado). Requer app_v39_instituto.js INST-7 e INST_S14.
   SYNC-V39-17: etapas da jornada vêm da configuração da igreja (v39_journey_stages); 'Instituto' é fixa. */
var JORNADA = { visitante: '1. Visitou', promovido: '2. Frequentando', membro: '3. Membro da igreja', emUso: {}, podeEditar: false };
function JV() { return JORNADA.visitante || ETAPAS[0]; }
function JP() { return JORNADA.promovido || ETAPAS[1]; }
function JM() { return JORNADA.membro || ETAPAS[2]; }
function aplicarJornada(r) {
  if (!r || !Array.isArray(r.etapas) || !r.etapas.length) return;
  ETAPAS.length = 0; r.etapas.forEach(function (e) { ETAPAS.push(e); });
  if (ETAPAS.indexOf('Instituto') < 0) ETAPAS.push('Instituto');
  JORNADA = { visitante: r.visitante, promovido: r.promovido, membro: r.membro, emUso: r.emUso || {}, podeEditar: !!r.podeEditar };
}
var INST_ATIV = { Mercado: 'Mercado Solidário', Farmacia: 'Farmácia Solidária', 'Farmácia': 'Farmácia Solidária', Atendimento: 'Atendimentos', Curso: 'Cursos' };
function auxiliosInstituto(p) {
  var l = (p && p.instAtividades) || [];
  return l.length ? 'Instituto: ' + l.map(function (a) { return INST_ATIV[a] || a; }).join(', ') : '';
}
var CANAIS = ['Evangelismo', 'Convite de membros', 'GC', 'Redes sociais', 'Outros'];

/* ───────── SHA-256 (puro JS, funciona em qualquer navegador) ───────── */
function sha256(str) {
  var utf8 = unescape(encodeURIComponent(str)), i, j;
  var K = [], H = [], primo = 2, n = 0;
  function frac(x) { return ((x - Math.floor(x)) * 4294967296) | 0; }
  while (n < 64) {
    var ok = true;
    for (i = 2; i * i <= primo; i++) if (primo % i === 0) { ok = false; break; }
    if (ok) { if (n < 8) H[n] = frac(Math.pow(primo, 1 / 2)); K[n] = frac(Math.pow(primo, 1 / 3)); n++; }
    primo++;
  }
  var bytes = [];
  for (i = 0; i < utf8.length; i++) bytes.push(utf8.charCodeAt(i));
  var bitLen = bytes.length * 8;
  bytes.push(0x80);
  while (bytes.length % 64 !== 56) bytes.push(0);
  var hi = Math.floor(bitLen / 4294967296), lo = bitLen >>> 0;
  bytes.push((hi >>> 24) & 255, (hi >>> 16) & 255, (hi >>> 8) & 255, hi & 255, (lo >>> 24) & 255, (lo >>> 16) & 255, (lo >>> 8) & 255, lo & 255);
  function rr(v, a) { return (v >>> a) | (v << (32 - a)); }
  for (i = 0; i < bytes.length; i += 64) {
    var w = [];
    for (j = 0; j < 16; j++) w[j] = (bytes[i + j * 4] << 24) | (bytes[i + j * 4 + 1] << 16) | (bytes[i + j * 4 + 2] << 8) | bytes[i + j * 4 + 3];
    for (j = 16; j < 64; j++) {
      var s0 = rr(w[j - 15], 7) ^ rr(w[j - 15], 18) ^ (w[j - 15] >>> 3);
      var s1 = rr(w[j - 2], 17) ^ rr(w[j - 2], 19) ^ (w[j - 2] >>> 10);
      w[j] = (w[j - 16] + s0 + w[j - 7] + s1) | 0;
    }
    var a = H[0], b = H[1], c = H[2], d = H[3], e = H[4], f = H[5], g = H[6], h = H[7];
    for (j = 0; j < 64; j++) {
      var S1 = rr(e, 6) ^ rr(e, 11) ^ rr(e, 25), ch = (e & f) ^ (~e & g);
      var t1 = (h + S1 + ch + K[j] + w[j]) | 0;
      var S0 = rr(a, 2) ^ rr(a, 13) ^ rr(a, 22), mj = (a & b) ^ (a & c) ^ (b & c);
      var t2 = (S0 + mj) | 0;
      h = g; g = f; f = e; e = (d + t1) | 0; d = c; c = b; b = a; a = (t1 + t2) | 0;
    }
    H[0] = (H[0] + a) | 0; H[1] = (H[1] + b) | 0; H[2] = (H[2] + c) | 0; H[3] = (H[3] + d) | 0;
    H[4] = (H[4] + e) | 0; H[5] = (H[5] + f) | 0; H[6] = (H[6] + g) | 0; H[7] = (H[7] + h) | 0;
  }
  return H.map(function (x) { return ('00000000' + (x >>> 0).toString(16)).slice(-8); }).join('');
}
function hashSenha(usuario, senha) { return sha256(String(usuario).toLowerCase().trim() + ':' + senha); }
window.__sha256 = sha256;

/* ───────── comunicação com o servidor ───────── */
var JN = 0;
function jsonp(params, ms) {
  return new Promise(function (res, rej) {
    if (!cfg.url) return rej(new Error('Servidor não configurado.'));
    var cb = '__gc' + (++JN) + '_' + Date.now(), qs = [];
    for (var k in params) if (params[k] !== undefined && params[k] !== null) qs.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
    qs.push('callback=' + cb);
    var s = document.createElement('script');
    var tm = setTimeout(function () { fim(); rej(new Error('Tempo esgotado. Verifique a internet.')); }, ms || 30000);
    function fim() { clearTimeout(tm); try { delete window[cb]; } catch (e) { window[cb] = undefined; } if (s.parentNode) s.parentNode.removeChild(s); }
    window[cb] = function (j) { fim(); res(j); };
    s.onerror = function () { fim(); rej(new Error('Não foi possível falar com o servidor. Verifique a internet ou a publicação do Apps Script.')); };
    s.src = cfg.url + (cfg.url.indexOf('?') >= 0 ? '&' : '?') + qs.join('&');
    document.head.appendChild(s);
  });
}
function fatiar(txt) {
  var partes = [], i = 0;
  while (i < txt.length) {
    var tam = 1800;
    while (tam > 100 && encodeURIComponent(txt.substr(i, tam)).length > 1900) tam = Math.floor(tam * 0.8);
    partes.push(txt.substr(i, tam)); i += tam;
  }
  return partes;
}
/** PWA: POST text/plain (requisição simples, sem pré-checagem de CORS). Os dados vão só no corpo. */
function postar(json) {
  var ctl = typeof AbortController !== 'undefined' ? new AbortController() : null;
  var tm = setTimeout(function () { if (ctl) ctl.abort(); }, 45000);
  return fetch(URL_PADRAO, { method: 'POST', headers: { 'Content-Type': 'text/plain;charset=utf-8' }, body: json, redirect: 'follow', credentials: 'omit', signal: ctl ? ctl.signal : undefined })
    .then(function (r) { if (!r.ok) throw new Error('Servidor respondeu ' + r.status + '.'); return r.text(); })
    .then(function (t) { try { return JSON.parse(t); } catch (e) { throw new Error('Resposta inválida do servidor. Confira a publicação do Apps Script.'); } })
    .catch(function (e) { throw new Error(e && e.name === 'AbortError' ? 'Tempo esgotado. Verifique a internet.' : (e && e.message && /Servidor|Resposta/.test(e.message) ? e.message : 'Sem conexão com o servidor. Verifique a internet.')); })
    .then(function (x) { clearTimeout(tm); return x; }, function (e) { clearTimeout(tm); throw e; });
}
/* APPS-SCRIPT-0: na v39 (config Supabase) o Apps Script foi cortado. As ações públicas que existiam lá vão à Edge auth;
   qualquer outra é recusada com código claro (antes caía no JSONP, que a CSP da v39 bloqueia, e travava até o tempo esgotar). */
var V39_SEM_APPS_SCRIPT = !!window.V39_CONFIG;
var V39_EDGE_PUBLICAS = { recuperar: 1, gcsPublico: 1, politica: 1, configPublica: 1, perfisCadastro: 1, igrejasCadastro: 1,
  usuarioDisponivel: 1, reenviarConfirmacao: 1, despacharEmails: 1 };   // EMAIL-1
function v39EdgePublica(req) {
  var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
  if (!base || !anon) return Promise.reject(new Error('Configuração do Supabase indisponível.'));
  var corpo = {}; for (var k in req) if (k !== 'token') corpo[k] = req[k];
  return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
    headers: { 'Content-Type': 'application/json', 'apikey': anon, 'Authorization': 'Bearer ' + anon }, body: JSON.stringify(corpo) })
    .then(function (r) { return r.text().then(function (t) { var j = null; try { j = t ? JSON.parse(t) : null; } catch (_) {}
      if (!j) throw new Error('Resposta inválida do servidor.');
      if (!r.ok && j.ok !== false) j.ok = false;
      if (j.ok === false && !j.erro) j.erro = j.mensagem || j.message || 'Falha no servidor.';
      return j; }); })
    .catch(function (e) { if (e && /Resposta inválida/.test(e.message)) throw e; throw new Error('Sem conexão com o servidor. Verifique a internet.'); });
}
function chamarBruto(req, progresso) {
  if (V39_SEM_APPS_SCRIPT) {
    if (req && V39_EDGE_PUBLICAS[req.acao]) return v39EdgePublica(req);
    return Promise.reject(Object.assign(new Error('Ação indisponível nesta versão (' + ((req && req.acao) || '?') + '). O servidor antigo foi desligado.'), { code: 'V39_APPS_SCRIPT_CORTADO', action: req && req.acao }));
  }
  var json = JSON.stringify(req);
  if (MODO_SCRIPT) {
    return new Promise(function (res, rej) {
      google.script.run.withSuccessHandler(function (r) { try { res(JSON.parse(r)); } catch (e) { rej(new Error('Resposta inválida')); } })
        .withFailureHandler(function (e) { rej(new Error((e && e.message) || String(e))); }).api(json);
    });
  }
  if (MODO_PWA) return postar(json);
  if (encodeURIComponent(json).length <= 1900) return jsonp({ d: json });
  var partes = fatiar(json), sid = 's' + Date.now() + Math.floor(Math.random() * 1e4), p = Promise.resolve();
  partes.forEach(function (parte, i) {
    p = p.then(function () {
      if (progresso) progresso(i + 1, partes.length);
      return jsonp({ acao: 'up', sid: sid, i: i, n: partes.length, parte: parte }).then(function (r) { if (!r || !r.ok) throw new Error((r && r.erro) || 'Falha no envio'); });
    });
  });
  return p.then(function () { return jsonp({ acao: 'commit', sid: sid }, 45000); });
}
/* SYNC-V39-27: checagem de duplicado no cadastro (chamar('checarPessoa')) na v39. Antes não estava mapeada: a chamada falhava
   e o cadastro seguia sem checar. Usa a base de pessoas já sincronizada (v39_list_people), com as regras da v38:
   forte = mesmo nome + (mesmo telefone ou mesma data de nascimento); mesmo telefone sozinho = pode ser da família. */
function checarPessoaV39(d) {
  var dig = function (x) { var s = String(x || '').replace(/\D/g, ''); return s.length >= 8 ? s.slice(-8) : ''; };
  var tok = function (n) { return normalizar(n).split(' ').filter(Boolean); };
  var qn = normalizar(d.nome), qt = tok(d.nome), qf = dig(d.fone), qb = String(d.nasc || '').slice(0, 10);
  var mesmoNome = function (p) {
    var pn = normalizar(p.nome); if (!qn || !pn) return false;
    if (pn === qn) return true;
    var pt = tok(p.nome);
    return qt.length >= 2 && pt.length >= 2 && qt[0] === pt[0] && qt[qt.length - 1] === pt[pt.length - 1];
  };
  var itens = (db.pessoas || []).filter(function (p) { return p && p.id && !p.deleted; }).map(function (p) {
    var nm = mesmoNome(p), mf = !!(qf && dig(p.fone) === qf), mn = !!(qb && String(p.nasc || '').slice(0, 10) === qb);
    var primeiro = qt.length && tok(p.nome)[0] === qt[0];
    if (!(nm || mf || (mn && primeiro))) return null;
    var g = p.gcId ? gcPor(p.gcId) : null, f = String(p.fone || '').replace(/\D/g, '');
    return { id: p.id, nome: p.nome, apelido: p.apelido || '', gcId: p.gcId || '', gc: g ? g.nome : 'sem GC', lider: g ? (g.liderNome || '') : '',
      bairro: p.bairro || '', fone4: f.length >= 4 ? f.slice(-4) : '', tipo: p.tipo || '', status: p.status || '',
      visitasIgreja: +p.visitasIgreja || 0, visitaIgrejaEm: p.visitaIgrejaEm || '', soGC: !!p.soGC, mesmoFone: mf, forte: nm && (mf || mn) };   // GC-VIS-1: soGC
  }).filter(Boolean).sort(function (a, b) { return (b.forte - a.forte) || (b.mesmoFone - a.mesmoFone) || String(a.nome).localeCompare(String(b.nome), 'pt-BR'); });
  return { ok: true, itens: itens.slice(0, 20) };
}
/* MEUS-CAD-1: quem não recebe a lista geral de pessoas (ex.: Voluntário, que só vê os próprios cadastros) perdia o aviso
   "Esta pessoa já está cadastrada?". Sem casamento forte na busca local, pergunta ao banco (app.v39_checar_pessoa_cadastro:
   só nome + telefone/nascimento, no máximo 5, dados mínimos). Sem sinal, função ausente ou recusa: fica a busca local. */
function checarPessoaV39Servidor(d) {
  var loc = checarPessoaV39(d), ig = cfg.usuario && cfg.usuario.igrejaId;
  if (!ig || loc.itens.some(function (x) { return x.forte; }) || !String(d.nome || '').trim() || (!String(d.fone || '').replace(/\D/g, '') && !d.nasc)) return Promise.resolve(loc);
  var srv = v39RpcApp('v39_checar_pessoa_cadastro', { p_church_id: ig, p_nome: String(d.nome || ''), p_fone: d.fone || null, p_nasc: d.nasc || null }).then(function (r) {
    var vistos = {}, itens = [];
    ((r && Array.isArray(r.itens)) ? r.itens : []).concat(loc.itens).forEach(function (x) { if (x && x.id && !vistos[x.id]) { vistos[x.id] = 1; itens.push(x); } });
    itens.sort(function (a, b) { return (b.forte - a.forte) || (b.mesmoFone - a.mesmoFone) || String(a.nome).localeCompare(String(b.nome), 'pt-BR'); });
    return { ok: true, itens: itens.slice(0, 20) };
  }).catch(function () { return loc; });
  return Promise.race([srv, new Promise(function (ok) { setTimeout(function () { ok(loc); }, 6000); })]);
}
function chamar(acao, dados, progresso) {
  if (cfg.token === 'supabase-v39' && acao === 'checarPessoa' && !(window.G2_V39 && G2_V39.p1 && G2_V39.p1.isRead && G2_V39.p1.isRead(acao))) return checarPessoaV39Servidor(dados || {});   // MEUS-CAD-1
  if (cfg.token === 'supabase-v39' && window.G2_V39 && G2_V39.p1) {
    if (G2_V39.p1.isMutation(acao)) return G2_V39.p1.execute(acao,dados||{},progresso);
    if (G2_V39.p1.isRead(acao)) return G2_V39.p1.read(acao,dados||{});
    return Promise.reject(Object.assign(new Error('Acao v39 nao mapeada: '+acao+'. Fallback Google Apps Script bloqueado.'),{code:'V39_ACTION_NOT_MAPPED',action:acao}));
  }

  var req = { acao: acao, token: cfg.token || '' };
  for (var k in (dados || {})) req[k] = dados[k];
  return chamarBruto(req, progresso).then(function (r) {
    if (!r) throw new Error('Resposta vazia do servidor.');
    if (r.sessao === false) { sessaoExpirada(); throw new Error(r.erro); }
    if (r.trocarSenha && cfg.usuario) { cfg.usuario.trocarSenha = true; verificarSenhaTemp(); }
    if (!r.ok) throw new Error(r.erro || 'Falha no servidor.');
    return r;
  });
}

/* ───────── permissões ───────── */
function eu() { return cfg.usuario || {}; }
var PAPEL_V39_V38 = { leader: 'lider', disciple: 'discipulo', secretary: 'secretaria', treasury: 'tesouraria', volunteer: 'voluntario',
  life_home_volunteer: 'voluntarioLV', institute_volunteer: 'voluntarioInst', health_professional: 'profissional',
  volunteer_level: 'voluntarioNivel' };   // PERFIS-2: nível Voluntário (primeiro nível). Menu vazio: o que a pessoa vê vem dos perfis somados.
function v39PapelLegado(p) { p = String(p || ''); return PAPEL_V39_V38[p] || p; }
function papel() { return v39PapelLegado(eu().papel); }
function ehGestor() { return pode('rede'); }
function ehAdmin() { return pode('usuarios'); }
function editaPessoas() { return pode('gc') || pode('rede') || pode('lvDirecionar'); }
/** Alterar dados pessoais de um cadastro existente: master, pastor e secretaria;
    quem criou o cadastro, nas primeiras 48 horas. (O banco aplica a mesma regra.) */
var EDICAO_HORAS = 48;
/* QA63R-01/04 (LGPD): pessoa anonimizada ou com tratamento restrito não entra nas listas gerais e não é alterada
   por nenhuma entrada do app (o banco recusa com PERSON_ANONYMIZED / PERSON_RESTRICTED). A busca por id (pessoaPor)
   continua achando o cadastro para a ficha e para o fluxo de anonimização do master. */
function travaLgpd(p) { return !p ? '' : p.anonimizadoEm ? 'PERSON_ANONYMIZED' : p.restritoLgpd ? 'PERSON_RESTRICTED' : ''; }
/** Texto do código PERSON_* (a tradução fica no módulo LGPD; aqui só o texto de reserva, se o módulo não carregou). */
function msgTravaLgpd(cod) {
  var L = window.G2_LGPD, m = L && typeof L.mensagem === 'function' ? L.mensagem(cod) : '';
  return m || (cod === 'PERSON_ANONYMIZED' ? 'Esta pessoa foi anonimizada (LGPD): o cadastro não pode ser alterado.'
    : 'Esta pessoa tem o tratamento restrito (LGPD): o cadastro não pode ser alterado.');
}
function avisoTravaLgpd(p) {
  var c = travaLgpd(p); return c ? '<div class="g-alert g-alert--danger" style="margin:8px 0;font-size:12.5px;line-height:1.5">' + esc(msgTravaLgpd(c)) + '</div>' : '';
}
function podeAlterarPessoa(p) {
  if (!p) return editaPessoas() || pode('visitantes');
  if (travaLgpd(p)) return false;                                                           // QA63R-04
  var pp = papel();
  if (pp === 'master' || pp === 'pastor' || pp === 'secretaria') return true;
  if (p._pend && !/^[0-9a-f]{8}-[0-9a-f]{4}-/i.test(String(p.id || ''))) return true;        // criado neste aparelho, ainda não enviado
  var meu = p.criadoPor && (p.criadoPor === eu().id || p.criadoPor === eu().authId);
  if (!meu) return false;
  var t = Date.parse(p.criadoEm || '');
  return isNaN(t) ? false : (Date.now() - t) < EDICAO_HORAS * 3600000;
}
/** Trocar/remover a foto de um cadastro: quem pode alterar o cadastro, ou o próprio usuário na própria foto. */
function podeFotoPessoa(p) {
  if (!p || travaLgpd(p)) return false;                                                     // QA63R-04: nem a própria foto
  if (eu().pessoaId && p.id === eu().pessoaId) return true;
  return podeAlterarPessoa(p);
}
function avisoSoLeitura(p) {
  return '<div class="g-alert g-alert--warning" style="margin:8px 0;font-size:12.5px;line-height:1.5">Somente <b>secretaria, pastor ou master</b> alteram os dados deste cadastro' +
    (p && p.criadoPor === eu().id ? ' (o prazo de ' + EDICAO_HORAS + ' horas para corrigir o seu cadastro terminou)' : '') + '.</div>';
}
/* tipo do GC e sexo vindos do banco podem estar em inglês ou abreviados */
function v39TipoGC(t) {
  var n = String(t || '').trim().toLowerCase();
  if (/^(homens|men|male|masculino|m)$/.test(n)) return 'Homens';
  if (/^(mulheres|women|female|feminino|f)$/.test(n)) return 'Mulheres';
  if (/jovem|jovens|youth|teen|adolesc/.test(n)) return 'Jovens e adolescentes';
  return t || '';
}
function v39Sexo(x) {
  var n = String(x || '').trim().toLowerCase();
  if (/^(m|male|masc|masculino|homem)$/.test(n)) return 'Masculino';
  if (/^(f|female|fem|feminino|mulher)$/.test(n)) return 'Feminino';
  return x || '';
}
function v39NormalizarDados() {
  (db.gcs || []).forEach(function (g) { g.tipoGC = v39TipoGC(g.tipoGC); if (g.sexoGC) g.sexoGC = v39Sexo(g.sexoGC); });
  (db.pessoas || []).forEach(function (p) { if (p.sexo) p.sexo = v39Sexo(p.sexo); });
}
/** Motivo claro quando a pessoa não combina com o GC. */
function motivoIncompat(g, p) {
  var pub = publicoGC(g), i = idadeDe(p), f = faixaGC(g);
  if (!g.tipoGC) return 'o ' + g.nome + ' está sem “Tipo de GC” (Homens, Mulheres ou Jovens). Peça ao supervisor ou pastor para completar em Editar GC.';
  if (pub && !p.sexo) return 'o cadastro de ' + pri(p.nome) + ' está sem sexo informado. Peça à secretaria para completar o cadastro.';
  if (pub && pub !== p.sexo) return pri(p.nome) + ' (' + p.sexo.toLowerCase() + ') não combina com o ' + g.nome + ' (' + g.tipoGC.toLowerCase() + ').';
  if (!naFaixaGC(f, i)) return i === null ? 'o ' + g.nome + ' tem faixa etária (' + faixaTexto(g) + ') e o cadastro de ' + pri(p.nome) + ' está sem data de nascimento.'
    : pri(p.nome) + ' tem ' + i + ' anos, fora da faixa do ' + g.nome + ' (' + faixaTexto(g) + ').';
  if (g.tipoGC === 'Jovens e adolescentes') return pri(p.nome) + ' não está na idade do GC de jovens.';
  return pri(p.nome) + ' está na idade do GC de jovens; o indicado é um GC de jovens.';
}

/* ───────── dados ───────── */
function GCS() { return db.gcs.filter(function (g) { return !g.deleted; }); }
function GCSativos() { return GCS().filter(function (g) { return g.status !== 'Inativo'; }); }
function gcPor(id) { for (var i = 0; i < db.gcs.length; i++) if (db.gcs[i].id === id) return db.gcs[i]; return null; }
function gcNome(id) { var g = gcPor(id); return g ? g.nome : '—'; }
function PES(gcId) { return db.pessoas.filter(function (p) { return !p.deleted && !travaLgpd(p) && (!gcId || p.gcId === gcId); }); }   // QA63R-01: sem anonimizada/restrita
/** Todos os cadastros não excluídos, inclusive os travados pela LGPD (só para contagens estruturais, ex.: excluir GC). */
function PEStodos(gcId) { return db.pessoas.filter(function (p) { return !p.deleted && (!gcId || p.gcId === gcId); }); }
function ENC(gcId) { return db.encontros.filter(function (e) { return !e.deleted && (!gcId || e.gcId === gcId); }); }
function encOrd(gcId) { return ENC(gcId).slice().sort(function (a, b) { return a.data < b.data ? -1 : 1; }); }
function achaEnc(gcId, data) { var l = ENC(gcId); for (var i = 0; i < l.length; i++) if (l[i].data === data) return l[i]; return null; }
function presentes(e) { var n = 0; for (var k in e.presencas) if (e.presencas[k] === 'P') n++; return n; }
function marcados(e) { return Object.keys(e.presencas || {}).length; }
var VISITAS_PARA_ATIVO = 3;
function lista(e) { if (!e) return { add: [], rem: [] }; var l = e.lista || {}; return { add: (l.add || []).slice(), rem: (l.rem || []).slice() }; }
function visitasDe(p) { var n = 0; ENC(p.gcId).forEach(function (e) { if (e.presencas[p.id] === 'P') n++; }); return n; }
function souLiderDe(g) { return papel() === 'lider' && !!g && g.liderId === eu().id; }
function podeEditarGC(g) { return ehGestor() || souLiderDe(g); }
function fotoGC(id) { var f = fotos[id]; return f && f.data ? f.data : LOGO; }
/* DS-4: imagem do topo da página só quando identifica algo (logo da igreja ou ícone do GC). O ícone padrão do 2Gather não
   aparece de novo logo abaixo do logo da barra superior. */
function ehLogo2G(src) { src = String(src || ''); return !src || src === LOGO_PADRAO || src.slice(-ICONE_2G.length) === ICONE_2G; }
function pintarHImg(src) { var im = $('h-img'); if (!im) return; im.src = src; im.classList.toggle('hide', ehLogo2G(src));
  /* INICIO-LOGO-2: o logo da igreja já está no topo; a linha só fica quando a imagem é o ícone do GC */
  var ph = im.closest && im.closest('.g-page-head'); if (ph) ph.classList.toggle('eh-gc', !ehLogo2G(src) && src !== LOGO); }
/* DS-4: GC sem foto/ícone próprio mostra um ícone neutro no cartão, em vez de repetir o logo do 2Gather em cada GC */
function fotoPropriaGC(id) { var ic = fotos[id + '#ic'], f = fotos[id]; return (f && f.data) || (ic && ic.data) || ''; }
/** Ícone do GC (barra superior e listas): ícone próprio → foto do GC → ícone da igreja. */
function iconeGC(id) { var ic = fotos[id + '#ic']; if (ic && ic.data) return ic.data; return fotoGC(id); }

function statusDe(p, encs) {
  if (p.status === 'Em visita') return { s: 'visita', faltas: 0 };
  if (p.status !== 'Ativo') return { s: 'inativo', faltas: 0 };
  var es = encs || encOrd(p.gcId), faltas = 0;
  for (var i = es.length - 1; i >= 0; i--) {
    var m = es[i].presencas[p.id];
    if (!m) continue;
    if (m === 'P') break;
    if (m === 'F') faltas++;
  }
  return { s: faltas >= 2 ? 'contatar' : faltas === 1 ? 'atencao' : 'emdia', faltas: faltas };
}
function statsDe(p, encs) {
  var pres = 0, mar = 0;
  (encs || ENC(p.gcId)).forEach(function (e) { var m = e.presencas[p.id]; if (m) { mar++; if (m === 'P') pres++; } });
  return { pres: pres, mar: mar, pct: mar ? pres / mar : 0 };
}
function metricas(gcId) {
  var pes = PES(gcId), encs = encOrd(gcId).filter(function (e) { return marcados(e) > 0; });
  var ativos = pes.filter(function (p) { return p.status === 'Ativo'; });
  var ult = encs.slice(-4), recentes = encs.slice(-8);
  var media = ult.length ? ult.reduce(function (s, e) { return s + presentes(e); }, 0) / ult.length : 0;
  var tp = 0, tm = 0;
  recentes.forEach(function (e) { tm += marcados(e); tp += presentes(e); });
  var vis = pes.filter(function (p) { return p.tipo === 'Visitante'; });
  var vcom = 0, vret = 0;
  vis.forEach(function (p) { var s = statsDe(p, encs); if (s.pres >= 1) vcom++; if (s.pres >= 2) vret++; });
  var mes = hoje().slice(0, 7);
  var ultimo = encs.length ? encs[encs.length - 1].data : '';
  var alertas = 0, atencao = 0;
  ativos.forEach(function (p) { var s = statusDe(p, encs).s; if (s === 'contatar') alertas++; if (s === 'atencao') atencao++; });
  return {
    ativos: ativos.length, membros: ativos.filter(function (p) { return p.tipo === 'Membro'; }).length,
    visitantes: pes.filter(function (p) { return p.tipo === 'Visitante' && (p.status === 'Ativo' || p.status === 'Em visita'); }).length,
    emVisita: pes.filter(function (p) { return p.status === 'Em visita'; }).length,
    media: media, pres: tm ? tp / tm : null, tp: tp, tm: tm, vcom: vcom, vret: vret,
    novos: pes.filter(function (p) { return String(p.prim || '').slice(0, 7) === mes; }).length,
    alertas: alertas, atencao: atencao, ultimo: ultimo,
    diasSem: ultimo ? diasEntre(parseData(ultimo), parseData(hoje())) : null,
    encontros: encs.length
  };
}
function financeiro(gcId, mes) {
  var r = { diz: 0, ofe: 0, enc: 0 };
  ENC(gcId).forEach(function (e) {
    if (mes && String(e.data).slice(0, 7) !== mes) return;
    var d = valor(e.dizimo), o = valor(e.oferta);
    if (d || o) r.enc++;
    r.diz += d; r.ofe += o;
  });
  r.tot = r.diz + r.ofe; return r;
}
function mesesAtras(n, refIso) {
  var out = [], d = parseData(refIso || hoje());
  for (var i = n - 1; i >= 0; i--) { var x = new Date(d.getFullYear(), d.getMonth() - i, 1); out.push(x.getFullYear() + '-' + pad(x.getMonth() + 1)); }
  return out;
}
var MESES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
function nomeMes(ym) { return MESES[+ym.slice(5, 7) - 1] + '/' + ym.slice(2, 4); }
function blocoFinanceiro(gcIds, titulo) {
  var meses = mesesAtras(6), soma = function (mes) {
    var r = { diz: 0, ofe: 0, tot: 0 };
    gcIds.forEach(function (id) { var f = financeiro(id, mes); r.diz += f.diz; r.ofe += f.ofe; r.tot += f.tot; });
    return r;
  };
  var atual = soma(meses[5]), ant = soma(meses[4]), por = meses.map(soma), mx = 1;
  por.forEach(function (x) { if (x.tot > mx) mx = x.tot; });
  var varia = ant.tot ? (atual.tot - ant.tot) / ant.tot : null;
  return '<h2 class="g-section-title">' + titulo + '</h2><div class="g-card">' +
    '<div class="kpis" style="margin-bottom:6px">' +
    '<div class="kpi dk"><div class="v" style="font-size:20px">' + moeda(atual.tot) + '</div><div class="l">Total em ' + nomeMes(meses[5]) + '</div></div>' +
    '<div class="kpi"><div class="v" style="font-size:20px">' + (varia === null ? '—' : (varia >= 0 ? '+' : '') + Math.round(varia * 100) + '%') + '</div><div class="l">vs. ' + nomeMes(meses[4]) + ' (' + moedaCurta(ant.tot) + ')</div></div>' +
    '<div class="kpi"><div class="v" style="font-size:18px">' + moeda(atual.diz) + '</div><div class="l">Dízimos no mês</div></div>' +
    '<div class="kpi"><div class="v" style="font-size:18px">' + moeda(atual.ofe) + '</div><div class="l">Ofertas no mês</div></div></div>' +
    '<div class="spark" style="margin-top:24px">' + por.map(function (x, i) {
      return '<div style="height:' + Math.max(3, x.tot / mx * 100) + '%;' + (x.tot ? '' : 'background:var(--g-cloud)') + '"><b>' + (x.tot ? moedaCurta(x.tot).replace('R$ ', '') : '') + '</b><u>' + nomeMes(meses[i]) + '</u></div>';
    }).join('') + '</div><div style="font-size:11px;color:var(--g-muted)">Valores lançados na tela Chamada de cada encontro.</div></div>';
}
/* ───────── sexo, tipo de GC e endereço ───────── */
var TIPOS_GC = ['Homens', 'Mulheres', 'Jovens e adolescentes'];
var IDADE_JOVENS = 25;          // até esta idade o GC de jovens e adolescentes aparece entre os sugeridos
function idadeDe(p) {
  var n = parseData(p && p.nasc); if (!n) return null;
  var h = parseData(hoje()), a = h.getFullYear() - n.getFullYear();
  if (h.getMonth() < n.getMonth() || (h.getMonth() === n.getMonth() && h.getDate() < n.getDate())) a--;
  return a;
}
/** O GC é adequado para a pessoa? (sexo → Homens/Mulheres; idade → Jovens e adolescentes) */
function numOuNulo(v) { var t = String(v == null ? '' : v).trim(); return t === '' || isNaN(+t) ? null : +t; }
/** Faixa etária do GC: usa a do cadastro quando preenchida; GC de jovens sem faixa usa até IDADE_JOVENS. */
function faixaGC(g) {
  var min = numOuNulo(g.idadeMin), max = numOuNulo(g.idadeMax);
  if (min === null && max === null && g.tipoGC === 'Jovens e adolescentes') max = IDADE_JOVENS;
  return { min: min, max: max };
}
function faixaTexto(g) {
  var f = faixaGC(g);
  if (f.min === null && f.max === null) return '';
  if (f.min !== null && f.max !== null) return f.min + ' a ' + f.max + ' anos';
  return f.min !== null ? 'a partir de ' + f.min + ' anos' : 'até ' + f.max + ' anos';
}
/** Público do GC: Homens → Masculino; Mulheres → Feminino; Jovens → o definido no GC (vazio = misto). */
function publicoGC(g) { var t = v39TipoGC(g.tipoGC); return t === 'Homens' ? 'Masculino' : t === 'Mulheres' ? 'Feminino' : v39Sexo(g.sexoGC || ''); }
function naFaixaGC(f, i) { return !(f.min !== null && (i === null || i < f.min)) && !(f.max !== null && (i === null || i > f.max)); }
/** Está na idade de algum GC de jovens? (lista enviada pelo servidor; sem GC de jovens: até IDADE_JOVENS) */
function ehJovem(p) {
  var i = idadeDe(p); if (i === null) return false;
  var jov = db.jovens || GCSativos().filter(function (g) { return g.tipoGC === 'Jovens e adolescentes'; }).map(faixaGC);
  if (!jov.length) return i <= IDADE_JOVENS;
  return jov.some(function (f) { return naFaixaGC(f, i); });
}
/** Regra: jovens só no GC de jovens do mesmo público; adultos no GC do mesmo sexo; faixa etária respeitada. */
function gcCompativel(g, p) {
  var pub = publicoGC(g), i = idadeDe(p), tipo = v39TipoGC(g.tipoGC);
  if (pub && pub !== v39Sexo(p.sexo)) return false;
  if (!naFaixaGC(faixaGC(g), i)) return false;
  var jovem = ehJovem(p);
  if (tipo === 'Jovens e adolescentes') return jovem;
  if (tipo !== 'Homens' && tipo !== 'Mulheres') return false;
  return !jovem;
}
function ehDecisor() { return papel() === 'master' || papel() === 'pastor'; }
var PASTOR = '__pastor__';
function enderecoTexto(p) {
  var rua = [p.endereco, p.numero].filter(function (x) { return String(x || '').trim(); }).join(', ');
  return [rua + (p.complemento ? ' - ' + p.complemento : ''), separarBairroCidade(p.bairro, p.cidade).bairro].filter(Boolean).join(' · ');
}
function camposEndereco(px, p, dis) {
  return '<label>Endereço (rua)</label><input id="' + px + '-endereco" value="' + esc(p ? p.endereco : '') + '" placeholder="Ex.: Rua das Flores"' + dis + '>' +
    '<div class="g2"><div><label>Número</label><input id="' + px + '-numero" inputmode="numeric" value="' + esc(p ? p.numero : '') + '" placeholder="Ex.: 120"' + dis + '></div>' +
    '<div><label>Complemento</label><input id="' + px + '-complemento" value="' + esc(p ? p.complemento : '') + '" placeholder="Apto, fundos..."' + dis + '></div></div>';
}
function campoSexo(px, p, dis, obrig) {
  return '<label>Sexo' + (obrig ? ' *' : '') + '</label><select id="' + px + '-sexo"' + dis + '>' +
    opts([['', '— selecionar —'], ['Masculino', 'Masculino'], ['Feminino', 'Feminino']], p ? p.sexo : '') + '</select>';
}

/* ───────── endereço: CEP, bairro e cidade ───────── */
function soDigitos(t) { return String(t || '').replace(/\D/g, ''); }
function mascaraCep(t) { var d = soDigitos(t).slice(0, 8); return d.length > 5 ? d.slice(0, 5) + '-' + d.slice(5) : d; }
/** Cadastros antigos tinham "Bairro - Cidade" no mesmo campo. Separa sem perder nada. */
function separarBairroCidade(bairro, cidade) {
  bairro = String(bairro || '').trim(); cidade = String(cidade || '').trim();
  if (!cidade) {
    var m = bairro.match(/^(.+?)\s+[-–]\s+(.+)$/);
    if (m && m[2].length >= 3 && !/^(i{1,3}|iv|vi{0,3}|\d+)$/i.test(m[2].trim())) { bairro = m[1].trim(); cidade = m[2].trim(); }
  }
  return { bairro: bairro, cidade: cidade };
}
function cidadePadrao(gcId) { var g = gcPor(gcId || gcA()); return (g && g.cidade) || cidadeIgreja(); }
var CN = 0;
/** Consulta o CEP no ViaCEP (gratuito). Usa JSONP: funciona no arquivo local e no Apps Script. */
function buscarCep(cep) {
  var d = soDigitos(cep);
  if (d.length !== 8) return Promise.reject(new Error('CEP deve ter 8 números.'));
  return fetch('https://viacep.com.br/ws/' + d + '/json/', { credentials: 'omit' })
    .then(function (r) { return r.json(); }, function () { throw new Error('Sem conexão para consultar o CEP.'); })
    .then(function (j) {
      if (!j || j.erro) throw new Error('CEP não encontrado.');
      return { logradouro: j.logradouro || '', bairro: j.bairro || '', cidade: (j.localidade || '') + (j.uf ? '/' + j.uf : '') };
    });
}
/** Preenche bairro/cidade (e rua, no GC) a partir do CEP digitado. */
function aplicarCep(prefixo) {
  var campo = $(prefixo + '-cep'), info = $(prefixo + '-cepinfo');
  if (!campo) return;
  var campoAtivo = document.activeElement;
  var d = soDigitos(campo.value);
  if (d.length !== 8) { if (info) info.textContent = ''; return; }
  if (info) { info.style.color = 'var(--g-muted)'; info.textContent = 'Consultando CEP...'; }
  buscarCep(d).then(function (r) {
    if (soDigitos(campo.value) !== d) return;
    if (r.bairro && $(prefixo + '-bairro')) { $(prefixo + '-bairro').value = bairroDaLista(r.bairro) || r.bairro; bairroSync(prefixo); bairroTravar(prefixo, true); }   // BAI-1: nome dos Correios, sem digitação
    if (r.cidade && $(prefixo + '-cidade')) $(prefixo + '-cidade').value = r.cidade;
    if (prefixo === 'v' && lvModoCad === 'membro') setTimeout(lvAtualizarGC, 0);
    if (r.logradouro && $(prefixo + '-endereco') && !$(prefixo + '-endereco').value.trim()) $(prefixo + '-endereco').value = r.logradouro + ($(prefixo + '-numero') ? '' : ', ');
    if (info) {
      info.style.color = 'var(--g-success)';
      info.textContent = 'CEP encontrado: ' + [r.bairro, r.cidade].filter(Boolean).join(' · ') +
        (r.bairro ? '' : ' — esta cidade usa CEP único; ' + dicaBuscaBairro(prefixo));
    }
    if (!r.bairro) { cepSemBairro(prefixo, false); return; }
    if (campoAtivo && document.body.contains(campoAtivo) && typeof campoAtivo.focus === 'function') campoAtivo.focus();
  }).catch(function (e) {
    if (info) { info.style.color = 'var(--g-danger)'; info.textContent = e.message + ' ' + dicaBuscaBairro(prefixo); }
    cepSemBairro(prefixo, true);
  });
}
/* BAI-1: fonte dos bairros = Correios (pelo CEP, via ViaCEP). Com o CEP encontrado, o bairro vem dos Correios e fica
   travado; sem CEP, escolhe-se da lista da cidade (montada com os nomes dos Correios). */
function bairroTravar(px, on) {
  var sel = $(px + '-bairrosel'), inp = $(px + '-bairro'); if (!inp) return;
  if (on) inp.dataset.correios = '1'; else delete inp.dataset.correios;
  inp.readOnly = !!on; inp.title = on ? 'Bairro dos Correios (pelo CEP). Para mudar, corrija o CEP.' : '';
  if (sel) sel.disabled = !!on;
}
var cepBairroCorreios = {};   // cache da sessão: CEP (8 dígitos) -> bairro dos Correios
function cepsDosCadastros() {
  var cid = chaveCidade(cidadeIgreja()), vistos = {}, out = [];
  var add = function (cep, bairro, cidade) {
    var d = soDigitos(cep); if (d.length !== 8 || vistos[d]) return;
    var e = separarBairroCidade(bairro, cidade); if (e.cidade && chaveCidade(e.cidade) !== cid) return;
    vistos[d] = 1; out.push(d);
  };
  PES().forEach(function (p) { add(p.cep, p.bairro, p.cidade); });
  GCS().forEach(function (g) { add(g.cep, g.bairro, g.cidade); });
  add(enderecoIgreja().cep, enderecoIgreja().bairro, cidadeIgreja());
  return out;
}
/** Consulta os CEPs já cadastrados nos Correios (um por vez, com pausa) e devolve {bairros, n, falhas}. */
function bairrosPelosCorreios(aoAndar) {
  var ceps = cepsDosCadastros(), cid = chaveCidade(cidadeIgreja()), achados = {}, falhas = 0, i = 0;
  function proximo() {
    if (i >= ceps.length) return Promise.resolve();
    var d = ceps[i++]; if (aoAndar) aoAndar(i, ceps.length);
    var feito = cepBairroCorreios[d] !== undefined ? Promise.resolve(cepBairroCorreios[d])
      : buscarCep(d).then(function (r) { var ok = r.bairro && chaveCidade(r.cidade) === cid ? r.bairro : ''; cepBairroCorreios[d] = ok; return ok; },
                          function () { falhas++; return ''; });
    return feito.then(function (bai) { if (bai) achados[normalizar(bai)] = bai; })
      .then(function () { return new Promise(function (ok) { setTimeout(ok, 120); }); }).then(proximo);
  }
  return proximo().then(function () { return { bairros: Object.keys(achados).map(function (k) { return achados[k]; }), n: ceps.length, falhas: falhas }; });
}
function cfBairrosCorreios() {
  cfgDraft = lerCfgForm();
  carregando(true, 'Consultando os Correios...');
  bairrosPelosCorreios(function (i, n) { $('carregando-txt').textContent = 'Consultando os Correios: CEP ' + i + ' de ' + n + '...'; }).then(function (r) {
    var idx = {}; (cfgDraft.bairros || []).forEach(function (bn, j) { idx[normalizar(bn)] = j; });
    var novos = 0, ajust = 0;
    r.bairros.forEach(function (bn) {
      var k = normalizar(bn);
      if (idx[k] === undefined) { cfgDraft.bairros.push(bn); idx[k] = cfgDraft.bairros.length - 1; novos++; }
      else if (cfgDraft.bairros[idx[k]] !== bn) { cfgDraft.bairros[idx[k]] = bn; ajust++; }   // grafia dos Correios prevalece
    });
    cfgDraft.bairros.sort(function (a, c) { return a.localeCompare(c, 'pt-BR'); });
    carregando(false); render();
    toast(r.n ? (novos + ' bairro(s) novo(s) e ' + ajust + ' grafia(s) ajustada(s) pelos Correios, de ' + r.n + ' CEP(s)' + (r.falhas ? ' (' + r.falhas + ' sem resposta)' : '') + '. Revise e salve.')
      : 'Nenhum CEP nos cadastros desta cidade.', 7000);
  }).catch(function (e) { carregando(false); toast((e && e.message) || 'Não foi possível consultar os Correios.', 5000); });
}
/* CAD-1: CEP sem bairro (não encontrado ou CEP único): busca do bairro na cidade da igreja (Configurações). */
function dicaBuscaBairro(px) {
  return ($(px + '-bairrosel') ? 'escolha o bairro de ' : 'digite para buscar o bairro em ') + cidadeIgreja() + '.';
}
function cepSemBairro(px, naoAchou) {
  var cid = $(px + '-cidade');
  if (naoAchou && cid && !cid.value.trim()) cid.value = cidadeIgreja();
  var sel = $(px + '-bairrosel'), inp = $(px + '-bairro');
  var alvo = sel && (!inp || inp.classList.contains('hide')) ? sel : inp;
  if (alvo && !String((inp && inp.value) || '').trim() && typeof alvo.focus === 'function') setTimeout(function () { alvo.focus(); }, 0);
}
/** Bairros conhecidos da cidade da igreja: a lista das Configurações + os já usados nos cadastros dessa cidade. */
function bairrosConhecidos() {
  var vistos = {}, out = [], ch = chaveCidade(cidadeIgreja());
  function add(b) { b = String(b || '').trim(); var k = normalizar(b); if (b && !vistos[k]) { vistos[k] = 1; out.push(b); } }
  listaBairros().forEach(add);
  try {
    ((db && db.pessoas) || []).forEach(function (p) {
      if (p.deleted || !p.bairro) return;
      var e = separarBairroCidade(p.bairro, p.cidade);
      if (!e.cidade || chaveCidade(e.cidade) === ch) add(e.bairro);
    });
  } catch (e) { /* sem base local */ }
  return out.sort(function (a, b) { return a.localeCompare(b, 'pt-BR'); });
}

/* ───────── mapa de calor por bairro ───────── */
var K_GEO = 'gcbv5_geo', geo = lerJSON(K_GEO, {}), geoTentado = {}, pedindoGeo = false, mapaObj = null, mapaGcs = null, leafletPromessa = null;
var CENTRO_PADRAO = [-21.6033, -48.3658];   // Matão/SP
function normalizar(t) {
  t = String(t || '').toLowerCase().trim().replace(/\s+/g, ' ');
  try { t = t.normalize('NFD').replace(/[\u0300-\u036f]/g, ''); } catch (e) {}
  return t.replace(/^(jd\.?|jardim) /, 'jardim ').replace(/^(vl\.?|vila) /, 'vila ').replace(/^(pq\.?|parque) /, 'parque ');
}
/** Nome do bairro por extenso para a busca no mapa (Jd. → Jardim, Vl. → Vila, Pq. → Parque). */
function bairroPorExtenso(t) {
  return String(t || '').trim().replace(/^jd\.?\s+/i, 'Jardim ').replace(/^vl\.?\s+/i, 'Vila ').replace(/^pq\.?\s+/i, 'Parque ').replace(/^res\.?\s+/i, 'Residencial ');
}
function chaveCidade(c) { return normalizar(c).replace(/\s*([\/,-]|\s)\s*[a-z]{2}$/, '').trim(); }
var mapaOpts = {};
/* MAPA-TIPOS-1: grupos do mapa de distribuição, cada um com sua cor do tema. Nada marcado = todos, separados por cor;
   marcado = só os grupos marcados. Membro = status Ativo (mesma regra dos números da Visão geral); visitante pela origem. */
var MAPA_TIPOS = [
  { k: 'igreja', rot: 'Visitas igreja', cor: '--g-coral' },
  { k: 'gc', rot: 'Visitas GC', cor: '--g-info' },
  { k: 'membro', rot: 'Membros', cor: '--g-success' }
], mapaFiltro = {};
function tipoMapa(p) {
  if (p.status === 'Ativo') return 'membro';
  if (p.origem === 'visita igreja') return 'igreja';
  if (p.origem === 'visita GC') return 'gc';
  return p.gcId ? 'gc' : 'igreja';
}
function mapaFiltrando() { return MAPA_TIPOS.some(function (t) { return mapaFiltro[t.k]; }); }
function dadosBairros(gcIds, semGC, comTipos) {
  var mapa = {}, semBairro = 0, tot = { igreja: 0, gc: 0, membro: 0 }, filtra = comTipos && mapaFiltrando();
  gcIds.concat(semGC ? ['__semgc__'] : []).forEach(function (gid) {
    var g = gcPor(gid), cidadeGC = (g && g.cidade) || 'Matão/SP';
    var lista = gid === '__semgc__' ? PES().filter(function (p) { return !p.gcId; }) : PES(gid);
    lista.forEach(function (p) {
      if (p.status !== 'Ativo' && p.status !== 'Em visita') return;
      var tp = tipoMapa(p); tot[tp]++;
      if (filtra && !mapaFiltro[tp]) return;
      var e = separarBairroCidade(p.bairro, p.cidade);
      if (!e.bairro) { semBairro++; return; }
      var cidade = e.cidade || cidadeGC;
      var chave = normalizar(e.bairro) + '|' + chaveCidade(cidade);
      if (!mapa[chave]) mapa[chave] = { chave: chave, bairro: e.bairro, cidade: cidade, n: 0, c: { igreja: 0, gc: 0, membro: 0 } };
      mapa[chave].n++; mapa[chave].c[tp]++;
    });
  });
  var lst = Object.keys(mapa).map(function (k) { return mapa[k]; }).sort(function (a, b) { return b.n - a.n; });
  return { lista: lst, semBairro: semBairro, tot: tot };
}
function chipsMapa(tot) {
  var filtra = mapaFiltrando();
  return '<div class="g-chips" style="margin:0 0 6px">' + MAPA_TIPOS.map(function (t) {
    var on = !!mapaFiltro[t.k];
    return '<button type="button" class="g-chip' + (on ? ' is-active' : '') + '" aria-pressed="' + on + '" data-a="mapaTipo" data-v="' + t.k + '">' +
      '<i style="width:10px;height:10px;border-radius:50%;background:var(' + t.cor + ');display:inline-block;box-shadow:0 0 0 2px var(--g-surface)"></i>' +
      t.rot + ' <span class="g-chip__n">' + (tot[t.k] || 0) + '</span></button>';
  }).join('') + (filtra ? '<button type="button" class="g-chip" data-a="mapaTipo" data-v="">Mostrar todos</button>' : '') + '</div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin:0 2px 8px">' + (filtra ? 'Mostrando só ' + MAPA_TIPOS.filter(function (t) { return mapaFiltro[t.k]; }).map(function (t) { return t.rot.toLowerCase(); }).join(' e ') +
      '. Desmarque para ver todos.' : 'Todos, separados por cor. Toque num grupo para ver só ele.') + '</div>';
}
function redesenharBlocoMapa() {
  var el = $('bloco-mapa');
  if (!el || !mapaGcs) return render();
  var o = mapaOpts; el.outerHTML = blocoMapa(mapaGcs, o.titulo, o); desenharMapa();
}
function gcsNoMapa(gcIds) {
  return gcIds.map(gcPor).filter(function (g) { return g && g.bairro; })
    .map(function (g) { return { g: g, chave: geoChave(g.bairro, g.cidade), bairro: g.bairro, cidade: g.cidade || 'Matão/SP' }; });
}
function blocoMapa(gcIds, titulo, opts) {
  mapaOpts = opts || {}; mapaOpts.titulo = titulo;
  var tipos = !!mapaOpts.tipos;   // MAPA-TIPOS-1
  var d = dadosBairros(gcIds, mapaOpts.semGC, tipos), tot = d.lista.reduce(function (s2, x) { return s2 + x.n; }, 0);
  mapaGcs = gcIds;
  var h = '<div id="bloco-mapa"><h2 class="g-section-title">' + titulo + '</h2><div class="g-card" style="padding:10px">' + (tipos ? chipsMapa(d.tot) : '');
  if (!d.lista.length) return h + '<div class="g-empty">' + (tipos && mapaFiltrando() ? 'Ninguém deste grupo com <b>bairro</b> no cadastro.' : 'Preencha <b>bairro e cidade</b> no cadastro das pessoas para ver o mapa.') + '</div></div></div>';
  var cids = {}; d.lista.forEach(function (x) { cids[chaveCidade(x.cidade)] = 1; });
  var multiCidade = Object.keys(cids).length > 1;
  h += '<div id="mapa-calor" style="height:280px;border-radius:12px;overflow:hidden;background:var(--g-cloud);position:relative;z-index:1"><div class="g-empty" style="padding-top:110px">Carregando mapa...</div></div>' +
    (mapaOpts.gcs ? '<div style="display:flex;align-items:center;gap:6px;font-size:10.5px;color:var(--g-muted);margin:8px 2px 0">' +
      '<span style="width:12px;height:12px;border-radius:50%;background:var(--g-ink);border:2px solid var(--dourado);display:inline-block"></span>local dos GCs (' + gcsNoMapa(gcIds).length + ')</div>' : '') +
    '<div style="display:flex;align-items:center;gap:8px;font-size:10.5px;color:var(--g-muted);margin:8px 2px 10px"><span>menos</span>' +
    '<span style="flex:1;display:flex;height:8px;border-radius:var(--g-r-full);overflow:hidden">' + ['--g-chart-3', '--g-chart-4', '--g-chart-2', '--g-coral', '--g-coral-deep'].map(function (k) { return '<i style="flex:1;background:var(' + k + ')"></i>'; }).join('') + '</span><span>mais frequentadores</span></div>';
  h += d.lista.slice(0, 8).map(function (x) {
    var w = x.n / d.lista[0].n * 100;
    var barra = tipos   // MAPA-TIPOS-1: barra dividida pelas cores dos grupos
      ? '<i style="width:' + w + '%;display:flex;background:none;overflow:hidden">' + MAPA_TIPOS.filter(function (t) { return x.c[t.k]; }).map(function (t) {
          return '<span style="display:block;flex:' + x.c[t.k] + ';background:var(' + t.cor + ')"></span>'; }).join('') + '</i>'
      : '<i style="width:' + w + '%"></i>';
    var det = tipos ? '<div style="font-size:10.5px;color:var(--g-muted);margin-top:2px">' + MAPA_TIPOS.filter(function (t) { return x.c[t.k]; }).map(function (t) {
      return x.c[t.k] + ' ' + t.rot.toLowerCase(); }).join(' · ') + '</div>' : '';
    return '<div class="fun"><div class="t"><span>' + esc(x.bairro) + (multiCidade ? ' <span style="color:var(--g-muted);font-weight:500">· ' + esc(x.cidade) + '</span>' : '') + '</span><span>' + x.n + ' · ' + pct(x.n / tot) + '</span></div><div class="bar">' + barra + '</div>' + det + '</div>';
  }).join('');
  if (d.lista.length > 8) h += '<div style="font-size:11px;color:var(--g-muted)">+ ' + (d.lista.length - 8) + ' outro(s) bairro(s)</div>';
  if (d.semBairro) h += '<div style="font-size:11px;color:var(--g-warning-ink);margin-top:6px">' + d.semBairro + ' pessoa(s) sem bairro no cadastro não aparecem no mapa.</div>';
  return h + '</div></div>';
}
function carregarLeaflet() {
  if (window.L && window.L.heatLayer) return Promise.resolve();
  if (leafletPromessa) return leafletPromessa;
  leafletPromessa = new Promise(function (res, rej) {
    var embCss = $('lib-leaflet-css'), embJs = $('lib-leaflet');
    if (embJs) {                                     // versão do Apps Script: bibliotecas embutidas na página
      try {
        if (embCss && !$('css-leaflet-ativo')) { var st = document.createElement('style'); st.id = 'css-leaflet-ativo'; st.textContent = embCss.textContent; document.head.appendChild(st); }
        var se = document.createElement('script'); se.textContent = embJs.textContent; document.head.appendChild(se);
        if (window.L && window.L.heatLayer) return res();
      } catch (e) {}
      leafletPromessa = null; return rej(new Error('mapa não carregou'));
    }
    if (!$('css-leaflet')) { var lk = document.createElement('link'); lk.id = 'css-leaflet'; lk.rel = 'stylesheet'; lk.href = 'lib/leaflet.css'; document.head.appendChild(lk); }
    var sc = document.createElement('script'); sc.src = 'lib/leaflet.js';
    sc.onload = function () { if (window.L && window.L.heatLayer) res(); else { leafletPromessa = null; rej(new Error('mapa não carregou')); } };
    sc.onerror = function () { leafletPromessa = null; rej(new Error('mapa indisponível')); };
    document.head.appendChild(sc);
  });
  return leafletPromessa;
}
function buscarGeo(lst) {
  // MAPA-GEO-2: bairro gravado como "não encontrado" (null, inclusive o cache antigo da v38) nunca era buscado de novo e o mapa
  // ficava sem pontos. Agora o que não tem posição é tentado de novo uma vez por sessão; repetidos vão uma vez só.
  var vistos = {}, falta = lst.filter(function (x) {
    if (!x.chave || vistos[x.chave] || Array.isArray(geo[x.chave]) || geoTentado[x.chave]) return false;
    vistos[x.chave] = 1; return true;
  });
  if (!falta.length || pedindoGeo || !cfg.token) return Promise.resolve(false);
  pedindoGeo = true;
  var v39 = cfg.token === 'supabase-v39';   // MAPA-GEO-1: na v39 a ação 'bairros' caía no Apps Script (bloqueado) e o mapa ficava sem pontos
  var itens = falta.slice(0, v39 ? 20 : 60).map(function (x) { return { chave: x.chave, bairro: bairroPorExtenso(x.bairro), cidade: x.cidade }; });
  itens.forEach(function (x) { geoTentado[x.chave] = 1; });
  return (v39 ? geoBairrosNavegador(itens).catch(function () { return v39GeoBairros(itens); }) : chamar('bairros', { itens: itens }))   // MAPA-GEO-3: navegador consulta o OSM; Edge só como reserva
    .then(function (r) {
      (r.pontos || []).forEach(function (p) { geo[p.chave] = p.lat !== null && p.lng !== null ? [p.lat, p.lng] : null; });
      lsSet(K_GEO, JSON.stringify(geo));
      return (r.pontos || []).length > 0 || falta.length > itens.length;   // MAPA-GEO-1/2: redesenha para pedir o próximo lote; cada bairro vai uma vez por sessão (não repete sem parar)
    })
    .catch(function (e) { console.warn('[2Gather][mapa] posição dos bairros falhou', e && e.message); return false; })   // MAPA-GEO-2
    .then(function (mudou) { pedindoGeo = false; return mudou; });
}
/** MAPA-GEO-3: posição dos bairros consultada pelo próprio navegador no OpenStreetMap (Nominatim). Pela Edge o OSM recusava
    os pedidos (servidores de nuvem): nenhum endereço ganhou coordenada. Só bairro e cidade saem do app; 1 consulta por segundo
    (regra de uso do Nominatim). Falha de rede/OSM não grava "não encontrado" (tenta de novo em outra sessão). */
function geoBairrosNavegador(itens) {
  var pontos = [], falhas = 0, i = 0;
  function proximo() {
    if (i >= itens.length) {
      if (!pontos.length && falhas) return Promise.reject(new Error('OpenStreetMap indisponível'));
      return Promise.resolve({ ok: true, pontos: pontos });
    }
    var x = itens[i++], esp = i > 1 ? 1100 : 0;
    var cid = String(x.cidade || '').trim(), uf = '', m = /^(.*?)\s*[\/,-]\s*([A-Za-z]{2})$/.exec(cid);
    if (m) { cid = m[1].trim(); uf = m[2].toUpperCase(); }
    var q = [x.bairro, cid, uf, 'Brasil'].filter(Boolean).join(', ');
    return new Promise(function (ok) { setTimeout(ok, esp); }).then(function () {
      return fetch('https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&countrycodes=br&accept-language=pt-BR&q=' + encodeURIComponent(q),
        { method: 'GET', mode: 'cors', credentials: 'omit', referrerPolicy: 'origin' });
    }).then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); }).then(function (j) {
      var a = Array.isArray(j) && j.length ? j[0] : null, lat = a ? +a.lat : NaN, lng = a ? +a.lon : NaN;
      pontos.push({ chave: x.chave, lat: isFinite(lat) ? lat : null, lng: isFinite(lng) ? lng : null });
    }, function () { falhas++; }).then(proximo);
  }
  return proximo();
}
/** MAPA-GEO-1: posição dos bairros pela Edge "auth" (ação geoBairros, OpenStreetMap), com a sessão do usuário. Só bairro e cidade saem do app. */
function v39GeoBairros(itens) {
  var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
  var V = window.G2_V39 || {};
  if (!base || !anon || !V.client || !V.client.auth) return Promise.reject(new Error('Supabase indisponível.'));
  return V.client.auth.getSession().then(function (r) {
    var tk = r && r.data && r.data.session && r.data.session.access_token;
    if (!tk) throw new Error('Sessão expirada.');
    return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', 'apikey': anon, 'Authorization': 'Bearer ' + tk },
      body: JSON.stringify({ acao: 'geoBairros', itens: itens }) });
  }).then(function (res) {
    return res.json().catch(function () { return {}; }).then(function (j) {
      if (!res.ok || !j || j.ok === false) throw new Error((j && j.erro) || 'Não foi possível localizar os bairros.');
      return j;
    });
  });
}
/* Fundo do mapa: OpenStreetMap (sem chave). Se falhar em sequência, troca para o mapa de ruas da Esri. */
var FUNDOS_MAPA = [
  { url: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', opt: { maxZoom: 19, attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>' } },
  { url: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}', opt: { maxZoom: 19, attribution: 'Tiles &copy; Esri' } }
];
function adicionarFundoMapa(m, i) {
  i = i || 0;
  var f = FUNDOS_MAPA[i]; if (!f) return;
  var erros = 0, ok = 0, camada = L.tileLayer(f.url, f.opt);
  camada.on('tileload', function () { ok++; });
  camada.on('tileerror', function () {
    erros++;
    if (erros >= 4 && ok === 0 && FUNDOS_MAPA[i + 1]) { m.removeLayer(camada); adicionarFundoMapa(m, i + 1); }
  });
  camada.addTo(m);
}
function desenharMapa() {
  var el = $('mapa-calor');
  if (mapaObj) { try { mapaObj.remove(); } catch (e) {} mapaObj = null; }
  if (!el || !mapaGcs) return;
  var d = dadosBairros(mapaGcs, mapaOpts.semGC, mapaOpts.tipos), gpts = mapaOpts.gcs ? gcsNoMapa(mapaGcs) : [];
  carregarLeaflet().then(function () {
    if (!document.body.contains(el)) return;
    var pts = d.lista.filter(function (x) { return geo[x.chave]; });
    var gOk = gpts.filter(function (x) { return geo[x.chave]; });
    el.innerHTML = '';
    var m = L.map(el, { zoomControl: true, scrollWheelZoom: false, attributionControl: true, zoomAnimation: false, fadeAnimation: false, markerZoomAnimation: false }).setView(CENTRO_PADRAO, 13);
    mapaObj = m;
    adicionarFundoMapa(m);
    var mx = 1; pts.forEach(function (x) { if (x.n > mx) mx = x.n; });
    if (pts.length) {
      L.heatLayer(pts.map(function (x) { return [geo[x.chave][0], geo[x.chave][1], 0.35 + 0.65 * x.n / mx]; }),
        { radius: 38, blur: 28, minOpacity: 0.45, maxZoom: 15, max: 1,
          gradient: { 0.2: gTok('--g-chart-3'), 0.45: gTok('--g-chart-4'), 0.65: gTok('--g-chart-2'), 0.82: gTok('--g-coral'), 1: gTok('--g-coral-deep') } }).addTo(m);   // DS-1: mapa de calor com a paleta de gráficos do kit
      if (mapaOpts.tipos) {   // MAPA-TIPOS-1: um ponto por grupo em cada bairro, na cor do grupo e no tamanho da quantidade
        var mxT = 1; pts.forEach(function (x) { MAPA_TIPOS.forEach(function (t) { if (x.c[t.k] > mxT) mxT = x.c[t.k]; }); });
        pts.forEach(function (x) {
          var gr = MAPA_TIPOS.filter(function (t) { return x.c[t.k]; }), c0 = geo[x.chave];
          gr.forEach(function (t, i) {
            var off = (i - (gr.length - 1) / 2) * 0.0016;
            L.circleMarker([c0[0], c0[1] + off], { radius: 5 + 8 * Math.sqrt(x.c[t.k] / mxT), color: gTok('--g-surface') || '#fff', weight: 2, fillColor: gTok(t.cor), fillOpacity: 0.92 })
              .bindTooltip('<b>' + esc(x.bairro) + '</b><br>' + t.rot + ': ' + x.c[t.k] + (gr.length > 1 ? '<br>Total no bairro: ' + x.n : '')).addTo(m);
          });
        });
      } else pts.forEach(function (x) {
        L.circleMarker(geo[x.chave], { radius: 5, color: gTok('--g-ink'), weight: 1, fillColor: gTok('--g-surface'), fillOpacity: 0.9 })
          .bindTooltip('<b>' + esc(x.bairro) + '</b><br>' + x.n + ' frequentador(es)').addTo(m);
      });
    }
    // GCs com o mesmo bairro ficam lado a lado (pequeno deslocamento)
    var usados = {};
    gOk.forEach(function (x) {
      var k = x.chave, n = usados[k] = (usados[k] || 0) + 1, c = geo[k];
      var pos = [c[0] + (n - 1) * 0.0012, c[1] + (n - 1) * 0.0012];
      L.marker(pos, { icon: L.divIcon({ className: '', iconSize: [22, 22], iconAnchor: [11, 11],
        html: '<div style="width:22px;height:22px;border-radius:50%;background:var(--g-ink);border:3px solid var(--g-warning);box-shadow:var(--g-shadow)"></div>' }) })
        .bindTooltip('<b>' + esc(x.g.nome) + '</b><br>' + esc(x.g.tipoGC || '') + (x.g.liderNome ? ' · ' + esc(x.g.liderNome) : '') + '<br>' + esc(x.bairro)).addTo(m);
    });
    var todos = pts.map(function (x) { return geo[x.chave]; }).concat(gOk.map(function (x) { return geo[x.chave]; }));
    if (todos.length === 1) m.setView(todos[0], 14);
    else if (todos.length > 1) m.fitBounds(todos, { padding: [30, 30], maxZoom: 15 });
    var faltam = d.lista.length - pts.length + gpts.length - gOk.length;
    if (faltam && !pedindoGeo) {
      buscarGeo(d.lista.concat(gpts)).then(function (mudou) { if (mudou && $('mapa-calor') === el) desenharMapa(); });
    }
  }).catch(function (err) {
    window.__mapaErro = String(err && (err.stack || err.message) || err);
    el.innerHTML = '<div class="g-empty" style="padding-top:100px">Mapa indisponível sem internet.<br>A lista de bairros abaixo continua válida.</div>';
  });
}
function proximoEncontro(g) {
  if (!g || g.diaSemana === '' || g.diaSemana == null) return '';
  var d = parseData(hoje()), alvo = +g.diaSemana;
  while (d.getDay() !== alvo) d.setDate(d.getDate() + 1);
  if (g.frequencia === 'Quinzenal' && g.inicio) {
    var ini0 = parseData(g.inicio);
    while (ini0 && diasEntre(ini0, d) % 14 !== 0) d.setDate(d.getDate() + 7);
  }
  return isoData(d);
}
function ultimoDiaEncontro(g) {
  if (!g || g.diaSemana === '' || g.diaSemana == null) return hoje();
  var d = parseData(hoje()), alvo = +g.diaSemana;
  while (d.getDay() !== alvo) d.setDate(d.getDate() - 1);
  return isoData(d);
}

/* ───────── sincronização ───────── */
var sincronizando = false, timerSync = null;
function pendentesLocais() {
  return {
    pessoas: db.pessoas.filter(function (p) { return p._pend; }).map(limpo),
    encontros: db.encontros.filter(function (e) { return e._pend; }).map(limpo)
  };
}
function limpo(o) { var c = {}; for (var k in o) if (k !== '_pend') c[k] = o[k]; return c; }
function chaveE(e) { return e.gcId + '|' + e.data; }

function sincronizar(avisar) {
  if (cfg.token === 'supabase-v39') {
    var P13 = window.G2_V39 && G2_V39.p13;
    if (!P13 || typeof P13.hydrate !== 'function') { cfg.ultima = agora(); salvarCfg(); pintarStatus('Supabase conectado'); return Promise.resolve({ ok: true, semMudanca: true, v39: true }); }
    if (sincronizando) return Promise.resolve();
    sincronizando = true; pintarStatus('Conferindo a sessão...');
    return v39GarantirSessao(false).then(function (ok) {     // MEMBROS-SESSAO-1
      if (ok === false) { sincronizando = false; v39SessaoCaiu(); return { ok: false, v39: true, sessao: false }; }
      sincronizando = false; return v39SincronizarDados(avisar);
    });
  }
  return sincronizarLegado(avisar);
}
/* MEMBROS-SESSAO-1: leitura do Supabase (antes ficava dentro de sincronizar). */
function v39SincronizarDados(avisar) {
  {
    var P13 = window.G2_V39 && G2_V39.p13;   // MEMBROS-SESSAO-2: na divisão (MEMBROS-SESSAO-1) P13 ficou só em sincronizar e a leitura falhava com 'P13 is not defined'
    if (!P13 || typeof P13.hydrate !== 'function') return Promise.resolve({ ok: false, v39: true, error: 'Camada Supabase não carregada.' });
    if (sincronizando) return Promise.resolve();
    sincronizando = true; pintarStatus('Enviando alterações ao Supabase...');
    v39CarregarConfig();   // CONFIG-1: configurações da igreja pelo Supabase (sem configuração salva lá, segue a fonte antiga)
    var envio = null;
    return v39EnviarPendentes().then(function (x) { envio = x; pintarStatus('Atualizando do Supabase...'); return P13.hydrate(cfg.usuario && cfg.usuario.igrejaId); }).then(function (r) {
      r = r || {};
      if (r.gcs) db.gcs = r.gcs;
      if (r.eventos) db.eventos = r.eventos;
      if (v39SemListaPessoas) return v39CarregarEquipeFotos(r);   // PERFIS-3b: menu pelos perfis e exceções também para quem não lista pessoas (antes: return r e o menu nunca era recalculado). SYNC-V39-27: perfil sem a lista geral (ex.: profissional de saúde) não pede de novo; mesmo caminho de quando o banco recusava
      return v39RpcApp('v39_list_people', { p_church_id: cfg.usuario && cfg.usuario.igrejaId }).then(function (lista) {
        if (Array.isArray(lista)) r.pessoas = lista.map(function (x) {
          var loc = (db.pessoas || []).filter(function (l) { return l.id === x.id; })[0];
          return Object.assign({}, loc || {}, x, { _pend: false });
        });
        v39RpcApp('v39_journey_stages', { p_church_id: cfg.usuario && cfg.usuario.igrejaId }).then(aplicarJornada).catch(function (eJ) { console.warn('[2Gather][jornada] usando etapas padrão', eJ); });
        return v39CarregarLarDeVida(r).then(v39CarregarEquipeFotos);
      }).catch(function (err) {
        if (/PERMISSION_DENIED|Sem permiss/i.test(String((err && (err.message || err.details || err.code)) || ''))) { v39SemListaPessoas = true; return v39CarregarEquipeFotos(r); }   // PERFIS-3b   // SYNC-V39-27: recusa por perfil não é erro e não repete
        console.warn('[2Gather][pessoas] leitura falhou', err); r.errors = (r.errors || []).concat(['Pessoas: ' + (err && err.message)]); return r;
      });
    }).then(function (r) {
      if (Array.isArray(r.pessoas)) {                         // preserva cadastro local ainda não enviado
        var locaisP = (db.pessoas || []).filter(function (p) { return p._pend; });
        db.pessoas = r.pessoas.filter(function (p) { return !locaisP.some(function (l) { return l.id === p.id; }); }).concat(locaisP);
      }
      return v39CarregarEncontrosGC(r.gcs || db.gcs).then(function (encontros) {
        if (encontros) {
          var locaisE = (db.encontros || []).filter(function (e) { return e._pend; });
          db.encontros = encontros.filter(function (e) { return !locaisE.some(function (l) { return chaveE(l) === chaveE(e); }); }).concat(locaisE);
        }
        if (envio && envio.falhas.length) { r.errors = (r.errors || []).concat(envio.falhas); console.warn('[2Gather][sync] não enviados', envio.falhas); }
        return r;
      });
    }).then(function (r) {
      v39NormalizarDados();
      cfg.ultima = agora(); salvarCfg(); salvarDB();
      validarContexto();
      if (typeof render === 'function') renderFundo();   // CONFIG-2: com alguém digitando em Configurações, espera
      enviarFotosPend().then(buscarFotosPessoas).then(function (m) { return v39BaixarFotosGC().then(function (m2) { if (m || m2) renderFundo(); }); }).catch(function () {});
      if (avisar) toast(r.errors && r.errors.length ? 'Atualizado com avisos' : 'Atualizado ✓');
      pintarStatus(r.errors && r.errors.length ? 'Supabase conectado · leitura parcial' : null);
      return { ok: !(r.errors && r.errors.length), v39: true, dados: r };
    }).catch(function (e) { pintarStatus('Supabase conectado · falha de leitura'); if (avisar) toast(e.message,4500); return { ok:false,v39:true,error:e.message }; })
      .then(function (r) {
        sincronizando = false;
        var errs = r && ((r.dados && r.dados.errors) || (r.error ? [r.error] : []));
        if (r && !r.ok && v39ErroSessao(errs)) {          // MEMBROS-SESSAO-1: leitura recusada por sessão: renova uma vez e lê de novo
          return v39GarantirSessao(true).then(function (ok) {
            if (ok === false) { v39SessaoCaiu(); return r; }
            if (ok && !v39SincronizarDados._repetiu) { v39SincronizarDados._repetiu = true; return v39SincronizarDados(avisar).then(function (r2) { v39SincronizarDados._repetiu = false; return r2; }); }
            return r;
          });
        }
        return r;
      });
  }
}
function sincronizarLegado(avisar) {
  if (!cfg.token) return Promise.resolve();
  if (sincronizando) return Promise.resolve();
  sincronizando = true; pintarStatus('Sincronizando...');
  var env = pendentesLocais();
  if (!env.pessoas.length && !env.encontros.length && cfg.hashSync && db.pessoas) env.hash = cfg.hashSync;
  var mapP = {}, mapE = {};
  env.pessoas.forEach(function (p) { mapP[p.id] = p.updatedAt; });
  env.encontros.forEach(function (e) { mapE[chaveE(e)] = e.updatedAt; });
  return chamar('sync', { dados: env }, function (i, n) { pintarStatus('Enviando ' + i + '/' + n + '...'); })
    .then(function (r) {
      if (r.usuario && cfg.usuario && r.usuario.id === cfg.usuario.id) { if (cfg.usuario.trocarSenha) r.usuario.trocarSenha = true; cfg.usuario = r.usuario; setTimeout(verificarSenhaTemp, 200); }   // SENHA-OBRIG-1: a sincronização não apaga a troca pendente
      if (r.semMudanca) {                                    // nada mudou no servidor: não reprocessa nem redesenha
        cfg.ultima = agora(); salvarCfg(); if (avisar) toast('Sincronizado ✓');
        return;
      }
      var d = r.dados;
      cfg.hashSync = r.hash || '';
      // preserva o que foi alterado durante o envio
      var locaisP = db.pessoas.filter(function (p) { return p._pend && mapP[p.id] !== p.updatedAt; });
      var locaisE = db.encontros.filter(function (e) { return e._pend && mapE[chaveE(e)] !== e.updatedAt; });
      var np = d.pessoas.map(function (p) { p.deleted = !!p.deleted; return p; });
      locaisP.forEach(function (l) { np = np.filter(function (p) { return p.id !== l.id; }); np.push(l); });
      var ne = d.encontros.map(function (e) { e.deleted = !!e.deleted; e.presencas = e.presencas || {}; e.lista = lista(e); return e; });
      locaisE.forEach(function (l) { ne = ne.filter(function (e) { return chaveE(e) !== chaveE(l); }); ne.push(l); });
      db.pessoas = np; db.encontros = ne; db.gcs = d.gcs || [];
      db.equipe = d.equipe || []; db.pendentes = d.pendentes || 0; db.alertas = d.alertas || []; db.eventos = d.eventos || [];
        db.reunioes = d.reunioes || []; db.aulas = d.aulas || []; db.equipeInst = d.equipeInst || []; db.jovens = d.jovens || null; db.waApi = !!d.waApi; db.equipeGC = d.equipeGC || []; db.mural = d.mural || []; db.voluntariosLV = d.voluntariosLV || [];
      atualizarConfig(d.config).then(function (mudou) { if (mudou) render(); });
      if (r.usuario && cfg.usuario && r.usuario.id === cfg.usuario.id) { cfg.usuario = r.usuario; setTimeout(verificarConsentimento, 300); }
      cfg.ultima = agora(); salvarCfg(); salvarDB();
      if (r.duplicados && r.duplicados.length) toast('Cadastro não criado: ' + r.duplicados.join(' · ') + '. Use o cadastro existente.', 7000);
      else if (r.rejeitados) toast(modoVisitante() ? msgBloqueioCadastro() : r.rejeitados + ' alteração(ões) recusada(s) por falta de permissão.', 5000);
      else if (avisar) toast('Sincronizado ✓');
      validarContexto();
      try { notificarNovos(); } catch (eN) {}
      render();
      return buscarFotos().then(enviarFotosPend).then(buscarFotosPessoas).then(function (m) { if (m) render(); });
    })
    .catch(function (e) {
      pintarStatus('Sem conexão — dados salvos no aparelho');
      if (avisar) toast(e.message, 4500);
    })
    .then(function () { sincronizando = false; setTimeout(pintarStatus, 1500); });
}
function buscarFotos() {
  var falta = db.gcs.filter(function (g) {
    return (g.temFoto && (!fotos[g.id] || fotos[g.id].v !== g.fotoV)) || (g.temIcone && (!fotos[g.id + '#ic'] || fotos[g.id + '#ic'].v !== g.iconeV));
  });
  var semFoto = db.gcs.filter(function (g) { return (!g.temFoto && fotos[g.id]) || (!g.temIcone && fotos[g.id + '#ic']); });
  semFoto.forEach(function (g) { if (!g.temFoto) delete fotos[g.id]; if (!g.temIcone) delete fotos[g.id + '#ic']; });
  if (!falta.length) { if (semFoto.length) { salvarFotos(); render(); } return Promise.resolve(); }
  return chamar('fotos', { gcs: falta.map(function (g) { return g.id; }) }).then(function (r) {   // todas numa chamada só
    (r.itens || []).forEach(function (x) {
      if (x.foto) fotos[x.gc] = { v: x.fotoV, data: x.foto }; else delete fotos[x.gc];
      if (x.icone) fotos[x.gc + '#ic'] = { v: x.iconeV, data: x.icone }; else delete fotos[x.gc + '#ic'];
    });
    salvarFotos(); render();
  }).catch(function () {});
}
function sincAuto() { clearTimeout(timerSync); timerSync = setTimeout(function () { sincronizar(false); }, 2500); }
function pintarStatus(txt) {
  var el = $('h-sub'); if (!el) return;
  /* INICIO-LOGO-2: a linha acima do título só aparece com problema (sem conexão, falha/leitura parcial, alteração não enviada) */
  var ph = el.closest && el.closest('.g-page-head');
  if (txt) { el.textContent = txt; if (ph) ph.classList.toggle('tem-aviso', /sem conex|falha|parcial|n[aã]o enviad/i.test(txt)); return; }
  var pend = pendentesLocais(), np = pend.pessoas.length + pend.encontros.length;
  /* SOBRE-1: no cabeçalho vai o nome da igreja; a hora da última sincronização fica em Configurações › Sobre.
     Alteração não enviada continua aqui (não pode passar despercebida: fechar o app sem enviar perde o registro). */
  var nome = $('h-tit') && $('h-tit').textContent === igrNome() ? '' : igrNome();
  var aviso = np ? (cfg.token === 'supabase-v39' ? np + ' alteração(ões) NÃO enviada(s) ao Supabase' : np + ' alteração(ões) aguardando envio') : '';
  el.textContent = nome && aviso ? nome + ' · ' + aviso : (aviso || nome);
  if (ph) ph.classList.toggle('tem-aviso', !!aviso);   // INICIO-LOGO-1
}

/* ───────── autenticação ───────── */
function mostrarTela(id) {
  ['s-login', 's-cadastro', 's-app'].forEach(function (x) { $(x).classList.toggle('hide', x !== id); });
  window.scrollTo(0, 0);
}
function erroEm(id, msg) { var el = $(id); el.textContent = msg; el.classList.toggle('hide', !msg); }

function v39AuthLogin(usuario, senha) {
  var C = window.V39_CONFIG || window.APP_CONFIG || {};
  var base = String(C.supabaseUrl || '').replace(/\/$/, '');
  var anon = C.supabaseAnonKey || '';
  if (!base || !anon) return Promise.reject(new Error('Configuração do Supabase indisponível.'));

  return fetch(base + '/functions/v1/auth', {
    method: 'POST',
    mode: 'cors',
    cache: 'no-store',
    credentials: 'omit',
    headers: {
      'Content-Type': 'application/json',
      'apikey': anon,
      'Authorization': 'Bearer ' + anon
    },
    body: JSON.stringify({ acao: 'login', usuario: usuario, senha: senha })
  }).then(function (res) {
    return res.text().then(function (text) {
      var data = {};
      try { data = text ? JSON.parse(text) : {}; }
      catch (_) { throw new Error('Resposta inválida do serviço de autenticação.'); }
      if (!res.ok || data.ok === false) {
        var msg = data.erro || data.message || data.mensagem || data.error_description || data.error || 'Usuário ou senha inválidos.';   // EMAIL-1: a Edge responde em "erro" (antes caía sempre na mensagem padrão)
        var e = new Error(msg); e.status = res.status; e.code = data.code || data.codigo || 'AUTH_LOGIN_FAILED'; throw e;
      }
      return data;
    });
  }).then(function (data) {
    var session = data.session || data.sessao || (data.data && data.data.session) || null;
    if (!session || !session.access_token || !session.refresh_token) throw new Error('A autenticação não devolveu uma sessão válida.');
    var V = window.G2_V39 || {};
    var ready = typeof V.init === 'function' ? Promise.resolve(V.init()) : Promise.resolve();
    return ready.then(function () {
      if (!V.client || !V.client.auth) throw new Error('Cliente Supabase indisponível após o login.');
      return V.client.auth.setSession({ access_token: session.access_token, refresh_token: session.refresh_token });
    }).then(function (r) {
      if (r && r.error) throw r.error;
      if (V.runtime && V.runtime.state) { V.runtime.state.started = true; V.runtime.state.authenticated = true; }
      if (typeof V.sessionContext === 'function') return Promise.resolve(V.sessionContext()).then(function (ctx) { V.context = ctx; return { data: data, session: session, context: ctx }; });
      if (V.facade && typeof V.facade.session === 'function') return Promise.resolve(V.facade.session()).then(function (ctx) { V.context = ctx; return { data: data, session: session, context: ctx }; });
      return { data: data, session: session, context: data.context || null };
    });
  });
}
function v39LegacyUsuario(login, auth, igrejaSel) {
  var d = auth.data || {}, c = auth.context || {}, a = c.account || c.userAccount || c.usuario || d.usuario || d.user || {};
  var person = c.person || c.pessoa || {};
  var churches = c.churches || c.igrejas || c.accesses || [];
  var assignments = c.assignments || c.profileAssignments || c.atribuicoes || [];
  // FIL-1: com acesso a mais de uma igreja (matriz e filiais), perfil e permissões são os da igreja escolhida
  // (a lembrada, senão a matriz). Com uma igreja só, nada muda.
  var ativasIg = churches.filter(function (x) { return x && x.status === 'active' && x.church_id; });
  var escolhidaIg = igrejaSel ? ativasIg.filter(function (x) { return x.church_id === igrejaSel; })[0] : null;
  if (!escolhidaIg && ativasIg.length > 1) escolhidaIg = ativasIg.filter(function (x) { return !(x.churches && x.churches.parent_church_id); })[0] || ativasIg[0];
  if (escolhidaIg) {
    churches = [escolhidaIg];
    assignments = assignments.filter(function (x) { return x && (x.church_user_access_id || x.access_id) === escolhidaIg.id; });
  }
  var now = Date.now();
  var activeAssignments = assignments.filter(function (x) {
    if (!x) return false;
    var from = x.valid_from ? Date.parse(x.valid_from) : null, until = x.valid_until ? Date.parse(x.valid_until) : null;
    return (!from || from <= now) && (!until || until >= now);
  });
  function profileCode(x) {
    if (!x) return '';
    var p = x.access_profiles || x.access_profile || x.profile || x.perfil || {};
    return String(x.profile_code || x.codigo || p.code || p.profile_code || p.slug || p.name || '').toLowerCase();
  }
  var primaryAssignment = activeAssignments.filter(function (x) { return x.is_primary === true; })[0] || activeAssignments[0] || null;
  var codes = activeAssignments.map(profileCode).filter(Boolean), papelAtual = profileCode(primaryAssignment);
  ['master','pastor','supervisor','leader','disciple'].some(function (code) { if (codes.indexOf(code) >= 0) { papelAtual = code; return true; } return false; });
  if (!papelAtual) papelAtual = String(a.profile_code || a.papel || c.profileCode || c.papel || d.profile_code || '').toLowerCase() || 'disciple';
  var accessId = primaryAssignment && (primaryAssignment.church_user_access_id || primaryAssignment.access_id);
  var primary = churches.filter(function (x) { return x && (x.is_primary === true || x.primary === true || (accessId && x.id === accessId)); })[0] || churches[0] || {};
  var church = primary.churches || primary.church || primary.igreja || primary;
  var permissions = c.permissions || c.permissoes || d.permissions || [];
  if (!Array.isArray(permissions)) permissions = Object.keys(permissions).filter(function (k) { return permissions[k]; });
  return Object.assign({}, a, {
    id: a.id || a.user_account_id || person.id || (auth.session.user && auth.session.user.id) || login,
    usuario: a.username || a.usuario || login,
    nome: person.preferred_name || person.display_name || person.full_name || person.name || a.name || a.nome || login,
    papel: v39PapelLegado(papelAtual), perfil: papelAtual, perfilV39: papelAtual, permissoes: permissions,
    perms: c.permissionOverrides || c.perms || a.perms || {},
    igrejaId: primary.church_id || church.id || church.church_id || c.churchId || c.church_id || '',
    churchUserAccessId: primary.id || accessId || '',
    gcId: c.growthGroupId || c.gcId || a.gcId || '',
    trocarSenha: !!(d.must_change_password || d.mustChangePassword || a.must_change_password),
    consent: person.consent !== undefined ? person.consent : true,   // LGPD-1: provisório; lgpdAtualizarConsent() troca pelo v39_privacy_my_status (RPC ausente: fica como antes)
    _v39Assignments: activeAssignments, _v39ProfileCodes: codes
  });
}
function v39AplicarContextoIgreja(usuario, context) {
  var V = window.G2_V39 || {}, runtime = V.runtime || {}, state = runtime.state || {};
  var ctx = context || state.context || V.context || {};
  var churches = ctx.churches || ctx.igrejas || ctx.accesses || [];
  var activeChurchId = state.activeChurchId || ctx.activeChurchId || ctx.active_church_id || '';
  var primary = churches.filter(function (x) {
    return x && (x.is_primary === true || x.primary === true || (activeChurchId && (x.church_id === activeChurchId || x.id === activeChurchId)));
  })[0] || churches[0] || {};
  var igrejaId = (usuario && usuario.igrejaId) || state.churchId || primary.church_id || activeChurchId || '';
  var churchUserAccessId = (usuario && usuario.churchUserAccessId) || state.churchUserAccessId || primary.id || '';
  if (usuario) {
    usuario.igrejaId = igrejaId;
    usuario.churchUserAccessId = churchUserAccessId;
  }
  if (runtime.state) {
    runtime.state.context = ctx || null;
    runtime.state.churchId = igrejaId || null;
    runtime.state.churchUserAccessId = churchUserAccessId || null;
    if (!runtime.state.activeChurchId && igrejaId) runtime.state.activeChurchId = igrejaId;
  }
  return igrejaId;
}
function entrar() {
  var u = $('l-usuario').value.trim().toLowerCase(), s = $('l-senha').value;
  if (!u || !s) { erroEm('l-erro', 'Informe usuário e senha.'); return; }
  erroEm('l-erro', ''); $('b-entrar').disabled = true; carregando(true, 'Entrando...');
  v39AuthLogin(u, s)
    .then(function (auth) { $('l-senha').value = ''; return v39EntrarComAuth(u, auth); })
    .catch(function (e) {
      var msg = e && e.message ? e.message : 'Não foi possível entrar.';
      erroEm('l-erro', msg);
      if (e && e.code === 'EMAIL_NAO_CONFIRMADO') v39BotaoReenviar(u, s);   // EMAIL-1
    })
    .then(function () { $('b-entrar').disabled = false; carregando(false); });
}
/* LOGIN-GOOGLE-1: o que acontece depois da senha conferida, separado do entrar() para o "Entrar com Google" usar igual
   (app_v39_google.js). auth = { data, session, context }; u = usuário de acesso. */
window.g2EntrarComAuth = function (u, auth) { return v39EntrarComAuth(u, auth); };
window.g2Carregando = function (on, txt) { carregando(on, txt); };
function v39EntrarComAuth(u, auth) {
  var usuario = v39LegacyUsuario(u, auth, lsGet(K_IGREJA_ATIVA) || '');   // FIL-1: última igreja usada (matriz ou filial)
  var trocou = cfg.usuario && cfg.usuario.id !== usuario.id;
  var trocouIgreja = !trocou && cfg.usuario && cfg.usuario.igrejaId && usuario.igrejaId && cfg.usuario.igrejaId !== usuario.igrejaId;
  if (trocou || trocouIgreja) { db = { pessoas: [], encontros: [], gcs: [], equipe: [], pendentes: 0 }; fotos = {}; salvarDB(); salvarFotos(); }
  if (trocouIgreja) { igr = { config: {}, logo: '', logoV: '' }; salvarIgr(); }
  cfg.token = 'supabase-v39'; cfg.usuario = usuario; cfg.ultima = ''; cfg.hashSync = '';
  if (window.G2_V39 && G2_V39.runtime && G2_V39.runtime.state) {
    G2_V39.runtime.state.authenticated = true;
    G2_V39.runtime.state.context = auth.context || null;
    v39AplicarContextoIgreja(usuario, auth.context || null);
  }
  setTimeout(verificarSenhaTemp, 250);
  setTimeout(function () { lgpdAtualizarConsent().then(verificarConsentimento); }, 300);
  cfg.modo = ['master','pastor','supervisor'].indexOf(usuario.papel) >= 0 || ehGestor() ? 'ger' : 'gc'; cfg.gcAtual = ''; cfg.aba = '';
  salvarCfg();
  iniciarApp();
  g2LogEvento('login');   // LOG_1
  return sincronizar(false);
}
/* EMAIL-1: login de quem ainda não confirmou o e-mail do cadastro: botão para reenviar a confirmação
   (a Edge confere usuário e senha de novo antes de reenviar). */
function v39BotaoReenviar(u, s) {
  var err = $('l-erro'); if (!err || $('l-reenviar')) return;
  var b = document.createElement('button'); b.id = 'l-reenviar'; b.type = 'button'; b.className = 'g-btn g-btn--outline';
  b.style.cssText = 'width:100%;margin-top:8px'; b.textContent = 'Reenviar e-mail de confirmação';
  err.parentNode.insertBefore(b, err.nextSibling);
  var limpar = function () { if (b.parentNode) b.remove(); };
  $('l-usuario').addEventListener('input', limpar, { once: true });
  b.addEventListener('click', function () {
    b.disabled = true; b.textContent = 'Enviando...';
    v39EdgePublica({ acao: 'reenviarConfirmacao', usuario: u, senha: s }).then(function (r) {
      if (!r || !r.ok) throw new Error((r && r.erro) || 'Não foi possível reenviar agora.');
      erroEm('l-erro', '');
      toast(r.jaConfirmado ? 'Seu e-mail já está confirmado. Tente entrar de novo.' : 'Enviamos de novo o e-mail de confirmação. Confira a caixa de entrada e o spam.', 6000);
      limpar();
    }).catch(function (x) { toast((x && x.message) || 'Não foi possível reenviar agora.', 5000); b.disabled = false; b.textContent = 'Reenviar e-mail de confirmação'; });
  });
}
function abrirCadastro() {
  mostrarTela('s-cadastro'); $('cad-form').classList.remove('hide'); $('cad-ok').classList.add('hide'); erroEm('c-erro', '');
  var sel = $('c-gc'); sel.innerHTML = '<option value="">Carregando...</option>';
  chamarBruto({ acao: 'gcsPublico' }).then(function (r) {
    var gs = (r && r.gcs) || [];
    sel.innerHTML = '<option value="">Ainda não participo / não sei</option>' +
      gs.map(function (g) { return '<option value="' + esc(g.id) + '">' + esc(g.nome) + '</option>'; }).join('');
  }).catch(function () { sel.innerHTML = '<option value="">(sem conexão com o servidor)</option>'; });
}
function cadastrar() {
  var v = function (id) { return $(id).value.trim(); };
  var u = v('c-usuario').toLowerCase();
  if (!v('c-nome')) return erroEm('c-erro', 'Informe o nome completo.');
  if (!/^[a-z0-9._-]{3,30}$/.test(u)) return erroEm('c-erro', 'Usuário: de 3 a 30 caracteres, sem espaços ou acentos (letras, números, ponto, hífen).');
  if ($('c-senha').value.length < 6) return erroEm('c-erro', 'A senha precisa ter pelo menos 6 caracteres.');
  if ($('c-senha').value !== $('c-senha2').value) return erroEm('c-erro', 'As senhas não conferem.');
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(($('c-email').value || '').trim())) return erroEm('c-erro', 'Informe um e-mail válido — ele é usado para recuperar a senha.');
  if (!$('c-aceite').checked) return erroEm('c-erro', 'Para se cadastrar, leia e aceite a Política de Privacidade.');
  erroEm('c-erro', ''); $('b-cadastrar').disabled = true; carregando(true, 'Enviando cadastro...');
  chamar('cadastro', { nome: v('c-nome'), usuario: u, fone: v('c-fone'), email: v('c-email'), h: hashSenha(u, $('c-senha').value),
                       gcSolicitado: v('c-gc'), papelSolicitado: v('c-papel'), obs: v('c-obs'), aceite: true })
    .then(function () {
      $('cad-form').classList.add('hide'); $('cad-ok').classList.remove('hide'); $('c-aceite').checked = false;
      ['c-nome', 'c-usuario', 'c-fone', 'c-email', 'c-senha', 'c-senha2', 'c-obs'].forEach(function (id) { $(id).value = ''; });
      $('l-usuario').value = u;
    })
    .catch(function (e) { erroEm('c-erro', e.message); })
    .then(function () { $('b-cadastrar').disabled = false; carregando(false); });
}
function sair(confirmar) {
  if (cfg.token === 'supabase-v39' && !sair._tentou) {
    var pend0 = pendentesLocais();
    if (pend0.pessoas.length + pend0.encontros.length) {
      sair._tentou = true; carregando(true, 'Enviando alterações antes de sair...');
      return v39EnviarPendentes().catch(function () {}).then(function () { carregando(false); sair(true); sair._tentou = false; });
    }
  }
  if (confirmar && pendentesLocais().pessoas.length + pendentesLocais().encontros.length > 0 &&
      !confirm('Há alterações que ainda não foram enviadas. Se sair agora, elas serão perdidas. Sair mesmo assim?')) return;
  if (confirmar && !confirm('Sair do app neste aparelho?')) return;
  if (cfg.token === 'supabase-v39') g2LogEvento('logout').then(function () { return v39SignOut('local'); }).catch(function () {});   // LOG_1
  else if (cfg.token) chamar('logout', {}).catch(function () {});
  fecharMenuUsuario();
  limparSessao();
  mostrarTela('s-login');
  if (V39_SEM_APPS_SCRIPT) v39ConfigPublica();   // MULTI-1: ao sair, tela neutra (ou a da igreja do link)
}
function limparSessao() {
  logHtml = '';   // LOG_1: a lista de acessos não fica na tela depois de sair
  chDraft = null; usuariosCache = null; cfgDraft = null; lvPendente = null; consentAberto = false; lvRasc = {}; lvRascModo = ''; lvRascDescartar = ''; fotoNovaP = null; if (typeof instLimpar === 'function') instLimpar();   // LV-RASC-1: rascunho do visitante não passa para outra conta
  var url = cfg.url;
  cfg = { url: url }; salvarCfg();
  db = { pessoas: [], encontros: [], gcs: [], equipe: [], pendentes: 0 }; fotos = {};
  lsDel(K_DB); lsDel(K_FOTOS);
  try { fotosP = {}; lsDel(K_FOTOSP); } catch (e) { /* cache de fotos de pessoas: AUD-1 */ }
}
function sessaoExpirada() {
  limparSessao(); mostrarTela('s-login');
  if (V39_SEM_APPS_SCRIPT) v39ConfigPublica();   // MULTI-1
  erroEm('l-erro', 'Sua sessão expirou ou seu acesso foi alterado. Entre novamente.');
}

/* ───────── navegação ───────── */
var IC_LAR = '<path d="M3 11l9-7 9 7"/><path d="M5 10v10h14V10"/><path d="M12 17s-3-1.9-3-3.8A1.6 1.6 0 0 1 12 12a1.6 1.6 0 0 1 3 1.2C15 15.1 12 17 12 17z"/>';
var IC_CURSO = '<path d="M2 9l10-5 10 5-10 5z"/><path d="M6 11v5c0 1.5 3 3 6 3s6-1.5 6-3v-5"/><path d="M22 9v6"/>';
var ABAS_VOL = [
  { id: 'lvnovo', nome: 'Cadastrar', ic: '<circle cx="12" cy="12" r="9"/><path d="M12 8v8M8 12h8"/>' },
  { id: 'lvmeus', nome: 'Meus cadastros', ic: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>' },
  { id: 'conta', nome: 'Conta', ic: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 4-6 8-6s8 2 8 6"/>' }
];
var ABAS_GER = [
  { id: 'bi', nome: 'Painel', ic: '<path d="M3 3v18h18"/><path d="M7 15l4-4 3 3 5-6"/>' },
  { id: 'gcs', nome: 'GCs', ic: '<path d="M3 10l9-7 9 7v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z"/><path d="M9 21V13h6v8"/>' },
  { id: 'cultos', nome: 'Cultos', ic: '<path d="M12 2v5M9.5 4.5h5"/><path d="M4 21V11l8-4 8 4v10"/><path d="M10 21v-5h4v5"/>', perm: function () { return temCultos(); } },
  { id: 'lv', nome: 'Lar de Vida', ic: IC_LAR, perm: function () { return pode('lvDirecionar'); } },
  { id: 'membros', nome: 'Pessoas', ic: '<circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/><path d="M11 8a2 2 0 1 1 0 4 2 2 0 0 1 0-4zM7.5 15c.8-1.4 2-2 3.5-2s2.7.6 3.5 2"/>', perm: function () { return pode('consulta'); } },
  { id: 'cursos', nome: 'Treinamentos', ic: IC_CURSO, perm: function () { return temCursos(); } },
  { id: 'usuarios', nome: 'Usuários', ic: '<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/>', admin: true },
  { id: 'conta', nome: 'Conta', ic: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 4-6 8-6s8 2 8 6"/>' }
];
var ABAS_GC = [
  { id: 'painel', nome: 'Painel', ic: '<path d="M3 13h8V3H3zM13 21h8V11h-8zM3 21h8v-6H3zM13 9h8V3h-8z"/>' },
  { id: 'pessoas', nome: 'Pessoas', ic: '<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/>' },
  { id: 'chamada', nome: 'Encontros', ic: '<path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/>' },
  { id: 'lar', nome: 'Lar de Vida', ic: IC_LAR },
  { id: 'alertas', nome: 'Alertas', ic: '<path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"/><path d="M12 9v4M12 17h.01"/>' },
  { id: 'mais', nome: 'Mais', ic: '<circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/><circle cx="5" cy="12" r="1"/>' }
];
var IC_INICIO = '<path d="M3 10l9-7 9 7v10a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>';
var IC_AGENDA = '<rect x="3" y="4" width="18" height="18" rx="3"/><path d="M16 2v4M8 2v4M3 10h18"/>';
var IC_PESSOAS = '<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/>';
var IC_AVISOS = '<path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9M13.7 21a2 2 0 0 1-3.4 0"/>';
var IC_PERFIL = '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 4-6 8-6s8 2 8 6"/>';
var IC_LISTA = '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>';
/** Barra inferior: no máximo 5 itens fixos (Início, Agenda, Pessoas, Avisos, Perfil). Os demais módulos ficam em blocos no Início. */
function abasAtuais() {
  if (cfg.modo === 'lv') {
    var A = [{ id: 'inicio', nome: 'Início', ic: IC_INICIO }];   // INICIO-1: tela de módulos (o cadastro de visitante abre pelo botão do topo e pelo cartão)
    if (temInst()) A.push({ id: 'instituto', nome: 'Instituto', ic: IC_INST });
    if (pode('lvVisitas')) A.push({ id: 'lvcasas', nome: 'Lar de Vida', ic: IC_LAR });
    if (temCultos() && !pode('lvVisitas')) A.push({ id: 'cultos', nome: 'Agenda', ic: IC_AGENDA });
    A.push({ id: 'avisos', nome: 'Avisos', ic: IC_AVISOS });
    if (pode('visitantes')) A.push({ id: 'lvmeus', nome: 'Cadastros', ic: IC_LISTA });
    else if (pode('consulta')) A.push({ id: 'membros', nome: 'Pessoas', ic: IC_PESSOAS });
    /* INICIO-1: Ministérios e os demais módulos ficam na tela Início (antes, MENU-MIN-1 punha Ministérios na barra quando sobrava lugar) */
    A = A.slice(0, 4); A.push({ id: 'conta', nome: 'Configurações', ic: IC_CONFIG });
    return A;
  }
  if (cfg.modo === 'ger') {
    var G = [{ id: 'bi', nome: 'Início', ic: IC_INICIO }];
    G.push(temCultos() ? { id: 'cultos', nome: 'Agenda', ic: IC_AGENDA } : { id: 'gcs', nome: 'GCs', ic: IC_GC });
    if (pode('consulta')) G.push({ id: 'membros', nome: 'Pessoas', ic: IC_PESSOAS });
    else if (temCultos()) G.push({ id: 'gcs', nome: 'GCs', ic: IC_GC });
    G.push({ id: 'avisos', nome: 'Avisos', ic: IC_AVISOS });
    G.push({ id: 'conta', nome: 'Configurações', ic: IC_CONFIG });
    return G;
  }
  return [{ id: 'painel', nome: 'Início', ic: IC_INICIO }, { id: 'chamada', nome: 'Encontros', ic: IC_AGENDA },
          { id: 'pessoas', nome: 'Pessoas', ic: IC_PESSOAS }, { id: 'alertas', nome: 'Avisos', ic: IC_AVISOS },
          { id: 'mais', nome: 'Configurações', ic: IC_CONFIG }];
}
function inicioId() { return cfg.modo === 'lv' ? 'inicio' : cfg.modo === 'ger' ? 'bi' : 'painel'; }
function validarContexto() {
  if (!pode('rede') && !pode('gc')) { cfg.modo = 'lv'; }
  else if (pode('rede') && cfg.modo === 'lv') { cfg.modo = 'ger'; }
  else if (!ehGestor()) {
    cfg.modo = 'gc';
    var meus = GCS();
    if (!cfg.gcAtual || (meus.length && !gcPor(cfg.gcAtual))) {
      var lidero = meus.filter(function (g) { return g.liderId === eu().id; })[0];
      cfg.gcAtual = papel() === 'lider' && lidero ? lidero.id
        : (eu().gcId && gcPor(eu().gcId)) ? eu().gcId : (meus[0] ? meus[0].id : '');
    }
  }
  if (cfg.modo === 'gc' && cfg.gcAtual && db.gcs.length && !gcPor(cfg.gcAtual) && !sincronizando) cfg.gcAtual = ehGestor() ? '' : cfg.gcAtual;
  if (cfg.modo === 'gc' && !cfg.gcAtual && ehGestor()) cfg.modo = 'ger';
  var ids = abasAtuais().map(function (a) { return a.id; }).concat(abasExtras());
  if (ids.indexOf(cfg.aba) < 0) cfg.aba = ids[0];
  salvarCfg();
}
/* ── navegação: cada tela aberta entra numa pilha; "Voltar" (seta, botão do celular ou do navegador) volta à anterior ── */
var navStack = [], histTipos = [], ignorarPop = 0, modalHist = false;
var HIST_OK = !MODO_SCRIPT && !!(window.history && history.pushState);
function fotoNav() { return { modo: cfg.modo, gcAtual: cfg.gcAtual, aba: cfg.aba, curso: cursoAberto, y: window.scrollY || 0,
  f: { culto: filtroCulto, gc: filtroGC, busca: buscaGC, p: filtroP, buscaP: buscaP } }; }
function empilhar(tipo) {
  if (!HIST_OK) return;
  try { history.pushState({ g2: tipo }, ''); histTipos.push(tipo); } catch (e) {}
}
/** Avança para uma tela guardando a atual (volta com a seta ou o botão Voltar). */
function navegar(muda) {
  navStack.push(fotoNav()); empilhar('nav');
  muda(); salvarCfg(); window.scrollTo(0, 0); render();
}
/** Barra inferior: abre a tela como ponto de partida (zera o caminho anterior). */
function muralNovos() { var v = lerVistos(), ult = v._mural || ''; return (db.mural || []).filter(function (m) { return !m.meu && m.criadoEm > ult; }).length; }
function irRaiz(id) {
  if (id === 'avisos' || id === 'alertas') { var vv = lerVistos(); vv._mural = new Date().toISOString(); salvarVistos(); }
  if (id === cfg.aba && !cursoAberto) { window.scrollTo(0, 0); return; }
  navegar(function () { cfg.aba = id; cursoAberto = ''; });        // Voltar retorna exatamente à tela de onde o usuário saiu
}
function restaurar(f) {
  cfg.modo = f.modo; cfg.gcAtual = f.gcAtual; cfg.aba = f.aba; cursoAberto = f.curso || '';
  if (f.f) { filtroCulto = f.f.culto || filtroCulto; filtroGC = f.f.gc || filtroGC; buscaGC = f.f.busca || ''; filtroP = f.f.p || filtroP; buscaP = f.f.buscaP || ''; }
  salvarCfg(); render(); setTimeout(function () { window.scrollTo(0, f.y || 0); }, 0);
}
/** Seta de voltar: usa o histórico do navegador quando existe; senão, volta direto. */
function voltar() {
  if ($('modal').classList.contains('on') && !consentAberto && !senhaObrig) { fechar(); return; }
  if (HIST_OK && histTipos.length) { history.back(); return; }
  if (navStack.length) { restaurar(navStack.pop()); return; }
  if (cfg.modo === 'gc' && ehGestor()) { cfg.modo = 'ger'; cfg.aba = 'gcs'; salvarCfg(); render(); return; }
  if (cfg.aba !== inicioId()) { cfg.aba = inicioId(); salvarCfg(); render(); }
}
if (HIST_OK) window.addEventListener('popstate', function () {
  histTipos.pop();
  if (ignorarPop) { ignorarPop--; return; }
  if (!cfg.token) return;
  if ($('modal').classList.contains('on')) {
    if (consentAberto || senhaObrig) { empilhar('modal'); return; }       // janela obrigatória: não fecha com o Voltar
    modalHist = false; fecharModalSo(); return;
  }
  if (navStack.length) { restaurar(navStack.pop()); return; }
  if (cfg.modo === 'gc' && ehGestor()) { cfg.modo = 'ger'; cfg.aba = 'gcs'; salvarCfg(); render(); return; }
  if (cfg.aba !== inicioId()) { cfg.aba = inicioId(); cursoAberto = ''; salvarCfg(); window.scrollTo(0, 0); render(); }
});
function irAba(id) { if (id === cfg.aba) return; navegar(function () { cfg.aba = id; }); }
function abrirGC(id) { navegar(function () { cfg.modo = 'gc'; cfg.gcAtual = id; cfg.aba = 'painel'; filtroP = 'todos'; }); }
function voltarRede() { if (navStack.length || histTipos.length) return voltar(); cfg.modo = 'ger'; cfg.aba = 'gcs'; salvarCfg(); window.scrollTo(0, 0); render(); }

function iniciarApp() {
  mostrarTela('s-app'); validarContexto(); render();
}

/* ───────── render principal ───────── */
var chDraft = null;
function guardarRascunhos() {
  if (cfg.aba === 'novo' && $('g-nome')) gcForm = lerFormGC();
  /* CONFIG-2: o que foi digitado em Configurações sobrevive ao redesenho em segundo plano. Só quando o rascunho é o mesmo
     que está na tela: os botões da tela (+ horário, remover, etapas, logo...) já leem o formulário e trocam o rascunho antes de redesenhar. */
  if (cfg.aba === 'config' && $('cf-nome') && cfgDraft && cfgDraft === cfgDraftDesenhado) { cfgDraft = lerCfgForm(); cfgDraftDesenhado = cfgDraft; jorLer(); }
  if ($('ch-tema')) chDraft = { gc: gcA(), data: $('ch-data').value, tema: $('ch-tema').value, preg: $('ch-preg').value,
                               diz: $('ch-diz') ? $('ch-diz').value : '', ofe: $('ch-ofe') ? $('ch-ofe').value : '', rec: $('ch-rec') ? $('ch-rec').value : '' };
  lvGuardarRascunho();   // LV-RASC-1
}
/* LV-RASC-1: o que foi digitado no cadastro de visitante / membro sem GC (aba Visitantes) sobrevive ao redesenho.
   Antes, a sincronização em segundo plano (renderFundo) redesenhava a tela e o formulário voltava vazio no meio do cadastro.
   Rascunho só em memória (some ao recarregar o app), um por aba do cadastro (Visitante do culto / Membro sem GC),
   guardado no modo em que o formulário foi desenhado. Depois de salvar, o rascunho daquele modo é descartado. */
var LV_RASC_CAMPOS = ['v-nome', 'v-apelido', 'v-fone', 'v-nasc', 'v-sexo', 'v-cep', 'v-endereco', 'v-numero', 'v-complemento', 'v-bairro', 'v-cidade',
  'v-freqig', 'v-igreja', 'v-aceita', 'v-canal', 'v-canaloutro', 'v-conv', 'v-consent', 'v-resp', 'v-obs', 'v-jornada', 'v-jornadaobs'];   // GC-VIS-1: jornada do Membro sem GC
var lvRasc = {}, lvRascModo = '', lvRascDescartar = '';   // lvRascDescartar: modo ('visitante'/'membro') cujo rascunho sai no próximo redesenho
function lvFormNaTela() { var el = $('v-nome'), m = $('main'); return el && m && m.contains(el) ? el : null; }   // formulário na tela (não no modal de edição)
function lvGuardarRascunho() {
  lvGuardarCampos();
  /* a foto escolhida (fotoNovaP) é de um rascunho só: na aba de cadastro vale a do modo que vai ser desenhado; fora dela fica guardada
     no rascunho e não passa para outro formulário (ex.: Editar visitante em Meus cadastros). Depois de salvar / registrar a visita, zera. */
  if (cfg.aba === 'lvnovo') { var rf = lvRasc[lvModoCad]; fotoNovaP = rf && rf._foto && rf._dia === hoje() ? rf._foto : null; }
  else if (lvRascModo) fotoNovaP = null;
}
function lvGuardarCampos() {
  if (lvRascDescartar) { var dm = lvRascDescartar; lvRascDescartar = ''; lvRasc[dm] = null; if (dm === lvRascModo) return; }   // o que ainda está na tela é do cadastro salvo
  if (!lvRascModo || !lvFormNaTela()) return;
  var r = {}, tem = false;
  LV_RASC_CAMPOS.forEach(function (k) { var el = $(k); if (el) { r[k] = el.value; if (String(el.value).trim() && k !== 'v-cidade' && k !== 'v-freqig' && k !== 'v-aceita' && k !== 'v-jornada') tem = true; } });
  r._dia = hoje(); r._foto = fotoNovaP || null; if (fotoNovaP && fotoNovaP !== '__remover__') tem = true;
  var bi = $('v-bairro'), ci = $('v-cepinfo');
  r._correios = !!(bi && bi.dataset.correios);   // BAI-1: bairro dos Correios continua travado depois do redesenho
  r._cepinfo = ci ? { t: ci.textContent, c: ci.style.color } : null;
  lvRasc[lvRascModo] = tem ? r : null;
}
function lvRestaurarRascunho() {
  lvRascModo = cfg.aba === 'lvnovo' && lvFormNaTela() ? lvModoCad : '';   // ao sair da aba, o próximo redesenho ainda guarda o que estava digitado
  var r = lvRascModo ? lvRasc[lvRascModo] : null;
  if (r && r._dia !== hoje()) { lvRasc[lvRascModo] = null; r = null; }   // recusado pela trava de horário: volta no mesmo dia (mesmo culto), não num culto de outro dia
  if (!r) return;
  LV_RASC_CAMPOS.forEach(function (k) { var el = $(k); if (el && r[k] !== undefined) el.value = r[k]; });
  /* mesmas dependências que o formulário liga ao mudar cada campo (ouvinte de change) */
  var qi = $('v-igrejawrap'); if (qi) qi.classList.toggle('hide', ($('v-freqig') || {}).value !== 'Sim');
  var cwr = $('v-canalwrap'); if (cwr) cwr.classList.toggle('hide', ($('v-canal') || {}).value !== 'Outros');
  var ci = $('v-cepinfo'); if (ci && r._cepinfo) { ci.textContent = r._cepinfo.t; ci.style.color = r._cepinfo.c; }   // texto da consulta do CEP
  try { bairroSync('v'); } catch (e) { /* segue */ }   // lista de bairros acompanha o texto restaurado
  if (r._correios) { try { bairroTravar('v', true); } catch (e) { /* segue */ } }
  try { pintarConsent('v'); } catch (e) { /* segue */ }
  if (lvRascModo === 'membro') setTimeout(lvAtualizarGC, 0);   // GC sugerido recalculado com sexo, nascimento e bairro restaurados
}
function render() {
  if (!cfg.token) return;
  evMsgAplicar();
  guardarRascunhos();
  validarContexto();
  var g = cfg.modo === 'gc' ? gcPor(cfg.gcAtual) : null;
  pintarHImg(g ? iconeGC(g.id) : LOGO);
  var TIT = { instituto: 'Instituto', instcursos: 'Cursos do Instituto', instmercado: 'Mercado solidário', instfarmacia: 'Farmácia solidária', instpac: 'Pacientes e prontuários', instagenda: 'Agenda', lvcasas: 'Lar de Vida', novo: 'Novo GC', relatorios: 'Relatórios', financeiro: 'Financeiro', ministerios: 'Ministérios', atendimento: 'Atendimento', mensagens: 'Mensagens', usuarios: 'Usuários e acessos', avisos: 'Avisos', gcs: 'GCs', conta: 'Configurações', mais: 'Configurações' };
  $('h-tit').textContent = TIT[cfg.aba] ? TIT[cfg.aba] : cfg.modo === 'lv' ? igrNome() : cfg.aba === 'config' ? 'Configurações' : cfg.aba === 'cultos' ? 'Cultos e eventos' : cfg.aba === 'membros' ? 'Cadastro de pessoas' : cfg.aba === 'cursos' ? 'Treinamentos/Reuniões' : cfg.modo === 'ger' ? igrNome() : (g ? g.nome : 'Meu GC');
  $('h-papel').textContent = PAPEL_NOME[papel()] || '';
  var raizes = abasAtuais().map(function (a) { return a.id; }), naRaiz = raizes.indexOf(cfg.aba) >= 0 && !cursoAberto;
  $('b-voltar').classList.toggle('hide', naRaiz && !navStack.length && !(cfg.modo === 'gc' && ehGestor() && cfg.aba === 'painel'));
  $('b-voltar-ger').classList.add('hide');
  var abas = abasAtuais(), abaNav = raizes.indexOf(cfg.aba) >= 0 ? cfg.aba : (navStack.length ? (navStack[0].aba && raizes.indexOf(navStack[0].aba) >= 0 ? navStack[0].aba : inicioId()) : inicioId());
  $('nav').innerHTML = abas.map(function (a) {
    var nb = a.id === 'avisos' ? (cfg.modo === 'lv' ? alertasNaoLidos(null).length : badgeAvisos()) + muralNovos() : a.id === 'alertas' ? alertasNaoLidos(null).length + lvBadgeGC() + muralNovos() : 0;
    var bdg = nb ? '<span class="bdg g-count">' + nb + '</span>' : '';
    return '<button type="button" data-a="nav" data-v="' + a.id + '" class="g-nav-item' + (abaNav === a.id ? ' is-active on" aria-current="page' : '') + '">' +
      '<svg viewBox="0 0 24 24" aria-hidden="true">' + a.ic + '</svg>' + a.nome + bdg + '</button>';
  }).join('');
  /* DS-1 (Design Kit Ink + Coral): ícone do cabeçalho da página = ícone da aba atual; logo da barra lateral volta ao Início */
  var abaIc = abas.filter(function (a) { return a.id === abaNav; })[0];
  /* DS-6: tela de um módulo (GCs, Cultos, Treinamentos...) mostra o ícone do módulo, não o da aba raiz (antes, quase tudo ficava com a casinha do Início) */
  var modIc = cfg.aba === 'novo' ? { ic: IC_GC } : cfg.aba === 'config' ? abas.filter(function (a) { return a.id === 'conta' || a.id === 'mais'; })[0] : null;
  if (!modIc && cfg.aba !== abaNav) { try { modIc = modulosDisponiveis().filter(function (m) { return m.id === cfg.aba; })[0]; } catch (e) { modIc = null; } }
  if (modIc) abaIc = modIc;
  if ($('h-ico')) $('h-ico').innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true">' + (abaIc ? abaIc.ic : IC_INICIO) + '</svg>';
  if ($('g-side-logo')) $('g-side-logo').setAttribute('data-v', inicioId());
  ['g-side-igr', 'g-head-igr'].forEach(function (id) { if ($(id)) $(id).setAttribute('data-v', inicioId()); });
  var f = {
    bi: rBI, gcs: rGCs, novo: rNovoGC, usuarios: rUsuarios, conta: rConta,
    painel: rPainel, pessoas: rPessoas, chamada: rChamada, alertas: rAlertas, mais: rMaisGC,
    lv: rLVGer, lar: rLar, instituto: rInstituto, instcursos: rInstCursos, instmercado: rEstoque, instfarmacia: rEstoque, instagenda: rInstAgenda, instpac: rInstPac, lvcasas: rLVVol, avisos: rAvisos, relatorios: rRelatorios, financeiro: rFinanceiro, lvnovo: rLVNovo, inicio: rInicio, lvmeus: rLVMeus, cultos: rCultos, config: rConfig, membros: rConsulta, cursos: rCursos, ministerios: rMinisterios, atendimento: rAtend, mensagens: rMsgs
  }[cfg.aba];
  if (cfg.modo === 'gc' && !g) {
    $('main').innerHTML = '<div class="g-empty">' + (db.gcs.length ? 'Você ainda não está vinculado a um GC. Fale com a liderança.' : 'Carregando dados do GC...') + '</div>';
  } else $('main').innerHTML = f ? f() : '';
  if (cfg.aba === 'lvnovo') lvRestaurarRascunho();   // LV-RASC-1: o redesenho não apaga o que foi digitado
  if (cfg.aba === 'usuarios') carregarUsuarios();
  if (cfg.aba === 'ministerios' && window.G2_MIN) setTimeout(function () { G2_MIN.montar(); }, 0);   // MIN-1
  if (cfg.aba === 'atendimento' && window.G2_ATEND) setTimeout(function () { G2_ATEND.montar(); }, 0);   // ATEND-1
  if (cfg.aba === 'mensagens' && window.G2_MSGS) setTimeout(function () { G2_MSGS.montar(); }, 0);   // ATEND-2: módulo Mensagens
  if (cfg.aba !== 'config') { if (cfgDraft) aplicarCor(igr.config && igr.config.cor); cfgDraft = null; jorDraft = null; logoNovo = null; iconeNovo = null; }
  if (!$('mapa-calor')) mapaGcs = null;   // MAPA-REL-1: antes só painel/bi mantinham o mapa; em Relatórios (aba relatorios) ficava em "Carregando mapa..."
  if (cfg.aba === 'lv') setTimeout(lvGeoFila, 0);
  setTimeout(desenharMapa, 0);
  pintarStatus();
  garantirBotaoUsuario();
  if (window.G2_ESCALA) { try { G2_ESCALA.aposRender(cfg.aba === inicioId()); } catch (eE) { /* segue */ } }   // KIDS-8: sino e Minhas escalas
}

/* ═══════════════════ GERENCIADOR ═══════════════════ */
function kpi(v, l, cls) { return '<div class="kpi ' + (cls || '') + '"><div class="v">' + v + '</div><div class="l">' + l + '</div></div>'; }
function barra(rot, n, tot, cor) {
  return '<div class="fun"><div class="t"><span>' + rot + '</span><span>' + n + '</span></div><div class="bar"><i style="width:' +
    (tot ? Math.min(100, n / tot * 100) : 0) + '%;' + (cor ? 'background:' + cor : '') + '"></i></div></div>';
}
function semanaDe(s) { var d = parseData(s); var dia = (d.getDay() + 6) % 7; d.setDate(d.getDate() - dia); return isoData(d); }

/* ── período do painel (mês ou intervalo de datas) ── */
var perBI = { modo: 'mes', mes: '', de: '', ate: '' };
function fimMes(ym) { var p = ym.split('-').map(Number); return isoData(new Date(p[0], p[1], 0)); }
function diasPeriodo(de, ate) { return diasEntre(parseData(de), parseData(ate)) + 1; }
function rotPeriodo(de, ate) {
  if (de.slice(8) === '01' && ate === fimMes(de.slice(0, 7))) return nomeMes(de.slice(0, 7));
  if (de.slice(0, 4) === ate.slice(0, 4) && de.slice(5) === '01-01' && ate.slice(5) === '12-31') return 'ano ' + de.slice(0, 4);
  if (de.slice(8) === '01' && ate === fimMes(ate.slice(0, 7))) return nomeMes(de.slice(0, 7)) + ' a ' + nomeMes(ate.slice(0, 7));
  return br(de) + (de.slice(0, 4) !== ate.slice(0, 4) ? '/' + de.slice(2, 4) : '') + ' a ' + br(ate) + '/' + ate.slice(2, 4);
}
/** Período ativo e o período anterior de mesma duração (para comparação). */
function periodoBI() {
  var hj = hoje(), de, ate, m = perBI.modo;
  if (m === 'mes') { var ym = perBI.mes || hj.slice(0, 7); de = ym + '-01'; ate = fimMes(ym); }
  else if (m === '3m') { var ms = mesesAtras(3); de = ms[0] + '-01'; ate = fimMes(ms[2]); }
  else if (m === 'ano') { de = hj.slice(0, 4) + '-01-01'; ate = hj.slice(0, 4) + '-12-31'; }
  else { de = perBI.de || hj.slice(0, 7) + '-01'; ate = perBI.ate || hj; if (ate < de) { var t = de; de = ate; ate = t; } }
  var antDe, antAte;
  if (de.slice(8) === '01' && ate === fimMes(ate.slice(0, 7))) {          // períodos de meses inteiros: compara com os meses anteriores
    var nm = (+ate.slice(0, 4) - +de.slice(0, 4)) * 12 + (+ate.slice(5, 7) - +de.slice(5, 7)) + 1;
    var a0 = parseData(de); a0 = new Date(a0.getFullYear(), a0.getMonth() - nm, 1);
    antDe = isoData(a0); antAte = isoData(new Date(a0.getFullYear(), a0.getMonth() + nm, 0));
  } else {
    var n = diasPeriodo(de, ate), x = parseData(de);
    var ae = new Date(x); ae.setDate(ae.getDate() - 1); var ad = new Date(ae); ad.setDate(ad.getDate() - n + 1);
    antDe = isoData(ad); antAte = isoData(ae);
  }
  return { de: de, ate: ate, rot: rotPeriodo(de, ate), antDe: antDe, antAte: antAte, antRot: rotPeriodo(antDe, antAte),
           noPer: function (d) { d = String(d || '').slice(0, 10); return d >= de && d <= ate; },
           noAnt: function (d) { d = String(d || '').slice(0, 10); return d >= antDe && d <= antAte; } };
}
function mesesDoPeriodo(P, minimo) {
  var out = [], a = parseData(P.de), b = parseData(P.ate);
  var d = new Date(a.getFullYear(), a.getMonth(), 1);
  while (d <= b && out.length < 24) { out.push(d.getFullYear() + '-' + pad(d.getMonth() + 1)); d = new Date(d.getFullYear(), d.getMonth() + 1, 1); }
  if (minimo && out.length < minimo) { var ex = mesesAtras(minimo, P.ate); out = ex; }
  return out;
}
function barraPeriodo() {
  var P = periodoBI(), hj = hoje(), mesesOp = mesesAtras(13).reverse();
  var tabs = [['mes', 'Mês'], ['3m', 'Últimos 3 meses'], ['ano', 'Ano ' + hj.slice(0, 4)], ['per', 'Período']];
  return '<div class="g-card" style="padding:10px 12px;position:sticky;top:66px;z-index:30;box-shadow:var(--g-shadow)">' +
    '<div class="tabs" style="margin-bottom:6px">' + tabs.map(function (t) {
      return '<button data-a="perModo" data-v="' + t[0] + '" class="' + (perBI.modo === t[0] ? 'on' : '') + '">' + t[1] + '</button>'; }).join('') + '</div>' +
    (perBI.modo === 'mes' ? '<select id="per-mes" aria-label="Mês">' + mesesOp.map(function (m) {
        return '<option value="' + m + '"' + ((perBI.mes || hj.slice(0, 7)) === m ? ' selected' : '') + '>' + MESES[+m.slice(5, 7) - 1] + '/' + m.slice(0, 4) + (m === hj.slice(0, 7) ? ' (atual)' : '') + '</option>'; }).join('') + '</select>' : '') +
    (perBI.modo === 'per' ? '<div class="g2"><div><label style="margin-top:0">De</label><input id="per-de" type="date" value="' + esc(P.de) + '"></div>' +
      '<div><label style="margin-top:0">Até</label><input id="per-ate" type="date" value="' + esc(P.ate) + '"></div></div>' : '') +
    '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">Período: <b style="color:var(--g-ink)">' + esc(P.rot) + '</b> · comparando com ' + esc(P.antRot) + '</div></div>';
}

/* ── central de avisos (gerenciador) ── */
function badgeAvisos() {
  return alertasNaoLidos(null).length + (ehAdmin() ? (db.pendentes || 0) : 0) + (pode('lvDirecionar') ? lvFila().length : 0);
}
function rAvisos() {
  var ids = GCSativos().map(function (g) { return g.id; }), h = '', n = 0;
  if (ehAdmin() && db.pendentes) { n++; h += '<div class="g-alert g-alert--danger" data-a="aba" data-v="usuarios" style="cursor:pointer"><b>' + db.pendentes + ' cadastro(s) aguardando sua validação.</b> Toque para revisar.</div>'; }
  if (pode('lvDirecionar') && lvFila().length) { n++; h += '<div class="g-alert g-alert--warning" data-a="aba" data-v="lv" style="cursor:pointer"><b>' + lvFila().length + ' visitante(s) da igreja sem GC.</b> Toque para direcionar.</div>'; }
  var atr = PES().filter(lvAtrasada).length;
  if (atr) { n++; h += '<div class="g-alert g-alert--danger" data-a="aba" data-v="lv" style="cursor:pointer"><b>' + atr + ' visita(s) do Lar de Vida atrasada(s).</b></div>'; }
  var al = blocoAlertas(null, true); if (al) n++;
  var ani = blocoAniversarios(); if (ani) n++;   // ANIV-1
  h = blocoNotif() + h + ani + blocoMinhasEscalas() + al;
  if (!n) h += '<div class="g-card"><div class="g-empty" style="padding:8px">Nenhum aviso para você agora. 🙌</div></div>';
  return h + blocoMural();
}

/* ── módulos (atalhos) ── */
var IC_MIN = '<path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>';
var IC_ATEND = '<path d="M21 11.5a8.4 8.4 0 0 1-9 8.4 8.6 8.6 0 0 1-3.9-.9L3 21l2-5.1a8.4 8.4 0 1 1 16-4.4z"/>';   // ATEND-1
var IC_MSGS = '<path d="M3 11v2a1 1 0 0 0 1 1h2l5 4V6L6 10H4a1 1 0 0 0-1 1z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/><path d="M18.5 5.5a9 9 0 0 1 0 13"/>';   // ATEND-2
var IC_FIN = '<path d="M12 1v22M17 5H9.5a3.5 3.5 0 0 0 0 7h5a3.5 3.5 0 0 1 0 7H6"/>';
var IC_MEM = '<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>';
var IC_ENC = '<path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/>';
var IC_GC = '<path d="M3 10l9-7 9 7v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z"/><path d="M9 21V13h6v8"/>';
var IC_CULTO = '<path d="M12 2v5M9.5 4.5h5"/><path d="M4 21V11l8-4 8 4v10"/><path d="M10 21v-5h4v5"/>';
function modulosDisponiveis() {
  /* INICIO-1: cada módulo aparece para quem tem a permissão, em qualquer modo (gestor, GC ou voluntário). As mesmas regras de
     abasExtras() decidem se a tela abre; antes, Cultos, Instituto, Financeiro e Treinamentos só apareciam no modo gestor. */
  var m = [], ger = cfg.modo === 'ger', lv = cfg.modo === 'lv';
  if (ger) m.push({ id: 'gcs', nome: 'GCs', ic: IC_GC });
  else if (cfg.modo === 'gc') m.push({ id: 'chamada', nome: 'Encontros', ic: IC_ENC });
  if (pode('visitantes')) m.push({ id: 'lvnovo', nome: 'Visitantes', ic: IC_VIS });
  if (ger && pode('lvDirecionar')) m.push({ id: 'lv', nome: 'Lar de Vida', ic: IC_LAR });
  else if (cfg.modo === 'gc') m.push({ id: 'lar', nome: 'Lar de Vida', ic: IC_LAR });
  else if (lv && pode('lvVisitas')) m.push({ id: 'lvcasas', nome: 'Lar de Vida', ic: IC_LAR });
  if (temCultos()) m.push({ id: 'cultos', nome: 'Cultos', ic: IC_CULTO });
  if (temInst()) m.push({ id: 'instituto', nome: 'Instituto', ic: IC_INST });
  if (pode('consulta') && cfg.modo !== 'gc') m.push({ id: 'membros', nome: 'Membros', ic: IC_MEM });
  else if (cfg.modo === 'gc') m.push({ id: 'pessoas', nome: 'Pessoas', ic: IC_MEM });
  if (podeFin()) m.push({ id: 'financeiro', nome: 'Financeiro', ic: IC_FIN });
  if (temCursos()) m.push({ id: 'cursos', nome: 'Treinamentos', ic: IC_CURSO });
  if (ger || podeVerValCulto()) m.push({ id: 'relatorios', nome: 'Relatórios', ic: IC_REL });   // CULTO-FIN-1: Tesouraria/Secretaria fora do modo gestor veem só o financeiro dos cultos
  m.push(window.G2_MIN ? { id: 'ministerios', nome: 'Ministérios', ic: IC_MIN } : { id: 'ministerios', nome: 'Ministérios', ic: IC_MIN, breve: true });   // MIN-1
  if (window.G2_ATEND && G2_ATEND.pode()) m.push({ id: 'atendimento', nome: 'Atendimento', ic: IC_ATEND, n: G2_ATEND.aguardando() });   // ATEND-1: acesso conferido no banco
  if (window.G2_MSGS && G2_MSGS.pode()) m.push({ id: 'mensagens', nome: 'Mensagens', ic: IC_MSGS });   // ATEND-2: disparos (atend.manage, conferido no banco)
  m.forEach(function (x) {
    if (x.id === 'lv') x.n = lvFila().length;
    if (x.id === 'lar') x.n = lvBadgeGC();
  });
  return m;
}
var IC_VIS = '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M19 8v6M22 11h-6"/>';   // INICIO-1
/* INICIO-1: tela Início do modo voluntário. Topo: o resumo do culto e o botão "Cadastrar visitante" (quem cadastra visitantes);
   depois, os módulos que a pessoa pode usar (Ministérios, Cultos, Instituto, Lar de Vida, Pessoas...). */
function rInicio() {
  /* DS-1 · Início no padrão do kit (mobile.html): saudação + grade de tiles com os módulos que o perfil pode abrir */
  var h = pode('visitantes') ? inicioVoluntario()
    : '<h2 class="g-greet">Olá' + (pri(eu().nome) ? ', ' + esc(pri(eu().nome)) : '') + '!</h2><p class="g-muted">Que bom te ver por aqui. Escolha um módulo para começar.</p>';
  return h + '<div class="g-section-head" style="margin-top:24px"><h3 class="g-card__title">Módulos</h3></div>' + blocoModulos();
}
function blocoModulos() {
  return '<div class="g-tiles g-tiles--auto">' + modulosDisponiveis().map(function (x) {
    return '<button type="button" class="g-tile' + (x.breve ? ' is-soon' : '') + '" data-a="modulo" data-v="' + x.id + '">' +
      '<svg viewBox="0 0 24 24" aria-hidden="true">' + x.ic + '</svg><span class="g-tile__label">' + x.nome + '</span>' +
      (x.breve ? '<span class="g-badge g-badge--neutral g-tile__badge">em breve</span>' : x.n ? '<span class="g-count g-tile__badge" aria-label="' + x.n + ' pendente(s)">' + x.n + '</span>' : '') + '</button>';
  }).join('') + '</div>';
}
function abrirModulo(id) {
  if (id === 'ministerios' && !window.G2_MIN) {   // MIN-1: com o módulo carregado, abre a aba
    return abrirModal('<h2 class="g-h2">Ministérios</h2><div class="g-alert g-alert--warning" style="margin-top:8px"><b>Em construção.</b> Este módulo vai reunir os ministérios da igreja ' +
      '(louvor, infantil, mídia, recepção, intercessão…), com equipes, escalas e avisos — no mesmo modelo da escala dos encontros do GC.</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-a="fechar">Entendi</button>');
  }

  irAba(id);
}

/* MIN-1: a tela de Ministérios é desenhada pelo app_v39_ministerios.js */
function rMinisterios() { return window.G2_MIN ? G2_MIN.html() : '<div class="g-empty">Carregando ministérios…</div>'; }
/* ATEND-1: Atendimento WhatsApp + IA, desenhado pelo app_v39_atend.js */
function rAtend() { return window.G2_ATEND ? G2_ATEND.html() : '<div class="g-empty">Carregando atendimento…</div>'; }
function rMsgs() { return window.G2_MSGS ? G2_MSGS.html() : '<div class="g-empty">Carregando mensagens…</div>'; }
function rBI() {
  var gcs = GCSativos(), ids = gcs.map(function (g) { return g.id; }), h = inicioGestor();
  if (pode('relFin') || pode('usuarios')) h += '<h2 class="g-section-title">Visão geral da igreja</h2>' + barraPeriodo() + blocoVisaoIgreja(gcs, true);
  else h += graficoGCSemanas(ids, 'Presença nos GCs — últimas 8 semanas');
  h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="aba" data-v="relatorios">Ver todos os relatórios e indicadores</button>';
  return h;
}

/* GCS-2 (29/11): lista de GCs redesenhada (mobile primeiro). Mantém tudo da GCS-1: Cadastrar novo GC (rede), Ativos/Inativos/Todos, busca
   (nome, bairro, líder), foto, situação, tipo e faixa, setor, líder e co-líder, encontros (dia, horário, frequência, próximo), endereço,
   ativos/média/presença/alertas, Abrir GC e Editar. Novo: resumo do topo, contagem nas abas, filtro por setor (com "Meu setor"),
   ordenação, barra de presença, cartão inteiro abre o GC e botão flutuante "+" no celular. */
var buscaGC = '', filtroGC = 'Ativo', filtroSetorGC = '', ordemGC = 'nome';
var IC_GCX = { lider: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 4-6 8-6s8 2 8 6"/>', dia: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M3 10h18M8 3v4M16 3v4"/>',
  end: '<path d="M12 21s-7-6.2-7-11a7 7 0 0 1 14 0c0 4.8-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/>', setor: '<path d="M3 7l9-4 9 4-9 4z"/><path d="M3 12l9 4 9-4M3 17l9 4 9-4"/>',
  busca: '<circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/>' };
function icx(k) { return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + IC_GCX[k] + '</svg>'; }
function gcxSetores() { var S = window.G2_SETORES; return S && typeof S.lista === 'function' ? S.lista() : []; }
function gcxStatusOk(g, f) { return f === 'todos' || (f === 'Ativo' ? g.status !== 'Inativo' : g.status === 'Inativo'); }
function rGCs() {
  var todos = GCS(), setores = gcxSetores(), meus = setores.filter(function (s) { return s.meu; }).map(function (s) { return s.id; });
  var busca = function (g) { return !buscaGC || (g.nome + ' ' + g.bairro + ' ' + g.liderNome).toLowerCase().indexOf(buscaGC) >= 0; };
  var doSetor = function (g) {
    if (!filtroSetorGC) return true;
    if (filtroSetorGC === '__meu__') return meus.indexOf(g.setorId) >= 0;
    if (filtroSetorGC === '__sem__') return !g.setorId;
    return g.setorId === filtroSetorGC;
  };
  var base = todos.filter(function (g) { return busca(g) && doSetor(g); });
  var lst = base.filter(function (g) { return gcxStatusOk(g, filtroGC); });
  var M = {}; todos.forEach(function (g) { M[g.id] = metricas(g.id); });
  var ord = {
    nome: function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); },
    alertas: function (a, b) { return M[b.id].alertas - M[a.id].alertas || ord.nome(a, b); },
    presenca: function (a, b) { var x = M[a.id].pres, y = M[b.id].pres; return (x === null ? 2 : x) - (y === null ? 2 : y) || ord.nome(a, b); },
    proximo: function (a, b) { return String(proximoEncontro(a) || '9999').localeCompare(String(proximoEncontro(b) || '9999')) || ord.nome(a, b); }
  };
  lst.sort(ord[ordemGC] || ord.nome);
  // resumo do que está na tela (status + setor + busca)
  var sAtivos = 0, sMed = 0, sTp = 0, sTm = 0, sAl = 0;
  lst.forEach(function (g) { var m = M[g.id]; sAtivos += m.ativos; sMed += m.media; sTp += m.tp; sTm += m.tm; sAl += m.alertas; });
  var h = '<div class="gcx-v2" data-gc-list>';   // DS-1 Etapa 2: markup .g-* (mesmos filtros, ordenação, métricas e ações)
  var kpi = function (v, rot, cls) { return '<div class="g-card g-kpi' + (cls ? ' ' + cls : '') + '"><div class="g-kpi__value">' + v + '</div><div class="g-kpi__label">' + rot + '</div></div>'; };
  h += '<div class="g-grid g-grid--4 g-grid--kpis" style="margin-bottom:16px">' + kpi(lst.length, 'GC' + (lst.length === 1 ? '' : 's')) + kpi(sAtivos, 'pessoas ativas') +
    kpi(sTm ? pct(sTp / sTm) : '—', 'presença') + kpi(sAl, 'alertas', sAl ? 'is-alert' : '') + '</div>';
  h += '<div class="g-toolbar" style="align-items:center"><label class="g-search" style="flex:1 1 280px">' + icx('busca') + '<input id="busca-gc" class="g-input" type="search" autocomplete="off" aria-label="Buscar GC" placeholder="Buscar GC, bairro ou líder..." value="' + esc(buscaGC) + '"></label>' +
    (pode('rede') ? '<button type="button" class="g-btn g-btn--primary g-hide-mobile" data-a="aba" data-v="novo">+ Cadastrar novo GC</button>' : '') + '</div>';
  h += '<div class="g-chips" role="group" aria-label="Situação">' + [['Ativo', 'Ativos'], ['Inativo', 'Inativos'], ['todos', 'Todos']].map(function (x) {
    var n = base.filter(function (g) { return gcxStatusOk(g, x[0]); }).length, on = filtroGC === x[0];
    return '<button type="button" data-a="filtroGC" data-v="' + x[0] + '" aria-pressed="' + on + '" class="g-chip' + (on ? ' is-active on' : '') + '">' + x[1] + ' <span class="g-chip__n">' + n + '</span></button>'; }).join('') + '</div>';
  var comGC = setores.filter(function (s) { return todos.some(function (g) { return g.setorId === s.id; }); });
  var semSetor = todos.some(function (g) { return !g.setorId; });
  var foraDoMeu = meus.length && todos.some(function (g) { return meus.indexOf(g.setorId) < 0; });
  if (comGC.length > 1 || foraDoMeu || (comGC.length && semSetor && ehDecisor())) {
    var op = [['', 'Todos os setores']];
    if (foraDoMeu) op.push(['__meu__', meus.length > 1 ? 'Meus setores' : 'Meu setor']);
    comGC.forEach(function (s) { op.push([s.id, s.nome]); });
    if (semSetor && ehDecisor()) op.push(['__sem__', 'Sem setor']);
    h += '<div class="g-chips" role="group" aria-label="Setor">' + icx('setor') + op.map(function (x) {
      var on = filtroSetorGC === x[0];
      return '<button type="button" data-a="filtroSetorGC" data-v="' + esc(x[0]) + '" aria-pressed="' + on + '" class="g-chip' + (on ? ' is-active on' : '') + '">' + esc(x[1]) + '</button>'; }).join('') + '</div>';
  }
  h += '<div class="g-listbar"><span class="g-sm g-muted">' + lst.length + ' de ' + todos.length + '</span><label for="gcx-ordem">Ordenar <select id="gcx-ordem" class="g-select g-select--compact">' +
    opts([['nome', 'Nome'], ['alertas', 'Mais alertas'], ['presenca', 'Menor presença'], ['proximo', 'Próximo encontro']], ordemGC) + '</select></label></div>';
  if (!lst.length) return h + '<div class="g-card"><div class="g-empty"><div class="g-empty__art">' + icx('lider') + '</div><h3 class="g-h3">Nenhum GC encontrado.</h3>' +
    (buscaGC || filtroSetorGC ? '<p class="g-sm">Limpe a busca ou o filtro de setor.</p>' : pode('rede') ? '<p class="g-sm">Use <b>+ Cadastrar novo GC</b> para cadastrar.</p>' : '') + '</div></div></div>';
  h += '<div class="g-cards">';
  lst.forEach(function (g) {
    var m = M[g.id], prox = proximoEncontro(g), pr = m.pres, faixa = faixaTexto(g);
    var tom = pr === null ? '' : pr >= 0.7 ? 'is-good' : pr >= 0.4 ? 'is-mid' : 'is-low';
    var temDia = g.diaSemana !== '' && g.diaSemana != null;
    h += '<div class="g-card" data-gc-card data-a="abrirGC" data-v="' + esc(g.id) + '">' +
      '<div style="display:flex;gap:14px;align-items:center">' + (fotoPropriaGC(g.id) ? '<span class="g-photo" style="background-image:url(\'' + fotoPropriaGC(g.id) + '\')" aria-hidden="true"></span>'
        : '<span class="g-photo g-photo--empty" aria-hidden="true">' + icx('lider') + '</span>') + '<div style="min-width:0"><h3 class="g-h3" style="margin:0">' + esc(g.nome) + '</h3>' +
      '<div style="display:flex;flex-wrap:wrap;gap:6px;margin-top:6px"><span class="g-badge ' + (g.status === 'Inativo' ? 'g-badge--neutral' : g.status === 'Multiplicado' ? 'g-badge--lavender' : 'g-badge--success') + '">' + esc(g.status || 'Ativo') + '</span>' +
      (g.tipoGC ? '<span class="g-badge g-badge--coral">' + esc(g.tipoGC) + (faixa ? ' · ' + faixa : '') + '</span>' : '') + '</div></div></div>' +
      '<div class="g-progress ' + tom + '" title="Presença nos últimos encontros" role="img" aria-label="Presença ' + (pr === null ? 'sem dados' : pct(pr)) + '"><i style="width:' + (pr === null ? 0 : Math.round(pr * 100)) + '%"></i></div>' +
      '<div class="g-card__body g-stack" style="margin-top:0">' +
      '<div class="g-meta-line g2-setor-ln">' + icx('setor') + '<span><b>Setor:</b> ' + (g.setorNome ? esc(g.setorNome) : '<span style="color:var(--g-warning-ink)">sem setor</span>') + '</span></div>' +
      '<div class="g-meta-line">' + icx('lider') + '<span><b>Líder:</b> ' + esc(g.liderNome || 'não definido') + (g.coLider ? ' · ' + esc(g.coLider) : '') + '</span></div>' +
      '<div class="g-meta-line">' + icx('dia') + '<span><b>Encontros:</b> ' + (temDia ? DIAS[+g.diaSemana] + (g.horario ? ', ' + esc(g.horario) : '') + (g.frequencia ? ' · ' + esc(g.frequencia) : '') : 'dia não definido') +
        (prox ? ' <span class="g-badge g-badge--coral">próximo ' + br(prox) + '</span>' : '') + '</span></div>' +
      '<div class="g-meta-line">' + icx('end') + '<span><b>Endereço:</b> ' + esc([g.endereco, g.bairro, g.cidade].filter(Boolean).join(' · ') || 'não informado') + '</span></div></div>' +
      '<div class="g-stats"><div><b>' + m.ativos + '</b><span>ativos</span></div><div><b>' + num1(m.media) + '</b><span>média</span></div>' +
      '<div class="' + tom + '"><b>' + (pr === null ? '—' : pct(pr)) + '</b><span>presença</span></div><div class="' + (m.alertas ? 'is-alert' : '') + '"><b>' + m.alertas + '</b><span>alertas</span></div></div>' +
      '<div class="g-actions"><button type="button" class="g-btn g-btn--primary g-btn--sm" data-a="abrirGC" data-v="' + esc(g.id) + '">Abrir GC</button><button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="editarGC" data-v="' + esc(g.id) + '">Editar</button>' +
        (g.status === 'Inativo' && ehGestor() ? '<button type="button" class="g-btn g-btn--secondary g-btn--sm" data-a="reativarGC" data-v="' + esc(g.id) + '">Reativar</button>' : '') + '</div></div>';   // REATIVAR-1
  });
  h += '</div>';
  if (pode('rede')) h += '<button type="button" class="g-fab g-show-mobile" data-a="aba" data-v="novo" aria-label="Cadastrar novo GC"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg></button>';
  return h + '</div>';
}

/* formulário de GC (novo / editar) */
var gcForm = null, fotoNova = null, iconeGCNovo = null;
function rNovoGC() {
  if (!gcForm || gcForm.id) { gcForm = { cidade: cidadeIgreja(), status: 'Ativo', frequencia: 'Semanal', supervisorId: papel() === 'supervisor' ? eu().id : '' }; fotoNova = null; }
  return formGC(gcForm) + '<div class="g-actions g-actions--form"><button class="g-btn g-btn--primary g-btn--lg" data-a="salvarGC">Salvar GC</button></div>';
}
function opts(lista, sel) { return lista.map(function (o) { var v = o[0], t = o[1]; return '<option value="' + esc(v) + '"' + (String(sel) === String(v) ? ' selected' : '') + '>' + esc(t) + '</option>'; }).join(''); }
/* GC-DISC-2: a pessoa combina com o GC? (mesma regra de gcCompativel; dado em branco não bloqueia) */
function discCombinaGC(gcfg, sexo, idade, jovem) {
  var pub = publicoGC(gcfg), tipo = v39TipoGC(gcfg.tipoGC);
  if (pub && sexo && pub !== sexo) return false;
  if (idade === null) return true;
  if (!naFaixaGC(faixaGC({ tipoGC: tipo, idadeMin: gcfg.idadeMin, idadeMax: gcfg.idadeMax }), idade)) return false;
  if (tipo === 'Jovens e adolescentes') return jovem;
  if (tipo === 'Homens' || tipo === 'Mulheres') return !jovem;
  return true;
}
/* GC-DISC-2: mostra/esconde a lista de discípulos conforme o formulário (tipo, público, idades e líder), sem salvar */
function filtrarDiscGC(g) {
  var itens = document.querySelectorAll('.g-disc-item'); if (!itens.length) return;
  var val = function (id, pad) { var e = $(id); return e ? e.value : pad; };
  var tipo = val('g-tipo', g && g.tipoGC || '');
  var gcfg = { tipoGC: tipo, sexoGC: tipo === 'Jovens e adolescentes' ? val('g-sexogc', g && g.sexoGC || '') : '', idadeMin: val('g-idmin', g && g.idadeMin), idadeMax: val('g-idmax', g && g.idadeMax) };
  var lider = val('g-lider', g && g.liderId || ''), vis = 0;
  for (var k = 0; k < itens.length; k++) {
    var it = itens[k], cb = it.querySelector('.g-disc'), id = it.getAttribute('data-idade');
    var ok = discCombinaGC(gcfg, it.getAttribute('data-sexo') || '', id === '' ? null : +id, it.getAttribute('data-jovem') === '1');
    var ehLider = lider && it.getAttribute('data-uid') === lider;
    var mostra = !ehLider && (ok || cb.checked);
    it.style.display = mostra ? 'flex' : 'none';
    var aviso = it.querySelector('.g-disc-fora'); if (aviso) aviso.style.display = mostra && !ok ? '' : 'none';
    if (mostra) vis++;
  }
  var vz = document.querySelector('.g-disc-vazio'); if (vz) vz.style.display = vis ? 'none' : '';
}
/* GC-DISC-1: nome de quem está no GC mas não aparece na equipe ativa (lista de nomes que veio com o GC) */
function discipuloNomeGC(g, id) {
  var ids = String((g && g.discipulos) || '').split(',').filter(Boolean), nomes = String((g && g.discipulosNomes) || '').split(', ');
  var i = ids.indexOf(id);
  return (i >= 0 && nomes[i]) || 'Participante do GC';
}
function formGC(g, restrito) {
  var eq = (db.equipe || []).slice().sort(function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); });
  var lideres = [['', '— escolher —']].concat(eq.filter(function (u) { return ['lider', 'supervisor', 'pastor', 'master'].indexOf(u.papel) >= 0; })
    .map(function (u) { return [u.id, u.nome + ' (' + (PAPEL_NOME[u.papel] || u.papel) + ')']; }));
  var sups = [['', '— nenhum —']].concat(eq.filter(function (u) { return u.papel === 'supervisor'; }).map(function (u) { return [u.id, u.nome]; }));
  var discSel = String(g.discipulos || '').split(',').filter(Boolean);
  /* GC-DISC-1: participante do GC pode ter qualquer nível (Master, Pastor, Supervisor, Voluntário...). Antes só Discípulo e Líder
     apareciam, e quem tinha outro nível era RETIRADO do GC ao salvar (sem caixa marcada).
     GC-DISC-2: a lista só oferece quem (1) tem acesso ativo, (2) está com o cadastro ativo, (3) não está em OUTRO GC (participante
     ou líder) e (4) combina com o GC (sexo, faixa etária e jovem x adulto, a mesma regra de gcCompativel). Cada pessoa aparece uma
     vez (contas da mesma pessoa viram uma) e o líder escolhido não aparece na lista. Sexo ou nascimento em branco não tira a pessoa
     (aparece com o aviso). Quem JÁ está no GC continua marcado, mesmo fora do perfil (com aviso): só sai se alguém desmarcar.
     O filtro acompanha o formulário (tipo, público, idades e líder) sem salvar. */
  var vistos = {}, candidatos = [];
  eq.forEach(function (u) {
    var chave = u.pessoaId || u.id, marcado = discSel.indexOf(u.id) >= 0;
    if (vistos[chave]) { if (marcado && !vistos[chave].marcado) { vistos[chave].u = u; vistos[chave].marcado = true; } return; }
    vistos[chave] = { u: u, marcado: marcado }; candidatos.push(vistos[chave]);
  });
  candidatos = candidatos.map(function (x) {
    var u = x.u, p = u.pessoaId ? (db.pessoas || []).filter(function (q) { return q.id === u.pessoaId; })[0] : null;
    var outroGC = u.gcId && u.gcId !== g.id ? u.gcId : (p && !p.gcId && p.gcLiderId && p.gcLiderId !== g.id ? p.gcLiderId : '');
    var inativa = !!(p && (p.deleted || travaLgpd(p) || p.status === 'Inativo'));
    return { u: u, p: p, marcado: x.marcado, fora: !x.marcado && (outroGC || inativa), outroGC: outroGC };
  }).filter(function (x) { return !x.fora; });
  discSel.forEach(function (id) {
    if (!candidatos.some(function (x) { return x.u.id === id; })) candidatos.push({ u: { id: id, nome: discipuloNomeGC(g, id), papel: '', semAcesso: true }, p: null, marcado: true });
  });
  var blocoDisc = candidatos.length ? candidatos.map(function (x) {
    var u = x.u, p = x.p, i = p ? idadeDe(p) : null;
    var dados = [p && v39Sexo(p.sexo) ? '' : 'sem sexo', i === null ? 'sem nascimento' : ''].filter(Boolean);
    return '<label class="g-disc-item" data-uid="' + esc(u.id) + '" data-sexo="' + esc(p ? v39Sexo(p.sexo) : '') + '" data-idade="' + (i === null ? '' : i) +
      '" data-jovem="' + (i === null ? '' : (ehJovem(p) ? '1' : '0')) + '" style="display:flex;align-items:center;gap:10px;margin:0;padding:9px 2px;border-bottom:1px solid var(--g-line);font-size:13.5px;color:var(--g-ink);font-weight:600">' +
      '<input type="checkbox" class="g-disc" value="' + esc(u.id) + '" style="width:20px;height:20px;flex:0 0 20px"' + (x.marcado ? ' checked' : '') + '>' +
      '<span style="flex:1">' + esc(u.nome) + '<span style="color:var(--g-muted);font-weight:500;font-size:11.5px"> · ' + esc(u.semAcesso ? 'sem acesso ativo ao app' : (PAPEL_NOME[u.papel] || u.papel || 'sem nível')) +
      (x.outroGC ? ' · também em ' + esc(gcNome(x.outroGC)) : '') + (p && dados.length ? ' · cadastro ' + dados.join(' e ') : '') +
      '</span><span class="g-disc-fora" style="display:none;color:var(--g-warning-ink);font-weight:500;font-size:11.5px"> · fora do perfil do GC</span></span></label>';
  }).join('') + '<div class="g-hint g-disc-vazio" style="padding:8px 0;display:none">Ninguém com acesso ativo e sem GC combina com o perfil deste GC (sexo e idade).</div>'
    : '<div class="g-hint" style="padding:8px 0">Nenhum discípulo aprovado ainda. Eles aparecem aqui depois que o cadastro deles for validado.</div>';
  setTimeout(function () { filtrarDiscGC(g); }, 0);
  var souSup = papel() === 'supervisor';
  var foto = fotoNova ? fotoNova : (g.id && fotos[g.id] ? fotos[g.id].data : '');
  return '<div class="g-steps"><section class="g-card g-step"><h3 class="g-h3 g-step__t">Identificação</h3><div class="g-field-label">Foto do GC</div><div class="fotoprev" data-a="escolherFoto" id="g-fotoprev" style="' + (foto ? 'background-image:url(\'' + foto + '\');border:none;color:transparent' : '') + '">Toque para escolher uma foto</div>' +
    (foto ? '<div style="text-align:right;margin-top:6px"><button type="button" class="g-btn g-btn--ghost g-btn--sm g-btn--danger-text" data-a="removerFoto">Remover foto</button></div>' : '') +
    blocoIconeGC(g) +
    '<label>Nome do GC *</label><input id="g-nome" value="' + esc(g.nome) + '" placeholder="Ex.: GC Jardim Paraíso">' +
    (restrito ? '<div class="g2"><div><label>Status</label><input value="' + esc(g.status || 'Ativo') + '" disabled></div>'
              : '<div class="g2"><div><label>Status</label><select id="g-status">' + opts([['Ativo', 'Ativo'], ['Inativo', 'Inativo'], ['Multiplicado', 'Multiplicado']], g.status || 'Ativo') + '</select></div>') +
    '<div><label>Data de início</label><input id="g-inicio" type="date" value="' + esc(g.inicio) + '"></div></div>' +
    '</section><section class="g-card g-step"><h3 class="g-h3 g-step__t">Endereço e público</h3>' +
    '<label>CEP <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label><input id="g-cep" name="gc-postal-code" autocomplete="postal-code" inputmode="numeric" maxlength="9" placeholder="00000-000" value="' + esc(mascaraCep(g.cep)) + '">' +
    '<div id="g-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
    '<label>Rua e número</label><input id="g-endereco" value="' + esc(g.endereco) + '" placeholder="Rua das Flores, 120">' +
    '<div class="g2"><div>' + campoBairro('g', g.bairro, false, '') + '</div>' +
    '<div><label>Cidade</label><input id="g-cidade" value="' + esc(g.cidade || cidadeIgreja()) + '"></div></div>' +
    '<label>Ponto de referência</label><input id="g-referencia" value="' + esc(g.referencia) + '">' +
    (cfg.token === 'supabase-v39' && g.id ? '<label>Localização no mapa <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label>' +
      '<input id="g-geo" inputmode="text" autocomplete="off" placeholder="Cole o link do Google Maps ou -21.6123, -48.3456" value="' + esc(geoTextoGC(g)) + '">' +
      '<div class="g-hint">' + esc(geoFonteGC(g)) + ' Usada para sugerir o GC mais perto da casa do visitante. No Google Maps: toque e segure no local do GC e copie as coordenadas.</div>' : '') +
    (restrito ? '<label>Tipo de GC</label><input value="' + esc((g.tipoGC || 'não definido') + (faixaTexto(g) ? ' · ' + faixaTexto(g) : '')) + '" disabled>'
              : '<label>Tipo de GC *</label><select id="g-tipo">' + opts([['', '— selecionar —']].concat(TIPOS_GC.map(function (t) { return [t, t]; })), g.tipoGC) + '</select>' +
                '<div id="g-pubwrap" class="' + (g.tipoGC === 'Jovens e adolescentes' ? '' : 'hide') + '"><label>Público do GC de jovens</label><select id="g-sexogc">' +
                opts([['', 'Misto (rapazes e moças)'], ['Feminino', 'Somente moças'], ['Masculino', 'Somente rapazes']], g.sexoGC || '') + '</select></div>' +
                '<div class="g2"><div><label>Idade mínima</label><input id="g-idmin" type="number" min="0" max="120" inputmode="numeric" value="' + esc(g.idadeMin) + '" placeholder="opcional"></div>' +
                '<div><label>Idade máxima</label><input id="g-idmax" type="number" min="0" max="120" inputmode="numeric" value="' + esc(g.idadeMax) + '" placeholder="opcional"></div></div>' +
                '<div class="g-hint">Visitantes são indicados ao GC do mesmo sexo. A faixa etária, quando preenchida, também é considerada. ' +
                'GC de jovens sem faixa usa até ' + IDADE_JOVENS + ' anos.</div>') +
    '</section><section class="g-card g-step"><h3 class="g-h3 g-step__t">Encontros</h3>' +
    '<div class="g2"><div><label>Dia da semana</label><select id="g-dia">' + opts([['', '—']].concat(DIAS.map(function (d, i) { return [String(i), d]; })), g.diaSemana) + '</select></div>' +
    '<div><label>Horário</label><input id="g-horario" type="time" value="' + esc(g.horario) + '"></div></div>' +
    '<label>Frequência</label><select id="g-freq">' + opts([['Semanal', 'Semanal'], ['Quinzenal', 'Quinzenal'], ['Mensal', 'Mensal']], g.frequencia || 'Semanal') + '</select>' +
    '</section><section class="g-card g-step"><h3 class="g-h3 g-step__t">Liderança</h3>' +
    (restrito ? '<div class="g-alert g-alert--info" style="margin-bottom:4px">Líder: <b>' + esc(g.liderNome || '—') + '</b><br>Discípulos: ' + esc(g.discipulosNomes || '—') +
                '<br>Supervisor: ' + esc(g.supervisorNome || '—') + '<br><span style="font-size:11px">Liderança, status e exclusão do GC são definidos pelo supervisor ou pastor.</span></div>'
    : '<label>Líder (acessa o app com este GC)</label><select id="g-lider">' + opts(lideres, g.liderId) + '</select>' +
    '<input type="hidden" id="g-lidernome" value="' + esc(g.liderNome) + '">' +
    '<div class="g-field-label" id="g-disc-rot">Discípulos com acesso ao app</div><div class="g-checklist" role="group" aria-labelledby="g-disc-rot">' + blocoDisc + '</div>' +
    '<div class="g-hint">Ao entrar, líder e discípulos marcados já caem direto neste GC. Qualquer nível pode participar do GC (inclusive Master, Pastor e Supervisor).</div>') +
    '<div class="g2"><div><label>Co-líder / auxiliar</label><input id="g-colider" value="' + esc(g.coLider) + '"></div>' +
    '<div><label>Anfitrião (casa)</label><input id="g-anfitriao" value="' + esc(g.anfitriao) + '"></div></div>' +
    (restrito ? '' : souSup ? '<label>Supervisor</label><input value="' + esc(eu().nome) + ' (você)" disabled><input type="hidden" id="g-sup" value="' + esc(eu().id) + '">'
            : '<label>Supervisor</label><select id="g-sup">' + opts(sups, g.supervisorId) + '</select>') +
    '<label>Telefone de contato</label><input id="g-fone" type="tel" value="' + esc(g.fone) + '">' +
    '<label>Observações</label><textarea id="g-obs" rows="2">' + esc(g.obs) + '</textarea>' +
    '</section></div>';
}
var CAMPOS_LIDER = ['cep', 'nome', 'endereco', 'bairro', 'cidade', 'referencia', 'diaSemana', 'horario', 'frequencia', 'inicio', 'coLider', 'anfitriao', 'fone', 'obs', 'geoLat', 'geoLng'];
/* GEO-GC-1: "Localização no mapa" do GC. Aceita "-21.6123, -48.3456" ou link do Google Maps (@lat,lng / q=lat,lng / !3dlat!4dlng).
   Só vai ao banco quando a pessoa muda o campo; apagar o campo não apaga a posição (o endereço continua valendo). */
function geoTextoGC(g) { return g && g.lat != null && g.lng != null && isFinite(g.lat) && isFinite(g.lng) ? (+g.lat).toFixed(6) + ', ' + (+g.lng).toFixed(6) : ''; }
function geoFonteGC(g) {
  var f = g && g.geoFonte;
  return f === 'manual' ? 'Posição marcada à mão.' : f === 'osm:endereco' ? 'Posição achada pelo endereço.' : f === 'osm:rua' ? 'Posição achada pela rua (aproximada).'
    : f === 'osm:bairro' ? 'Posição achada só pelo bairro (aproximada): marque o local exato.' : f === 'osm:nao_encontrado' ? 'O endereço não foi achado no mapa: marque o local.' : 'Ainda sem posição.';
}
function geoLerCoord(t) {
  t = String(t || '').trim(); if (!t) return null;
  var m = /!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)/.exec(t) || /[@=](-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)/.exec(t) ||
          /^\s*\(?\s*(-?\d+(?:[.,]\d+)?)\s*[,;\s]\s*(-?\d+(?:[.,]\d+)?)\s*\)?\s*$/.exec(t);   // também "-21,6123, -48,3456"
  if (!m) return null;
  var lat = +String(m[1]).replace(',', '.'), lng = +String(m[2]).replace(',', '.');
  if (!isFinite(lat) || !isFinite(lng) || lat < -34 || lat > 6 || lng < -74.5 || lng > -28) return null;   // só território brasileiro
  return [Math.round(lat * 1e7) / 1e7, Math.round(lng * 1e7) / 1e7];
}
function geoFormGC(g) {
  var el = $('g-geo'); if (!el) return;
  var t = el.value.trim(); delete g.geoLat; delete g.geoLng; g._geoErro = false;
  if (!t || t === geoTextoGC(gcForm)) return;
  var c = geoLerCoord(t);
  if (c) { g.geoLat = c[0]; g.geoLng = c[1]; } else g._geoErro = true;
}
function lerFormGC() {
  var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
  var g = {};
  for (var k in gcForm) g[k] = gcForm[k];
  if (gcForm && gcForm._restrito) {
    var mapa = { cep: 'g-cep', nome: 'g-nome', endereco: 'g-endereco', bairro: 'g-bairro', cidade: 'g-cidade', referencia: 'g-referencia', diaSemana: 'g-dia',
                 horario: 'g-horario', frequencia: 'g-freq', inicio: 'g-inicio', coLider: 'g-colider', anfitriao: 'g-anfitriao', fone: 'g-fone', obs: 'g-obs' };
    for (var c in mapa) if ($(mapa[c])) g[c] = v(mapa[c]);
    g.cep = mascaraCep(g.cep);
    geoFormGC(g);
    return g;
  }
  g.cep = mascaraCep(v('g-cep'));
  g.tipoGC = v('g-tipo'); g.idadeMin = v('g-idmin'); g.idadeMax = v('g-idmax'); g.sexoGC = g.tipoGC === 'Jovens e adolescentes' ? v('g-sexogc') : '';
  if (g.idadeMin !== '' && g.idadeMax !== '' && +g.idadeMin > +g.idadeMax) { var tr = g.idadeMin; g.idadeMin = g.idadeMax; g.idadeMax = tr; }
  g.nome = v('g-nome'); g.status = v('g-status'); g.inicio = v('g-inicio'); g.endereco = v('g-endereco'); g.bairro = v('g-bairro');
  g.cidade = v('g-cidade'); g.referencia = v('g-referencia'); g.diaSemana = v('g-dia'); g.horario = v('g-horario'); g.frequencia = v('g-freq');
  g.liderId = v('g-lider'); g.liderNome = v('g-lidernome'); g.coLider = v('g-colider'); g.anfitriao = v('g-anfitriao');
  g.supervisorId = v('g-sup'); g.fone = v('g-fone'); g.obs = v('g-obs');
  var marc = document.querySelectorAll('.g-disc'), ds = [];
  for (var i = 0; i < marc.length; i++) if (marc[i].checked) ds.push(marc[i].value);
  if (marc.length || !g.discipulos) g.discipulos = ds.join(',');
  var sup = (db.equipe || []).filter(function (u) { return u.id === g.supervisorId; })[0]; g.supervisorNome = sup ? sup.nome : '';
  var l = (db.equipe || []).filter(function (u) { return u.id === g.liderId; })[0];
  g.liderNome = l ? l.nome : (g.liderId ? g.liderNome : '');
  geoFormGC(g);
  return g;
}
function salvarGC(fecharModal) {
  var g = lerFormGC();
  if (!g.nome) { toast('Informe o nome do GC.'); return; }
  if (g._geoErro) { toast('Localização no mapa: não reconheci as coordenadas. Cole o link do Google Maps ou algo como -21.6123, -48.3456 (precisa ser no Brasil).'); return; }
  delete g._geoErro;
  var envio = {};
  if (g._restrito) { envio.id = g.id; CAMPOS_LIDER.forEach(function (c) { envio[c] = g[c]; }); }
  else for (var k in g) if (k !== 'temFoto' && k !== 'foto' && k !== 'fotoV' && k !== '_restrito') envio[k] = g[k];
  // GC-ESCALA-1: a referência da agenda vigente vai sempre (também para o líder, que só edita CAMPOS_LIDER);
  // sem ela o banco tentava criar uma segunda agenda em vez de atualizar/encerrar a atual
  ['_agendaId', '_agendaDesde', '_agendaOrig'].forEach(function (c) { if (g[c] != null && g[c] !== '') envio[c] = g[c]; });
  if (fotoNova === '__remover__') envio.foto = '__remover__';
  else if (fotoNova) envio.foto = fotoNova;
  if (iconeGCNovo) envio.icone = iconeGCNovo;
  delete envio.temIcone; delete envio.iconeV;
  if (g.id) delete envio.status; // status usa fluxo próprio; update_growth_group rejeita este campo
  carregando(true, 'Salvando GC...');
  if (g.id) delete envio.status;
  chamar('salvarGC', { gc: envio }, function (i, n) { $('carregando-txt').textContent = 'Enviando foto ' + i + '/' + n + '...'; })
    .then(function (r) {
      var novo = !g.id;
      if (fotoNova && fotoNova !== '__remover__') fotos[r.gc.id] = { v: r.gc.fotoV, data: fotoNova };
      if (fotoNova === '__remover__') delete fotos[r.gc.id];
      if (iconeGCNovo && iconeGCNovo !== '__remover__') fotos[r.gc.id + '#ic'] = { v: r.gc.iconeV, data: iconeGCNovo };
      if (iconeGCNovo === '__remover__') delete fotos[r.gc.id + '#ic'];
      salvarFotos(); iconeGCNovo = null;
      var anterior = g.id ? gcPor(g.id) : null;
      var fotoGC = fotoNova, iconeGC = r.gc && fotos[r.gc.id + '#ic'] ? fotos[r.gc.id + '#ic'].data : null;
      var fimImagens = cfg.token !== 'supabase-v39' || !v39Uuid(r.gc.id) ? Promise.resolve(null) : Promise.resolve()
        .then(function () { if (!fotoGC) return; return v39SalvarImagemGC(r.gc.id, 'foto', fotoGC).then(function (c) { r.gc.temFoto = !!c; r.gc.fotoV = c; r.gc.fotoPath = c; if (c) fotos[r.gc.id] = { v: c, data: fotoGC }; }); })
        .then(function () { if (!envio.icone) return; return v39SalvarImagemGC(r.gc.id, 'icone', envio.icone).then(function (c) { r.gc.temIcone = !!c; r.gc.iconeV = c; r.gc.iconePath = c; if (c && iconeGC) fotos[r.gc.id + '#ic'] = { v: c, data: iconeGC }; }); })
        .then(function () { salvarFotos(); }, function (eF) { toast('Os dados do GC foram salvos, mas a imagem não: ' + ((eF && eF.message) || 'erro desconhecido'), 6000); });
      var fimEquipe = cfg.token !== 'supabase-v39' || g._restrito || !v39Uuid(r.gc.id) ? Promise.resolve(null)
        : v39GravarEquipeGC(g, r.gc.id, anterior).then(function () {
            r.gc.liderId = g.liderId || ''; r.gc.liderNome = g.liderNome || ''; r.gc.supervisorId = g.supervisorId || ''; r.gc.supervisorNome = g.supervisorNome || '';
            r.gc.discipulos = g.discipulos || ''; r.gc.discipulosNomes = g.discipulosNomes || '';
          }, function (eq) {
            var t = String((eq && (eq.message || eq.details)) || '');
            toast('Os dados do GC foram salvos, mas a liderança não: ' + (/GC_PERSON_IN_OTHER_GC/.test(t) ? gcOutroGCTexto(eq)
        : /PERMISSION|permiss/i.test(t) ? 'somente master ou pastor definem o líder.' : /PERSON_NOT_LINKED/.test(t) ? 'o líder escolhido não tem cadastro de pessoa.' : (eq && eq.message) || 'erro desconhecido'), 8000);
          });
      var mudouStatus = !!(g.id && g.status && anterior && g.status !== anterior.status && !g._restrito);
      var fimStatus = !mudouStatus || cfg.token !== 'supabase-v39' ? Promise.resolve(null)
        : v39RpcApp('v39_set_growth_group_status', { p_growth_group_id: g.id, p_status: g.status });
      return Promise.all([fimStatus, fimEquipe, fimImagens]).then(function () {
        if (mudouStatus) r.gc.status = g.status;
        db.gcs = db.gcs.filter(function (x) { return x.id !== r.gc.id; }).concat([r.gc]); salvarDB();
        gcForm = null; fotoNova = null;
        if (fecharModal) fechar();
        if (mudouStatus && filtroGC !== 'todos' && filtroGC !== g.status) filtroGC = 'todos';   // continua vendo o GC alterado
        toast(novo ? 'GC cadastrado ✓' : mudouStatus ? 'GC atualizado e marcado como ' + g.status + ' ✓' : 'GC atualizado ✓');
        if (novo) { cfg.aba = 'gcs'; salvarCfg(); }
        render(); sincronizar(false);
      }, function (eSt) {
        db.gcs = db.gcs.filter(function (x) { return x.id !== r.gc.id; }).concat([r.gc]); salvarDB();
        if (fecharModal) fechar();
        render();
        throw new Error('Os dados do GC foram salvos, mas a situação (' + g.status + ') não foi alterada: ' + ((eSt && eSt.message) || 'erro desconhecido'));
      });
    })
    .catch(function (e) { toast(e.message, 4500); })
    .then(function () { carregando(false); });
}
function editarGC(id) {
  var g = gcPor(id); if (!g || !podeEditarGC(g)) return;
  var restrito = !ehGestor();
  gcForm = {}; for (var k in g) gcForm[k] = g[k]; gcForm._restrito = restrito; fotoNova = null; iconeGCNovo = null;
  abrirModal('<h2 class="g-h2">' + (restrito ? 'Dados do meu GC' : 'Editar GC') + '</h2>' + formGC(gcForm, restrito) +
    '<div class="g-actions g-actions--form">' + (ehAdmin() && !restrito ? '<button class="g-btn g-btn--danger" data-a="excluirGC" data-v="' + esc(id) + '" style="margin-right:auto">Excluir GC</button>' : '') +
    '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button><button class="g-btn g-btn--primary" data-a="salvarGCmodal">Salvar alterações</button></div>');
}
/* REATIVAR-1 (06/12/2026): GC inativo volta a Ativo direto no cartão (mesma RPC do "Status" do Editar GC: master, pastor ou
   supervisor do setor; o banco confere). Não passa pelo salvar do formulário (agenda, equipe e foto ficam como estão). */
function reativarGC(id) {
  var g = gcPor(id); if (!g || g.status !== 'Inativo') return;
  if (!confirm('Reativar o GC "' + g.nome + '"?\n\nEle volta para a lista de GCs ativos, com as pessoas e o histórico que já tinha.')) return;
  if (cfg.token !== 'supabase-v39') { editarGC(id); return; }
  carregando(true, 'Reativando GC...');
  v39RpcApp('v39_set_growth_group_status', { p_growth_group_id: id, p_status: 'Ativo' }).then(function () {
    g.status = 'Ativo'; salvarDB();
    if (filtroGC === 'Inativo') filtroGC = 'todos';
    toast('GC reativado ✓'); render(); sincronizar(false);
  }).catch(function (e) {
    var t = String((e && (e.message || e.details)) || '');
    toast(/PERMISSION|permiss/i.test(t) ? 'Só master, pastor ou o supervisor do setor reativam o GC.' : 'Não foi possível reativar: ' + (t || 'erro desconhecido'), 6000);
  }).then(function () { carregando(false); });
}
function excluirGC(id) {
  /* GC-ENCERRAR-1 (GC_ENCERRAR_1): "Excluir GC" encerra o GC (nada é apagado). O banco antes tentava apagar e sempre recusava
     (todo GC tem agenda), e a caixa nativa de confirmação pode estar bloqueada no app instalado: o motivo é pedido na janela do app. */
  var g = gcPor(id); if (!g) return;
  var n = PEStodos(id).length;
  if (n) return toast('O GC "' + g.nome + '" ainda tem ' + n + ' pessoa(s). Mude essas pessoas de GC antes de excluir.', 6000);
  gPedirTexto({ titulo: 'Excluir o GC "' + g.nome + '"',
    texto: 'O GC sai de todas as telas. Encontros, participantes antigos, Lar de Vida e histórico ficam guardados.\nLideranças e agenda do GC são encerradas.\n\nMotivo da exclusão (mínimo de 10 letras):',
    ok: 'Excluir GC', erro: function (v) { return String(v || '').trim().length < 10 ? 'Informe o motivo (mínimo de 10 letras).' : ''; } }).then(function (motivo) {
    if (motivo == null) return;
    carregando(true, 'Excluindo...');
    var envio = {}; for (var k2 in g) if (k2 !== 'temFoto' && k2 !== 'temIcone') envio[k2] = g[k2];
    envio.deleted = true; envio.motivo = String(motivo).trim();
    chamar('salvarGC', { gc: envio }).then(function () {
      db.gcs = db.gcs.filter(function (x) { return x.id !== id; });
      if (cfg.gcAtual === id) cfg.gcAtual = '';
      salvarDB(); fechar(); toast('GC excluído. O histórico fica guardado.', 4000); render();
    }).catch(function (e) {
      var c = String((e && (e.code || e.message)) || '').split(':')[0];
      toast(({ GC_HAS_ACTIVE_PARTICIPANTS: 'O GC ainda tem participante ativo. Mude essas pessoas de GC antes de excluir.',
               GC_ALREADY_CLOSED: 'Este GC já foi excluído. Atualize a tela.', REASON_REQUIRED: 'Informe o motivo (mínimo de 10 letras).',
               PERMISSION_DENIED: 'Somente o master exclui GC.', GC_NOT_FOUND: 'GC não encontrado. Atualize a tela.' })[c] || (e && e.message) || 'Não foi possível excluir.', 6000);
    }).then(function () { carregando(false); });
  });
}

/* ícone: recorta o centro em quadrado e reduz (PNG; JPEG se ficar grande) */
function processarIcone(file, lado, pronto) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var m = Math.min(img.width, img.height), sx = (img.width - m) / 2, sy = (img.height - m) / 2, url = '', l = lado;
      for (var t = 0; t < 5; t++) {
        var cv = document.createElement('canvas'); cv.width = l; cv.height = l;
        cv.getContext('2d').drawImage(img, sx, sy, m, m, 0, 0, l, l);
        url = cv.toDataURL('image/png');
        if (url.length > 45000) url = cv.toDataURL('image/jpeg', 0.85);
        if (url.length < 45000) break;
        l = Math.round(l * 0.8);
      }
      if (url.length >= 45000) return toast('Não foi possível reduzir esta imagem. Tente outra.');
      pronto(url);
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}
function blocoIconeGC(g) {
  var ic = iconeGCNovo === '__remover__' ? '' : (iconeGCNovo || (g.id && fotos[g.id + '#ic'] ? fotos[g.id + '#ic'].data : ''));
  return '<label>Ícone do GC <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label>' +
    '<div style="display:flex;gap:12px;align-items:center"><div class="fotoprev" data-a="escolherIconeGC" id="g-iconeprev" style="height:72px;width:72px;flex:0 0 72px;border-radius:18px;background-size:cover;font-size:10px;padding:4px;' +
    (ic ? 'background-image:url(\'' + ic + '\');border:none;color:transparent' : '') + '">Escolher</div>' +
    '<div style="font-size:11px;color:var(--g-muted);line-height:1.45">Aparece na barra superior quando alguém está neste GC. Sem ícone, usa a foto do GC ou o ícone da igreja.' +
    '<div id="g-iconerem" class="' + (ic ? '' : 'hide') + '" style="margin-top:6px"><span class="g-badge g-badge--neutral" data-a="removerIconeGC" style="cursor:pointer">remover ícone</span></div></div></div>';
}
function pintarIconeGC(url) {
  var p = $('g-iconeprev'); if (!p) return;
  p.style.backgroundImage = url ? "url('" + url + "')" : ''; p.style.border = url ? 'none' : ''; p.style.color = url ? 'transparent' : '';
  var r = $('g-iconerem'); if (r) r.classList.toggle('hide', !url);
}

/* foto: reduz no aparelho antes de enviar */
function processarFoto(file) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var max = 640, q = 0.72, url = '';
      for (var t = 0; t < 6; t++) {
        var esc2 = Math.min(1, max / Math.max(img.width, img.height));
        var cv = document.createElement('canvas');
        cv.width = Math.round(img.width * esc2); cv.height = Math.round(img.height * esc2);
        cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
        url = cv.toDataURL('image/jpeg', q);
        if (url.length < 45000) break;
        max = Math.round(max * 0.8); q = Math.max(0.5, q - 0.06);
      }
      if (url.length >= 45000) { toast('Não foi possível reduzir esta foto. Tente outra.'); return; }
      fotoNova = url;
      var prev = $('g-fotoprev');
      if (prev) { prev.style.backgroundImage = "url('" + url + "')"; prev.style.border = 'none'; prev.style.color = 'transparent'; }
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}

/* usuários */
var usuariosCache = null, logCache = [], carregandoUsr = false;
function carregarUsuarios(forcar) {
  if (!ehAdmin() || carregandoUsr || (usuariosCache && !forcar)) return;
  carregandoUsr = true;
  chamar('usuarios', {}).then(function (r) {
    usuariosCache = r.usuarios; logCache = r.log || [];
    db.pendentes = usuariosCache.filter(function (u) { return u.status === 'pendente'; }).length; salvarDB();
    if (cfg.aba === 'usuarios') render();
  }).catch(function (e) { toast(e.message, 4000); }).then(function () { carregandoUsr = false; });
}
function papeisPermitidos() {
  var l = ['supervisor', 'lider', 'discipulo', 'secretaria', 'tesouraria', 'voluntario', 'voluntarioLV', 'voluntarioInst', 'profissional'];
  if (papel() === 'master') l = ['master', 'pastor'].concat(l);
  return l.map(function (p) { return [p, PAPEL_NOME[p]]; });
}
function gcsOpts(sel) { return opts([['', '— sem GC —']].concat(GCS().map(function (g) { return [g.id, g.nome]; })), sel); }
function avisoServidor() {
  if (servidorV === null || servidorV >= SERVIDOR_ESPERADO) return '';
  return '<div class="g-alert g-alert--danger"><b>Servidor desatualizado (v' + servidorV + ').</b> Este app precisa do Código.gs v' + SERVIDOR_ESPERADO +
    '. Cole o código novo, rode “Configurar / migrar” e publique uma <b>Nova versão</b> da implantação — sem isso, alterações podem não ser gravadas.</div>';
}
function rUsuarios() {
  if (!ehAdmin()) return '<div class="g-empty">Sem permissão.</div>';
  if (servidorV !== null && servidorV < SERVIDOR_ESPERADO) return avisoServidor();
  if (!usuariosCache) return '<div class="g-card"><div class="g-empty">Carregando usuários...</div></div>';
  var pend = usuariosCache.filter(function (u) { return u.status === 'pendente'; });
  var h = '<h2 class="g-section-title">Aguardando validação (' + pend.length + ')</h2>';
  if (!pend.length) h += '<div class="g-card"><div class="g-empty">Nenhum cadastro pendente. 🙌</div></div>';
  pend.forEach(function (u) {
    var papelSug = u.papelSolicitado === 'pastor' && papel() !== 'master' ? 'lider' : (u.papelSolicitado || 'discipulo');
    h += '<div class="g-card"><div class="row" style="padding-top:0">' + avatarU(u) + '<div class="info"><div class="nm">' + esc(u.nome) + '</div>' +
      '<div class="sb">@' + esc(u.usuario) + (u.fone ? ' · ' + esc(u.fone) : '') + (u.email ? ' · ' + esc(u.email) : '') + '<br>Pediu: <b>' + esc(PAPEL_NOME[u.papelSolicitado] || '—') + '</b> em <b>' + esc(u.gcSolicitado ? gcNome(u.gcSolicitado) : 'nenhum GC') + '</b> · ' + dataHoraLocal(u.criadoEm) + '</div>' +
      (u.obs ? '<div class="sb" style="font-style:italic">"' + esc(u.obs) + '"</div>' : '') + '</div></div>' +
      '<div class="g2"><div><label>Nível de acesso</label><select id="ap-papel-' + u.id + '">' + opts(papeisPermitidos(), papelSug) + '</select></div>' +
      '<div><label>GC</label><select id="ap-gc-' + u.id + '">' + gcsOpts(u.gcSolicitado) + '</select></div></div><div class="gap"></div>' +
      '<div class="acoes"><button class="g-btn g-btn--secondary g-btn--sm" data-a="aprovar" data-v="' + u.id + '">Aprovar</button><button class="g-btn g-btn--danger g-btn--sm" data-a="recusar" data-v="' + u.id + '">Recusar</button></div>' +
      (papel() === 'master' ? '<div class="acoes" style="margin-top:7px"><button class="g-btn g-btn--outline g-btn--sm" data-a="corrigirUsuario" data-v="' + u.id + '">Corrigir dados</button>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-a="excluirUsuario" data-v="' + u.id + '" style="color:var(--vermelho)">Excluir</button></div>' : '') + '</div>';
  });
  var ativos = usuariosCache.filter(function (u) { return u.status !== 'pendente'; });
  var ordem = { master: 0, pastor: 1, supervisor: 2, lider: 3, discipulo: 4, secretaria: 5, tesouraria: 6, profissional: 7, voluntario: 8, voluntarioLV: 8, voluntarioInst: 8 };
  ativos.sort(function (a, b) { return (ordem[a.papel] || 9) - (ordem[b.papel] || 9) || String(a.nome).localeCompare(String(b.nome), 'pt-BR'); });
  h += '<h2 class="g-section-title">Usuários (' + ativos.length + ')</h2><div class="g-card">';
  h += ativos.length ? ativos.map(function (u) {
    var st = u.status === 'ativo' ? '' : '<span class="pill ' + (u.status === 'recusado' ? 'p-cinza' : 'p-vermelho') + '">' + esc(u.status) + '</span>';
    return '<div class="row cl" data-a="editarUsuario" data-v="' + u.id + '">' + avatarU(u) + '<div class="info"><div class="nm">' + esc(u.nome) + '</div>' +
      '<div class="sb">@' + esc(u.usuario) + ' · ' + (u.gcId ? esc(gcNome(u.gcId)) : 'todos os GCs') + (u.ultimoAcesso ? ' · último acesso ' + dataHoraLocal(u.ultimoAcesso) : '') + '</div></div>' +
      (st || '<span class="g-badge g-badge--lavender">' + esc(PAPEL_NOME[u.papel] || '—') + (u.acessos && Object.keys(u.acessos).length ? ' +' : '') + '</span>') + '</div>';
  }).join('') : '<div class="g-empty">Nenhum usuário.</div>';
  h += '</div><div class="g-card" style="font-size:12px;line-height:1.6;color:var(--g-muted)"><b>Níveis de acesso</b><br>' +
    '<b>Master</b> e <b>Pastor</b>: acesso completo, validam cadastros (só o master concede master/pastor).<br>' +
    '<b>Supervisor</b>: painel da rede, cadastro e edição de GCs, acesso a todos os GCs.<br>' +
    '<b>Líder</b>: o próprio GC, completo; libera as visitas do Lar de Vida.<br><b>Discípulo</b>: o próprio GC — chamada e visitas do Lar de Vida.<br>' +
    '<b>Secretaria</b>: cultos e eventos, cadastro de visitantes e recados.<br><b>Tesouraria</b>: valores dos cultos e relatório financeiro.<br>' +
    '<b>Voluntário</b>: só cadastra visitantes no horário do culto liberado. <b>Voluntário Lar de Vida</b>: também visita as casas que o líder liberar. <b>Voluntário Instituto</b>: agenda atendimentos, sem ver os nomes dos pacientes.<br>' +
    '<b>Profissional de saúde</b>: vê apenas a própria agenda, os nomes dos pacientes e o prontuário — nem o master nem o pastor têm acesso a esses dados.<br>' +
    '<span style="color:var(--g-muted)">Toque num usuário para ajustar acessos individuais (o “+” indica ajustes).</span></div>';
  if (logCache.length) {
    h += '<h2 class="g-section-title">Atividade recente</h2><div class="g-card">' + logCache.slice(0, 25).map(function (l) {
      return '<div class="row" style="padding:7px 0"><div class="info"><div class="sb" style="margin:0"><b style="color:var(--g-ink)">@' + esc(l.usuario) + '</b> · ' + esc(l.acao) + (l.detalhe ? ' · ' + esc(l.detalhe) : '') + '</div></div><span style="font-size:10.5px;color:var(--g-muted);white-space:nowrap">' + dataHoraLocal(l.data) + '</span></div>';
    }).join('') + '</div>';
  }
  if (papel() === 'master') h += '<button class="g-btn g-btn--primary" data-a="auditoria">Registro de auditoria</button><div class="gap"></div>';
  h += '<button class="g-btn g-btn--outline" data-a="recarregarUsuarios">Atualizar lista</button>';
  return h;
}
function salvarUsuarioSrv(dados, msg) {
  carregando(true, 'Salvando...');
  return chamar('salvarUsuario', { usuario: dados }).then(function (r) {
    toast(r.aviso ? (msg || 'Salvo ✓') + ' — ' + r.aviso : (msg || 'Salvo ✓'), r.aviso ? 7000 : 2800);
    fechar(); usuariosCache = null; carregarUsuarios(true); sincronizar(false);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function aprovar(id) {
  var p = $('ap-papel-' + id).value, g = $('ap-gc-' + id).value;
  if ((p === 'lider' || p === 'discipulo') && !g) { toast('Escolha o GC para líder ou discípulo.'); return; }
  salvarUsuarioSrv({ id: id, papel: p, gcId: (p === 'lider' || p === 'discipulo') ? g : g, status: 'ativo' }, 'Cadastro aprovado ✓');
}
function recusar(id) { if (confirm('Recusar este cadastro?')) salvarUsuarioSrv({ id: id, status: 'recusado' }, 'Cadastro recusado'); }
function editarUsuario(id) {
  var u = (usuariosCache || []).filter(function (x) { return x.id === id; })[0]; if (!u) return;
  var proprio = u.id === eu().id, bloqueado = u.papel === 'master' && papel() !== 'master';
  var papeis = papeisPermitidos();
  if (!papeis.some(function (x) { return x[0] === u.papel; }) && u.papel) papeis.unshift([u.papel, PAPEL_NOME[u.papel]]);
  abrirModal('<h2 class="g-h2">' + esc(u.nome) + '</h2><div class="g-sm g-muted">@' + esc(u.usuario) + (u.fone ? ' · ' + esc(u.fone) : '') + (u.email ? ' · ' + esc(u.email) : '') + '</div>' +
    (u.aprovadoPor ? '<div style="font-size:11.5px;color:var(--g-muted);margin-top:4px">Aprovado por @' + esc(u.aprovadoPor) + ' em ' + dataHoraLocal(u.aprovadoEm) + '</div>' : '') +
    (bloqueado ? '<div class="g-alert g-alert--warning" style="margin-top:12px">Somente o master pode alterar outro master.</div>' :
    '<label>Nível de acesso</label><select id="eu-papel"' + (proprio ? ' disabled' : '') + '>' + opts(papeis, u.papel) + '</select>' +
    '<label>GC vinculado</label><select id="eu-gc">' + gcsOpts(u.gcId) + '</select>' +
    '<label>Situação</label><select id="eu-status"' + (proprio ? ' disabled' : '') + '>' + opts([['ativo', 'Ativo'], ['bloqueado', 'Bloqueado'], ['recusado', 'Recusado']], u.status) + '</select>' +
    (u.papel === 'master' ? '<div class="g-alert g-alert--warning" style="margin-top:12px">O nível <b>Master</b> tem acesso total a todas as ações, independentemente dos acessos marcados.</div>'
      : blocoAcessos(u, proprio || (u.papel === 'pastor' && papel() !== 'master'))) +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="salvarUsuario" data-v="' + u.id + '">Salvar</button><div class="gap"></div>' +
    '<button class="g-btn g-btn--outline" data-a="redefinirSenha" data-v="' + u.id + '">Redefinir senha</button><div class="gap"></div>' +
    (proprio ? '' : '<button class="g-btn g-btn--outline" data-a="encerrarSessoes" data-v="' + u.id + '">Encerrar sessões (desconectar dos aparelhos)</button><div class="gap"></div>')) +
    '<div style="font-size:11px;color:var(--g-muted);margin:2px 0 10px">' + (u.consentEm ? 'Aceitou a política de privacidade em ' + dataHoraLocal(u.consentEm) : 'Ainda não aceitou a política de privacidade.') + '</div>' +
    (papel() === 'master' ? '<h2 class="g-section-title" style="margin-left:0">Cadastro (somente master)</h2>' +
      '<button class="g-btn g-btn--outline" data-a="corrigirUsuario" data-v="' + u.id + '">Corrigir nome, usuário, telefone ou e-mail</button><div class="gap"></div>' +
      (proprio ? '' : '<button class="g-btn g-btn--danger" data-a="excluirUsuario" data-v="' + u.id + '">Excluir usuário</button><div class="gap"></div>') : '') +
    '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function corrigirUsuario(id) {
  var u = (usuariosCache || []).filter(function (x) { return x.id === id; })[0]; if (!u) return;
  abrirModal('<h2 class="g-h2">Corrigir cadastro</h2><div class="g-sm g-muted">' + esc(PAPEL_NOME[u.papel] || 'Pendente') + ' · ' + esc(u.status) + '</div>' +
    '<label>Nome completo *</label><input id="cu-nome" value="' + esc(u.nome) + '">' +
    '<label>Usuário de acesso *</label><input id="cu-usuario" autocapitalize="none" autocorrect="off" spellcheck="false" value="' + esc(u.usuario) + '">' +
    '<div id="cu-senhawrap" class="hide"><div class="g-alert g-alert--warning" style="margin:10px 0 0">Ao trocar o usuário de acesso é preciso definir uma <b>senha nova</b>. Informe a pessoa.</div>' +
    '<label>Nova senha (mín. 6)</label><input id="cu-senha" type="text" autocomplete="off"></div>' +
    '<div class="g2"><div><label>WhatsApp</label><input id="cu-fone" type="tel" inputmode="numeric" value="' + esc(u.fone) + '"></div>' +
    '<div><label>E-mail</label><input id="cu-email" type="email" autocapitalize="none" value="' + esc(u.email) + '"></div></div>' +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="salvarCorrecao" data-v="' + esc(id) + '" data-orig="' + esc(u.usuario) + '">Salvar correção</button><div class="gap"></div>' +
    '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function salvarCorrecao(id, btn) {
  var orig = btn.getAttribute('data-orig'), login = $('cu-usuario').value.trim().toLowerCase(), d = { id: id, nome: $('cu-nome').value.trim(), usuario: login, fone: $('cu-fone').value.trim(), email: $('cu-email').value.trim() };
  if (!d.nome) return toast('Informe o nome.');
  if (!/^[a-z0-9._-]{3,30}$/.test(login)) return toast('Usuário: 3 a 30 caracteres, sem espaços ou acentos.');
  if (login !== orig) {
    var sn = $('cu-senha').value;
    if (sn.length < 6) { $('cu-senhawrap').classList.remove('hide'); return toast('Defina uma nova senha (mínimo 6 caracteres) para o novo usuário de acesso.', 4500); }
    d.h = hashSenha(login, sn);
  }
  carregando(true, 'Salvando...');
  chamar('corrigirUsuario', { usuario: d }).then(function (r) {
    toast(r.trocouLogin ? 'Cadastro corrigido ✓ — informe o novo usuário e a senha à pessoa' : 'Cadastro corrigido ✓', 4500);
    if (id === eu().id) { cfg.usuario.nome = d.nome; cfg.usuario.usuario = login; salvarCfg(); }
    fechar(); usuariosCache = null; carregarUsuarios(true); sincronizar(false);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function excluirUsuario(id) {
  var u = (usuariosCache || []).filter(function (x) { return x.id === id; })[0]; if (!u) return;
  var gcs = GCS().filter(function (g) { return g.liderId === id || g.supervisorId === id || String(g.discipulos || '').split(',').indexOf(id) >= 0; });
  var casas = PES().filter(function (p) { return p.lvDiscipuloId === id && p.lvStatus === 'acompanhando'; }).length;
  var msg = 'Excluir definitivamente o usuário ' + u.nome + ' (@' + u.usuario + ')?\n\nEle perde o acesso ao app na hora.' +
    (gcs.length ? '\n• Sai da liderança/discípulos de: ' + gcs.map(function (g) { return g.nome; }).join(', ') : '') +
    (casas ? '\n• ' + casas + ' casa(s) do Lar de Vida voltam para o líder liberar de novo.' : '') +
    '\n\nOs cadastros de pessoas, chamadas e histórico continuam guardados. Para só suspender o acesso, use Situação = Bloqueado.';
  if (!confirm(msg)) return;
  carregando(true, 'Excluindo...');
  chamar('excluirUsuario', { id: id }).then(function (r) {
    var e = r.efeitos || {};
    toast('Usuário excluído' + (e.gcs ? ' · ' + e.gcs + ' GC(s) atualizado(s)' : '') + (e.casas ? ' · ' + e.casas + ' casa(s) liberada(s)' : ''), 4500);
    fechar(); usuariosCache = null; carregarUsuarios(true); sincronizar(false);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function salvarUsuario(id) {
  var d = { id: id, gcId: $('eu-gc').value };
  if (!$('eu-papel').disabled) d.papel = $('eu-papel').value;
  if (!$('eu-status').disabled) d.status = $('eu-status').value;
  var ac = lerAcessos(); if (ac) d.acessos = ac;
  salvarUsuarioSrv(d, 'Usuário atualizado ✓');
}
function redefinirSenha(id) {
  var u = (usuariosCache || []).filter(function (x) { return x.id === id; })[0]; if (!u) return;
  gPedirTexto({ texto: 'Nova senha provisória para @' + u.usuario + ' (mínimo 6 caracteres).\nInforme a pessoa e peça para trocar em Conta.', senha: true,   // PROMPT-1
    erro: function (v) { return v.length < 6 ? 'A senha precisa ter pelo menos 6 caracteres.' : ''; } }).then(function (s) {
    if (s === null) return;
    carregando(true, 'Redefinindo...');
    chamar('redefinirSenha', { id: id, h: hashSenha(u.usuario, s) }).then(function () { toast('Senha redefinida ✓'); fechar(); })
      .catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
  });
}

/* conta */
function blocoConta() {
  var u = eu(), v39 = cfg.token === 'supabase-v39';
  /* CONFIG-3: "Meus dados" e o cartão "Perfis e acessos" (app_v39_usuarios_acesso.js) saem junto com a tela. Antes a tela era desenhada sem eles
     e remendada 0,7 s depois, a cada redesenho (sincronização, fotos...): aparecia a tela antiga e depois a nova. */
  var UA = v39 && window.G2_USUARIOS ? window.G2_USUARIOS : null, paHtml = '';
  if (UA && typeof UA.contaPerfisAcessos === 'function') { try { paHtml = UA.contaPerfisAcessos() || ''; } catch (eUA) { paHtml = ''; } }
  return '<div class="g-card"><div class="row" style="padding-top:0"><div class="fp-click" ' + (u.pessoaId ? 'data-a="fotoDireta" data-v="' + esc(u.pessoaId) + '"' : '') + '>' + avatarU(u) + (u.pessoaId ? '<span aria-label="Trocar foto">' + SVG_CAMERA + '</span>' : '') + '</div><div class="info"><div class="nm">' + esc(u.nome) + '</div>' +
    '<div class="sb">@' + esc(u.usuario) + ' · ' + esc(PAPEL_NOME[u.papel] || '') + (u.gcId ? ' · ' + esc(gcNome(u.gcId)) : '') + '</div></div></div>' +
    (UA && typeof UA.meusDados === 'function' ? '<button class="g-btn g-btn--outline" id="g2-btn-meus" data-a="meusDados" style="width:100%">Meus dados</button><div class="gap"></div>' : '') +
    (pode('config') ? '<button class="g-btn g-btn--primary" data-a="aba" data-v="config">Configurações da igreja</button><div class="gap"></div>' : '') +
    (ehAdmin() && !paHtml ? (v39 ? '<button class="g-btn g-btn--outline" data-a="abrirPedidosAcesso">Cadastros aguardando liberação</button><div class="gap"></div>'
      : '<button class="g-btn g-btn--outline" data-a="aba" data-v="usuarios">Usuários e acessos' + (db.pendentes ? ' · <b style="color:var(--vermelho)">' + db.pendentes + ' aguardando</b>' : '') + '</button><div class="gap"></div>') : '') +
    (podeFin() && cfg.modo !== 'ger' ? '<button class="g-btn g-btn--outline" data-a="aba" data-v="financeiro">Consolidado financeiro</button><div class="gap"></div>' : '') +
    (temCultos() && cfg.modo !== 'ger' ? '<button class="g-btn g-btn--outline" data-a="aba" data-v="cultos">Cultos e eventos</button><div class="gap"></div>' : '') +
    (temCursos() && cfg.modo !== 'ger' ? '<button class="g-btn g-btn--outline" data-a="aba" data-v="cursos">Treinamentos/Reuniões</button><div class="gap"></div>' : '') +
    (temInst() && cfg.modo !== 'ger' ? '<button class="g-btn g-btn--outline" data-a="aba" data-v="instituto">Instituto</button><div class="gap"></div>' : '') +
    (pode('consulta') && cfg.modo !== 'ger' ? '<button class="g-btn g-btn--outline" data-a="aba" data-v="membros">Consultar cadastro de pessoas</button><div class="gap"></div>' : '') +
    (!pwaInstalado() ? '<button class="g-btn g-btn--secondary" data-a="pwaInstalar">Instalar o app neste aparelho</button><div class="gap"></div>' : '') +
    '<button class="g-btn g-btn--outline" data-a="verPolitica">Política de privacidade</button></div>' + paHtml +
    '<div class="g-card" style="font-size:12.5px;color:var(--tx2);line-height:1.55;display:flex;gap:10px;align-items:center">' +
      '<span style="flex:0 0 30px;height:30px;border-radius:50%;background:var(--pri);color:var(--g-on-ink);display:inline-flex;align-items:center;justify-content:center;font-weight:800;font-size:11px">' + esc(ini(u.nome || '?')) + '</span>' +
      '<span>Sincronizar, trocar a senha e sair do app ficam no botão com as suas iniciais, no canto superior direito.</span></div>' +
    blocoSobre();
}
/* SOBRE-1: Configurações › Sobre. Sincronização (saiu do cabeçalho), versão do app e dos módulos, últimas atualizações.
   A lista de novidades é atualizada a cada versão publicada (texto para o usuário, sem código). */
var NOVIDADES = [
  ['08/12/2026', 'Configurações: a tela abre direto com Meus dados e Perfis e acessos, sem mostrar antes a versão antiga.'],
  ['07/12/2026', 'Configurações da igreja: endereço e pastor presidente voltam a ser salvos; o que você digita não some mais enquanto o app atualiza; a tela não volta para os dados antigos depois de salvar.'],
  ['06/12/2026', 'GC: o botão Excluir GC volta a funcionar. O GC sai das telas e o histórico fica guardado (só o Master, com motivo).'],
  ['06/12/2026', 'Pessoas: ao excluir uma pessoa que tem usuário do app, o usuário também é excluído (só o Master).'],
  ['06/12/2026', 'Pessoas: quem é atendido pelo Instituto não aparece mais em Inativos; tem o filtro Instituto.'],
  ['06/12/2026', 'GC inativo: botão Reativar no cartão. Usuários: reativar conta suspensa, corrigir usuário ou e-mail, excluir usuário (só o Master); cadastro aguardando: trocar e-mail e reenviar a confirmação.'],
  ['04/12/2026', 'Configurações › Sobre: o Master vê as entradas, saídas e erros do app nos últimos 90 dias.'],
  ['04/12/2026', 'Ministérios, Kids e Escala voltam a abrir sem erro.'],
  ['04/12/2026', 'Lar de Vida: no fim das visitas o líder decide o próximo passo; histórico da casa num lugar só; painel do Lar de Vida.'],
  ['04/12/2026', 'Novo visual do 2Gather (Ink + Coral) em todas as telas, no login e no site.'],
  ['04/12/2026', 'Foto da pessoa: enquadrar no rosto e ver a foto inteira.'],
  ['04/12/2026', 'Lar de Vida: combinar a próxima visita até 7 dias depois da última, casa com foto e WhatsApp para a família.'],
  ['04/12/2026', 'Acessos: vêm do nível, da equipe do ministério e do GC; as telas antigas de perfis saíram.']
];
function sobreLinha(rot, val) {
  return '<div class="g-list__item" style="background:transparent;padding:8px 0;border-bottom:1px solid var(--g-line);border-radius:0"><span class="g-list__body" style="flex:1;min-width:0">' +
    '<span class="g-list__meta" style="display:block">' + rot + '</span><span class="g-list__title" style="display:block;overflow-wrap:anywhere">' + val + '</span></span></div>';
}
function blocoSobre() {
  var np = umPendentes(), d = cfg.ultima ? new Date(cfg.ultima) : null;
  var quando = d && !isNaN(d) ? br(d.toLocaleDateString('sv-SE')) + ' às ' + horaLocal(cfg.ultima) : 'Ainda não sincronizado';
  /* a 1ª tela é desenhada enquanto os módulos ainda carregam: versão, módulos e pacote entram depois que a página termina */
  var preencher = function () {
    var bv = $('sobre-build'), ml = $('sobre-mods'), mc = $('sobre-mods-n'); if (!bv) return;
    bv.textContent = '2Gather v39 · ' + (window.G2_BUILD || '—');
    var mods = Array.prototype.slice.call(document.querySelectorAll('script[src*="?v="]')).map(function (sc) {
      var m = String(sc.getAttribute('src')).match(/([^/]+)\.js\?v=(.+)$/); return m ? m[1].replace(/^app_v39_/, '') + ' · ' + m[2] : '';
    }).filter(Boolean);
    if (ml) ml.innerHTML = mods.map(esc).join('<br>'); if (mc) mc.textContent = mods.length;
    var el = $('sobre-cache'); if (!el) return;
    if (!window.caches) { el.textContent = '—'; return; }
    caches.keys().then(function (k) { var v = k.filter(function (x) { return /^2gather/.test(x); }); if ($('sobre-cache')) $('sobre-cache').textContent = v.join(', ') || '—'; }).catch(function () {});
  };
  if (document.readyState === 'complete') setTimeout(preencher, 0); else window.addEventListener('load', function () { setTimeout(preencher, 0); }, { once: true });
  return '<h2 class="g-section-title" id="sobre">Sobre</h2><div class="g-card">' +
    '<h3 class="g-h3" style="margin:0 0 4px">Sincronização</h3>' +
    sobreLinha('Última sincronização', esc(quando)) +
    sobreLinha('Alterações deste aparelho', np ? '<span style="color:var(--g-danger)">' + np + (np === 1 ? ' aguardando envio' : ' aguardando envio') + '</span>' : 'Tudo enviado') +
    '<button class="g-btn g-btn--outline" data-a="sincronizar" style="margin-top:12px">Sincronizar agora</button>' +
    '<h3 class="g-h3" style="margin:20px 0 4px">Sistema</h3>' +
    sobreLinha('Igreja', esc(igrNome())) +
    sobreLinha('Versão do app', '<span id="sobre-build">2Gather v39 · ' + esc(window.G2_BUILD || '…') + '</span>') +
    sobreLinha('Pacote no aparelho', '<span id="sobre-cache">…</span>') +
    sobreLinha('Como está aberto', pwaInstalado() ? 'App instalado' : 'Navegador') +
    '<details style="margin-top:10px"><summary class="g-sm" style="cursor:pointer;font-weight:600">Versões dos módulos (<span id="sobre-mods-n">…</span>)</summary><div class="g-sm g-muted" id="sobre-mods" style="line-height:1.7;margin-top:6px"></div></details>' +
    '<h3 class="g-h3" style="margin:20px 0 4px">Últimas atualizações</h3>' +
    '<div class="g-sm" style="line-height:1.5">' + NOVIDADES.map(function (n) {
      return '<div style="padding:8px 0;border-bottom:1px solid var(--g-line)"><span class="g-muted">' + esc(n[0]) + '</span><br>' + esc(n[1]) + '</div>';
    }).join('') + '</div>' + blocoLog() + '</div>';
}
/* LOG_1: Configurações › Sobre › Acessos e erros. Só o Master (o banco confere: app.v39_app_events_listar). */
var LOG_TIPOS = { login: ['Entrou', 'success'], logout: ['Saiu', 'neutral'], login_falhou: ['Falha ao entrar', 'warning'], erro: ['Erro no app', 'danger'] };
var logFiltro = { dias: '7', tipo: '' }, logHtml = '';   // logHtml: último resultado, redesenhado se a tela renderizar de novo
function blocoLog() {
  if (cfg.token !== 'supabase-v39' || papel() !== 'master') return '';
  var op = function (v, t, sel) { return '<option value="' + v + '"' + (v === sel ? ' selected' : '') + '>' + t + '</option>'; };
  return '<h3 class="g-h3" style="margin:20px 0 4px" id="sobre-log-t">Acessos e erros</h3>' +
    '<div class="g-sm g-muted" style="line-height:1.5">Entradas, saídas e erros do app nesta igreja. Fica guardado por 90 dias; só o Master vê.</div>' +
    '<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:flex-end;margin-top:10px">' +
      '<label class="g-sm" style="flex:1 1 140px">Período<select id="log-dias" class="g-select">' + op('1', 'Hoje e ontem', logFiltro.dias) + op('7', '7 dias', logFiltro.dias) + op('30', '30 dias', logFiltro.dias) + op('90', '90 dias', logFiltro.dias) + '</select></label>' +
      '<label class="g-sm" style="flex:1 1 140px">Tipo<select id="log-tipo" class="g-select">' + op('', 'Todos', logFiltro.tipo) + op('login', 'Entradas', logFiltro.tipo) + op('logout', 'Saídas', logFiltro.tipo) + op('login_falhou', 'Falhas ao entrar', logFiltro.tipo) + op('erro', 'Erros no app', logFiltro.tipo) + '</select></label>' +
      '<button class="g-btn g-btn--outline" data-a="logCarregar" style="flex:0 0 auto;width:auto">Ver registros</button>' +
    '</div><div id="sobre-log" aria-live="polite" style="margin-top:10px">' + logHtml + '</div>';
}
function logCarregar() {
  var box = $('sobre-log'); if (!box) return;
  logFiltro.dias = ($('log-dias') || {}).value || '7'; logFiltro.tipo = ($('log-tipo') || {}).value || '';
  box.innerHTML = '<div class="g-sm g-muted">Carregando...</div>';
  v39RpcApp('v39_app_events_listar', { p_church_id: eu().igrejaId, p_dias: +logFiltro.dias, p_tipo: logFiltro.tipo || null, p_limite: 300 }).then(function (r) {
      var it = (r && r.itens) || [], rs = (r && r.resumo) || {};
    var chips = Object.keys(LOG_TIPOS).filter(function (k) { return rs[k]; }).map(function (k) {
      return '<span class="g-badge g-badge--' + LOG_TIPOS[k][1] + '">' + esc(LOG_TIPOS[k][0]) + ': ' + rs[k] + '</span>';
    }).join(' ');
    var lin = it.map(function (x) {
      var t = LOG_TIPOS[x.tipo] || [x.tipo, 'neutral'], d = new Date(x.em);
      var quando = isNaN(d) ? '' : br(d.toLocaleDateString('sv-SE')) + ' ' + horaLocal(x.em);
      return '<div style="padding:8px 0;border-bottom:1px solid var(--g-line)">' +
        '<div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap"><span class="g-badge g-badge--' + t[1] + '">' + esc(t[0]) + '</span>' +
        '<b class="g-sm">' + esc(x.usuario || '(sem usuário)') + '</b><span class="g-sm g-muted" style="margin-left:auto">' + esc(quando) + '</span></div>' +
        (x.detalhe ? '<div class="g-sm" style="margin-top:4px;overflow-wrap:anywhere">' + esc(x.detalhe) + '</div>' : '') +
        '<div class="g-sm g-muted" style="margin-top:2px;overflow-wrap:anywhere">' + esc([x.aparelho, x.versao].filter(Boolean).join(' · ')) + '</div></div>';
    }).join('');
    logHtml = (chips ? '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:6px">' + chips + '</div>' : '') +
      (lin || '<div class="g-empty">Nenhum registro no período.</div>') +
      (it.length >= 300 ? '<div class="g-sm g-muted" style="margin-top:6px">Mostrando os 300 mais recentes.</div>' : '');
    if ($('sobre-log')) $('sobre-log').innerHTML = logHtml;
  }).catch(function (e) {
    if ($('sobre-log')) $('sobre-log').innerHTML = '<div class="g-alert g-alert--warning">' + esc((e && e.message) || 'Não foi possível carregar os registros.') + '</div>';
  });
}
function rConta() { return blocoConta(); }
function trocarSenha() {
  abrirModal('<h2 class="g-h2">Trocar senha</h2><label>Senha atual</label><input id="ts-a" type="password"><label>Nova senha</label><input id="ts-n" type="password">' +
    '<label>Confirmar nova senha</label><input id="ts-c" type="password"><div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="confirmarSenha">Salvar nova senha</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
/** SENHA-1: na v39 a troca de senha vai pela Edge "auth" (acao trocarSenha), com a sessão do usuário.
    A Edge confere a senha atual (exceto senha temporária) e grava no Supabase Auth; senha em texto só no corpo HTTPS, nunca em log. */
function v39TrocarSenha(atual, nova) {
  var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
  var V = window.G2_V39 || {};
  if (!base || !anon) return Promise.reject(new Error('Configuração do Supabase indisponível.'));
  if (!V.client || !V.client.auth) return Promise.reject(new Error('Sessão expirada. Entre novamente.'));
  return V.client.auth.getSession().then(function (r) {
    var tk = r && r.data && r.data.session && r.data.session.access_token;
    if (!tk) throw new Error('Sessão expirada. Entre novamente.');
    return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', 'apikey': anon, 'Authorization': 'Bearer ' + tk },
      body: JSON.stringify({ acao: 'trocarSenha', atual: String(atual || ''), nova: String(nova || '') }) });
  }).then(function (res) {
    return res.text().then(function (t) {
      var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (_) {}
      if (!res.ok || j.ok === false) throw new Error(j.erro || j.message || j.mensagem || 'Não foi possível trocar a senha agora.');
      return j;
    });
  });
}
function confirmarSenha() {
  var a = $('ts-a').value, n = $('ts-n').value, c = $('ts-c').value, us = eu().usuario;
  if (n.length < 6) return toast('A nova senha precisa ter pelo menos 6 caracteres.');
  if (n !== c) return toast('As senhas não conferem.');
  carregando(true, 'Salvando...');
  var tr = cfg.token === 'supabase-v39' ? v39TrocarSenha(a, n) : chamar('trocarSenha', { atual: hashSenha(us, a), nova: hashSenha(us, n) });
  tr.then(function () { fechar(); toast('Senha alterada ✓'); })
    .catch(function (e) { toast(e.message, 4000); }).then(function () { carregando(false); });
}
function servidor() {
  abrirModal('<h2 class="g-h2">Servidor de dados</h2><div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin-top:4px">URL do App da Web do Apps Script (termina em /exec). Só altere se a liderança pedir.</div>' +
    '<label>URL</label><textarea id="sv-url" rows="3" style="font-size:12px">' + esc(cfg.url) + '</textarea><div style="height:14px"></div>' +
    '<button class="g-btn g-btn--primary" data-a="salvarServidor">Salvar e testar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="padraoServidor">Voltar ao padrão</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function salvarServidor(url) {
  url = (url || $('sv-url').value).trim();
  if (!/\/exec(\?.*)?$/.test(url)) return toast('A URL precisa terminar em /exec.');
  var ant = cfg.url; cfg.url = url;
  carregando(true, 'Testando...');
  chamarBruto({ acao: 'ping' }).then(function (r) {
    if (!r || !r.ok) throw new Error('Resposta inesperada');
    salvarCfg(); fechar(); toast('Servidor OK (v' + r.versao + ')');
  }).catch(function (e) { cfg.url = ant; toast('Não conectou: ' + e.message, 4500); }).then(function () { carregando(false); });
}

/* ═══════════════════ VISÃO DO GC ═══════════════════ */
function gcA() { return cfg.gcAtual; }
function rPainel() {
  var id = gcA(), m = metricas(id), g = gcPor(id), h = '';
  if (!g) return '<div class="g-empty">GC não encontrado.</div>';
  var lidera = pode('gcEvento') || pode('lvLiberar');
  // GC_PERM_1: o participante do GC vê o mesmo painel do líder (o início dele continua o do discípulo: escalas e casas do Lar de Vida)
  if (!lidera && !podeGC(id, 'encontros')) return inicioDiscipulo(g) + blocoCursosHoje();     // sem vínculo com o GC: início enxuto
  h += (lidera ? inicioLider(g) : inicioDiscipulo(g)) + blocoCursosHoje();
  h += '<h2 class="g-section-title">Indicadores do GC</h2>';
  if (pode('lvLiberar')) h += blocoOrganograma();
  if (podeGC(id, 'dadosGC')) h += '<button class="g-btn g-btn--outline" data-a="editarGC" data-v="' + esc(id) + '" style="margin-bottom:12px">Editar dados do GC</button>';
  // GC-ACESSOS-2: acessos dos participantes saíram do painel do GC; ficam em Configurações › Usuários › ficha › "No GC".
  var prox = proximoEncontro(g);
  if (prox) h += '<div class="g-card" style="display:flex;align-items:center;gap:12px;padding:12px 14px"><div style="width:6px;align-self:stretch;background:var(--dourado);border-radius:4px"></div><div style="flex:1"><div style="font-size:11px;color:var(--g-muted);font-weight:700">PRÓXIMO ENCONTRO</div><div style="font-weight:800">' +
    DIAS[parseData(prox).getDay()] + ', ' + br(prox) + (g.horario ? ' às ' + esc(g.horario) : '') + '</div>' + (g.endereco ? '<div style="font-size:11.5px;color:var(--g-muted)">' + esc(g.endereco) + '</div>' : '') + '</div></div>';
  h += '<div class="kpis">' + kpi(m.ativos, 'Pessoas ativas', 'dk') + kpi(num1(m.media), 'Média de presentes') +
    kpi(m.pres === null ? '—' : pct(m.pres), '% de presença') + kpi(m.vcom ? pct(m.vret / m.vcom) : '—', 'Retorno do visitante') +
    kpi(m.novos, 'Novos no mês') + kpi(m.alertas, 'Com 2+ faltas', 'al') + '</div>';
  h += graficoGCEncontros(id);
  h += blocoLVResumo([id], true);
  h += blocoMapa([id], 'Onde estão os frequentadores');
  if (podeGC(id, 'valores') || pode('relFin')) h += blocoFinanceiro([id], 'Dízimos e ofertas');
  var pes = PES(id), t = pes.length || 1;
  h += '<h2 class="g-section-title">Jornada do Membro</h2><div class="g-card">' + ETAPAS.map(function (e) { return barra(e, pes.filter(function (p) { return p.jornada === e; }).length, t); }).join('') + '</div>';
  var encs = encOrd(id);
  var cs = [['Em dia', 'emdia', 'var(--verde)'], ['Atenção — 1 falta', 'atencao', 'var(--amarelo)'], ['Contatar — 2+ faltas', 'contatar', 'var(--vermelho)'], ['Visitantes em visita', 'visita', 'var(--azul)'], ['Inativos', 'inativo', 'var(--g-muted)']];
  h += '<h2 class="g-section-title">Situação do cuidado</h2><div class="g-card">' + cs.map(function (c) {
    return barra('<i class="dot" style="background:' + c[2] + '"></i>' + c[0], pes.filter(function (p) { return statusDe(p, encs).s === c[1]; }).length, t, c[2]); }).join('') + '</div>';
  var cl = (function () { var m = {}; pes.forEach(function (p) { if (p.canal) m[p.canal] = (m[p.canal] || 0) + 1; }); return Object.keys(m).map(function (k) { return [k, m[k]]; }); })().sort(function (a, b) { return b[1] - a[1]; });
  h += '<h2 class="g-section-title">Como conheceram / receberam o convite</h2><div class="g-card">' + (cl.length ? cl.map(function (x) { return barra(x[0], x[1], t); }).join('') : '<div class="g-empty">Cadastre pessoas para ver os canais.</div>') + '</div>';
  return h;
}

var filtroP = 'todos', buscaP = '';
function rPessoas() {
  var id = gcA(), encs = encOrd(id), todos = PES(id);
  var ativos = function (p) { return p.status === 'Ativo' || p.status === 'Em visita'; };
  var cont = { todos: todos.length, Membro: todos.filter(function (p) { return p.tipo === 'Membro' && ativos(p); }).length,
    Visitante: todos.filter(function (p) { return p.tipo === 'Visitante' && ativos(p); }).length,
    inativos: todos.filter(function (p) { return !ativos(p) && p.status !== 'Instituto'; }).length };   // PESSOAS-INST-1
  var q = normalizar(buscaP);
  var l = todos.filter(function (p) { return !q || normalizar(p.nome + ' ' + (p.apelido || '') + ' ' + (p.bairro || '')).indexOf(q) >= 0 || (soDigitos(buscaP).length >= 4 && soDigitos(p.fone).indexOf(soDigitos(buscaP)) >= 0); });
  if (filtroP === 'inativos') l = l.filter(function (p) { return !ativos(p) && p.status !== 'Instituto'; });
  else if (filtroP !== 'todos') l = l.filter(function (p) { return p.tipo === filtroP && ativos(p); });
  l.sort(function (a, b) { return a.nome.localeCompare(b.nome, 'pt-BR'); });
  var h = '<div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg>' +
    '<input id="busca-p" placeholder="Buscar nome, telefone ou bairro" value="' + esc(buscaP) + '" autocomplete="off"></div>';
  h += '<div class="chips">' + [['todos', 'Todos'], ['Membro', 'Membros'], ['Visitante', 'Visitantes'], ['inativos', 'Inativos']].map(function (x) {
    return '<button data-a="filtroP" data-v="' + x[0] + '" class="' + (filtroP === x[0] ? 'on' : '') + '">' + x[1] + ' <span>' + cont[x[0]] + '</span></button>'; }).join('') + '</div>';
  if (!l.length) return h + '<div class="g-card"><div class="g-empty">Nenhuma pessoa encontrada.</div></div>' + fabPessoa();
  var grupos = {}, ordem = [];
  l.forEach(function (p) { var k = normalizar(p.nome).charAt(0).toUpperCase() || '#'; if (!grupos[k]) { grupos[k] = []; ordem.push(k); } grupos[k].push(p); });
  h += '<div class="lista-pes">' + ordem.map(function (k) {
    return '<div class="grp"><div class="letra">' + k + '</div><div class="g-card lp">' + grupos[k].map(function (p) {
      var st = statusDe(p, encs), s2 = statsDe(p, encs);
      var pill = { emdia: ['p-verde', 'em dia'], atencao: ['p-amarelo', '1 falta'], contatar: ['p-vermelho', st.faltas + ' faltas'], inativo: ['p-cinza', String(p.status).toLowerCase()],
                   visita: ['p-dour', 'visitante ' + visitasDe(p) + '/' + VISITAS_PARA_ATIVO] }[st.s] || ['p-cinza', ''];
      var sub = [s2.mar ? pct(s2.pct) + ' presença' : 'sem chamada', separarBairroCidade(p.bairro, p.cidade).bairro, p.lvStatus === 'acompanhando' ? 'Lar de Vida ' + lvVis(p).length + '/' + LV_SEMANAS : ''].filter(Boolean).join(' · ');
      return '<div class="row cl" data-a="fichaPessoa" data-v="' + esc(p.id) + '">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) +
        (p.apelido ? ' <span class="apel">“' + esc(p.apelido) + '”</span>' : '') + '</div><div class="sb">' + esc(sub) + '</div></div>' +
        '<span class="pill ' + pill[0] + '">' + pill[1] + '</span></div>';
    }).join('') + '</div></div>';
  }).join('') + '</div>';
  return h + '<div class="meta">' + l.length + ' pessoa(s) · o cadastro do GC não dá acesso ao app</div>' + fabPessoa();
}
function fabPessoa() { return editaPessoas() ? '<button class="fab" data-a="novaPessoa" title="Cadastrar pessoa"><svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg></button>' : ''; }
function corAvatar(nome) { return 'background:var(--g-lavender);color:var(--g-ink)'; }   // DS-1: avatar com iniciais = lavanda + Ink (DESIGN.md §3)
var editP = null;
var ctxPessoa = {};
function abrirPessoa(id, ctx) {
  var p = id ? db.pessoas.filter(function (x) { return x.id === id; })[0] : null;
  editP = id || null; ctx = ctx || {}; ctxPessoa = ctx;
  var ro = p ? !podeAlterarPessoa(p) : !editaPessoas(), dis = ro ? ' disabled' : '';
  // GC_PERM_1: situação de quem é do GC só muda com "Mudar a situação das pessoas" (liderança do GC ou quem ela liberou), secretaria, pastor ou master
  var semSit = !ro && !!p && !!p.gcId && !ehDecisor() && papel() !== 'secretaria' && !podeGC(p.gcId, 'situacao'), disS = semSit ? ' disabled' : dis;
  var g = function (k, d) { return esc(p ? (p[k] || '') : (d || '')); };
  var end = separarBairroCidade(p ? p.bairro : '', p ? p.cidade : '');
  fotoNovaP = null; fpAlvo = { pid: id || '', direto: false };
  abrirModal('<h2 class="g-h2">' + (p ? (ro ? esc(p.nome) : 'Editar pessoa') : (ctx.addChamada ? 'Visitante — 1ª visita' : 'Nova pessoa')) + '</h2>' +
    (p && p.origem ? '<span class="g-badge g-badge--coral">' + esc(p.origem) + (p.gcOrigemNome ? ' · ' + esc(p.gcOrigemNome) : '') + '</span>' : '') + (p && p.soGC ? ' <span class="g-badge g-badge--warning">vai só no GC</span>' : '') + (p ? lvResumoPill(p) + pillIgreja(p) : '') +   // GC-VIS-1 (p && travaLgpd(p) ? avisoTravaLgpd(p) : p && ro && editaPessoas() ? avisoSoLeitura(p) : '') +
    (ro ? '' : campoFotoPessoa(id || '')) +
    '<label>Nome completo *</label><input id="f-nome" value="' + g('nome') + '"' + dis + '>' +
    '<label>Como gostaria de ser chamado(a) / apelido</label><input id="f-apelido" value="' + g('apelido') + '" placeholder="Ex.: Juninho, Dona Cida"' + dis + '>' +
    '<div class="g2"><div><label>Tipo</label><select id="f-tipo"' + dis + '>' + opts([['Membro', 'Membro'], ['Visitante', 'Visitante'], ['Criança/Adolescente', 'Criança/Adolescente'], ['Instituto', 'Instituto']], p ? p.tipo : 'Visitante') + '</select></div>' +
    '<div><label>Status</label><select id="f-status"' + disS + (semSit ? ' title="Só a liderança do GC muda a situação"' : '') + '>' + opts([['Em visita', 'Em visita'], ['Ativo', 'Ativo'], ['Inativo', 'Inativo'], ['Mudou de GC', 'Mudou de GC'], ['Afastado', 'Afastado'], ['Instituto', 'Instituto']], p ? p.status : (ctx.tipo === 'Membro' ? 'Ativo' : 'Em visita')) + '</select></div></div>' +
    '<div class="g2"><div><label>WhatsApp</label><input id="f-fone" type="tel" inputmode="numeric" value="' + g('fone') + '"' + dis + '></div>' +
    '<div><label>Nascimento</label><input id="f-nasc" type="date" value="' + g('nasc') + '"' + dis + '></div></div>' +
    campoSexo('f', p, dis, false) +
    '<div class="g2"><div><label>CEP <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label><input id="f-cep" inputmode="numeric" maxlength="9" placeholder="00000-000" value="' + esc(mascaraCep(p ? p.cep : '')) + '"' + dis + '></div>' +
    '<div><label>1ª participação</label><input id="f-prim" type="date" value="' + g('prim', ctx.prim || hoje()) + '"' + dis + '></div></div>' +
    '<div id="f-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
    camposEndereco('f', p, dis) +
    '<div class="g2"><div>' + campoBairro('f', end.bairro, false, dis) + '</div>' +
    '<div><label>Cidade</label><input id="f-cidade" value="' + esc(end.cidade || (p ? '' : cidadePadrao(ctx.gcId))) + '" placeholder="Ex.: Matão/SP"' + dis + '></div></div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">Bairro e cidade definem a posição no mapa de calor.</div>' +
    (p && p.status === 'Em visita' ? '<div style="font-size:11.5px;color:var(--g-warning-ink);margin-top:6px">' + visitasDe(p) + ' de ' + VISITAS_PARA_ATIVO + ' visitas — passa para Ativo automaticamente na ' + VISITAS_PARA_ATIVO + 'ª presença.</div>' : '') +
    campoJornadaCad('f', p ? (p.jornada || (p.status === 'Instituto' ? 'Instituto' : '')) : JV(), p ? p.jornadaObs : '', disS, true, p ? !!p.soGC : ctx.tipo !== 'Membro') +   // GC-VIS-1: visitante novo do GC já vem marcado (desmarca com um toque)
    campoCanal('f', p, dis) +
    camposIgrejaVisita('f', p, dis) +
    '<div class="g2"><div><label>Convidado por</label><input id="f-conv" value="' + g('conv') + '"' + dis + '></div>' +
    '<div><label>Discipulador</label><input id="f-disc" value="' + g('disc') + '"' + dis + '></div></div>' +
    (ehGestor() ? '<label>GC</label><select id="f-gc">' + opts(GCS().map(function (x) { return [x.id, x.nome]; }), p ? p.gcId : gcA()) + '</select>' : '') +
    (p && cfg.token === 'supabase-v39' && pode('usuarios') ? '<div id="f-nivel-box"' + (ro ? ' data-ro="1"' : '') + '></div>' : '') +   // PESSOAS-NIVEL-1
    camposConsent('f', p, dis) +
    (auxiliosInstituto(p) ? '<div class="g-alert g-alert--warning" style="margin:12px 0 0;font-size:12.5px;line-height:1.5;background:var(--pri-s);border-left-color:var(--pri);color:var(--pri)"><b>' + esc(auxiliosInstituto(p)) + '</b><br><span style="font-size:11px">Atualizado automaticamente pelas entregas, atendimentos e cursos do Instituto.</span></div>' : '') +
    '<label>Observações</label><textarea id="f-obs" rows="2"' + dis + '>' + g('obs') + '</textarea><div style="height:16px"></div>' +
    (ro ? '' : '<button class="g-btn g-btn--primary" data-a="salvarPessoa">Salvar</button><div class="gap"></div>') +
    (p && !ro ? '<button class="g-btn g-btn--danger" data-a="excluirPessoa">Excluir pessoa</button><div class="gap"></div>' : '') +
    '<button class="g-btn g-btn--outline" data-a="fechar">' + (ro ? 'Fechar' : 'Cancelar') + '</button>');
  if ($('f-nivel-box')) { if (contasPessoas) pintarNivelPessoa(id); else carregarContasPessoas(); }   // PESSOAS-NIVEL-1
}
function salvarPessoa(forcar) {
  var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
  if (!v('f-nome')) return toast('Informe o nome.');
  var ant = editP ? db.pessoas.filter(function (x) { return x.id === editP; })[0] : null;
  if (ant && travaLgpd(ant)) return toast(msgTravaLgpd(travaLgpd(ant)), 5500);                // QA63R-04: não grava nem enfileira
  if (ant && !podeAlterarPessoa(ant)) return toast('Somente secretaria, pastor ou master alteram este cadastro.', 4500);
  var errC = validarConsent('f', !ant); if (errC) return toast(errC, 4500);
  if (trocarNivelAntes(ant, function () { salvarPessoa(forcar); })) return;   // PESSOAS-NIVEL-1: nível primeiro (direto no banco, com motivo)
  var o = {};
  if (ant) for (var kk in ant) o[kk] = ant[kk];      // preserva campos que o formulário não mostra (Lar de Vida, origem...)
  var novoO = { id: editP || ('p' + Date.now() + Math.floor(Math.random() * 1000)), nome: v('f-nome'), tipo: v('f-tipo'), status: v('f-status'),
    fone: v('f-fone'), nasc: v('f-nasc'), bairro: v('f-bairro'), cidade: v('f-cidade'), cep: mascaraCep(v('f-cep')),
      endereco: v('f-endereco'), numero: v('f-numero'), complemento: v('f-complemento'), sexo: v('f-sexo'), prim: v('f-prim'), jornada: v('f-jornada'), canal: v('f-canal'), canalOutro: v('f-canal') === 'Outros' ? v('f-canaloutro') : '',
    conv: v('f-conv'), disc: v('f-disc'), obs: v('f-obs'), apelido: v('f-apelido'), gcId: $('f-gc') ? v('f-gc') : (ant ? ant.gcId : gcA()),
    soGC: !!($('f-sogc') && $('f-sogc').checked), jornadaObs: v('f-jornadaobs'),   // GC-VIS-1
    updatedAt: agora(), deleted: false, _pend: true,
    frequentaIgreja: v('f-freqig'), igrejaQual: v('f-freqig') === 'Sim' ? v('f-igreja') : '', aceitaVisita: v('f-aceita') };
  for (var kn in novoO) o[kn] = novoO[kn];
  aplicarConsent(o, v('f-consent'), v('f-resp'));
  // GC-VIS-1: cadastro feito no GC guarda a origem e o GC (o banco grava o GC e não manda para a fila do supervisor)
  if (!ant) { o.criadoPor = eu().id; o.origem = o.tipo === 'Visitante' ? 'visita GC' : (o.tipo === 'Membro' && o.gcId ? 'membro GC' : ''); }
  if (!o.origem && o.tipo === 'Visitante') o.origem = 'visita GC';
  if (!ant && !o.gcId && (o.tipo === 'Visitante' || o.tipo === 'Membro') && ctxPessoa && ctxPessoa.addChamada) return toast('Escolha o GC antes de salvar.', 4000);
  /* GC-VIS-3 (12/12/2026, pedido do Diogo: evangelismo do GC): visitante novo do GC sem horário para quem faz a chamada do GC
     (líder, co-líder ou discípulo liberado). O banco confere (GC_VIS_3: só o próprio GC, só quem faz a chamada). */
  if (!ant && o.tipo === 'Visitante' && o.gcId && !pode('gcEvento') && !diaEncontroHoje(o.gcId) && !podeGC(o.gcId, 'chamada'))
    return toast('Visitante novo do GC: só quem faz a chamada do GC cadastra fora do dia do encontro. Fale com o líder.', 4500);
  if (!ant && forcar !== true) { var oc = o; return checarAntesGC(o, function () { gravarPessoaGC(oc, null); }); }
  if (forcar === true && gcPendente) { o = gcPendente.o; gcPendente = null; }
  gravarPessoaGC(o, ant);
}
function gravarPessoaGC(o, ant) {
  lvAjustarPendencia(o); aplicarFotoNova(o.id);
  db.pessoas = db.pessoas.filter(function (x) { return x.id !== o.id; }).concat([o]);
  if (!ant && ctxPessoa.addChamada) { incluirNaChamada(o.id, true); toast(nomeChamado(o) + ' cadastrado(a) e marcado(a) presente na chamada ✓'); }
  ctxPessoa = {};
  salvarDB(); fechar(); render(); sincAuto();
  if (ant && ant.gcId !== o.gcId) toast(pri(o.nome) + ' transferido(a) para ' + gcNome(o.gcId));
}
function excluirPessoa() {
  var pEx = editP ? pessoaPor(editP) : null;
  if (pEx && travaLgpd(pEx)) return toast(msgTravaLgpd(travaLgpd(pEx)), 5500);                // QA63R-04
  if (pEx && !podeAlterarPessoa(pEx)) return toast('Somente secretaria, pastor ou master podem excluir este cadastro.', 4500);
  /* USU-PESSOA-1 (USU_GESTAO_2): pessoa com usuário do app -> o usuário também é excluído (revogado; o histórico fica).
     Só o master; vai direto ao banco (não entra na fila) para a recusa aparecer na hora. Sem saber se tem usuário (lista de
     contas ainda não lida), também vai direto: o banco confere. */
  var conta = pEx ? contaDaPessoa(pEx) : null, v39 = cfg.token === 'supabase-v39' && pEx && /^[0-9a-f-]{36}$/i.test(String(pEx.id || ''));
  if (conta && papel() !== 'master') return toast('Esta pessoa tem o usuário ' + conta.usuario + ' no app. Só o master exclui o cadastro (o usuário sai junto).', 6000);
  if (!confirm(conta ? 'Esta pessoa tem o usuário ' + conta.usuario + ' no app.\n\nAo excluir o cadastro, o usuário também é excluído: perde o acesso e sai dos aparelhos. O histórico fica guardado.\n\nExcluir esta pessoa e o usuário?' : 'Excluir esta pessoa?')) return;
  if (v39 && (conta || contasPessoas === null)) {
    var idEx = pEx.id;
    carregando(true, 'Excluindo...');
    v39RpcApp('v39_save_person', { p_church_id: cfg.usuario && cfg.usuario.igrejaId, p_person: { id: idEx, deleted: true } }).then(function () {
      db.pessoas = db.pessoas.filter(function (p) { return p.id !== idEx; });
      if (contasPessoas) delete contasPessoas[idEx];
      salvarDB(); fechar(); render(); toast(conta ? 'Pessoa e usuário excluídos' : 'Pessoa excluída', 3500);
    }).catch(function (e) {
      var c = String((e && (e.message || e.code)) || '');
      toast(({ PERSON_HAS_USER: 'Esta pessoa tem usuário do app. Só o master exclui o cadastro (o usuário sai junto).',
               SELF_ACTION_FORBIDDEN: 'Você não pode excluir o próprio cadastro.',
               LAST_MASTER_PROTECTED: 'Esta pessoa é o único master da igreja: dê o nível master a outra pessoa antes.',
               PERSON_EDIT_DENIED: 'Somente secretaria, pastor ou master podem excluir este cadastro.' })[c] || c || 'Não foi possível excluir.', 6000);
    }).then(function () { carregando(false); });
    return;
  }
  db.pessoas = db.pessoas.map(function (p) { if (p.id === editP) { p.deleted = true; p.updatedAt = agora(); p._pend = true; } return p; });
  salvarDB(); fechar(); render(); sincAuto();
}

/** Quem aparece na chamada de uma data:
 *  ativos + visitantes cuja 1ª visita é nesta data + incluídos manualmente + quem já tem marcação,
 *  menos quem foi removido desta chamada. */
function listaChamada(id, d, e) {
  var l = lista(e), ids = {}, out = [];
  PES(id).forEach(function (p) {
    var entra = p.status === 'Ativo' || (p.status === 'Em visita' && p.prim === d) ||
      l.add.indexOf(p.id) >= 0 || (e && e.presencas[p.id]);
    if (entra && l.rem.indexOf(p.id) < 0 && !ids[p.id]) { ids[p.id] = 1; out.push(p); }
  });
  return out.sort(function (a, b) { return a.nome.localeCompare(b.nome, 'pt-BR'); });
}
function promoverVisitantes(gcId) {
  var promovidos = [];
  PES(gcId).forEach(function (p) {
    if (p.status !== 'Em visita' || visitasDe(p) < VISITAS_PARA_ATIVO) return;
    p.status = 'Ativo';
    if (!p.jornada || p.jornada === JV()) p.jornada = JP();
    p.updatedAt = agora(); p._pend = true;
    promovidos.push(nomeChamado(p));
  });
  if (promovidos.length) toast(promovidos.join(', ') + ' completou ' + VISITAS_PARA_ATIVO + ' visitas e agora está Ativo ✓', 4500);
  return promovidos;
}
function dataChamada() {
  if (cfg.dataChamada && cfg.dataChamadaGC === gcA()) return cfg.dataChamada;
  var hj = hoje(), l = encOrd(gcA());
  if (achaEnc(gcA(), hj)) return hj;
  var prox = l.filter(function (e) { return e.data > hj; })[0], ult = l.filter(function (e) { return e.data < hj; }).slice(-1)[0];
  return prox ? prox.data : ult ? ult.data : hj;
}
function rChamada() {
  var id = gcA(), d = dataChamada(), e = achaEnc(id, d);
  var topo = blocoMinhasEscalas() + listaEncontros(id, d);
  if (!e) {
    return topo + '<div class="g-card"><h3 class="g-h3" style="margin:0">' + (d === hoje() ? 'Nenhum encontro criado para hoje' : 'Nenhum encontro em ' + brCompleto(d)) + '</h3>' +   // DS-1 Etapa 2
      '<p class="g-card__body">A chamada fica vinculada ao encontro criado pelo líder do GC e abre só no dia e no horário do encontro.</p>' +
      (podeGC(id, 'abrir') ? '<div class="g-actions"><button type="button" class="g-btn g-btn--primary" data-a="encEditar" data-v="' + esc(d) + '">Criar encontro em ' + br(d) + '</button></div>' : '') +
      '<input type="hidden" id="ch-data" value="' + d + '"></div>';
  }
  topo += cartaoEncontro(e);
  if (e.id) {   // TRAVA-1
    carregarTravas('gc', [e.id]);
    var bt = blocoTrava('gc', e.id, e.data > hoje());
    if (bt) topo += '<div class="g-card" style="padding:12px 16px">' + bt + '</div>';
    if (travado('gc', e.id)) return topo + '<div class="trv-ro">' + corpoChamada(id, d, e) + '</div>';
  }
  if (!podeChamada(e)) {
    return topo + '<div class="g-card is-closed"><h3 class="g-h3" style="margin:0">Chamada fechada</h3><div class="g-card__body">' +
      (e.data > hoje() ? 'Este encontro ainda não aconteceu. A chamada abre ' + textoJanelaGC(e) + '.'
        : e.data === hoje() ? 'A chamada abre ' + textoJanelaGC(e) + '.' : 'O horário da chamada deste encontro já terminou. Só o líder pode lançar presenças de encontros passados.') +
      '</div><input type="hidden" id="ch-data" value="' + d + '"></div>';
  }
  return topo + corpoChamada(id, d, e);
}
var filtroCh = 'todos';
function atualizarProgCh() {
  var id = gcA(), d = ($('ch-data') && $('ch-data').value) || dataChamada(), e = achaEnc(id, d), l = listaChamada(id, d, e);
  var marc = l.filter(function (p) { return e && e.presencas[p.id]; }).length, pres = l.filter(function (p) { return e && e.presencas[p.id] === 'P'; }).length;
  if ($('ch-marc')) $('ch-marc').textContent = marc + ' de ' + l.length + ' marcados';
  if ($('ch-pres')) $('ch-pres').textContent = pres + ' presente(s)';
  if ($('ch-bar')) $('ch-bar').style.width = (l.length ? Math.round(marc / l.length * 100) : 0) + '%';
}
function chTodosP() {
  var e = encontroAtual(true); if (!e) return;
  var l = listaChamada(gcA(), e.data, e), n = 0;
  l.forEach(function (p) { if (!e.presencas[p.id]) { e.presencas[p.id] = 'P'; n++; } });
  e.updatedAt = agora(); e._pend = true; salvarDB(); promoverVisitantes(gcA()); render();
  toast(n + ' pessoa(s) marcada(s) como presente — confira e salve a chamada.', 3500);
}
function corpoChamada(id, d, e) {
  var dr = chDraft && chDraft.gc === id && chDraft.data === d ? chDraft : null;
  var tema = dr ? dr.tema : (e ? e.tema : ''), preg = dr ? dr.preg : (e ? e.anfitriao : '');
  var diz = dr ? dr.diz : campoMoeda(e && e.dizimo), ofe = dr ? dr.ofe : campoMoeda(e && e.oferta);
  var rec = dr ? dr.rec : (e ? e.recados || '' : '');
  var edE = podeEditarEnc(e), roE = edE ? '' : ' disabled', verV = podeGC(id, 'valores');   // GC_PERM_1
  var l = listaChamada(id, d, e);
  var tot = l.length, marc = l.filter(function (p) { return e && e.presencas[p.id]; }).length, pres = l.filter(function (p) { return e && e.presencas[p.id] === 'P'; }).length;
  var visit = l.filter(function (p) { return p.status === 'Em visita' || p.tipo === 'Visitante'; }).length;
  var lf = filtroCh === 'membros' ? l.filter(function (p) { return !(p.status === 'Em visita' || p.tipo === 'Visitante'); })
    : filtroCh === 'visitantes' ? l.filter(function (p) { return p.status === 'Em visita' || p.tipo === 'Visitante'; })
    : filtroCh === 'sem' ? l.filter(function (p) { return !(e && e.presencas[p.id]); }) : l;
  var prog = '<div class="g-card" style="margin-bottom:16px"><div class="g-split"><span id="ch-marc">' + marc + ' de ' + tot + ' marcados</span><span id="ch-pres" style="color:var(--g-success-ink)">' + pres + ' presente(s)</span></div>' +
    '<div class="g-progress g-progress--lg" role="img" aria-label="Chamada marcada"><i id="ch-bar" style="width:' + (tot ? Math.round(marc / tot * 100) : 0) + '%"></i></div>' +
    (podeGC(id, 'chamada') && tot && marc < tot ? '<button type="button" class="g-btn g-btn--outline g-btn--sm g-btn--wrap" data-a="chTodosP" style="margin-top:12px;width:100%">Marcar todos sem registro como presentes</button>' : '') + '</div>' +
    '<div class="g-chips" role="group" aria-label="Filtro da chamada">' + [['todos', 'Todos', tot], ['membros', 'Membros', tot - visit], ['visitantes', 'Visitantes', visit], ['sem', 'Sem marcar', tot - marc]].map(function (x) {
      var on = filtroCh === x[0];
      return '<button type="button" data-a="filtroCh" data-v="' + x[0] + '" aria-pressed="' + on + '" class="g-chip' + (on ? ' is-active on' : '') + '">' + x[1] + ' <span class="g-chip__n">' + x[2] + '</span></button>'; }).join('') + '</div>';
  /* GC-CHAMADA-2: tema, pregador, dízimos, ofertas e recados ficam só em "Editar encontro e escala" (mesma permissão).
     Quem não edita o encontro continua vendo tema, pregador e recados aqui, só leitura. */
  var dadosEnc = '<input type="hidden" id="ch-data" value="' + d + '">' +
    (!edE && (tema || preg || rec)
      ? '<h2 class="g-section-title">Dados do encontro · ' + br(d) + '</h2><div class="g-card g-card__body" style="margin-top:0">' +
        (tema ? '<div><b>Tema:</b> ' + esc(tema) + '</div>' : '') + (preg ? '<div><b>Pregador:</b> ' + esc(preg) + '</div>' : '') +
        (rec ? '<div style="white-space:pre-line;margin-top:4px"><b>Recados:</b> ' + esc(rec) + '</div>' : '') + '</div>'
      : '');
  var h = '<h2 class="g-section-title">Presença</h2>' + prog + '<div class="g-card" style="padding-top:6px;padding-bottom:16px">';
  var corpoLista = lf.length ? lf.map(function (p) {
    var m = (e && e.presencas[p.id]) || '';
    var etiqueta = p.status === 'Em visita' ? '<span class="g-badge g-badge--coral">' + (p.prim === d ? '1ª visita' : 'visita ' + Math.min(visitasDe(p) + (m === 'P' ? 0 : 1), VISITAS_PARA_ATIVO) + '/' + VISITAS_PARA_ATIVO) + '</span>'
      : (p.tipo === 'Visitante' ? '<span class="g-badge g-badge--coral">visitante</span>' : '');
    var nome = p.apelido ? p.apelido + ' · ' + p.nome : p.nome, NM = { P: 'presente', F: 'falta', J: 'falta justificada' };
    return '<div class="g-attend">' + avatarP(p) + '<div class="g-attend__name"><b>' + esc(nome) + '</b>' + etiqueta + '</div>' +
      '<div class="g-seg" role="group" aria-label="Presença de ' + esc(nome) + '">' + ['P', 'F', 'J'].map(function (x) { return '<button type="button" class="' + x.toLowerCase() + (m === x ? ' on' : '') + '" aria-label="' + NM[x] + '" data-a="marcar" data-v="' + esc(p.id) + '" data-m="' + x + '">' + x + '</button>'; }).join('') +
      '<button type="button" class="rm" data-a="remChamada" data-v="' + esc(p.id) + '" title="Tirar da chamada deste dia" aria-label="Tirar ' + esc(nome) + ' da chamada deste dia">×</button></div></div>';
  }).join('') : '<div class="g-empty" style="padding:24px 8px">' + (l.length ? 'Ninguém neste filtro.' : 'Ninguém na lista deste encontro.') + '</div>';
  h += '<div class="g-attend-list">' + corpoLista + '</div><button type="button" class="g-btn g-btn--outline" data-a="addChamada" style="margin-top:12px;width:100%">+ Adicionar visitante ou pessoa</button></div>';
  h += '<div class="g-actions"><button type="button" class="g-btn g-btn--primary g-btn--lg" data-a="salvarChamada" style="width:100%">Salvar chamada</button></div>' + dadosEnc;
  h += '<p class="g-help" style="margin-top:16px">P = presente · F = falta · J = justificada · × tira da lista do dia<br>Visitante entra sozinho só na 1ª visita. Nas próximas, use “Adicionar pessoa”.<br>Com ' + VISITAS_PARA_ATIVO + ' presenças o visitante passa para Ativo.</p>';
  return h;
}
function encontroAtual(criar) {
  var id = gcA(), d = $('ch-data') ? $('ch-data').value || hoje() : dataChamada(), e = achaEnc(id, d);
  if (!e && criar && podeGC(id, 'abrir')) { e = { data: d, gcId: id, tema: '', anfitriao: '', presencas: {}, lista: { add: [], rem: [] }, deleted: false }; db.encontros.push(e); }
  return e;
}
function marcar(pid, m, btn) {
  var e = encontroAtual(true);
  if (!e) return toast('Só o líder abre encontro novo.');
  if (m === 'J' && e.presencas[pid] !== 'J') {   // GC-PERM-1B: o banco exige o motivo da falta justificada
    var pj = (db.pessoas || []).filter(function (x) { return x.id === pid; })[0];
    return gPedirTexto({ texto: 'Motivo da falta justificada' + (pj ? ' de ' + nomeChamado(pj) : '') + ':', valor: (e.justif && e.justif[pid]) || '',   // PROMPT-1
      erro: function (v) { return v.trim() ? '' : 'Informe o motivo para marcar J (justificada).'; } }).then(function (mj) {
      if (mj === null) return;
      var e2 = encontroAtual(true) || e;   // a sincronização pode ter trocado o objeto enquanto a janela estava aberta
      e2.justif = e2.justif || {}; e2.justif[pid] = mj.trim();
      marcarAplicar(e2, pid, m, btn);
    });
  }
  marcarAplicar(e, pid, m, btn);
}
function marcarAplicar(e, pid, m, btn) {   // PROMPT-1: resto do marcar(), depois do motivo da J
  if (e.presencas[pid] === m) delete e.presencas[pid]; else e.presencas[pid] = m;
  e.updatedAt = agora(); e._pend = true;
  if (btn && btn.isConnected && btn.parentElement) {
    var bs = btn.parentElement.querySelectorAll('button');
    for (var i = 0; i < bs.length; i++) bs[i].classList.toggle('on', bs[i].getAttribute('data-m') === e.presencas[pid]);
    salvarDB(); atualizarProgCh();
  } else { salvarDB(); render(); }   // PROMPT-1: a lista foi redesenhada enquanto a janela do motivo estava aberta
  if (m === 'P' && promoverVisitantes(gcA()).length) { salvarDB(); render(); }
}
function remChamada(pid) {
  var e = encontroAtual(true), l = lista(e);
  l.add = l.add.filter(function (x) { return x !== pid; });
  if (l.rem.indexOf(pid) < 0) l.rem.push(pid);
  delete e.presencas[pid];
  e.lista = l; e.updatedAt = agora(); e._pend = true;
  var p = db.pessoas.filter(function (x) { return x.id === pid; })[0];
  salvarDB(); render(); toast((p ? nomeChamado(p) : 'Pessoa') + ' saiu da chamada deste dia');
}
function incluirNaChamada(pid, marcarP) {
  var e = encontroAtual(true), l = lista(e);
  l.rem = l.rem.filter(function (x) { return x !== pid; });
  if (l.add.indexOf(pid) < 0) l.add.push(pid);
  if (marcarP) e.presencas[pid] = 'P';
  e.lista = l; e.updatedAt = agora(); e._pend = true;
  salvarDB();
}
var buscaAdd = '';
function abrirAddChamada() {
  buscaAdd = '';
  abrirModal('<h2 class="g-h2" style="margin:0 0 4px">Adicionar à chamada</h2><div class="g-sm g-muted" style="margin-bottom:16px">Encontro de ' + br(($('ch-data') && $('ch-data').value) || dataChamada()) + '</div>' +
    '<button type="button" class="g-btn g-btn--primary" data-a="novoVisitanteChamada" style="width:100%">+ Cadastrar visitante novo (1ª visita)</button>' +
    '<label class="g-search" style="margin:12px 0 8px"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg><input id="busca-add" class="g-input" aria-label="Buscar pessoa" placeholder="Buscar pessoa já cadastrada..."></label>' +
    '<div id="lista-add" class="g-list"></div><button type="button" class="g-btn g-btn--outline" data-a="fechar" style="width:100%;margin-top:16px">Fechar</button>');
  pintarAdd();
}
function pintarAdd() {
  var el = $('lista-add'); if (!el) return;
  var id = gcA(), d = ($('ch-data') && $('ch-data').value) || dataChamada(), e = achaEnc(id, d);
  var dentro = {}; listaChamada(id, d, e).forEach(function (p) { dentro[p.id] = 1; });
  var cand = PES(id).filter(function (p) { return !dentro[p.id] && (p.nome + ' ' + (p.apelido || '')).toLowerCase().indexOf(buscaAdd) >= 0; })
    .sort(function (a, b) { var va = a.status === 'Em visita' ? 0 : 1, vb = b.status === 'Em visita' ? 0 : 1; return va - vb || a.nome.localeCompare(b.nome, 'pt-BR'); });
  el.innerHTML = cand.length ? cand.map(function (p) {
    var sub = p.status === 'Em visita' ? 'Visitante · ' + visitasDe(p) + ' de ' + VISITAS_PARA_ATIVO + ' visitas' : esc(p.tipo) + ' · ' + esc(p.status);
    return '<button type="button" class="g-list__item" data-a="incluirChamada" data-v="' + esc(p.id) + '">' + avatarP(p) + '<span class="g-list__body"><span class="g-list__title" style="display:block">' + esc(p.nome) +
      (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</span><span class="g-list__meta">' + sub + '</span></span><span class="g-badge g-badge--success">+ incluir</span></button>';
  }).join('') : '<div class="g-empty" style="padding:24px 8px">Todos já estão na chamada deste dia.</div>';
}
function v39Uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(String(x || '')); }
var v39SemListaPessoas = false;   // SYNC-V39-27: true depois que o banco recusa v39_list_people por perfil (vale até recarregar a página)
/* LOG_1: registro de entradas, saídas e erros (app.v39_app_events_registrar). Nunca trava a tela nem mostra erro:
   o banco limpa e-mail/CPF/token do texto, limita 60 por hora por usuário e guarda 90 dias. Erro repetido vai uma vez por sessão. */
var g2LogVistos = {}, g2LogN = 0;
function g2Aparelho() {
  var ua = navigator.userAgent || '';
  var so = /iPhone|iPad|iPod/.test(ua) ? 'iOS' : /Android/.test(ua) ? 'Android' : /Windows/.test(ua) ? 'Windows' : /Mac OS/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : 'Outro';
  var nav = /Edg\//.test(ua) ? 'Edge' : /CriOS|Chrome\//.test(ua) ? 'Chrome' : /FxiOS|Firefox\//.test(ua) ? 'Firefox' : /Safari\//.test(ua) ? 'Safari' : 'Navegador';
  var inst = false; try { inst = pwaInstalado(); } catch (e) {}
  return so + ' · ' + nav + (inst ? ' · app instalado' : '');
}
function g2LogEvento(tipo, detalhe) {
  try {
    var ig = cfg.usuario && cfg.usuario.igrejaId;
    if (cfg.token !== 'supabase-v39' || !ig) return Promise.resolve(false);
    if (tipo === 'erro') {
      var k = String(detalhe || '').slice(0, 200);
      if (g2LogVistos[k] || g2LogN >= 20) return Promise.resolve(false);
      g2LogVistos[k] = 1; g2LogN++;
    }
    var p = v39RpcApp('v39_app_events_registrar', {
      p_church_id: ig, p_kind: tipo, p_detail: detalhe ? String(detalhe).slice(0, 500) : null,
      p_build: String(window.G2_BUILD || '').slice(0, 60) || null, p_device: g2Aparelho()
    }).catch(function () { return false; });
    return Promise.race([p, new Promise(function (ok) { setTimeout(function () { ok(false); }, 2500); })]);
  } catch (e) { return Promise.resolve(false); }
}
window.g2LogEvento = g2LogEvento;
function v39RpcApp(nome, args) {
  var V = window.G2_V39 || {};
  var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
  return pronto.then(function () {
    if (!V.client) throw new Error('Cliente Supabase indisponível.');
    return V.client.schema('app').rpc(nome, args || {});
  }).then(function (r) { if (r.error) throw r.error; return r.data; });
}
function v39StatusPresenca(x) { return x === 'P' ? 'present' : x === 'F' ? 'absent' : x === 'J' ? 'justified' : 'not_recorded'; }
function v39TipoParticipante(p) {
  var t = String((p && (p.status || p.tipo)) || '').toLowerCase();
  return t === 'em visita' || t === 'visitante' ? 'visitor' : t === 'convidado' ? 'guest' : 'member';
}
function v39EncontroLegado(detalhe) {
  var m = detalhe && (detalhe.meeting || detalhe) || {}, roll = detalhe && detalhe.roll_call || [], pres = {}, add = [];
  var justif = {};
  roll.forEach(function (x) {
    pres[x.person_id] = x.attendance_status === 'present' ? 'P' : x.attendance_status === 'absent' ? 'F' : x.attendance_status === 'justified' ? 'J' : '';
    if (x.justification) justif[x.person_id] = x.justification;   // GC-PERM-1B
    if (x.was_added_during_roll_call) add.push(x.person_id);
  });
  return { id:m.id, meetingId:m.id, gcId:m.growth_group_id, data:m.meeting_date || '', horario:String(m.starts_at || '').slice(0, 5), fim:String(m.ends_at || '').slice(0, 5), tema:m.theme || '', recados:m.announcements || '', obs:m.notes || '', status:m.status || 'planned', deleted:m.status === 'cancelled', presencas:pres, justif:justif, lista:{add:add,rem:[]}, _supabase:true, _pend:false };
}
/* GC_ESCALA_1B: a escala lida do banco vale; se o banco não tem escala para o encontro (ou a leitura falhou),
   mantém a que está no aparelho. Chave = ID da conta do usuário (mesma de equipeDoGC e de "Sua escala").
   O pregador NÃO passa por aqui: continua no resumo do encontro (v39_save_gc_meeting_summary / host_name). */
function v39JuntarEscala(e, mapa) {
  var x = mapa && mapa[e.id], srv = x && x.escala && typeof x.escala === 'object' ? x.escala : null;
  if (srv && Object.keys(srv).length) { e.escala = srv; return; }
  var loc = (db.encontros || []).filter(function (o) { return o && (o.id === e.id || o.meetingId === e.id); })[0];
  if (loc && loc.escala) e.escala = loc.escala;
}
function v39CarregarEncontrosGC(gcs) {
  if (cfg.token !== 'supabase-v39') return Promise.resolve(null);
  var grupos = (gcs || db.gcs || []).filter(function (g) { return g && v39Uuid(g.id) && !g.deleted; });
  return Promise.all(grupos.map(function (g) {
    // GC_ESCALA_1B: a escala vem de app.v39_gc_escalas; se a leitura falhar, mantém a que está no aparelho
    var pEsc = v39RpcApp('v39_gc_escalas', { p_growth_group_id: g.id }).then(function (l) {
      var mapa = {}; (Array.isArray(l) ? l : []).forEach(function (x) { mapa[x.meetingId] = x; }); return mapa;
    }).catch(function (err) { console.warn('[2Gather][GC] escala nao carregada', g.id, err); return null; });
    return v39RpcApp('list_gc_meetings', { p_growth_group_id:g.id, p_date_from:null, p_date_to:null }).then(function (rows) {
      rows = v39Lista(rows);
      return Promise.all([pEsc].concat(rows.map(function (m) { return v39RpcApp('get_gc_meeting', {p_meeting_id:m.id}).then(v39EncontroLegado).catch(function () { return null; }); })));
    }).then(function (r) {
      var mapa = r[0], encs = r.slice(1);
      encs.forEach(function (e) { if (e) v39JuntarEscala(e, mapa); });
      return encs;
    }).catch(function (err) { console.warn('[2Gather][GC] encontros nao carregados', g.id, err); return null; });
  })).then(function (listas) {
    if (listas.some(function (l) { return l === null; })) return null;   // leitura parcial: mantém os encontros locais
    return [].concat.apply([], listas).filter(Boolean);
  }).catch(function () { return null; });
}
function v39Lista(x) {
  if (Array.isArray(x)) return x;
  if (x && typeof x === 'object') { var k = ['items','meetings','rows','data','encontros']; for (var i = 0; i < k.length; i++) if (Array.isArray(x[k[i]])) return x[k[i]]; }
  return [];
}
function v39PessoaPorId(pid) { return (db.pessoas || []).filter(function (p) { return p.id === pid; })[0] || {}; }
/* Persiste UM encontro do GC (encontro + chamada) e devolve o registro relido do Supabase.
   Se houver pessoa ainda sem UUID (criada só no aparelho), o encontro continua pendente. */
/* Procura no Supabase o encontro do mesmo GC e data (evita GC_MEETING_CONFLICT ao reenviar). */
async function v39EncontroExistente(gcId, e) {
  try {
    var rows = await v39RpcApp('list_gc_meetings', { p_growth_group_id: gcId, p_date_from: e.data, p_date_to: e.data });
    rows = (Array.isArray(rows) ? rows : []).filter(function (m) { return m.meeting_date === e.data && m.status !== 'cancelled'; });
    if (!rows.length) return null;
    var h = String(e.horario || '').slice(0, 5);
    var mesmo = rows.filter(function (m) { return String(m.starts_at || '').slice(0, 5) === h; })[0];
    return (mesmo || rows[0]).id;
  } catch (err) { console.warn('[2Gather][GC] busca de encontro existente falhou', err); return null; }
}
async function v39PersistirEncontro(e) {
  var gcId = e.gcId || gcA();
  if (!v39Uuid(gcId)) throw new Error('GC inválido para persistência no Supabase.');
  var meetingId = v39Uuid(e.meetingId) ? e.meetingId : (v39Uuid(e.id) ? e.id : null);
  // GC_PERM_1: quem só faz a chamada (sem editar o encontro agora) grava só as presenças; o encontro não é regravado
  var soChamada = !!meetingId && !e.deleted && !podeEditarEnc(e) && podeGC(gcId, 'chamada');
  var meeting = soChamada ? { id: meetingId } : await v39RpcApp('v39_save_gc_meeting', {
    p_growth_group_id: gcId, p_meeting_id: meetingId,
    p_payload: { meeting_date: e.data, starts_at: e.horario || null, ends_at: e.fim || null, theme: e.tema || null, host_person_id: null,
                 location_text: e.local || null, announcements: e.recados || null, notes: e.obs || null, status: e.deleted ? 'cancelled' : 'planned' },
    p_reason: e.deleted ? 'Encontro excluído no app' : null
  });
  // sem escala no aparelho (nunca definida aqui ou leitura falhou) não manda nada: não apaga a escala gravada por outro aparelho
  if (!soChamada && !e.deleted && meeting && meeting.id && e.escala && typeof e.escala === 'object') {
    // GC_ESCALA_1B: escala do encontro (chave = conta do usuário); falha aqui não segura a chamada.
    // Só funções conhecidas (FUNCOES_GC); o pregador em texto segue pelo resumo do encontro.
    var esc = {}; FUNCOES_GC.forEach(function (f) { var v = e.escala && e.escala[f[0]]; esc[f[0]] = v39Uuid(v) ? v : ''; });
    try { await v39RpcApp('v39_gc_escala_salvar', { p_meeting_id: meeting.id, p_escala: esc }); }
    catch (err) { console.warn('[2Gather][GC] escala nao gravada', err); if (typeof toast === 'function') toast('A escala deste encontro não foi gravada. Tente salvar de novo.', 4000); }
  }
  var add = (e.lista && e.lista.add) || [], semUuid = 0;
  var itens = Object.keys(e.presencas || {}).filter(function (pid) { return e.presencas[pid]; }).map(function (pid) {
    if (!v39Uuid(pid)) { semUuid++; return null; }
    return { person_id: pid, attendance_status: v39StatusPresenca(e.presencas[pid]), participant_type: v39TipoParticipante(v39PessoaPorId(pid)),
             was_added_during_roll_call: add.indexOf(pid) >= 0, notes: null,
             // GC-PERM-1B: o banco exige motivo na justificada; marcação antiga sem motivo vai com o aviso (não fica presa no aparelho)
             justification: e.presencas[pid] === 'J' ? ((e.justif && e.justif[pid]) || 'Falta justificada (motivo não informado)') : null };
  }).filter(Boolean);
  // GC-CHAMADA-3: encontro já encerrado (nas 24 h de ajustes) — o banco exige motivo na correção da chamada; vai o mesmo motivo automático do encontro
  var encStatus = (meeting && meeting.status) || ((typeof travaDe === 'function' && travaDe('gc', meeting.id)) || {}).status;
  if (itens.length) await v39RpcApp('save_gc_attendance', { p_meeting_id: meeting.id, p_items: itens, p_reason: encStatus === 'completed' ? 'Atualizacao da chamada pelo app' : null });
  var remoto = v39EncontroLegado(await v39RpcApp('get_gc_meeting', { p_meeting_id: meeting.id }));
  var junto = Object.assign({}, e, remoto);
  junto.presencas = Object.assign({}, e.presencas || {}, remoto.presencas || {});
  junto.justif = Object.assign({}, e.justif || {}, remoto.justif || {});   // não perde marcação local de pessoa ainda sem UUID
  junto._pend = semUuid > 0;
  var idx = db.encontros.indexOf(e);
  if (idx >= 0) db.encontros[idx] = junto; else db.encontros.push(junto);
  return { encontro: junto, semUuid: semUuid };
}
/* Erro PERSON_DUPLICATE do Supabase → id da pessoa já existente (ou ''). */
function v39DuplicadoId(e) {
  var txt = String((e && (e.details || e.message)) || '');
  if (txt.indexOf('PERSON_DUPLICATE') < 0) return '';
  try { var d = JSON.parse(e.details); var id = d && (d.detail && d.detail.person_id || d.person_id); return v39Uuid(id) ? id : ''; }
  catch (x) { var m = txt.match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i); return m ? m[0] : ''; }
}
/* Lar de Vida: jornada, discípulo e visitas de cada pessoa + discípulos de cada GC (etapa C). */
var LV_CAMPOS = ['lvStatus', 'lvDiscipuloId', 'lvDiscipuloNome', 'lvInicio', 'lvLiberadoPor', 'lvVisitas', 'lvResultado', 'lvObsFinal', 'lvEncerradoEm'];
function v39CarregarLarDeVida(r) {
  var ig = cfg.usuario && cfg.usuario.igrejaId;
  var pLv = v39RpcApp('v39_list_life_home', { p_church_id: ig }).then(function (l) {
    var mapa = {}; (Array.isArray(l) ? l : []).forEach(function (x) { mapa[x.personId] = x; });
    (r.pessoas || []).forEach(function (p) { var x = mapa[p.id]; if (x) LV_CAMPOS.forEach(function (k) { p[k] = x[k]; }); });
  }).catch(function (e) { console.warn('[2Gather][lar] leitura falhou', e); r.errors = (r.errors || []).concat(['Lar de Vida']); });
  var pDisc = v39RpcApp('v39_gc_discipulos', { p_church_id: ig }).then(function (d) {
    var gcs = (d && d.gcs) || {};
    var mem = (d && d.membros) || gcs;
    (db.gcs || []).forEach(function (g) {
      var l = mem[g.id] || []; g.discipulos = l.map(function (x) { return x.id; }).join(','); g.discipulosNomes = l.map(function (x) { return x.nome; }).join(', ');
      g.lvResp = gcs[g.id] || [];                                 // só discípulos/voluntários liberados para visitar
    });
    db.voluntariosLV = (d && d.voluntariosLV) || [];
  }).catch(function (e) { console.warn('[2Gather][lar] discípulos não carregados', e); });
  return Promise.all([pLv, pDisc]).then(function () { return r; });
}

/* ═══ SYNC-V39-15: equipe do GC, permissões por módulo e fotos (Supabase) ═══ */
var V39_PADRAO_PERMS = { supervisor: ['visitantes', 'rede', 'gc', 'gcEvento', 'lvDirecionar', 'lvLiberar'], lider: ['gc', 'gcEvento', 'lvLiberar'],
  discipulo: ['gc', 'lvVisitas'], secretaria: ['eventos', 'visitantes', 'recados', 'consulta', 'instituto', 'institutoAdmin', 'institutoCursos', 'instMercado', 'agendaPastoral'],
  tesouraria: ['financeiro', 'relFin'], voluntario: ['visitantes'], voluntarioLV: ['visitantes', 'lvVisitas'], voluntarioInst: ['instituto', 'instMercado'], profissional: ['instituto', 'prontuario'],
  voluntarioNivel: [] };   // PERFIS-2
var V39_MODULOS = { gcs: { controla: ['gc', 'gcEvento'], libera: ['gc'] }, life_home: { controla: ['lvVisitas', 'lvLiberar', 'lvDirecionar'], libera: ['lvVisitas'] },
  worship: { controla: ['eventos', 'recados', 'visitantes'], libera: ['eventos', 'visitantes'] }, events: { controla: ['eventos', 'recados'], libera: ['eventos'] },
  financial: { controla: ['financeiro', 'relFin'], libera: ['financeiro', 'relFin'] }, people: { controla: ['consulta'], libera: ['consulta'] },
  institute: { controla: ['instituto', 'institutoAdmin', 'institutoCursos'], libera: ['instituto'] }, solidarity_market: { controla: ['instMercado'], libera: ['instMercado'] },
  access: { controla: ['usuarios'], libera: ['usuarios'] } };
function v39AplicarModulos(mods) {
  var u = cfg.usuario; if (!u) return;
  var p = v39PapelLegado(u.papel);
  if (p === 'master' || p === 'pastor' || !V39_PADRAO_PERMS[p]) return;
  var lig = {};
  (mods || []).forEach(function (m) { lig[m.modulo] = m; });
  u.perms = v39PermsDoPapel(p, lig);
  v39AplicarJornada(u, p, lig);   // JORNADA-1
  salvarCfg();
}
/* JORNADA-1 (decisão do Diogo, 29/11): itens que o banco libera pelo NOME do perfil ou pelo vínculo do GC, e não por permissão de módulo.
   O filtro de módulos apagava esses itens (o supervisor ficava só com 'rede'; a secretaria sem eventos, recados e visitantes).
   Ficam na lista do perfil, salvo "Bloqueado" na ficha.
   Banco: secretaria grava culto/evento (save_worship_service, v39_save_church_event); supervisor grava encontro, chamada,
   valores e dados nos GCs que supervisiona (JORNADA_1, item 7) e libera Lar de Vida (v39_save_life_home). */
var V39_PERMS_POR_NOME = { supervisor: ['visitantes', 'gc', 'gcEvento', 'lvDirecionar', 'lvLiberar'], secretaria: ['eventos', 'recados', 'visitantes'] };
/* regra do menu para um perfil (SYNC-V39-15 + PERFIS-1), separada em função para o JORNADA-1 usar também nas funções somadas */
function v39PermsDoPapel(p, lig) {
  var u = cfg.usuario, comJ1 = !!(u && u.funcoes && u.funcoes.ok);   // supervisor só com o banco já no JORNADA_1 (senão a gravação no GC seria recusada)
  var on = {}, cod = {}, porNome = (p === 'supervisor' && !comJ1) ? [] : (V39_PERMS_POR_NOME[p] || []);
  (V39_PADRAO_PERMS[p] || []).forEach(function (c) { on[c] = true; });
  Object.keys(V39_MODULOS).forEach(function (k) { V39_MODULOS[k].controla.forEach(function (c) { (cod[c] = cod[c] || []).push(k); }); });
  Object.keys(on).forEach(function (c) {
    var ms = cod[c]; if (!ms || porNome.indexOf(c) >= 0) return;
    if (!ms.some(function (k) { var m = lig[k]; return !m || m.doPerfil || m.excecao === 'allow'; })) delete on[c];
  });
  Object.keys(lig).forEach(function (k) {
    var m = lig[k], d = V39_MODULOS[k]; if (!d) return;
    if (m.excecao === 'deny') d.controla.forEach(function (c) { delete on[c]; });
    else if (m.excecao === 'allow' || m.doMinisterio) d.libera.forEach(function (c) { on[c] = true; });   // PERFIS-1: visão da equipe do ministério abre o módulo
  });
  return on;
}
/* JORNADA-1 (JORNADA_1 no banco): a jornada (perfil principal: discípulo, líder, supervisor) diz o nível; as funções somadas dizem os módulos.
   1) função somada à mão (Secretaria, Tesouraria, Voluntário, Profissional de saúde) soma o mesmo que ela daria como perfil principal
      (mesma regra de módulos, v39PermsDoPapel; sem nada, a lista padrão, como o pode() faria);
   2) jornada de liderança SEM a função "GC e Lar de Vida" (gc_area: manual, ou automática por liderar/supervisionar GC) fica com o nível de
      discípulo no GC e no Lar de Vida: sem gcEvento, rede, lvDirecionar e lvLiberar (o 'gc' de membro continua);
   3) "Bloqueado" na ficha continua valendo por cima de tudo.
   Sem v39_my_functions (banco sem JORNADA_1) ou sem nada a mudar, u.perms fica exatamente como antes. */
var V39_FUNCOES_LEGADO = ['secretaria', 'tesouraria', 'voluntario', 'voluntarioLV', 'voluntarioInst', 'profissional'];
var V39_LIDERANCA_GC = ['gcEvento', 'rede', 'lvDirecionar', 'lvLiberar'];
function v39AplicarJornada(u, p, lig) {
  var f = u.funcoes; if (!f || !f.ok) return;
  var ef = {}, k;
  if (u.perms && Object.keys(u.perms).length) { for (k in u.perms) if (u.perms[k]) ef[k] = true; }
  else (PERM_PADRAO_C[p] || []).forEach(function (c) { ef[c] = true; });   // o mesmo que pode() usaria
  var antes = Object.keys(ef).sort().join();
  (f.funcoes || []).forEach(function (code) {
    var l = v39PapelLegado(code); if (V39_FUNCOES_LEGADO.indexOf(l) < 0) return;
    var pl = v39PermsDoPapel(l, lig), ks = Object.keys(pl);
    (ks.length ? ks : (PERM_PADRAO_C[l] || [])).forEach(function (c) { ef[c] = true; });
  });
  /* PERFIS-3 (PERFIS_2C no banco): perfil NOVO somado (Recepção, Músico, perfil criado pela igreja...) abre no menu os módulos em que o
     master marcou permissão para ele (ex.: Recepção com "Visualizar cultos" abre Cultos e o cadastro de visitantes). Perfis antigos
     (Secretaria, Tesouraria, Voluntário...) e "Líder de GC" seguem a regra de cima. Sem a chave no banco, nada muda. */
  (f.modulosPorPerfil || []).forEach(function (x) {
    if (!x || x.code === 'gc_area' || V39_FUNCOES_LEGADO.indexOf(v39PapelLegado(x.code)) >= 0) return;
    (x.modulos || []).forEach(function (m) { var d = V39_MODULOS[m]; if (d) d.libera.forEach(function (c) { ef[c] = true; }); });
  });
  if (f.jornadaGrupo === 'jornada' && !f.gcArea) {
    V39_LIDERANCA_GC.forEach(function (c) { if ((PERM_PADRAO_C.discipulo || []).indexOf(c) < 0) delete ef[c]; });
  }
  Object.keys(lig || {}).forEach(function (m) { var d = V39_MODULOS[m]; if (d && lig[m].excecao === 'deny') d.controla.forEach(function (c) { delete ef[c]; }); });
  if (Object.keys(ef).sort().join() === antes) return;
  ef._jornada = true;   // perms nunca fica vazio aqui: pode() não volta para a lista padrão
  u.perms = ef;
}
/* GC-VOL-1 (ACESSO_MOD_1 + GC_VOL_1): quem está só no nível Voluntário não tem o GC no menu. Quando o master libera "Ver o GC"
   na ficha, o banco devolve o GC em v39_my_gc_liberados e o app abre a aba do GC desse GC (a lista de pessoas vem só com as pessoas dele).
   Sem a liberação (ou sem a RPC no banco), nada muda. */
function v39GcLiberado() {
  var u = cfg.usuario; if (!u || pode('gc') || pode('rede')) return null;
  return v39RpcApp('v39_my_gc_liberados', { p_church_id: u.igrejaId }).then(function (l) {
    var ids = (Array.isArray(l) ? l : []).filter(v39Uuid); if (!ids.length || !cfg.usuario) return;
    var perms = {}, k; for (k in (u.perms || {})) if (u.perms[k]) perms[k] = true;
    if (!Object.keys(perms).length) (PERM_PADRAO_C[v39PapelLegado(u.papel)] || []).forEach(function (c) { perms[c] = true; });
    perms.gc = true; perms._jornada = true;
    u.perms = perms;
    if (ids.indexOf(u.gcId) < 0) u.gcId = ids[0];
    if (cfg.gcAtual && ids.indexOf(cfg.gcAtual) < 0) cfg.gcAtual = '';
    salvarCfg();
  }).catch(function () { return null; });
}
/* ACESSO-MOD-2 (ACESSO_MOD_2 no banco): as chaves do menu dos módulos do nível (visitantes, eventos, recados, consulta, agendaPastoral,
   cursos, usuarios, config) vêm do banco já resolvidas pela regra única (app.v39_my_menu → private.v39_pode: master, Bloqueado,
   nível × módulo × função em Módulos e níveis, Secretaria, Liberado). O pode() usa essas chaves por cima da lista fixa; as demais
   (GC, Lar de Vida, Instituto, Financeiro) seguem como antes. Sem a RPC no banco, a lista fixa continua valendo. */
function v39AplicarMenuBanco(r) {
  var u = cfg.usuario; if (!u) return;
  var ch = r && r.chaves && typeof r.chaves === 'object' ? r.chaves : null, m = {}, k;
  if (ch) for (k in ch) if (Object.prototype.hasOwnProperty.call(ch, k)) m[k] = ch[k] === true;
  if (ch) u.menuBanco = m; else delete u.menuBanco;
  salvarCfg();
}
function v39CarregarEquipeFotos(r) {
  var ig = cfg.usuario && cfg.usuario.igrejaId;
  var pEq = v39RpcApp('v39_gc_team', { p_church_id: ig }).then(function (t) {
    db.equipe = (t && t.equipe) || [];
    var mapa = (t && t.gcs) || {};
    (r.gcs || db.gcs || []).forEach(function (g) {
      var x = mapa[g.id]; if (!x) return;
      g.liderId = x.liderId || ''; g.liderNome = x.liderNome || '';
      g.supervisorId = x.supervisorId || ''; g.supervisorNome = x.supervisorNome || '';
    });
    var me = (db.equipe || []).filter(function (u) { return u.id === eu().id; })[0];
    if (me && cfg.usuario) { if (me.pessoaId) cfg.usuario.pessoaId = me.pessoaId; if (me.gcId && !cfg.usuario.gcId) cfg.usuario.gcId = me.gcId; }
  }).catch(function (e) { console.warn('[2Gather][equipe] rode v39_equipe_fotos.sql', e); });
  var pFun = v39RpcApp('v39_my_functions', { p_church_id: ig }).catch(function () { return null; });   // JORNADA-1: sem a RPC, como antes
  var pMenu = v39RpcApp('v39_my_menu', { p_church_id: ig }).then(v39AplicarMenuBanco).catch(function (e) {   // ACESSO-MOD-2
    if (/PGRST202|find the function|does not exist|Could not find/i.test(String(e && (e.message || e.details || e.code)))) v39AplicarMenuBanco(null);   // banco sem ACESSO_MOD_2: lista fixa, como antes
    else console.warn('[2Gather][menu] leitura falhou; fica a última lista do banco', e);
  });
  var pLivre = v39RpcApp('v39_visita_livre', { p_church_id: ig }).then(function (x) {   // VISITA-IGREJA-1: quem cadastra visitante fora da janela (banco)
    if (cfg.usuario) { cfg.usuario.visitaLivre = x === true; salvarCfg(); }
  }).catch(function (e) {
    if (/PGRST202|find the function|does not exist|Could not find/i.test(String(e && (e.message || e.details || e.code)))) { if (cfg.usuario) delete cfg.usuario.visitaLivre; }   // banco sem VISITA_JANELA_1: regra das permissões
    else console.warn('[2Gather][visitantes] leitura da trava falhou; fica a última resposta do banco', e);
  });
  var pPerm = Promise.all([v39RpcApp('v39_my_module_access', { p_church_id: ig }), pFun])
    .then(function (x) { if (cfg.usuario) cfg.usuario.funcoes = x[1] || null; v39AplicarModulos(x[0]); return v39GcLiberado(); })
    .catch(function (e) { console.warn('[2Gather][permissões] leitura falhou', e); });
  var pFoto = v39RpcApp('v39_people_photos', { p_church_id: ig, p_person_ids: null }).then(function (l) {
    var m = {}; (Array.isArray(l) ? l : []).forEach(function (x) { m[x.id] = x; });
    (r.pessoas || []).forEach(function (p) { var x = m[p.id]; p.temFoto = !!x; p.fotoV = x ? x.fotoV : ''; p.fotoPath = x ? x.path : ''; p.fotoLink = x ? x.linkId : ''; });
  }).catch(function (e) { console.warn('[2Gather][fotos] leitura falhou', e); });
  var pFotoGC = v39RpcApp('v39_gc_photos', { p_church_id: ig }).then(function (l) {
    var m = {}; (Array.isArray(l) ? l : []).forEach(function (x) { (m[x.gcId] = m[x.gcId] || {})[x.tipo] = x.path; });
    (r.gcs || db.gcs || []).forEach(function (g) {
      var x = m[g.id] || {};
      g.temFoto = !!x.foto; g.fotoV = x.foto || ''; g.fotoPath = x.foto || '';
      g.temIcone = !!x.icone; g.iconeV = x.icone || ''; g.iconePath = x.icone || '';
    });
  }).catch(function (e) { console.warn('[2Gather][fotos GC] leitura falhou', e); });
  /* ENCAMINHA-GC-1: o banco encaminha quem está sem GC (GC compatível mais próximo -> supervisor do setor, ou fila do pastor) e
     a fila do Lar de Vida recebe o GC sugerido e o responsável. Sem as RPCs no banco, a fila fica como antes. */
  var pRot = v39RpcApp('v39_gc_route_pending', { p_church_id: ig }).catch(function () { return null; }).then(function () {
    if (!pode('lvDirecionar') && papel() !== 'master' && papel() !== 'pastor') return null;
    // GEO-GC-1: pendentes recalculados pela distância casa x GC (sai GC inativo; o devolvido pelo supervisor fica como está)
    return v39RpcApp('v39_gc_routing_recalcular', { p_church_id: ig }).catch(function () { return null; })
      .then(function () { return v39LerRotas(ig, r.pessoas || db.pessoas || []); })
      .then(function () { setTimeout(function () { v39GeoCasas(ig); }, 1500); });
  });
  return Promise.all([pEq, pPerm, pMenu, pLivre, pFoto, pFotoGC, pRot]).then(function () { if (r.gcs) db.gcs = r.gcs; return r; });
}
/** ENCAMINHA-GC-1 + GEO-GC-1: GC sugerido, responsável e (GEO_GC_1) a lista de GCs compatíveis com a distância calculada no banco. */
function v39LerRotas(ig, pessoas) {
  return v39RpcApp('v39_gc_routing_list', { p_church_id: ig }).then(function (mapa) {
    if (!mapa || typeof mapa !== 'object') return;
    (pessoas || []).forEach(function (p) {
      var x = mapa[p.id];
      if (x) {
        p.supRespId = x.supRespId || ''; p.supRespNome = x.supRespNome || ''; p.gcSugeridoId = x.gcSugeridoId || ''; p.filaMotivo = x.supRespId === PASTOR ? (x.filaMotivo || '') : '';
        p.geoOpc = Array.isArray(x.opcoes) ? x.opcoes : null; p.casaFonte = x.casaFonte || '';
      }
      else if (!p._pend && p.supRespId) { p.supRespId = ''; p.supRespNome = ''; p.gcSugeridoId = ''; p.filaMotivo = ''; p.geoOpc = null; p.casaFonte = ''; }
    });
  }).catch(function (e) { console.warn('[2Gather][encaminhamento] leitura falhou', e); });
}
/* ── GEO-GC-1: posição da casa e do GC pelo endereço (OpenStreetMap, consultado pelo navegador) ──
   O banco lista o que falta (v39_geo_pendentes: GCs, quem está na fila e casas do Lar de Vida) com a chave do endereço;
   o navegador busca rua+número → rua → bairro, só aceita resultado da mesma cidade e, na rua longa, o trecho do bairro/CEP;
   o banco grava (v39_geo_salvar) sem piorar o que já existe (GPS da visita manda) e recalcula o encaminhamento. */
var geoCasa = { rodando: false, ultima: 0 };
function v39GeoCasas(ig) {
  if (geoCasa.rodando || !ig || Date.now() - geoCasa.ultima < 10 * 60 * 1000) return;
  geoCasa.rodando = true; geoCasa.ultima = Date.now();
  v39RpcApp('v39_geo_pendentes', { p_church_id: ig }).then(function (r) {
    var itens = r && Array.isArray(r.itens) ? r.itens.slice(0, 15) : [];
    if (!itens.length) return null;
    return geoCasaLocalizar(itens).then(function (res) {
      return res.length ? v39RpcApp('v39_geo_salvar', { p_church_id: ig, p_itens: res }) : null;
    });
  }).then(function (s) {
    if (!s) return null;
    console.info('[2Gather][geo] casas e GCs localizados', s);
    if (!(s.salvos > 0)) return null;
    return v39LerRotas(ig, db.pessoas || []).then(function () { if (cfg.aba === 'lv') render(); });
  }).catch(function (e) { console.warn('[2Gather][geo] localização das casas falhou', e && e.message); })
    .then(function () { geoCasa.rodando = false; });
}
function geoSemTipo(t) {   // nome da rua sem o tipo (Rua, Av., Travessa...) para comparar com o OpenStreetMap
  return normalizar(t).replace(/^(rua|r\.?|avenida|av\.?|travessa|tv\.?|alameda|al\.?|estrada|rodovia|praca|pca\.?|largo)\s+/, '').replace(/[^a-z0-9 ]/g, '').trim();
}
function geoBaseBairro(t) { return normalizar(bairroPorExtenso(t)).replace(/\s+(i{1,3}|iv|v|vi{1,3}|\d+)$/, '').trim(); }
function geoCasaLocalizar(itens) {
  var out = [], i = 0, pedidos = 0, MAX = 45;
  function buscar(q) {
    if (pedidos >= MAX) return Promise.reject(new Error('limite'));
    var esp = pedidos++ ? 1100 : 0;   // regra do Nominatim: 1 consulta por segundo
    return new Promise(function (ok) { setTimeout(ok, esp); }).then(function () {
      return fetch('https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&limit=6&countrycodes=br&accept-language=pt-BR&q=' + encodeURIComponent(q),
        { method: 'GET', mode: 'cors', credentials: 'omit', referrerPolicy: 'origin' });
    }).then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); }).then(function (j) { return Array.isArray(j) ? j : []; });
  }
  function proximo() {
    if (i >= itens.length) return Promise.resolve(out);
    var x = itens[i++], e = separarBairroCidade(x.bairro, x.cidade), cid = String(e.cidade || x.cidade || '').trim(), uf = String(x.uf || '').trim().toUpperCase();
    var m = /^(.*?)\s*[\/,-]\s*([A-Za-z]{2})$/.exec(cid);
    if (m) { cid = m[1].trim(); uf = uf || m[2].toUpperCase(); }
    var nCid = normalizar(cid), bairro = String(e.bairro || '').trim(), nBai = normalizar(bairroPorExtenso(bairro)), bBai = geoBaseBairro(bairro);
    var cep = String(x.cep || '').replace(/\D/g, ''), rua = String(x.rua || '').trim(), num = String(x.numero || '').replace(/[^0-9a-zA-Z]/g, '');
    var rn = !num && /^(.*?\D)\s*[,\s]\s*(?:n[º°o.]?\s*)?(\d+\s?[a-zA-Z]?)$/.exec(rua);   // "Rua Acre,579" (número junto da rua, comum no cadastro do GC)
    if (rn && geoSemTipo(rn[1].replace(/[,\s]+$/, ''))) { rua = rn[1].replace(/[,\s]+$/, ''); num = rn[2].replace(/\s/g, ''); }
    var nRua = geoSemTipo(rua);
    var daCidade = function (a) {
      var d = a.address || {}, c = normalizar(d.city || d.town || d.village || d.municipality || d.city_district || '');
      return !nCid || c === nCid;
    };
    var nota = function (a) {   // rua longa: o trecho do mesmo CEP / bairro vem primeiro
      var d = a.address || {}, pc = String(d.postcode || '').replace(/\D/g, ''), sb = d.suburb || d.neighbourhood || d.quarter || '', s = 0;
      if (cep.length === 8 && pc === cep) s += 4; else if (cep.length === 8 && pc.slice(0, 5) === cep.slice(0, 5)) s += 1;
      if (nBai && normalizar(sb) === nBai) s += 3; else if (bBai && geoBaseBairro(sb) === bBai) s += 2;
      return s;
    };
    var melhor = function (l) { return l.slice().sort(function (a, b) { return nota(b) - nota(a); })[0] || null; };
    var ponto = function (a, fonte) { return { tipo: x.tipo, id: x.id, chave: x.chave, fonte: fonte, lat: +a.lat, lng: +a.lon }; };
    var ruas = function (l) {
      return l.filter(function (a) { var d = a.address || {}; return daCidade(a) && nRua && d.road && (geoSemTipo(d.road) === nRua || geoSemTipo(d.road).indexOf(nRua) >= 0 || nRua.indexOf(geoSemTipo(d.road)) >= 0); });
    };
    var bairros = function (l) {
      return l.filter(function (a) { return daCidade(a) && /^(suburb|neighbourhood|quarter|city_district|residential|borough|hamlet)$/.test(a.addresstype || a.type || ''); });
    };
    var base = [cid, uf, 'Brasil'].filter(Boolean);
    var passo = Promise.resolve(null);
    if (nRua) {
      passo = buscar([rua].concat(num ? [num] : [], base).join(', ')).then(function (l) {
        var ok = ruas(l), a = melhor(ok);
        if (a) { var d = a.address || {}; return ponto(a, num && String(d.house_number || '').replace(/[^0-9a-zA-Z]/g, '') === num ? 'osm:endereco' : 'osm:rua'); }
        if (!num) return null;
        return buscar([rua].concat(base).join(', ')).then(function (l2) { var b = melhor(ruas(l2)); return b ? ponto(b, 'osm:rua') : null; });
      });
    }
    passo = passo.then(function (p) {
      if (p || !bairro) return p;
      return buscar([bairroPorExtenso(bairro)].concat(base).join(', ')).then(function (l) {
        var a = melhor(bairros(l));
        if (a || !bBai || bBai === nBai) return a ? ponto(a, 'osm:bairro') : null;
        return buscar([bBai].concat(base).join(', ')).then(function (l2) { var b = melhor(bairros(l2)); return b ? ponto(b, 'osm:bairro') : null; });
      });
    });
    return passo.then(function (p) {
      out.push(p && isFinite(p.lat) && isFinite(p.lng) ? p : { tipo: x.tipo, id: x.id, chave: x.chave, fonte: 'osm:nao_encontrado' });
    }, function () { /* rede, limite ou OpenStreetMap fora: não grava "não encontrado"; tenta de novo depois */ }).then(function () {
      return pedidos >= MAX ? out : proximo();
    });
  }
  return proximo();
}
/* GC-TEAM-1: o banco (GC_TEAM_1) recusa participante novo que já está em outro GC ativo; o detail traz nome e GC */
function gcOutroGCTexto(e) {
  var d = {};
  try { d = (JSON.parse(String((e && e.details) || '{}')) || {}).detail || {}; } catch (x) { d = {}; }
  return (d.nome ? d.nome : 'uma das pessoas marcadas') + ' já está ' + (d.gc ? 'no ' + d.gc : 'em outro GC') +
    '. Retire a pessoa do outro GC antes de incluí-la aqui. Nenhuma mudança de discípulos ou líder foi gravada.';
}
/** Grava líder, supervisor e discípulos do GC (função oficial de vínculo com o GC). */
function v39GravarEquipeGC(g, gcId, ant) {
  var ok = function (x) { return v39Uuid(x); }, lista = function (t) { return String(t || '').split(',').filter(ok); };
  var nd = lista(g.discipulos), ad = lista(ant && ant.discipulos);
  var mudou = (g.liderId || '') !== ((ant && ant.liderId) || '') || (g.supervisorId || '') !== ((ant && ant.supervisorId) || '') || nd.slice().sort().join() !== ad.slice().sort().join();
  if (!mudou) return Promise.resolve(null);
  return v39RpcApp('v39_set_gc_team', { p_church_id: cfg.usuario.igrejaId, p_gc_id: gcId, p_leader_user: ok(g.liderId) ? g.liderId : null,
    p_supervisor_user: ok(g.supervisorId) ? g.supervisorId : null, p_discipulos: nd, p_previous: ad }).then(function (res) {
    if (res && res.avisos && res.avisos.length) console.warn('[2Gather][equipe]', res.avisos);
    return res;
  });
}
/* fotos no Storage (bucket privado person-photos) */
/* UUID v4 em minúsculas (o banco exige o nome do arquivo da foto neste formato) */
function v39Uuid4() {
  if (window.crypto && crypto.randomUUID) return String(crypto.randomUUID()).toLowerCase();
  var b = new Uint8Array(16); crypto.getRandomValues(b); b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
  var h = Array.prototype.map.call(b, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
  return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
}
function v39DataUrlBlob(u) {
  var p = String(u).split(','), mime = (p[0].match(/data:([^;]+)/) || [])[1] || 'image/jpeg', bin = atob(p[1] || ''), a = new Uint8Array(bin.length);
  for (var i = 0; i < bin.length; i++) a[i] = bin.charCodeAt(i);
  return new Blob([a], { type: mime });
}
function v39BlobDataUrl(b) { return new Promise(function (ok, er) { var fr = new FileReader(); fr.onload = function () { ok(fr.result); }; fr.onerror = er; fr.readAsDataURL(b); }); }
function v39Cliente() {
  var V = window.G2_V39 || {}, pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
  return pr.then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client; });
}
/* MEMBROS-SESSAO-1: confere a sessão do Supabase antes de ler os dados. Antes, quando a sessão caía (app muito tempo em segundo plano,
   saída em outra aba, renovação interrompida), o app seguia "logado", todas as leituras voltavam 401 e a lista de membros sumia até
   sair e entrar de novo. Resposta: true = sessão válida; false = caiu de vez (precisa entrar de novo); null = sem rede (não decide). */
function v39GarantirSessao(forcar) {
  return v39Cliente().then(function (c) {
    return c.auth.getSession().then(function (s) {
      var ses = s && s.data && s.data.session, exp = ses && ses.expires_at ? ses.expires_at * 1000 : 0;
      if (ses && !forcar && exp - Date.now() > 60000) return true;
      if (!ses) return false;
      return c.auth.refreshSession().then(function (r) {
        if (r && r.data && r.data.session && !r.error) return true;
        var er = r && r.error;
        if (er && (er.name === 'AuthRetryableFetchError' || !er.status || er.status >= 500)) return null;   // rede/servidor: tenta na próxima
        return false;
      });
    });
  }).catch(function () { return null; });
}
function v39ErroSessao(lista) {
  return (lista || []).some(function (e) { return /JWT|PGRST30[0-9]|not authenticated|Auth session missing|invalid claim/i.test(String((e && (e.message || e)) || '')); });
}
/** A sessão caiu: volta ao login. Alterações ainda não enviadas ficam guardadas no aparelho e sobem quando o mesmo usuário entrar. */
function v39SessaoCaiu() {
  var pend = pendentesLocais();
  if (!(pend.pessoas.length + pend.encontros.length)) { sessaoExpirada(); return; }
  cfg.token = ''; salvarCfg();
  mostrarTela('s-login');
  if (V39_SEM_APPS_SCRIPT) v39ConfigPublica();
  erroEm('l-erro', 'Sua sessão expirou. Entre novamente: ' + (pend.pessoas.length + pend.encontros.length) + ' alteração(ões) guardada(s) no aparelho serão enviadas.');
}
function v39SalvarFoto(pid, foto) {
  var ig = cfg.usuario && cfg.usuario.igrejaId;
  if (!v39Uuid(pid)) return Promise.reject(new Error('Cadastro não encontrado no servidor ainda.'));
  if (foto === '__remover__') {
    return v39RpcApp('v39_remove_person_photo', { p_church_id: ig, p_person_id: pid, p_reason: 'Foto removida no app' })
      .then(function () { var p = pessoaPor(pid); if (p) { p.temFoto = false; p.fotoV = ''; p.fotoPath = ''; } return { fotoV: '' }; });
  }
  var blob = v39DataUrlBlob(foto), caminho = ig + '/people/' + pid + '/' + v39Uuid4() + '.jpg';
  return v39Cliente().then(function (c) { return c.storage.from('person-photos').upload(caminho, blob, { contentType: 'image/jpeg', upsert: false }); })
    .then(function (r) {
      if (r.error) throw /row-level|policy|permission|403|unauthorized/i.test(r.error.message || '') ? new Error('Você não tem permissão para enviar fotos. Peça à liderança para liberar “Gerenciar foto de pessoa” no seu perfil.') : r.error;
      if (!(window.crypto && crypto.subtle && blob.arrayBuffer)) return null;
      return blob.arrayBuffer().then(function (b) { return crypto.subtle.digest('SHA-256', b); })
        .then(function (h) { return Array.prototype.map.call(new Uint8Array(h), function (x) { return ('0' + x.toString(16)).slice(-2); }).join(''); }).catch(function () { return null; });
    })
    .then(function (h) {
      return v39RpcApp('register_person_photo', { p_church_id: ig, p_person_id: pid, p_storage_path: caminho, p_original_file_name: 'foto.jpg', p_checksum_sha256: h })
        .catch(function (e) { console.warn('[2Gather][fotos] foto enviada, mas o registro oficial falhou', e); toast('A foto foi enviada, mas não ficou registrada no cadastro: ' + ((e && (e.message || e.details)) || 'erro desconhecido') + '. Avise o administrador.', 8000); });
    })
    .then(function () {
      var p = pessoaPor(pid); if (p) { p.temFoto = true; p.fotoV = caminho; p.fotoPath = caminho; }
      try { if (window.G2_INST && typeof G2_INST.esquecerFoto === 'function') G2_INST.esquecerFoto(pid); if (instD && instD.pac && instD.pac[pid]) delete instD.pac[pid].foto; instD.t = 0; } catch (eF) { /* segue */ }   // SYNC-V39-27: Instituto busca a foto nova
      return { fotoV: caminho };
    });
}
/* GC: envia foto/ícone ao bucket 2gather-media e baixa os que faltam no aparelho */
function v39SalvarImagemGC(gcId, tipo, dado) {
  var ig = cfg.usuario && cfg.usuario.igrejaId, pasta = ig + '/gcs/' + gcId;
  return v39Cliente().then(function (c) {
    var b = c.storage.from('2gather-media');
    return b.list(pasta, { limit: 100 }).then(function (r) {
      var velhos = ((r && r.data) || []).filter(function (o) { return o.name.indexOf(tipo + '-') === 0; }).map(function (o) { return pasta + '/' + o.name; });
      if (dado === '__remover__') return velhos.length ? b.remove(velhos).then(function () { return ''; }) : '';
      var caminho = pasta + '/' + tipo + '-' + Date.now() + '.jpg';
      return b.upload(caminho, v39DataUrlBlob(dado), { contentType: 'image/jpeg', upsert: false }).then(function (u) {
        if (u.error) throw u.error;
        if (velhos.length) b.remove(velhos).catch(function () {});
        return caminho;
      });
    });
  });
}
function v39BaixarFotosGC() {
  var lista = [];
  (db.gcs || []).forEach(function (g) {
    if (g.temFoto && (!fotos[g.id] || fotos[g.id].v !== g.fotoV)) lista.push({ k: g.id, path: g.fotoPath, v: g.fotoV });
    if (g.temIcone && (!fotos[g.id + '#ic'] || fotos[g.id + '#ic'].v !== g.iconeV)) lista.push({ k: g.id + '#ic', path: g.iconePath, v: g.iconeV });
  });
  if (!lista.length) return Promise.resolve(false);
  return v39Cliente().then(function (c) {
    return Promise.all(lista.map(function (x) {
      return c.storage.from('2gather-media').download(x.path).then(function (r) {
        if (r.error || !r.data) return;
        return v39BlobDataUrl(r.data).then(function (u) { fotos[x.k] = { v: x.v, data: u }; });
      }).catch(function () {});
    }));
  }).then(function () { salvarFotos(); return true; });
}
function v39BaixarFotos(ids) {
  var alvo = PES().filter(function (p) { return ids.indexOf(p.id) >= 0 && p.fotoPath; });
  if (!alvo.length) return Promise.resolve({ itens: [] });
  return v39Cliente().then(function (c) {
    return Promise.all(alvo.map(function (p) {
      return c.storage.from('person-photos').download(p.fotoPath).then(function (r) {
        if (r.error || !r.data) return null;
        return v39BlobDataUrl(r.data).then(function (u) { return { id: p.id, fotoV: p.fotoV, foto: u }; });
      }).catch(function () { return null; });
    }));
  }).then(function (l) { return { itens: l.filter(Boolean) }; });
}
/* Envia ao Supabase tudo que ficou marcado como pendente no aparelho. */
async function v39EnviarPendentes() {
  var res = { enviados: 0, falhas: [], pessoasSemContrato: 0, duplicados: [], dupVisitas: 0, recusados: [], travadosLgpd: [], foraJanela: [] };
  var H = window.G2_V39 && G2_V39.p1;
  var pessoas = (db.pessoas || []).filter(function (p) { return p._pend && !p._foraJanela; });   // CAD-VIS-1: recusado pela janela fica guardado, sem reenviar sozinho
  for (var i = 0; i < pessoas.length; i++) {
    var pe = pessoas[i];
    try {
      var igrejaId = cfg.usuario && cfg.usuario.igrejaId;
      if (!v39Uuid(igrejaId)) throw new Error('Igreja ativa não identificada.');
      var envioP = limpo(pe); if (!v39Uuid(envioP.gcId)) envioP.gcId = '';
      var nova;
      try { nova = await v39RpcApp('v39_save_person', { p_church_id: igrejaId, p_person: envioP }); }
      catch (eDup) {
        var dupId = v39DuplicadoId(eDup);
        if (!dupId || v39Uuid(pe.id)) throw eDup;
        // já cadastrada na igreja: não cria de novo; as marcações da chamada passam para o cadastro existente
        db.encontros.forEach(function (en) {
          if (en.presencas && en.presencas[pe.id] !== undefined) { en.presencas[dupId] = en.presencas[pe.id]; delete en.presencas[pe.id]; en._pend = true; }
          if (en.lista && en.lista.add) en.lista.add = en.lista.add.map(function (x) { return x === pe.id ? dupId : x; });
        });
        db.pessoas = db.pessoas.filter(function (x) { return x.id !== pe.id; });
        res.duplicados.push(pe.nome || 'Pessoa');
        // CAD-VIS-1: visitante do culto que já existia: a visita deste culto vai para o cadastro existente (antes se perdia)
        if (String(pe.origem || '') === 'visita igreja') {
          try {
            var rVis = await v39RpcApp('v39_registrar_visita_igreja', { p_church_id: igrejaId, p_person_id: dupId, p_event_id: v39Uuid(pe.eventoId) ? pe.eventoId : null });
            res.dupVisitas++;
            if (rVis && rVis.gc) (res.dupGC = res.dupGC || []).push((pe.nome || 'Pessoa') + ' já participa do ' + rVis.gc + (rVis.soGC ? ' (1ª visita à igreja)' : '') + (+rVis.avisados > 0 ? ' — o líder foi avisado' : ''));   // GC-VIS-1
          } catch (eVis) {
            console.warn('[2Gather][cadastro] visita no cadastro existente', eVis);
            res.falhas.push('Visita ao culto de ' + (pe.nome || 'pessoa') + ' no cadastro que já existia: ' + ((eVis && eVis.message) || eVis));
          }
        }
        // CAD-VIS-1: autorização LGPD dada agora vale para o cadastro existente (o banco confere a permissão; recusa não trava o envio)
        if (pe._consentPend && pe.consentimento === 'Sim') {
          try { await v39RpcApp('v39_person_consent_set', { p_church_id: igrejaId, p_person_id: dupId, p_consent: 'Sim', p_responsavel: pe.responsavel || null }); }
          catch (eCd) { console.warn('[2Gather][lgpd] autorização no cadastro existente', eCd); }
        }
        // CAD-VIS-1: foto tirada no cadastro duplicado não substitui a do cadastro existente: sai da fila do aparelho
        if (fotoPend[pe.id] || fotosP[pe.id]) { delete fotoPend[pe.id]; delete fotosP[pe.id]; salvarFotosP(); }
        continue;
      }
      if (nova && nova.id && nova.id !== pe.id) {               // troca o id local pelo UUID em encontros, listas e fotos
          if (fotoPend[pe.id]) { fotoPend[nova.id] = fotoPend[pe.id]; delete fotoPend[pe.id]; }
          if (fotosP[pe.id]) { fotosP[nova.id] = fotosP[pe.id]; delete fotosP[pe.id]; }
          salvarFotosP();
        db.encontros.forEach(function (en) {
          if (en.presencas && en.presencas[pe.id] !== undefined) { en.presencas[nova.id] = en.presencas[pe.id]; delete en.presencas[pe.id]; en._pend = true; }
          if (en.lista && en.lista.add) en.lista.add = en.lista.add.map(function (x) { return x === pe.id ? nova.id : x; });
        });
      }
      var gravada = Object.assign({}, pe, nova || {}, { _pend: false });
      // LGPD-CADASTRO-1: autorização marcada na ficha (o v39_save_person não grava consentimento)
      if (pe._consentPend && pe.consentimento && v39Uuid(gravada.id)) {
        try {
          var cs = await v39RpcApp('v39_person_consent_set', { p_church_id: igrejaId, p_person_id: gravada.id, p_consent: pe.consentimento, p_responsavel: pe.responsavel || null });
          if (cs) { gravada.consentimento = cs.consentimento || ''; gravada.consentEm = cs.consentEm || ''; gravada.responsavel = cs.responsavel || ''; }
          delete gravada._consentPend;
        } catch (eC) {
          var txC = String((eC && (eC.code || '')) + ' ' + (eC && (eC.details || '')) + ' ' + (eC && (eC.message || eC)));
          if (/PGRST202|find the function|PERSON_EDIT_DENIED|PERMISSION_DENIED|ACCESS_DENIED|PERSON_ANONYMIZED|PERSON_RESTRICTED|CONSENT_VALUE_INVALID/.test(txC)) {
            delete gravada._consentPend;   // não adianta repetir: mantém o que o banco tem
            if (!/PGRST202|find the function/.test(txC)) res.falhas.push('Autorização LGPD de ' + (pe.nome || 'pessoa') + ': sem permissão para alterar.');
            else console.warn('[2Gather][lgpd] v39_person_consent_set ainda não existe no banco (LGPD_CADASTRO_1)');
          } else { gravada._pend = true; res.falhas.push('Autorização LGPD de ' + (pe.nome || 'pessoa') + ': ' + (eC && eC.message || eC)); }
        }
      }
      db.pessoas = db.pessoas.filter(function (x) { return x.id !== pe.id && (!nova || x.id !== nova.id); }).concat([gravada]);
      if (pe.lvStatus !== undefined && v39Uuid(gravada.id)) {
        try { await v39RpcApp('v39_save_life_home', { p_church_id: igrejaId, p_person: Object.assign({}, envioP, { id: gravada.id }) }); }
        catch (eLv) { gravada._pend = true; res.falhas.push('Lar de Vida de ' + (pe.nome || 'pessoa') + ': ' + (eLv && eLv.message || eLv)); }
      }
      res.enviados++;
    } catch (err) {
      var tx = String((err && (err.code || '')) + ' ' + (err && (err.details || '')) + ' ' + (err && (err.message || err)));
      var travaSrv = /PERSON_ANONYMIZED|PERSON_RESTRICTED/.exec(tx);
      if (travaSrv) {
        // QA63R-04: o banco recusou porque a pessoa está anonimizada/restrita (LGPD). Não adianta repetir: tira da fila,
        // marca o cadastro como travado (a próxima leitura traz o estado do servidor) e avisa com o texto traduzido.
        pe._pend = false;
        if (travaSrv[0] === 'PERSON_RESTRICTED') pe.restritoLgpd = true; else pe.anonimizadoEm = pe.anonimizadoEm || agora();
        if (fotoPend[pe.id]) { delete fotoPend[pe.id]; salvarFotosP(); }
        res.travadosLgpd.push({ nome: pe.nome || 'Pessoa', codigo: travaSrv[0] });
        continue;
      }
      if (/VISITOR_REGISTRATION_CLOSED/.test(tx) && !v39Uuid(pe.id)) {
        // VISITA-JANELA-1 / CAD-VIS-1: o banco recusou o visitante do culto (sem culto liberado ou fora da janela, inclusive envio sem sinal
        // depois de 72 h). Antes o cadastro era apagado do aparelho; agora fica guardado em Meus cadastros, sem reenviar sozinho,
        // para quem cadastrou tentar de novo ou descartar.
        pe._foraJanela = true;
        res.foraJanela.push(pe.nome || 'Visitante');
        continue;
      }
      if (/PERMISSION_DENIED|PERSON_EDIT_DENIED|PERSON_STATUS_DENIED/.test(tx)) {
        // O servidor recusou por falta de permissão: não adianta tentar de novo. Descarta do aparelho e avisa.
        if (v39Uuid(pe.id)) {
          if (pe.lvStatus !== undefined) {              // a liberação do Lar de Vida não depende da permissão de editar o cadastro
            try { await v39RpcApp('v39_save_life_home', { p_church_id: cfg.usuario && cfg.usuario.igrejaId, p_person: limpo(pe) }); } catch (eLv2) { console.warn('[2Gather][lar] recusado', eLv2); }
          }
          pe._pend = false;                              // a próxima leitura traz o cadastro como está no servidor
        } else {
          db.pessoas = db.pessoas.filter(function (x) { return x.id !== pe.id; });
          db.encontros.forEach(function (en) { if (en.presencas && en.presencas[pe.id] !== undefined) { delete en.presencas[pe.id]; en._pend = true; } });
        }
        res.recusados.push(pe.nome || 'Pessoa');
      } else res.falhas.push('Pessoa ' + (pe.nome || pe.id) + ': ' + (err && err.message || err));
    }
  }
  var encs = (db.encontros || []).filter(function (e) { return e._pend; });
  for (var j = 0; j < encs.length; j++) {
    try { await v39PersistirEncontro(encs[j]); res.enviados++; }
    catch (err2) {
      if (String((err2 && (err2.message || err2.code)) || '') === 'REGISTRO_TRAVADO') {   // TRAVA-1: encontro travado no servidor; descarta a alteração local (não reenvia para sempre)
        encs[j]._pend = false; res.falhas.push('Encontro ' + br(encs[j].data) + ': encerrado há mais de 24h; a alteração feita sem sinal não foi gravada.');
      } else res.falhas.push('Encontro ' + br(encs[j].data) + ': ' + (err2 && err2.message || err2));
    }
  }
  salvarDB();
  if (res.recusados.length) toast('Sem permissão para alterar o cadastro de ' + res.recusados.join(', ') + '. A alteração foi descartada. Somente secretaria, pastor ou master alteram cadastros.', 8000);
  if (res.foraJanela.length) toast('Cadastro não gravado: ' + res.foraJanela.join(', ') + '. Visitante do culto só é gravado no horário do culto ou evento liberado (sem sinal, até 3 dias depois). O cadastro ficou guardado em Meus cadastros.', 9000);   // VISITA-JANELA-1 / CAD-VIS-1
  if (res.travadosLgpd.length) toast(res.travadosLgpd.map(function (x) { return x.nome + ': ' + msgTravaLgpd(x.codigo); }).join(' ') + ' A alteração foi descartada.', 8000);
  if (res.duplicados.length) toast(res.duplicados.join(', ') + ' já estava(m) cadastrado(s) na igreja. O cadastro existente foi usado e nenhuma pessoa foi duplicada.' +
    (res.dupVisitas ? ' A visita ao culto foi registrada nele.' : '') + (res.dupGC && res.dupGC.length ? ' ' + res.dupGC.join('. ') + '.' : '') + ' Telefone, endereço e foto digitados agora não mudam o cadastro existente: se mudaram, avise a secretaria.', 9000);   // CAD-VIS-1
  return res;
}
async function salvarChamada() {
  var e = encontroAtual(true);
  if (!e) return toast('Só o líder abre encontro novo.');
  // GC-CHAMADA-2: dados do encontro (tema, pregador, valores, recados) são salvos em "Editar encontro e escala"
  e.updatedAt = agora(); e._pend = true; chDraft = null; promoverVisitantes(gcA());
  if (cfg.token !== 'supabase-v39') { salvarDB(); toast('Chamada de ' + br(e.data) + ' salva · ' + presentes(e) + ' presente(s)'); render(); sincronizar(false); return; }
  carregando(true, 'Salvando encontro e chamada...');
  try {
    var envio = await v39EnviarPendentes();                     // pessoas novas primeiro, depois encontros
    var atual = achaEnc(e.gcId || gcA(), e.data) || e;
    var r = { encontro: atual, semUuid: atual._pend ? 1 : 0 };
    if (envio.falhas.length) throw new Error(envio.falhas.join(' · '));
    salvarDB(); render();
    toast(r.semUuid ? 'Chamada salva. ' + r.semUuid + ' pessoa(s) nova(s) ainda aguardam envio do cadastro.' : 'Chamada de ' + br(r.encontro.data) + ' salva no Supabase · ' + presentes(r.encontro) + ' presente(s)', 5000);
  } catch (err) {
    salvarDB();
    console.error('[2Gather][GC]', err); toast('Chamada guardada no aparelho, mas NÃO enviada: ' + ((err && err.message) || 'erro desconhecido'), 6500);
  } finally { carregando(false); pintarStatus(); }
}

/* ATEND-ETQ-1: marcador da etiqueta "Envio automático ligado" (preenchido pelo app_v39_atend.js, modo vindo do banco) */
function etqAuto(c) { return window.G2_AUTO ? G2_AUTO.marca(c) : ''; }
function msgDe(p, tipo) {
  var n = nomeChamado(p), gc = gcNome(p.gcId);
  if (tipo === 'contatar') return 'Oi, ' + n + '! Tudo bem? Sentimos sua falta nos últimos encontros do ' + gc + '. Passando para saber como você está e dizer que estamos orando por você. Nos vemos no próximo encontro? Se precisar de algo, me chama!';
  if (tipo === 'aniversario') return 'Feliz aniversário, ' + n + '! Que Deus te abençoe muito neste novo ano de vida. O ' + gc + ' te ama!';
  return 'Oi, ' + n + '! Você fez falta no último encontro do ' + gc + '. Tudo certo por aí? Te espero no próximo!';
}
function linhaContato(p, tipo, encs) {
  var f = fone(p.fone), l = f ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent(msgDe(p, tipo)) : '';
  var s = statusDe(p, encs), st = statsDe(p, encs);
  var sub = tipo === 'aniversario' ? 'Faz ' + (new Date().getFullYear() - parseInt(p.nasc.slice(0, 4), 10)) + ' anos dia ' + p.nasc.slice(8, 10)
    : s.faltas + ' falta' + (s.faltas > 1 ? 's seguidas' : '') + ' · ' + (st.mar ? pct(st.pct) + ' presença' : '—');
  return '<div class="row">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div><div class="sb">' + sub + '</div></div>' +
    (l ? '<a class="wa" href="' + l + '" target="_blank" rel="noopener"' + (tipo === 'contatar' ? ' data-a="faltaEnviar" data-v="' + esc((p.gcId || gcA()) + '|' + p.id) + '"' : '') + '>' +
      (tipo === 'contatar' && faltaDe(p.gcId || gcA(), p.id) ? 'Reenviar' : 'Enviar') + '</a>' : '<span class="g-badge g-badge--neutral">sem nº</span>') + '</div>';
}
/* ── GC-FALTAS-1: mensagem de faltas registrada no banco, justificativa ou retorno, Lar de Vida automático (GC_FALTAS_LV_1) ──
   app.v39_gc_absence_contact registra o envio; com 21 dias sem presença o banco cria o Lar de Vida para o discípulo/voluntário
   do GC com menos casas e avisa; app.v39_gc_absence_reply encerra (justificativa ou retorno); presença na chamada encerra sozinha. */
var FALTAS = { itens: [], em: 0, carregando: false };
function carregarFaltas(forcar) {
  var ig = cfg.usuario && cfg.usuario.igrejaId;
  if (cfg.token !== 'supabase-v39' || !v39Uuid(ig) || FALTAS.carregando || (!forcar && Date.now() - FALTAS.em < 120000)) return;
  FALTAS.carregando = true;
  v39RpcApp('v39_gc_absence_list', { p_church_id: ig }).then(function (l) { FALTAS.itens = Array.isArray(l) ? l : []; })
    .catch(function (e) { console.warn('[2Gather][faltas] lista não carregada', e); })
    .then(function () { FALTAS.carregando = false; FALTAS.em = Date.now(); if (['alertas', 'lar', 'lvcasas'].indexOf(cfg.aba) >= 0) render(); });
}
function faltaAberta(f) { return f.status === 'contacting' || f.status === 'life_home'; }
function faltaDe(gcId, pid) { return FALTAS.itens.filter(function (f) { return faltaAberta(f) && f.gcId === gcId && f.personId === pid; })[0] || null; }
function dataBR(ts) { return ts ? br(String(ts).slice(0, 10)) : ''; }
function faltaSituacao(f) {
  if (f.status === 'contacting') return ['p-dour', 'mensagem enviada'];
  if (f.status === 'life_home') return f.lvCriado ? (f.lvResponsavel ? ['p-verde', 'Lar de Vida'] : ['p-vermelho', 'sem responsável']) : ['p-verde', 'já em Lar de Vida'];
  return f.status === 'justified' ? ['p-cinza', 'justificou'] : ['p-verde', 'voltou'];
}
function blocoFaltas(gcId, soLar) {
  if (cfg.token !== 'supabase-v39') return '';
  var l = FALTAS.itens.filter(function (f) { return (!gcId || f.gcId === gcId) && (!soLar || f.lvCriado); });
  var ab = l.filter(faltaAberta), fe = l.filter(function (f) { return !faltaAberta(f); });
  if (!l.length) return '';
  var h = '<h2 class="g-section-title">' + (soLar ? 'Vindos das faltas no GC' : 'Acompanhamento das faltas') + '</h2><div class="g-card">';
  h += ab.length ? ab.map(function (f) {
    var s = faltaSituacao(f);
    var sub = (f.status === 'contacting'
        ? 'Mensagem em ' + dataBR(f.primeiroContato) + (f.enviadoPor ? ' por ' + esc(f.enviadoPor) : '') + (f.contatos > 1 ? ' (' + f.contatos + ' envios)' : '')
        : (f.lvCriado ? (f.lvResponsavel ? 'Lar de Vida com ' + esc(f.lvResponsavel) : 'Lar de Vida aguardando responsável') : 'Já estava em Lar de Vida') + (f.encaminhadoEm ? ' desde ' + dataBR(f.encaminhadoEm) : '')) +
      ' · última presença ' + (f.ultimaPresenca ? br(f.ultimaPresenca) : '—') + (gcId ? '' : ' · ' + esc(f.gcNome || ''));
    return '<div class="row"><div class="info"><div class="nm">' + esc(f.nome) + ' <span class="pill ' + s[0] + '">' + s[1] + '</span></div><div class="sb">' + sub + '</div>' +
      '<div style="display:flex;gap:7px;margin-top:7px;flex-wrap:wrap"><button class="g-btn g-btn--outline g-btn--sm" data-a="faltaJust" data-v="' + esc(f.id) + '">Justificou</button>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-a="faltaVoltou" data-v="' + esc(f.id) + '">Voltou ao GC</button></div></div></div>';
  }).join('') : '<div class="g-empty">Nenhum acompanhamento aberto.</div>';
  if (fe.length) h += '<div style="font-size:11.5px;color:var(--g-muted);margin-top:10px;line-height:1.5"><b>Encerrados nos últimos 30 dias:</b><br>' +
    fe.map(function (f) { return esc(f.nome) + ' · ' + esc(f.motivo || '') + ' (' + dataBR(f.encerradoEm) + ')'; }).join('<br>') + '</div>';
  return h + '</div>';
}
function faltaEnviar(v) {   // o link do WhatsApp abre normalmente; aqui só registra o envio
  var x = String(v || '').split('|'), gcId = x[0], pid = x[1];
  if (cfg.token !== 'supabase-v39' || !v39Uuid(gcId) || !v39Uuid(pid)) return;
  v39RpcApp('v39_gc_absence_contact', { p_growth_group_id: gcId, p_person_id: pid }).then(function (r) {
    var res = r && r.resultado;
    toast(res === 'encaminhado' ? 'Mensagem registrada. Mais de 21 dias sem presença: encaminhado ao Lar de Vida de um discípulo do GC.'
      : res === 'sem_responsavel' ? 'Mensagem registrada. Mais de 21 dias sem presença, mas ninguém do GC tem vaga no Lar de Vida: o líder foi avisado.'
      : res === 'ja_em_lar' ? 'Mensagem registrada. A pessoa já está em Lar de Vida.'
      : 'Mensagem registrada. Com 21 dias sem presença ela vai para o Lar de Vida.', 5500);
    carregarFaltas(true); if (res === 'encaminhado' || res === 'sem_responsavel') sincronizar(false);
  }).catch(function (e) { console.warn('[2Gather][faltas] registro do envio', e); toast('A mensagem abriu, mas o envio não foi registrado: ' + ((e && e.message) || 'erro'), 5500); });
}
function faltaResponder(id, tipo) {
  gPedirTexto({ texto: tipo === 'justificativa' ? 'Qual a justificativa da pessoa? (encerra o acompanhamento e o Lar de Vida aberto pelas faltas)'   // PROMPT-1
    : 'Voltou ao GC: alguma observação? (opcional; encerra o acompanhamento e o Lar de Vida aberto pelas faltas)', valor: '',
    erro: function (v) { return tipo === 'justificativa' && v.trim().length < 3 ? 'Informe a justificativa.' : ''; } }).then(function (txt) {
    if (txt === null) return;
    faltaResponderEnviar(id, tipo, txt.trim());
  });
}
function faltaResponderEnviar(id, tipo, txt) {   // PROMPT-1: resto do faltaResponder(), depois do texto
  carregando(true, 'Salvando...');
  v39RpcApp('v39_gc_absence_reply', { p_followup_id: id, p_tipo: tipo, p_texto: txt }).then(function () {
    toast(tipo === 'justificativa' ? 'Justificativa registrada. Acompanhamento encerrado.' : 'Retorno registrado. Acompanhamento encerrado.');
    carregarFaltas(true); sincronizar(false);
  }).catch(function (e) {
    var m = String((e && e.message) || '');
    toast(/PERMISSION_DENIED/.test(m) ? 'Só quem enviou a mensagem, o líder do GC ou o responsável pelo Lar de Vida pode informar.'
      : /GC_ABSENCE_CLOSED/.test(m) ? 'Este acompanhamento já foi encerrado.' : 'Não foi possível salvar: ' + m, 5000);
    carregarFaltas(true);
  }).then(function () { carregando(false); });
}
function rAlertas() {
  var id = gcA(), encs = encOrd(id), pes = PES(id), topo = blocoNotif() + blocoAniversarios() + blocoMinhasEscalas() + blocoAlertas(null, false) + blocoMural() + '<h2 class="g-section-title">Cuidado do GC</h2>' + blocoLVResumo([id], true);
  var c = pes.filter(function (p) { return statusDe(p, encs).s === 'contatar'; }).sort(function (a, b) { return statusDe(b, encs).faltas - statusDe(a, encs).faltas; });
  var a = pes.filter(function (p) { return statusDe(p, encs).s === 'atencao'; });
  var mes = new Date().getMonth() + 1;
  var an = pes.filter(function (p) { return p.status === 'Ativo' && p.nasc && parseInt(p.nasc.slice(5, 7), 10) === mes; })
    .sort(function (x, y) { return parseInt(x.nasc.slice(8, 10), 10) - parseInt(y.nasc.slice(8, 10), 10); });
  carregarFaltas(false);   // GC-FALTAS-1
  return topo + '<div class="g-card" style="border-left:5px solid var(--vermelho)"><h3>Quem precisa de contato</h3><div style="font-size:13px;color:var(--g-muted);line-height:1.5">Duas ou mais faltas seguidas. Toque em <b>Enviar</b> para abrir o WhatsApp com a mensagem pronta.' +
    (cfg.token === 'supabase-v39' ? ' O envio fica registrado: se a pessoa passar de 21 dias sem presença, ela vai para o Lar de Vida de um discípulo do GC. Quando ela justificar ou voltar, informe em <b>Acompanhamento das faltas</b>.' : '') + '</div>' + etqAuto('gc_falta_ausente') + '</div>' +
    '<div class="g-card">' + (c.length ? c.map(function (p) { return linhaContato(p, 'contatar', encs); }).join('') : '<div class="g-empty">Ninguém com 2 faltas seguidas. 🙌</div>') + '</div>' +
    blocoFaltas(id, false) +
    '<h2 class="g-section-title">Atenção — 1 falta</h2><div class="g-card">' + (a.length ? a.map(function (p) { return linhaContato(p, 'atencao', encs); }).join('') : '<div class="g-empty">Ninguém nesta lista.</div>') + '</div>' +
    '<h2 class="g-section-title">Aniversariantes do mês</h2>' + etqAuto('aniversario') + '<div class="g-card">' + (an.length ? an.map(function (p) { return linhaContato(p, 'aniversario', encs); }).join('') : '<div class="g-empty">Nenhum aniversariante neste mês.</div>') + '</div>';
}
function rMaisGC() {
  var id = gcA(), g = gcPor(id) || {}, h = '';
  h += '<div class="gccard"><div class="ft" style="background-image:url(\'' + fotoGC(id) + '\')"></div><div class="bd"><h4>' + esc(g.nome) + '</h4>' +
    '<div class="ln"><b>Líder:</b> ' + esc(g.liderNome || '—') + (g.coLider ? ' · Co-líder: ' + esc(g.coLider) : '') + '</div>' +
    (g.anfitriao ? '<div class="ln"><b>Anfitrião:</b> ' + esc(g.anfitriao) + '</div>' : '') +
    '<div class="ln"><b>Encontros:</b> ' + (g.diaSemana !== '' && g.diaSemana != null ? DIAS[+g.diaSemana] + (g.horario ? ', ' + esc(g.horario) : '') + ' · ' + esc(g.frequencia || '') : 'dia não definido') + '</div>' +
    '<div class="ln"><b>Endereço:</b> ' + esc([g.endereco, g.bairro, g.cidade].filter(Boolean).join(' · ') || '—') + (g.referencia ? ' (' + esc(g.referencia) + ')' : '') + '</div>' +
    (g.discipulosNomes ? '<div class="ln"><b>Discípulos:</b> ' + esc(g.discipulosNomes) + '</div>' : '') +
    (g.supervisorNome ? '<div class="ln"><b>Supervisor:</b> ' + esc(g.supervisorNome) + '</div>' : '') +
    (podeEditarGC(g) ? '<div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-a="editarGC" data-v="' + esc(id) + '">Editar dados do GC</button>' : '') + '</div></div>';
  if (!ehGestor() && GCS().length > 1) {
    h += '<h2 class="g-section-title">Meus GCs</h2><div class="g-card">' + GCS().map(function (x) {
      return '<div class="row cl" data-a="trocarGC" data-v="' + esc(x.id) + '"><img class="av" src="' + iconeGC(x.id) + '"><div class="info"><div class="nm">' + esc(x.nome) + '</div></div>' +
        (x.id === id ? '<span class="g-badge g-badge--coral">atual</span>' : '<span class="g-badge g-badge--neutral">abrir</span>') + '</div>'; }).join('') + '</div>';
  }
  var es = encOrd(id).slice().reverse().slice(0, 15);
  h += '<h2 class="g-section-title">Histórico de encontros</h2><div class="g-card">' + (es.length ? es.map(function (e) {
    return '<div class="row"><div class="info"><div class="nm">' + br(e.data) + ' — ' + (esc(e.tema) || 'sem tema') + '</div><div class="sb">' + presentes(e) + ' presente(s)' + (e.anfitriao ? ' · pregação de ' + esc(e.anfitriao) : '') +
      ((valor(e.dizimo) + valor(e.oferta)) ? ' · ' + moeda(valor(e.dizimo) + valor(e.oferta)) : '') + '</div></div></div>';
  }).join('') : '<div class="g-empty">Nenhum encontro registrado.</div>') + '</div>';
  if (editaPessoas()) h += '<h2 class="g-section-title">Dados</h2><div class="g-card"><button class="g-btn g-btn--outline" data-a="csv">Exportar pessoas (.csv)</button></div>';
  h += '<h2 class="g-section-title">Minha conta</h2>' + blocoConta();
  return h;
}
function exportarCSV() {
  var id = gcA(), encs = encOrd(id);
  chamar('registrarEvento', { tipo: 'exportou CSV', detalhe: gcNome(id) + ' · ' + PES(id).length + ' pessoa(s)' }).catch(function () {});
  var hd = ['Nome', 'Apelido', 'Tipo', 'Status', 'WhatsApp', 'Nascimento', 'Sexo', 'CEP', 'Endereco', 'Numero', 'Complemento', 'Bairro', 'Cidade', '1a participacao', 'Jornada', 'Como chegou', 'Convidado por', 'Discipulador', 'Presencas', 'Marcacoes', '% presenca', 'Faltas seguidas'];
  var rows = PES(id).map(function (p) { var s = statsDe(p, encs), st = statusDe(p, encs);
    return [p.nome, p.apelido || '', p.tipo, p.status, p.fone, p.nasc, p.sexo || '', p.cep || '', p.endereco || '', p.numero || '', p.complemento || '', separarBairroCidade(p.bairro, p.cidade).bairro, separarBairroCidade(p.bairro, p.cidade).cidade, p.prim, p.jornada, p.canal, p.conv, p.disc, s.pres, s.mar, s.mar ? pct(s.pct) : '', st.faltas]; });
  var csv = [hd].concat(rows).map(function (r) { return r.map(function (c) { return '"' + String(c == null ? '' : c).replace(/"/g, '""') + '"'; }).join(';'); }).join('\n');
  var b = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' }), a = document.createElement('a');
  a.href = URL.createObjectURL(b); a.download = (gcNome(id) + '-' + hoje()).replace(/\s+/g, '_') + '.csv';
  document.body.appendChild(a); a.click(); document.body.removeChild(a);
}

/* ═══════════════════ LAR DE VIDA ═══════════════════
 Visitantes que aceitam visita recebem um discípulo do GC, que visita a casa
 uma vez por semana durante 7 semanas (até 5 casas por discípulo).
 Fluxo: voluntário/GC cadastra → supervisor direciona ao GC (visitante da igreja)
        → líder libera para um discípulo → discípulo registra as 7 visitas → encerra. */
var LV_SEMANAS = 7, LV_CASAS = 5, lvFiltroSel = '';
function pessoaPor(id) { for (var i = 0; i < db.pessoas.length; i++) if (db.pessoas[i].id === id) return db.pessoas[i]; return null; }
function lvVis(p) { return Array.isArray(p.lvVisitas) ? p.lvVisitas : []; }
function lvSemanaAtual(p) {
if (!p.lvInicio) return 1;
var d = diasEntre(parseData(p.lvInicio), parseData(hoje()));
return Math.max(1, Math.min(LV_SEMANAS, Math.floor(d / 7) + 1));
}
var LV_PRAZO = 7;
/** Data limite da próxima visita: 7 dias após a última visita registrada (ou após a liberação). */
function lvPrazo(p) {
if (p.lvStatus !== 'acompanhando' || !p.lvInicio) return '';
var v = lvVis(p); if (v.length >= LV_SEMANAS) return '';
var d = parseData(String(v.length ? v[v.length - 1].data || p.lvInicio : p.lvInicio).slice(0, 10)); if (!d) return '';
d.setDate(d.getDate() + LV_PRAZO); return isoData(d);
}
/** Atrasada = passou o prazo de 7 dias sem registrar a próxima visita. */
function lvAtrasada(p) { var pz = lvPrazo(p); return !!pz && pz < hoje(); }
function lvPrazoPill(p) {
var pz = lvPrazo(p); if (!pz) return '';
var dias = diasEntre(parseData(hoje()), parseData(pz));
if (dias < 0) return '<span class="g-badge g-badge--danger">visita atrasada ' + (-dias) + ' dia(s)</span>';
if (dias <= 2) return '<span class="g-badge g-badge--warning">' + (dias === 0 ? 'visitar hoje' : 'visitar até ' + br(pz)) + '</span>';
return '<span class="g-badge g-badge--neutral">próxima visita até ' + br(pz) + '</span>';
}
function lvCasasDe(uid) { return PES().filter(function (p) { return p.lvStatus === 'acompanhando' && p.lvDiscipuloId === uid; }); }
function discipulosDoGC(g) {
if (g && Array.isArray(g.lvResp) && cfg.token === 'supabase-v39') return g.lvResp.map(function (x) { return { id: x.id, nome: x.nome || 'Discípulo' }; });
var ids = String((g && g.discipulos) || '').split(',').filter(Boolean);
var nomes = String((g && g.discipulosNomes) || '').split(', ');
return ids.map(function (id, i) { return { id: id, nome: nomes[i] || 'Discípulo' }; });
}
function lvAguardando(gcId) { return PES(gcId).filter(function (p) { return p.lvStatus === 'pendente'; }); }
/** KIDS-2: criança cadastrada pelo Kids (canal = source 'kids') fica fora da fila de visita e do direcionamento a GC. */
function ehKids(p) { return !!p && p.canal === 'kids'; }
function lvFila() { return PES().filter(function (p) { return !p.gcId && p.status !== 'Inativo' && p.status !== 'Instituto' && p.tipo !== 'Instituto' && p.origem !== 'usuário do app' && p.origem !== 'instituto' && !ehKids(p); }); }
function lvBadgeGC() {
if (cfg.modo !== 'gc') return 0;
var g = gcPor(gcA()); if (!g) return 0;
if (pode('lvLiberar')) return lvAguardando(g.id).length + PES(g.id).filter(lvAtrasada).length;
return PES(g.id).filter(function (p) { return p.lvDiscipuloId === eu().id && lvAtrasada(p); }).length;
}
/** Quem aceita visita entra na fila do Lar de Vida; quem deixa de aceitar sai (se ainda não começou). */
function lvAjustarPendencia(o) {
if (o.lvStatus === 'acompanhando' || o.lvStatus === 'encerrado') return;
o.lvStatus = o.aceitaVisita === 'Sim' && o.status !== 'Inativo' ? 'pendente' : '';
}
/* ── alertas: visitante do GC que foi à igreja pela 1ª vez ── */
function alertasNaoLidos(gcIds) {
  return (db.alertas || []).filter(function (a) { return !a.lido && (!gcIds || gcIds.indexOf(a.gcId) >= 0); })
    .sort(function (a, b) { return String(b.criadoEm).localeCompare(String(a.criadoEm)); });
}
function blocoAlertas(gcIds, mostrarGC) {
  var l = alertasNaoLidos(gcIds);
  if (!l.length) return '';
  return '<div class="g-card" style="border-left:5px solid var(--azul);background:var(--g-cloud)">' +
    '<h3 style="margin-bottom:6px">🔔 Avisos (' + l.length + ')</h3>' + l.map(function (a) {
      return '<div class="row" style="align-items:flex-start"><div class="info"><div class="nm" style="white-space:normal;font-weight:600;font-size:13.5px">' + esc(a.mensagem) + '</div>' +
        '<div class="sb">' + (mostrarGC ? esc(gcNome(a.gcId)) + ' · ' : '') + 'registrado por ' + esc(a.criadoPor || '—') + ' · ' + dataHoraLocal(a.criadoEm) + '</div></div>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-a="lerAlerta" data-v="' + esc(a.id) + '">Ciente</button></div>';
    }).join('') + '<div style="font-size:11px;color:var(--g-muted);margin-top:6px">Aproveite para dar as boas-vindas e reforçar o convite para o próximo culto.</div></div>';
}
function lerAlerta(id) {
  (db.alertas || []).forEach(function (a) { if (a.id === id) a.lido = true; });
  salvarDB(); render();
  chamar('lerAlerta', { id: id }).catch(function () {});
}
function pillIgreja(p) { return p.visitaIgrejaEm ? ' <span class="pill" style="background:var(--pri-s);color:var(--pri)">visitou a igreja ' + br(p.visitaIgrejaEm) + '</span>' : ''; }
function lvResumoPill(p) {
if (p.lvStatus === 'acompanhando') return ' <span class="pill ' + (lvAtrasada(p) ? 'p-vermelho' : 'p-verde') + '">Lar de Vida ' + lvVis(p).length + '/' + LV_SEMANAS + '</span>';
if (p.lvStatus === 'pendente') return ' <span class="g-badge g-badge--warning">Lar de Vida: aguardando</span>';
if (p.lvStatus === 'encerrado') return ' <span class="g-badge g-badge--neutral">Lar de Vida: ' + esc(p.lvResultado || 'encerrado') + '</span>';
return '';
}
function camposIgrejaVisita(px, p, dis) {
var fi = p ? (p.frequentaIgreja || 'Não') : 'Não', av = p ? (p.aceitaVisita || 'Não') : 'Não';
return '<div class="g2"><div><label>Frequenta alguma igreja?</label><select id="' + px + '-freqig"' + dis + '>' + opts([['Não', 'Não'], ['Sim', 'Sim']], fi) + '</select></div>' +
  '<div><label>Aceita visita em casa?</label><select id="' + px + '-aceita"' + dis + '>' + opts([['Não', 'Não'], ['Sim', 'Sim']], av) + '</select></div></div>' +
  '<div id="' + px + '-igrejawrap" class="' + (fi === 'Sim' ? '' : 'hide') + '"><label>Qual igreja?</label><input id="' + px + '-igreja" value="' + esc(p ? p.igrejaQual : '') + '"' + dis + '></div>' +
  '<div class="g-hint">Quem aceita visita entra no Lar de Vida: um discípulo do GC visita a casa por ' + LV_SEMANAS + ' semanas.</div>';
}
function lvSituacaoTexto(p) {
if (!p.gcId) return ['p-amarelo', 'aguardando direcionamento'];
if (p.lvStatus === 'pendente') return ['p-amarelo', gcNome(p.gcId) + ' · aguardando líder'];
if (p.lvStatus === 'acompanhando') return [lvAtrasada(p) ? 'p-vermelho' : 'p-verde', 'Lar de Vida ' + lvVis(p).length + '/' + LV_SEMANAS];
if (p.lvStatus === 'encerrado') return ['p-cinza', p.lvResultado || 'encerrado'];
return ['p-cinza', gcNome(p.gcId)];
}

/* ── distância bairro × GC ── */
function geoChave(bairro, cidade) { var e = separarBairroCidade(bairro, cidade); return normalizar(e.bairro) + '|' + chaveCidade(e.cidade || 'Matão/SP'); }
function distKm(a, b) {
var r = Math.PI / 180, dLat = (b[0] - a[0]) * r, dLng = (b[1] - a[1]) * r;
var x = Math.sin(dLat / 2) * Math.sin(dLat / 2) + Math.cos(a[0] * r) * Math.cos(b[0] * r) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
return 6371 * 2 * Math.atan2(Math.sqrt(x), Math.sqrt(1 - x));
}
function gcsPorDistancia(p) {
// GEO-GC-1: com a lista do banco (v39_gc_route_opcoes), a ordem e os km são os do banco: casa x GC pela coordenada.
// Sem ela (banco antigo ou pessoa fora da fila), segue o cálculo antigo pelo centro do bairro.
var opc = Array.isArray(p.geoOpc) && p.geoOpc.length ? p.geoOpc : null, ord = {};
if (opc) opc.forEach(function (o, i) { ord[o.gcId] = { i: i, d: o.m === null || o.m === undefined ? null : o.m / 1000 }; });
var kp = geoChave(p.bairro, p.cidade), gp = geo[kp];
return GCSativos().map(function (g) {
  var d;
  if (opc) d = ord[g.id] ? ord[g.id].d : null;
  else { var kg = geoChave(g.bairro, g.cidade), gg = geo[kg]; d = g.bairro && kp === kg ? 0 : (gp && gg ? distKm(gp, gg) : null); }
  var ok = gcCompativel(g, p);
  // jovens e adolescentes vão primeiro para o GC de jovens; adultos, para o GC do mesmo sexo
  var prio = !ok ? 0 : (g.tipoGC === 'Jovens e adolescentes' ? 2 : 1);
  return { g: g, d: d, ok: ok, prio: prio, o: opc && ord[g.id] ? ord[g.id].i : null };
}).sort(function (a, b) {
  return b.prio - a.prio || (a.o !== null && b.o !== null ? a.o - b.o : (a.o === null) - (b.o === null)) ||
    (a.d === null ? 1e9 : a.d) - (b.d === null ? 1e9 : b.d) || String(a.g.nome).localeCompare(String(b.g.nome), 'pt-BR');
});
}
/** GEO-GC-1: de onde veio a posição da casa (mostrado no card da fila). */
function geoCasaTexto(p) {
if (!Array.isArray(p.geoOpc)) return '';
var f = p.casaFonte || '', semGC = p.geoOpc.filter(function (o) { return o.m === null || o.m === undefined; }).length;
var t = { 'gps:visita': 'pelo GPS da visita', 'manual': 'posição manual', 'osm:endereco': 'pelo endereço', 'osm:rua': 'pela rua (aproximada)', 'osm:bairro': 'só pelo bairro (aproximada)' }[f];
if (!t) return '<div class="g-hint" style="color:var(--g-warning-ink)">Casa sem localização: a distância não foi calculada. Confira rua, número e bairro no cadastro.</div>';
return '<div class="g-hint">Distância da casa ' + t + (!semGC ? '' : semGC === p.geoOpc.length ? ' · os GCs compatíveis ainda estão sem localização' : ' · ' + semGC + ' GC(s) compatível(is) sem localização') + '</div>';
}
function opcoesGCDirecionar(p, sugerido) {
var lista = gcsPorDistancia(p), comp = lista.filter(function (x) { return x.ok; }), out = lista.filter(function (x) { return !x.ok; });
var sel = sugerido && comp.some(function (x) { return x.g.id === sugerido; }) ? sugerido : (comp[0] ? comp[0].g.id : '');
var op = function (x, exc) {
  return '<option value="' + esc(x.g.id) + '"' + (x.g.id === sel ? ' selected' : '') + (exc ? ' data-exc="1"' : '') + '>' + esc(x.g.nome) +
    (x.g.tipoGC ? ' (' + esc(x.g.tipoGC) + (publicoGC(x.g) && x.g.tipoGC === 'Jovens e adolescentes' ? ' · ' + (publicoGC(x.g) === 'Feminino' ? 'mulheres' : 'homens') : '') + (faixaTexto(x.g) ? ', ' + faixaTexto(x.g) : '') + ')' : '') +
    (x.d !== null ? ' · ' + km(x.d) : '') + (x.g.id === sel ? ' — sugerido' : '') + '</option>';
};
var h = comp.length ? '' : '<option value="">' + (ehDecisor() ? '— nenhum GC compatível: escolha uma exceção —' : 'nenhum GC compatível') + '</option>';
if (comp.length) h += '<optgroup label="Compatíveis (' + (ehJovem(p) ? 'jovens' : p.sexo === 'Masculino' ? 'homens' : p.sexo === 'Feminino' ? 'mulheres' : 'sexo não informado') + ')">' + comp.map(function (x) { return op(x, false); }).join('') + '</optgroup>';
if (out.length && ehDecisor()) h += '<optgroup label="Exceção — fora da regra (pastor/master)">' + out.map(function (x) { return op(x, true); }).join('') + '</optgroup>';
return { html: h, comp: comp.length };
}
function lvGeoFila() {
if (cfg.aba !== 'lv') return;
var itens = [];
lvFila().forEach(function (p) {
  var e = separarBairroCidade(p.bairro, p.cidade);
  if (e.bairro) itens.push({ chave: geoChave(p.bairro, p.cidade), bairro: e.bairro, cidade: e.cidade || 'Matão/SP' });
});
GCSativos().forEach(function (g) { if (g.bairro) itens.push({ chave: geoChave(g.bairro, g.cidade), bairro: g.bairro, cidade: g.cidade || 'Matão/SP' }); });
buscarGeo(itens).then(function (mudou) { if (mudou && cfg.aba === 'lv') render(); });
}
function km(d) { return d === null ? '' : d < 1 ? 'menos de 1 km' : num1(d) + ' km'; }

/* ── resumo (painel do GC e da rede) ── */
function lvContagem(gcIds) {
var c = { ac: 0, ag: 0, at: 0, enc: 0, fic: 0 };
gcIds.forEach(function (id) {
  PES(id).forEach(function (p) {
    if (p.lvStatus === 'acompanhando') { c.ac++; if (lvAtrasada(p)) c.at++; }
    if (p.lvStatus === 'pendente') c.ag++;
    if (p.lvStatus === 'encerrado') { c.enc++; if (p.lvResultado === 'Ficou') c.fic++; }
  });
});
return c;
}
function blocoLVResumo(gcIds, doGC) {
var c = lvContagem(gcIds), fila = doGC ? 0 : lvFila().length;
if (!c.ac && !c.ag && !c.enc && !fila) return '';
return '<h2 class="g-section-title">Lar de Vida</h2><div class="g-card" data-a="aba" data-v="' + (doGC ? 'lar' : 'lv') + '" style="cursor:pointer">' +
  '<div class="mini" style="margin:0 0 8px">' +
  '<div><b>' + c.ac + '</b><span>em visita</span></div>' +
  '<div><b>' + (doGC ? c.ag : c.ag + fila) + '</b><span>aguardando</span></div>' +
  '<div><b style="color:' + (c.at ? 'var(--vermelho)' : '') + '">' + c.at + '</b><span>atrasadas</span></div>' +
  '<div><b>' + c.fic + '/' + c.enc + '</b><span>ficaram</span></div></div>' +
  '<div style="font-size:11.5px;color:var(--g-muted)">Toque para abrir o Lar de Vida</div></div>';
}

/* ── cards de acompanhamento ── */
function lvDots(p) {
var v = lvVis(p), sem = lvSemanaAtual(p), h = '';
for (var i = 0; i < LV_SEMANAS; i++) {
  var x = v[i];
  var cor = x ? (x.realizada === 'Sim' ? (x.estava === 'Sim' ? 'var(--verde)' : 'var(--amarelo)') : 'var(--vermelho)')
              : (i < sem - 1 ? 'var(--g-danger)' : 'var(--g-muted)');
  h += '<span title="Semana ' + (i + 1) + '" style="flex:1;height:9px;border-radius:5px;background:' + cor + '"></span>';
}
return '<div style="display:flex;gap:4px;margin:10px 0 6px">' + h + '</div>';
}
function lvCard(p, podeRegistrar, gere) {
var v = lvVis(p), n = v.length, atr = lvAtrasada(p), ult = n ? v[n - 1] : null;
var end = separarBairroCidade(p.bairro, p.cidade);
var pill = atr ? ['p-vermelho', 'atrasada'] : n >= LV_SEMANAS ? ['p-verde', 'encerrar'] : ['p-dour', 'visita ' + (n + 1) + '/' + LV_SEMANAS];
var f = fone(p.fone);
var wa = f ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent('Oi, ' + nomeChamado(p) + '! Aqui é ' + pri(eu().nome) + ', do ' + gcNome(p.gcId) + '. Posso passar aí essa semana para te visitar?') : '';
var h = '<div class="g-card lvc' + (atr ? ' atr' : '') + '"><div class="row" style="padding:0;border:none">' +
  '' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div>' +
  '<div class="sb">Discípulo: <b>' + esc(p.lvDiscipuloNome || '—') + '</b> · início ' + br(p.lvInicio) + ' · ' + n + ' de ' + LV_SEMANAS + ' visitas</div></div>' +
  (lvPrazo(p) ? lvPrazoPill(p) : '<span class="pill ' + pill[0] + '">' + pill[1] + '</span>') + '</div>' + lvDots(p) +
  '<div class="sb" style="font-size:11.5px;color:var(--g-muted);line-height:1.5">' + esc([enderecoTexto(p), end.cidade].filter(Boolean).join(' · ') || 'endereço não informado') +
  (p.origem ? ' · ' + esc(p.origem) : '') + '</div>' +
  (ult ? '<div style="font-size:12px;color:var(--g-muted);margin-top:6px;line-height:1.5"><b>Última:</b> ' + br(ult.data) + ' — ' +
    (ult.realizada === 'Sim' ? 'realizada' + (ult.estava === 'Sim' ? ', pessoa em casa' : ', pessoa não estava') : 'não realizada') +
    (ult.obs ? ' · <i>"' + esc(ult.obs) + '"</i>' : '') + '</div>' : '') +
  '<div style="display:flex;flex-wrap:wrap;gap:7px;margin-top:10px">';
if (podeRegistrar && n < LV_SEMANAS) h += '<button class="g-btn g-btn--secondary g-btn--sm" data-a="lvRegistrar" data-v="' + esc(p.id) + '">Registrar visita ' + (n + 1) + '</button>';
if (podeRegistrar && n >= LV_SEMANAS) h += '<button class="g-btn g-btn--secondary g-btn--sm" data-a="lvEncerrar" data-v="' + esc(p.id) + '">Encerrar acompanhamento</button>';
if (gere && n < LV_SEMANAS) h += '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvEncerrar" data-v="' + esc(p.id) + '">Encerrar antes</button>';
if (gere) h += '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvTrocar" data-v="' + esc(p.id) + '">Trocar discípulo</button>';
h += '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvHistorico" data-v="' + esc(p.id) + '">Histórico</button>';
if (wa) h += '<a class="wa" href="' + wa + '" target="_blank" rel="noopener">WhatsApp</a>';
return h + '</div></div>';
}
function opcoesDiscipulos(g, sel, ignorarId) {
var ds = discipulosDoGC(g), vs = (db.voluntariosLV || []).filter(function (v) { return !ds.some(function (d) { return d.id === v.id; }); });
var op = function (d) {
  var n = lvCasasDe(d.id).filter(function (p) { return p.id !== ignorarId; }).length, cheio = n >= LV_CASAS;
  return '<option value="' + esc(d.id) + '"' + (cheio ? ' disabled' : '') + (sel === d.id ? ' selected' : '') + '>' + esc(d.nome) + ' (' + n + '/' + LV_CASAS + ' casas)' + (cheio ? ' — lotado' : '') + '</option>';
};
return '<option value="">— escolher quem vai visitar —</option>' + (ds.length ? '<optgroup label="Discípulos do GC">' + ds.map(op).join('') + '</optgroup>' : '') +
  (vs.length ? '<optgroup label="Voluntários do Lar de Vida">' + vs.map(op).join('') + '</optgroup>' : '');
}

/* ── aba Lar de Vida do GC (líder e discípulos) ── */
function rLar() {
var id = gcA(), g = gcPor(id), gere = pode('lvLiberar'), me = eu().id;
var pes = PES(id), c = lvContagem([id]);
var ac = pes.filter(function (p) { return p.lvStatus === 'acompanhando'; })
  .sort(function (a, b) { return (lvAtrasada(b) ? 1 : 0) - (lvAtrasada(a) ? 1 : 0) || lvVis(b).length - lvVis(a).length; });
var ag = lvAguardando(id), enc = pes.filter(function (p) { return p.lvStatus === 'encerrado'; })
  .sort(function (a, b) { return String(b.lvEncerradoEm).localeCompare(String(a.lvEncerradoEm)); });
var minhas = ac.filter(function (p) { return p.lvDiscipuloId === me; });
var h = (gere && !pode('lvVisitas') ? '<div class="g-alert g-alert--warning">O registro das visitas é feito pelo discípulo responsável por cada casa. Aqui você acompanha o andamento, libera novas casas e troca discípulos.</div>' : '') +
    '<div class="kpis">' + kpi(c.ac, 'Casas em acompanhamento', 'dk') + kpi(c.ag, 'Aguardando liberação') +
  kpi(c.at, 'Visitas atrasadas', c.at ? 'al' : '') + kpi(c.enc ? c.fic + '/' + c.enc : '—', 'Ficaram no GC/igreja') + '</div>';
carregarFaltas(false); h += blocoFaltas(id, true);   // GC-FALTAS-1: Lar de Vida aberto pelas faltas no GC
if (minhas.length || pode('lvVisitas')) {
  h += '<h2 class="g-section-title">Minhas casas · ' + minhas.length + ' de ' + LV_CASAS + '</h2>' + etqAuto('lv_convite_visita') + etqAuto('lv_visita_combinada');
  h += minhas.length ? minhas.map(function (p) { return lvCard(p, pode('lvVisitas'), gere); }).join('')
    : '<div class="g-card"><div class="g-empty">Nenhuma casa liberada para você ainda.<br>O líder do GC libera as visitas por aqui.</div></div>';
}
if (gere) {
  var ds = discipulosDoGC(g);
  h += '<div class="sec">Aguardando liberação (' + ag.length + ')</div>';
  if (!ds.length && ag.length) h += '<div class="g-alert g-alert--warning">Este GC ainda não tem discípulos no cadastro. Peça ao supervisor para incluí-los em <b>Editar GC</b>.</div>';
  h += ag.length ? ag.map(function (p) {
    var end = separarBairroCidade(p.bairro, p.cidade);
    return '<div class="g-card"><div class="row" style="padding:0;border:none">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) +
      (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div>' +
      '<div class="sb">' + esc([enderecoTexto(p), end.cidade].filter(Boolean).join(' · ') || 'endereço não informado') + (p.fone ? ' · ' + esc(p.fone) : '') + '</div></div>' +
      (p.origem ? '<span class="pill p-dour">' + esc(p.origem) + '</span>' : '') + '</div>' +
      (p.frequentaIgreja === 'Sim' ? '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">Frequenta: ' + esc(p.igrejaQual || 'outra igreja') + '</div>' : '') +
      (p.direcionadoPor ? '<div style="font-size:11.5px;color:var(--g-muted);margin-top:4px">Direcionado por ' + esc(p.direcionadoPor) + ' em ' + br(p.direcionadoEm) + '</div>' : '') +
      '<div class="g2"><div><label>Discípulo</label><select id="lvd-' + esc(p.id) + '">' + opcoesDiscipulos(g, '', '') + '</select></div>' +
      '<div><label>Início das visitas</label><input type="date" id="lvi-' + esc(p.id) + '" value="' + hoje() + '"></div></div><div class="gap"></div>' +
      '<button class="g-btn g-btn--primary g-btn--sm" data-a="lvLiberar" data-v="' + esc(p.id) + '">Liberar visitas</button></div>';
  }).join('') : '<div class="g-card"><div class="g-empty">Ninguém aguardando. Quem marcar “aceita visita” no cadastro aparece aqui.</div></div>';
}
/* LV-PERM-1 (03/12/2026): quem não libera casas vê só as suas ("Minhas casas"). A fila "Aguardando o líder liberar" e
   "Outras casas do GC" saíram para quem não é líder: o banco (LV_PERM_1) também deixou de enviar essas casas. O líder vê todas. */
var outros = gere ? ac : [];
if (outros.length) h += '<div class="sec">Em acompanhamento (' + outros.length + ')</div>' +
  outros.map(function (p) { return lvCard(p, p.lvDiscipuloId === me && pode('lvVisitas'), gere); }).join('');
if (gere && discipulosDoGC(g).length) {
  h += '<div class="sec">Casas por discípulo</div><div class="g-card">' + discipulosDoGC(g).map(function (d) {
    var n = lvCasasDe(d.id).length;
    return barra(esc(d.nome), n + '/' + LV_CASAS, 0).replace('width:0%', 'width:' + (n / LV_CASAS * 100) + '%' + (n >= LV_CASAS ? ';background:var(--vermelho)' : ''));
  }).join('') + '</div>';
}
if (enc.length) {
  h += '<div class="sec">Encerrados (' + enc.length + ')</div><div class="g-card">' + enc.slice(0, 15).map(function (p) {
    var real = lvVis(p).filter(function (x) { return x.realizada === 'Sim'; }).length;
    return '<div class="row cl" data-a="lvHistorico" data-v="' + esc(p.id) + '">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
      '<div class="sb">' + br(p.lvEncerradoEm) + ' · ' + real + ' de ' + LV_SEMANAS + ' visitas realizadas · ' + esc(p.lvDiscipuloNome || '') + '</div></div>' +
      '<span class="pill ' + (p.lvResultado === 'Ficou' ? 'p-verde' : 'p-cinza') + '">' + esc(p.lvResultado || '—') + '</span></div>';
  }).join('') + '</div>';
}
h += '<div class="meta">Cada discípulo acompanha até ' + LV_CASAS + ' casas, com uma visita por semana durante ' + LV_SEMANAS + ' semanas.<br>' +
  'Verde = visita feita e pessoa em casa · amarelo = não estava · vermelho = não realizada ou semana sem registro.</div>';
return h;
}
function lvLiberar(pid) {
var p = pessoaPor(pid), g = gcPor(gcA()), sel = $('lvd-' + pid) ? $('lvd-' + pid).value : '';
if (!p) return;
if (!sel) return toast('Escolha quem vai visitar (discípulo ou voluntário do Lar de Vida).');
if (!ehDecisor() && !p.excecaoPor && !gcCompativel(g, p)) return toast('Não foi possível liberar: ' + motivoIncompat(g, p), 7000);
if (lvCasasDe(sel).length >= LV_CASAS) return toast('Este discípulo já tem ' + LV_CASAS + ' casas.');
p.lvStatus = 'acompanhando'; p.lvDiscipuloId = sel; p.lvDiscipuloNome = nomeResponsavelLV(g, sel);
p.lvInicio = ($('lvi-' + pid) && $('lvi-' + pid).value) || hoje(); p.lvLiberadoPor = eu().nome; p.lvVisitas = [];
p.lvResultado = ''; p.lvEncerradoEm = ''; p.lvObsFinal = '';
p.updatedAt = agora(); p._pend = true;
salvarDB(); render(); sincAuto();
toast('Visitas liberadas para ' + pri(p.lvDiscipuloNome) + ' ✓ — 1ª visita até ' + br(lvPrazo(p)), 4000);
}
function lvTrocar(pid) {
var p = pessoaPor(pid), g = gcPor(p ? p.gcId : '');
if (!p) return;
abrirModal('<h2 class="g-h2">Trocar discípulo</h2><div class="g-sm g-muted">' + esc(p.nome) + ' · atual: ' + esc(p.lvDiscipuloNome || '—') + '</div>' +
  '<label>Novo discípulo</label><select id="lv-novo">' + opcoesDiscipulos(g, p.lvDiscipuloId, p.id) + '</select>' +
  '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">As visitas já registradas continuam no histórico.</div><div style="height:14px"></div>' +
  '<button class="g-btn g-btn--primary" data-a="lvConfirmarTroca" data-v="' + esc(pid) + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function lvConfirmarTroca(pid) {
var p = pessoaPor(pid), sel = $('lv-novo').value, g = gcPor(p.gcId);
if (!sel) return toast('Escolha o discípulo.');
if (sel !== p.lvDiscipuloId && lvCasasDe(sel).length >= LV_CASAS) return toast('Este discípulo já tem ' + LV_CASAS + ' casas.');
p.lvDiscipuloId = sel; p.lvDiscipuloNome = nomeResponsavelLV(g, sel); p.updatedAt = agora(); p._pend = true;
salvarDB(); fechar(); render(); sincAuto(); toast('Discípulo alterado ✓');
}
function lvRegistrar(pid) {
var p = pessoaPor(pid); if (!p) return;
var n = lvVis(p).length + 1;
abrirModal('<h2 class="g-h2">Visita ' + n + ' de ' + LV_SEMANAS + '</h2><div class="g-sm g-muted">' + esc(p.nome) + ' · ' + esc(separarBairroCidade(p.bairro, p.cidade).bairro) + '</div>' +
  '<label>Data da visita</label><input type="date" id="lv-data" value="' + hoje() + '">' +
  '<label>A visita foi realizada?</label><select id="v-real">' + opts([['Sim', 'Sim'], ['Não', 'Não']], 'Sim') + '</select>' +
  '<div id="lv-estavawrap"><label>A pessoa estava em casa?</label><select id="lv-estava">' + opts([['Sim', 'Sim'], ['Não', 'Não']], 'Sim') + '</select></div>' +
  '<label>Observações</label><textarea id="lv-obs" rows="3" placeholder="Como foi a conversa, pedidos de oração, motivo de não ter acontecido, próximos passos..."></textarea>' +
  '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="lvSalvarVisita" data-v="' + esc(pid) + '">Registrar visita</button><div class="gap"></div>' +
  '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function lvSalvarVisita(pid) {
var p = pessoaPor(pid); if (!p) return;
var v = lvVis(p).slice(), real = $('v-real').value;
v.push({ sem: v.length + 1, data: $('lv-data').value || hoje(), realizada: real, estava: real === 'Sim' ? $('lv-estava').value : '',
         obs: $('lv-obs').value.trim(), por: eu().nome, em: agora() });
p.lvVisitas = v; p.updatedAt = agora(); p._pend = true;
salvarDB(); fechar(); sincAuto();
if (v.length >= LV_SEMANAS) { render(); toast('7ª visita registrada. Agora encerre o acompanhamento.', 3500); lvEncerrar(pid); }
else { render(); toast('Visita ' + v.length + ' de ' + LV_SEMANAS + ' registrada ✓'); }
}
function lvEncerrar(pid) {
var p = pessoaPor(pid); if (!p) return;
var v = lvVis(p), real = v.filter(function (x) { return x.realizada === 'Sim'; }).length, estava = v.filter(function (x) { return x.estava === 'Sim'; }).length;
abrirModal('<h2 class="g-h2">Encerrar Lar de Vida</h2><div class="g-sm g-muted">' + esc(p.nome) + '</div>' +
  '<div class="mini"><div><b>' + v.length + '</b><span>registros</span></div><div><b>' + real + '</b><span>realizadas</span></div>' +
  '<div><b>' + estava + '</b><span>em casa</span></div><div><b>' + br(p.lvInicio) + '</b><span>início</span></div></div>' +
  (v.length < LV_SEMANAS ? '<div class="g-alert g-alert--warning">Ainda faltam ' + (LV_SEMANAS - v.length) + ' visita(s). Encerre antes só se o acompanhamento não puder continuar.</div>' : '') +
  '<label>A pessoa permaneceu na igreja / no GC?</label><select id="v-res">' +
  opts([['Ficou', 'Sim — passar status de visitante para Ativo'], ['Não ficou', 'Não'], ['Mudou-se', 'Mudou-se'], ['Desistiu', 'Pediu para não receber mais visitas']], 'Ficou') + '</select>' +
  '<label>Observação final</label><textarea id="lv-obsfim" rows="2"></textarea><div style="height:14px"></div>' +
  '<button class="g-btn g-btn--primary" data-a="lvConfirmarEncerrar" data-v="' + esc(pid) + '">Encerrar acompanhamento</button><div class="gap"></div>' +
  '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function lvConfirmarEncerrar(pid) {
var p = pessoaPor(pid); if (!p) return;
var res = $('v-res').value;
p.lvStatus = 'encerrado'; p.lvResultado = res; p.lvObsFinal = $('lv-obsfim').value.trim(); p.lvEncerradoEm = hoje();
if (res === 'Ficou') { p.status = 'Ativo'; if (!p.jornada || p.jornada === JV()) p.jornada = JP(); }
p.updatedAt = agora(); p._pend = true;
salvarDB(); fechar(); render(); sincAuto();
toast(res === 'Ficou' ? nomeChamado(p) + ' agora está Ativo ✓' : 'Acompanhamento encerrado');
}
function lvHistorico(pid) {
var p = pessoaPor(pid); if (!p) return;
var v = lvVis(p);
abrirModal('<h2 class="g-h2">' + esc(p.nome) + '</h2><div style="margin:4px 0 8px">' + (p.origem ? '<span class="g-badge g-badge--coral">' + esc(p.origem) + '</span>' : '') + lvResumoPill(p) + '</div>' +
  '<div class="sb" style="font-size:12.5px;color:var(--g-muted);line-height:1.6">GC: ' + esc(gcNome(p.gcId)) + ' · Discípulo: ' + esc(p.lvDiscipuloNome || '—') +
  (p.lvLiberadoPor ? '<br>Liberado por ' + esc(p.lvLiberadoPor) + ' · início ' + brCompleto(p.lvInicio) : '') +
  (p.direcionadoPor ? '<br>Direcionado por ' + esc(p.direcionadoPor) + ' em ' + brCompleto(p.direcionadoEm) : '') + '</div>' +
  lvDots(p) + '<div class="g-card" style="box-shadow:none;border:1px solid var(--g-line)">' + (v.length ? v.map(function (x) {
    return '<div class="row" style="align-items:flex-start"><div class="av" style="font-size:12px">' + x.sem + 'ª</div><div class="info"><div class="nm" style="white-space:normal">' + br(x.data) + ' — ' +
      (x.realizada === 'Sim' ? 'realizada' + (x.estava === 'Sim' ? ', em casa' : ', não estava') : 'não realizada') + '</div>' +
      '<div class="sb">' + (x.obs ? esc(x.obs) + '<br>' : '') + 'por ' + esc(x.por || '') + '</div></div></div>';
  }).join('') : '<div class="g-empty">Nenhuma visita registrada ainda.</div>') + '</div>' +
  (p.lvStatus === 'encerrado' ? '<div class="g-alert g-alert--warning">Encerrado em ' + brCompleto(p.lvEncerradoEm) + ' · resultado: <b>' + esc(p.lvResultado) + '</b>' + (p.lvObsFinal ? '<br>' + esc(p.lvObsFinal) : '') + '</div>' : '') +
  '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}

/* ── aba Lar de Vida do Gerenciador (supervisor, pastor, master) ── */
var filtroLvFila = 'todos';   // GCS-2: supervisor pode ver só os visitantes encaminhados a ele
function rLVGer() {
var fila = lvFila(), gcs = GCSativos(), c = lvContagem(gcs.map(function (g) { return g.id; }));
var nomeUsr = {}; (db.equipe || []).forEach(function (u) { nomeUsr[u.id] = u.nome; });
var h = '<button class="g-btn g-btn--secondary" data-a="lvNovoModal">+ Cadastrar visitante da igreja</button><div class="gap"></div>' +
  '<div class="kpis">' + kpi(fila.length, 'Visitantes da igreja sem GC', fila.length ? 'al' : 'dk') + kpi(c.ac, 'Casas em acompanhamento') +
  kpi(c.ag, 'Aguardando o líder liberar') + kpi(c.at, 'Visitas atrasadas', c.at ? 'al' : '') + '</div>';
var doPastor = fila.filter(function (p) { return p.supRespId === PASTOR; });
if (ehDecisor() && doPastor.length) h += '<div class="g-alert g-alert--danger"><b>' + doPastor.length + ' visitante(s) na fila do pastor</b> — sem GC compatível, GC sem supervisor ou devolvidos pelo supervisor. Decida o GC abaixo.</div>';
var meusFila = ehDecisor() ? fila : fila.filter(function (p) { return p.supRespId && p.supRespId === eu().id; });
var chipsFila = !ehDecisor() && meusFila.length < fila.length;
if (chipsFila && filtroLvFila === 'meus') fila = meusFila;
h += '<h2 class="g-section-title">' + (ehDecisor() ? 'Direcionar ao GC (' + fila.length + ')' : 'Encaminhados a você (' + fila.length + ')') + '</h2>';
if (chipsFila) h += '<div class="gcx-chips">' + [['todos', 'Todos', lvFila().length], ['meus', 'Só os encaminhados a mim', meusFila.length]].map(function (x) {
  return '<button data-a="filtroLvFila" data-v="' + x[0] + '" class="' + (filtroLvFila === x[0] ? 'on' : '') + '">' + x[1] + ' <i>' + x[2] + '</i></button>'; }).join('') + '</div>';
if (!fila.length) h += '<div class="g-card"><div class="g-empty">' + (ehDecisor() ? 'Nenhum visitante da igreja aguardando direcionamento.' : 'Nenhum visitante encaminhado a você agora.<br>Os visitantes chegam aqui sozinhos quando o GC compatível mais próximo é um dos seus.') + '</div></div>';
fila.sort(function (a, b) { return (a.supRespId === PASTOR ? 0 : 1) - (b.supRespId === PASTOR ? 0 : 1) || (a.aceitaVisita === 'Sim' ? 0 : 1) - (b.aceitaVisita === 'Sim' ? 0 : 1) || String(a.prim).localeCompare(String(b.prim)); });
fila.forEach(function (p) {
  var end = separarBairroCidade(p.bairro, p.cidade), opG = opcoesGCDirecionar(p, p.gcSugeridoId);
  var enc = p.supRespId === PASTOR ? '<div class="g-alert g-alert--danger" style="margin:10px 0 0"><b>Fila do pastor:</b> ' + esc(p.filaMotivo || 'decisão do pastor') + '</div>'
    : p.supRespId ? '<div style="font-size:12px;color:var(--g-success-ink);margin-top:6px"><b>Encaminhado a:</b> ' + esc(p.supRespNome || 'supervisor') + (p.gcSugeridoId ? ' · GC sugerido: ' + esc(gcNome(p.gcSugeridoId)) : '') + '</div>'
    : '<div style="font-size:12px;color:var(--g-muted);margin-top:6px">Encaminhamento em cálculo — sincronize.</div>';
  h += '<div class="g-card"><div class="row" style="padding:0;border:none">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) +
    (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div>' +
    '<div class="sb">' + esc(p.sexo || 'sexo não informado') + (idadeDe(p) !== null ? ' · ' + idadeDe(p) + ' anos' : '') + ' · ' +
      esc([enderecoTexto(p), end.cidade].filter(Boolean).join(' · ') || 'endereço não informado') + (p.fone ? ' · ' + esc(p.fone) : '') + '</div></div>' +
    '<span class="pill ' + (p.aceitaVisita === 'Sim' ? 'p-verde' : 'p-cinza') + '">' + (p.aceitaVisita === 'Sim' ? 'aceita visita' : 'sem visita') + '</span></div>' +
    (+p.visitasIgreja >= 2 ? '<div style="margin-top:6px"><span class="g-badge g-badge--danger">' + p.visitasIgreja + ' visitas ao culto sem GC</span></div>' : '') +
    '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px;line-height:1.5">' + esc(p.origem || 'visita igreja') + ' · cadastrado em ' + br(p.prim) +
    (p.criadoPor && nomeUsr[p.criadoPor] ? ' por ' + esc(nomeUsr[p.criadoPor]) : '') +
    (p.frequentaIgreja === 'Sim' ? ' · frequenta ' + esc(p.igrejaQual || 'outra igreja') : '') + (p.obs ? '<br><i>"' + esc(p.obs) + '"</i>' : '') + '</div>' +
    (p.matchId ? '<div class="g-alert g-alert--warning" style="margin:10px 0 0;border-left-color:var(--azul);background:var(--g-cloud);color:var(--pri)">Possível cadastro já existente: <b>' + esc(p.matchInfo || '') + '</b>' +
      '<div style="display:flex;gap:7px;margin-top:8px;flex-wrap:wrap"><button class="g-btn g-btn--primary g-btn--sm" data-a="lvVincularFila" data-v="' + esc(p.id) + '">É a mesma pessoa — avisar o GC</button>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvNaoEMesma" data-v="' + esc(p.id) + '">Não é</button></div></div>' : '') +
    enc +
    '<label>GC (compatíveis pelo sexo e idade, mais próximos primeiro)</label><select id="lvg-' + esc(p.id) + '">' + opG.html + '</select>' + geoCasaTexto(p) +
    (!opG.comp ? '<div style="font-size:11.5px;color:var(--g-warning-ink);margin-top:5px">' + (!p.sexo ? 'Sexo não informado — edite o cadastro.' : ehDecisor() ? 'Nenhum GC compatível. Escolha uma exceção ou cadastre o GC adequado.' : 'Nenhum dos seus GCs é compatível — devolva ao pastor.') + '</div>' : '') +
    '<div class="gap"></div>' +
    '<div class="acoes"><button class="g-btn g-btn--primary g-btn--sm" data-a="lvDirecionar" data-v="' + esc(p.id) + '">Direcionar</button>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="lvEditar" data-v="' + esc(p.id) + '">Editar cadastro</button></div>' +
    (!ehDecisor() ? '<div class="gap"></div><button class="g-btn g-btn--danger g-btn--sm" data-a="lvDevolver" data-v="' + esc(p.id) + '" style="width:100%">Devolver ao pastor</button>'
      : p.supRespId === PASTOR && p.filaMotivo && /^Devolvido/.test(p.filaMotivo) ? '<div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-a="lvReencaminhar" data-v="' + esc(p.id) + '" style="width:100%">Reencaminhar automaticamente</button>' : '') + '</div>';
});
h += '<h2 class="g-section-title">Lar de Vida por GC</h2><div class="g-card" style="padding:8px 10px;overflow-x:auto">';
h += gcs.length ? '<table class="tbl"><tr><th>GC</th><th style="text-align:right">Aguard.</th><th style="text-align:right">Visitas</th><th style="text-align:right">Atras.</th><th style="text-align:right">Ficaram</th></tr>' +
  gcs.map(function (g) {
    var x = lvContagem([g.id]);
    return '<tr class="cl" data-a="lvAbrirGC" data-v="' + esc(g.id) + '"><td><b>' + esc(g.nome) + '</b><div style="font-size:10.5px;color:var(--g-muted)">' + discipulosDoGC(g).length + ' discípulo(s)</div></td>' +
      '<td class="n">' + x.ag + '</td><td class="n">' + x.ac + '</td><td class="n" style="color:' + (x.at ? 'var(--vermelho)' : 'var(--g-muted)') + '">' + x.at + '</td>' +
      '<td class="n">' + (x.enc ? x.fic + '/' + x.enc : '—') + '</td></tr>';
  }).join('') + '</table><div style="font-size:10.5px;color:var(--g-muted);margin-top:8px">Toque num GC para abrir o Lar de Vida dele.</div>'
  : '<div class="g-empty">Nenhum GC.</div>';
return h + '</div>';
}
function lvDirecionar(pid) {
var p = pessoaPor(pid), el = $('lvg-' + pid), sel = el ? el.value : '';
if (!p) return;
if (!sel) return toast('Escolha o GC.');
var g = gcPor(sel);
if (!gcCompativel(g, p)) {
  if (!ehDecisor()) return toast('GC incompatível com a pessoa (sexo/idade).', 4500);
  if (!confirm('EXCEÇÃO: ' + g.nome + ' não segue a regra (sexo/idade) para ' + p.nome + '.\nDirecionar mesmo assim? Fica registrado na auditoria.')) return;
  p.excecaoPor = eu().nome + ' em ' + hoje();
}
p.supRespId = ''; p.supRespNome = ''; p.filaMotivo = ''; p.gcSugeridoId = '';
p.gcId = sel; p.direcionadoPor = eu().nome; p.direcionadoEm = hoje();
if (!p.prim) p.prim = hoje();
lvAjustarPendencia(p);
p.updatedAt = agora(); p._pend = true;
salvarDB(); render(); sincAuto();
toast(nomeChamado(p) + ' direcionado(a) ao ' + gcNome(sel) + (p.aceitaVisita === 'Sim' ? ' — o líder já pode liberar as visitas' : ''), 4000);
}

function lvDevolver(pid) {
var p = pessoaPor(pid); if (!p) return;
gPedirTexto({ texto: 'Devolver ' + p.nome + ' ao pastor. Motivo (opcional):', valor: '' }).then(function (m) {   // PROMPT-1
if (m === null) return;
lvDevolverEnviar(p, m);
});
}
function lvDevolverEnviar(p, m) {   // PROMPT-1: resto do lvDevolver(), depois do motivo
p.supRespId = PASTOR; p.supRespNome = 'Pastor'; p.filaMotivo = 'Devolvido por ' + eu().nome + (m.trim() ? ': ' + m.trim() : '');
p.updatedAt = agora(); p._pend = true;
if (cfg.token === 'supabase-v39' && v39Uuid(p.id)) v39RpcApp('v39_gc_routing_return', { p_church_id: cfg.usuario.igrejaId, p_person_id: p.id, p_motivo: m.trim() || null })   // ENCAMINHA-GC-1
  .catch(function (e) { console.warn('[2Gather][encaminhamento] devolver', e); toast('Não foi possível registrar a devolução no servidor. Tente de novo.', 5000); });
salvarDB(); render(); sincAuto(); toast('Devolvido ao pastor ✓');
}
function lvReencaminhar(pid) {
var p = pessoaPor(pid); if (!p) return;
p.supRespId = ''; p.supRespNome = ''; p.filaMotivo = ''; p.updatedAt = agora(); p._pend = true;
if (cfg.token === 'supabase-v39' && v39Uuid(p.id)) {   // ENCAMINHA-GC-1: o banco recalcula
  salvarDB(); render(); toast('Reencaminhando ao supervisor do GC compatível mais próximo...');
  return v39RpcApp('v39_gc_routing_reroute', { p_church_id: cfg.usuario.igrejaId, p_person_id: p.id })
    .catch(function (e) { console.warn('[2Gather][encaminhamento] reencaminhar', e); toast('Não foi possível reencaminhar agora. Tente de novo.', 5000); })
    .then(function () { sincronizar(false); });
}
salvarDB(); sincronizar(false); toast('Reencaminhando ao supervisor do GC compatível mais próximo...');
}

/* ── cadastro de visitante da igreja (voluntário e gestores) ── */
function lvForm(p) {
var g = function (k, d) { return esc(p ? (p[k] || '') : (d || '')); };
var end = separarBairroCidade(p ? p.bairro : '', p ? p.cidade : '');
return '<div class="g-steps"><section class="g-card g-step"><h3 class="g-h3 g-step__t"><span class="g-step__n" aria-hidden="true">1</span>Quem é</h3>' +   // DS-5: cadastro em 2 passos (todos os campos visíveis)
  campoFotoPessoa(p ? p.id : '') + '<label>Nome completo *</label><input id="v-nome" value="' + g('nome') + '">' +
  '<label>Como gostaria de ser chamado(a) / apelido</label><input id="v-apelido" value="' + g('apelido') + '" placeholder="Ex.: Juninho, Dona Cida">' +
  '<div class="g2"><div><label>WhatsApp</label><input id="v-fone" type="tel" inputmode="numeric" value="' + g('fone') + '"></div>' +
  '<div><label>Nascimento</label><input id="v-nasc" type="date" value="' + g('nasc') + '"></div></div>' +
  campoSexo('v', p, '', true) +
  '<div class="g-hint">Define o GC indicado: masculino → GC de homens, feminino → GC de mulheres.</div>' +
  '</section><section class="g-card g-step"><h3 class="g-h3 g-step__t"><span class="g-step__n" aria-hidden="true">2</span>Onde mora e como chegou</h3>' +
  '<label>CEP <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label><input id="v-cep" inputmode="numeric" maxlength="9" placeholder="00000-000" value="' + esc(mascaraCep(p ? p.cep : '')) + '">' +
  '<div id="v-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
  camposEndereco('v', p, '') +
  '<div class="g2"><div>' + campoBairro('v', end.bairro, true, '') + '</div>' +
  '<div><label>Cidade</label><input id="v-cidade" value="' + esc(end.cidade || cidadeIgreja()) + '"></div></div>' +
  '<div class="g-hint">O bairro é usado para encaminhar ao GC mais próximo.</div>' +
  camposIgrejaVisita('v', p, '') +
  campoCanal('v', p, '') +
  '<div>' +
  '<div><label>Convidado por</label><input id="v-conv" value="' + g('conv') + '"></div></div>' +
  (!p && lvModoCad === 'membro' ? campoJornadaCad('v', JM(), '') : '') +   // GC-VIS-1: jornada no cadastro do Membro sem GC (opcional)
  camposConsent('v', p, '') +
  '<label>Observações</label><textarea id="v-obs" rows="2" placeholder="Pedido de oração, melhor horário para visita...">' + g('obs') + '</textarea></section></div>';
}
/* GC-VIS-1: etapa da jornada (já vem preenchida) + informações da jornada na igreja (opcional, uma linha).
   comSoGC: caixa "Vai só no GC" (só no cadastro feito dentro do GC). Nada aqui é obrigatório: o cadastro continua com os mesmos passos. */
function campoJornadaCad(px, jor, obs, dis, comSoGC, soGC) {
  dis = dis || '';
  return '<label>Etapa da jornada</label><select id="' + px + '-jornada"' + dis + '>' + opts(ETAPAS.map(function (e) { return [e, e]; }), jor || '') + '</select>' +
    (comSoGC ? '<label class="g-check" style="display:flex;gap:8px;align-items:center;margin-top:10px;font-weight:600"><input type="checkbox" id="' + px + '-sogc"' + (soGC ? ' checked' : '') + dis + ' style="width:auto;margin:0"> Vai só no GC (ainda não começou a jornada na igreja)</label>' : '') +
    '<label>Informações da jornada na igreja <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label>' +
    '<input id="' + px + '-jornadaobs" maxlength="500" value="' + esc(obs || '') + '" placeholder="Ex.: batizado em 2019, fez o curso de membros"' + dis + '>';
}
function lvAbrirForm(pid) {
var p = pid ? pessoaPor(pid) : null;
if (p && travaLgpd(p)) return toast(msgTravaLgpd(travaLgpd(p)), 5500);                        // QA63R-04
if (p && !podeAlterarPessoa(p)) return toast('Somente secretaria, pastor ou master alteram este cadastro. Quem cadastrou pode corrigir nas primeiras ' + EDICAO_HORAS + ' horas.', 5500);
lvModoCad = 'visitante'; fotoNovaP = null;   // LV-RASC-1: a foto escolhida no cadastro da aba Visitantes não vai para o cadastro editado
abrirModal('<h2 class="g-h2">' + (p ? 'Editar visitante' : 'Visitante da igreja') + '</h2><span class="g-badge g-badge--warning">visita igreja</span>' + lvForm(p) +
  '<div class="g-actions g-actions--form"><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>' +
  '<button class="g-btn g-btn--primary" data-a="' + (p ? 'lvSalvarEd' : 'lvSalvarNovo') + '" data-v="' + esc(pid || '') + '">Salvar</button></div>');
}
var lvPendente = null;
function lvSalvarForm(pid, forcar) {
var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
if (!pid && !forcar && $('v-nome')) {
  if (lvModoCad === 'visitante' && !cadastroForaDaJanela() && !eventoAbertoAgora()) { render(); return toast(msgBloqueioCadastro(), 6000); }
  if (!v('v-nome')) return toast('Informe o nome.');
  if (!v('v-sexo')) return toast('Informe o sexo — ele define o GC indicado (homens ou mulheres).');
  if (!v('v-bairro')) return toast('Informe o bairro — ele define o GC mais próximo.');
  var errV = validarConsent('v', true); if (errV) return toast(errV, 4500);
  var campos = {};
  ['v-nome', 'v-apelido', 'v-fone', 'v-nasc', 'v-cep', 'v-bairro', 'v-cidade', 'v-freqig', 'v-igreja', 'v-aceita', 'v-canal', 'v-canaloutro', 'v-conv', 'v-obs',
   'v-sexo', 'v-endereco', 'v-numero', 'v-complemento', 'v-gc', 'v-consent', 'v-resp', 'v-jornada', 'v-jornadaobs'].forEach(function (k) { campos[k] = v(k); });
  campos._modo = lvModoCad;
  carregando(true, 'Consultando a base dos GCs...');
  chamar('checarPessoa', { nome: campos['v-nome'], fone: campos['v-fone'], nasc: campos['v-nasc'] }).then(function (r) {
    carregando(false);
    if (!r.itens || !r.itens.length) { lvPendente = campos; lvSalvarForm(null, true); return; }
    lvPendente = campos;
    if (campos._modo === 'membro') {
      abrirModal('<h2 class="g-h2">Esta pessoa já está cadastrada?</h2><div style="font-size:13px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">Encontramos cadastro parecido com <b>' + esc(campos['v-nome']) + '</b>:</div>' +
        r.itens.map(function (x) {
          return '<div class="g-card" style="box-shadow:none;border:1.5px solid var(--g-line)"><div class="nm" style="font-weight:800">' + esc(x.nome) + '</div>' +
            '<div class="sb" style="font-size:12px;color:var(--g-muted);margin-top:3px">' + esc(x.gc) + (x.lider ? ' · líder ' + esc(x.lider) : '') + ' · ' + esc(x.tipo) + ' · ' + esc(x.status) +
            (x.mesmoFone ? ' · <b style="color:var(--verde)">mesmo telefone</b>' : '') + '</div></div>';
        }).join('') +
        '<div class="g-alert g-alert--warning">Se for a mesma pessoa, ela já está na base e não precisa de novo cadastro.</div>' +
        (r.itens.some(function (x) { return x.forte; }) ? '' : '<button class="g-btn g-btn--outline" data-a="lvForcarNovo">Não é — cadastrar e direcionar mesmo assim</button><div class="gap"></div>') +
        '<button class="g-btn g-btn--primary" data-a="lvMesmaPessoa">É a mesma pessoa — não cadastrar</button>');   // LV-RASC-1: limpa o formulário (antes só fechava e os dados ficavam para o próximo cadastro)
      return;
    }
    var forte = r.itens.some(function (x) { return x.forte; });
    abrirModal('<h2 class="g-h2">Esta pessoa já está cadastrada?</h2>' +
      '<div style="font-size:13px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">Encontramos ' + (r.itens.length > 1 ? 'cadastros parecidos' : 'um cadastro parecido') +
      ' com <b>' + esc(campos['v-nome']) + '</b>' + (campos['v-fone'] ? ' (' + esc(campos['v-fone']) + ')' : '') + ':</div>' +
      blocoCorrespondencias(r.itens, function (x) {
        return (x.visitaIgrejaEm ? '<div style="font-size:11.5px;color:var(--pri);margin-top:4px">1ª visita ao culto em ' + br(x.visitaIgrejaEm) + '</div>' : '') +
          '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--sm" data-a="lvVincular" data-v="' + esc(x.id) + '">É esta pessoa — registrar ' + ((x.visitasIgreja || 0) + 1) + 'ª visita ao culto</button>';
      }) +      (forte ? '<div class="g-alert g-alert--danger">Há um cadastro igual (mesmo nome e telefone/nascimento). Registre a visita no cadastro existente — não é possível cadastrar de novo.</div>'
             : '<button class="g-btn g-btn--outline" data-a="lvForcarNovo">Não é — cadastrar como novo visitante</button><div class="gap"></div>') +
      '<button class="g-btn g-btn--outline" data-a="fechar">Voltar ao formulário</button>');
  }).catch(function () { carregando(false); lvPendente = campos; lvSalvarForm(null, true); });
  return;
}
if (forcar && lvPendente) v = function (id) { return String(lvPendente[id] == null ? '' : lvPendente[id]).trim(); };
if (!v('v-nome')) return toast('Informe o nome.');
if (!v('v-sexo')) return toast('Informe o sexo — ele define o GC indicado (homens ou mulheres).');
if (!v('v-bairro')) return toast('Informe o bairro — ele define o GC mais próximo.');
var modo = forcar && lvPendente ? (lvPendente._modo || 'visitante') : (pid ? 'visitante' : lvModoCad);
var ant = pid ? pessoaPor(pid) : null, o = {};
if (ant && travaLgpd(ant)) { lvPendente = null; return toast(msgTravaLgpd(travaLgpd(ant)), 5500); }   // QA63R-04
if (ant) for (var k in ant) o[k] = ant[k];
else if (modo === 'membro') {
  // ENCAMINHA-GC-1 (decisão do Diogo, 30/11): sem escolha de GC no cadastro; o sistema sugere o GC e o supervisor libera
  o.id = 'p' + Date.now() + Math.floor(Math.random() * 1000); o.tipo = 'Membro'; o.status = 'Ativo'; o.gcId = '';
  o.origem = 'membro igreja'; o.prim = hoje(); o.jornada = v('v-jornada') || JM(); o.jornadaObs = v('v-jornadaobs'); o.criadoPor = eu().id; o.deleted = false; o.lvStatus = '';   // GC-VIS-1
}
else {
  o.id = 'p' + Date.now() + Math.floor(Math.random() * 1000); o.tipo = 'Visitante'; o.status = 'Em visita'; o.gcId = '';
  o.origem = 'visita igreja'; o.prim = hoje(); o.jornada = JV(); o.criadoPor = eu().id; o.deleted = false;
}
o.nome = v('v-nome'); o.apelido = v('v-apelido'); o.fone = v('v-fone'); o.nasc = v('v-nasc'); o.cep = mascaraCep(v('v-cep'));
o.bairro = v('v-bairro'); o.cidade = v('v-cidade'); o.frequentaIgreja = v('v-freqig'); o.igrejaQual = o.frequentaIgreja === 'Sim' ? v('v-igreja') : '';
o.aceitaVisita = v('v-aceita'); o.canal = v('v-canal'); o.canalOutro = o.canal === 'Outros' ? v('v-canaloutro') : ''; o.conv = v('v-conv'); o.obs = v('v-obs');
if (pid && $('v-consent')) { var errE = validarConsent('v', false); if (errE) return toast(errE, 4500); }
aplicarConsent(o, v('v-consent'), v('v-resp'));
o.sexo = v('v-sexo'); o.endereco = v('v-endereco'); o.numero = v('v-numero'); o.complemento = v('v-complemento');
if (!ant) {
  var evA = eventoAbertoAgora();
  if (modo === 'visitante' && !cadastroForaDaJanela() && !evA) { lvPendente = null; render(); return toast(msgBloqueioCadastro(), 6000); }
  if (evA) { o.eventoId = evA.id; if (modo === 'visitante') o.prim = evA.data; }
  o.cadastradoEm = agora();   // CAD-VIS-1: hora em que foi feito no aparelho; o banco aceita o envio sem sinal até 72 h depois se ela cair na janela do culto
}
o.updatedAt = agora(); o._pend = true;
aplicarFotoNova(o.id);
if (modo !== 'membro') lvAjustarPendencia(o);
db.pessoas = db.pessoas.filter(function (x) { return x.id !== o.id; }).concat([o]);
lvPendente = null;
if (!ant && cfg.aba === 'lvnovo') lvRascDescartar = modo;   // LV-RASC-1: salvo, o próximo cadastro começa vazio
if ($('v-nome') && !ant && cfg.aba === 'lvnovo') ['v-nome', 'v-apelido', 'v-fone', 'v-nasc', 'v-cep', 'v-endereco', 'v-numero', 'v-complemento', 'v-bairro', 'v-obs', 'v-conv'].forEach(function (k) { if ($(k)) $(k).value = ''; });
salvarDB(); fechar(); render(); sincronizar(false);
if (!ant && window.G2_KIDS && typeof G2_KIDS.aposCadastroVisitante === 'function') { try { G2_KIDS.aposCadastroVisitante(o); } catch (eK) { /* segue */ } }   // KIDS-5: volta ao Kids
lvGCManual = false;
toast(ant ? 'Cadastro atualizado ✓' : modo === 'membro' ? nomeChamado(o) + ' cadastrado(a) ✓ — segue para o supervisor do GC mais compatível analisar e liberar'
  : nomeChamado(o) + ' cadastrado(a) ✓ — segue para o supervisor direcionar ao GC', 4200);
}
/* VISITA-IGREJA-1: "É esta pessoa — registrar Nª visita ao culto" grava no banco (app.v39_registrar_visita_igreja: presença de visitante
   no culto liberado, mesma trava de horário do cadastro novo; avisa o líder do GC). Antes a ação 'visitaIgreja' não existia na v39
   ("Acao v39 nao mapeada"). Cadastro duplicado ainda não enviado sai só do aparelho; já gravado no banco não é apagado. */
function lvVincular(mid, descartarId) {
  var ev = eventoAbertoAgora();
  if (!ev && !cadastroForaDaJanela()) { toast(msgBloqueioCadastro(), 5000); return; }
  carregando(true, 'Registrando...');
  var doForm = !descartarId && lvPendente ? (lvPendente._modo || 'visitante') : '';   // LV-RASC-1: veio do formulário de cadastro
  chamar('visitaIgreja', { pessoaId: mid, data: hoje(), eventoId: ev ? ev.id : '', descartarId: descartarId || '' }).then(function (r) {
    if (doForm && cfg.aba === 'lvnovo') lvRascDescartar = doForm;   // visita registrada na pessoa existente: o próximo cadastro começa vazio
    lvPendente = null; fechar();
    if (descartarId && !v39Uuid(descartarId)) db.pessoas = db.pessoas.filter(function (p) { return p.id !== descartarId; });
    var p = pessoaPor(mid);
    if (p && r.visitasIgreja != null) { p.visitasIgreja = +r.visitasIgreja || 0; p.visitaIgrejaEm = r.visitaIgrejaEm || ''; p.visitasIgrejaDatas = r.visitasIgrejaDatas || []; }
    if (p && r.soGC) p.soGC = false;   // GC-VIS-1: veio ao culto, deixa de ser "só no GC" (o banco já mudou)
    salvarDB(); render(); sincronizar(false);
    toast(r.jaHoje ? 'A visita deste culto já estava registrada.' : (r.soGC ? '1ª visita à igreja de quem ia só no ' + r.gc + ' ✓' : r.visitas + 'ª visita ao culto registrada ✓') +
      (+r.avisados > 0 ? ' — o líder do ' + r.gc + ' foi avisado' : r.gc ? ' (' + r.gc + ')' : ''), 5000);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function lvNaoEMesma(pid) {
  var p = pessoaPor(pid); if (!p) return;
  p.matchId = ''; p.matchInfo = ''; p.updatedAt = agora(); p._pend = true;
  salvarDB(); render(); sincAuto(); toast('Ok, mantido como novo visitante');
}
var lvModoCad = 'visitante', lvGCManual = false;
/** Situação do cadastro de visitantes agora: aberto, ainda vai abrir hoje, já encerrou ou sem evento. */
function situacaoCadastro() {
  var ab = eventoAbertoAgora();
  if (ab) return { s: 'aberto', ev: ab };
  var d = new Date(), m = d.getHours() * 60 + d.getMinutes(), hj = eventosHoje(), prox = null, ult = null;
  hj.forEach(function (e) {
    var j = janelaEvento(e); if (!j) return;
    if (j.de > m && (!prox || j.de < janelaEvento(prox).de)) prox = e;
    if (j.ate < m && (!ult || j.ate > janelaEvento(ult).ate)) ult = e;
  });
  if (prox) return { s: 'antes', ev: prox, hora: hhmm(janelaEvento(prox).de) };
  if (ult) return { s: 'depois', ev: ult, hora: hhmm(janelaEvento(ult).ate) };
  return { s: 'nenhum' };
}
function msgBloqueioCadastro() {
  var st = situacaoCadastro();
  if (st.s === 'antes') return 'Novos cadastros bloqueados devido ao horário do culto. O cadastro do “' + st.ev.titulo + '” abre às ' + st.hora + '.';
  if (st.s === 'depois') return 'Novos cadastros bloqueados devido ao horário do culto. O cadastro do “' + st.ev.titulo + '” foi encerrado às ' + st.hora + '.';
  if (st.s === 'aberto') return 'O cadastro está aberto. Tente salvar novamente.';
  return 'Novos cadastros bloqueados: não há culto ou evento liberado para hoje.';
}
function cabecalhoEvento(ev) {
  return '<div class="g-card g-card--ink is-live">' +
    '<div class="g-eyebrow">Cadastro referente ao ' + esc((ev.tipo || 'Culto').toLowerCase()) + '</div>' +
    '<div class="g-h3" style="margin-top:2px">' + esc(ev.titulo) + '</div>' +
    '<div class="g-sm" style="margin-top:2px">' + DIAS[parseData(ev.data).getDay()] + ', ' + brCompleto(ev.data) +
    (ev.inicio ? ' · ' + esc(ev.inicio) + (ev.fim ? '–' + esc(ev.fim) : '') : '') + (ev.pregador ? ' · ' + esc(ev.pregador) : '') + '</div>' +
    '<div class="g-sm" style="margin-top:4px;opacity:.85">' + textoJanela(ev) + '</div></div>';
}
function gcSelectHtml() {
  var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
  var p = { sexo: v('v-sexo'), nasc: v('v-nasc'), bairro: v('v-bairro'), cidade: v('v-cidade') || cidadeIgreja() };
  var atual = v('v-gc'), op = opcoesGCDirecionar(p);
  var html = op.html;
  if (lvGCManual && atual) html = html.replace(/ selected/g, '').replace('value="' + atual + '"', 'value="' + atual + '" selected');
  return '<label>GC de destino *</label><select id="v-gc">' + html + '</select>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">Indicados pelo sexo e pela idade, com o mais próximo do bairro primeiro. ' +
    (!p.sexo ? '<b style="color:var(--g-warning-ink)">Informe o sexo para ver os GCs indicados.</b>' : '') + '</div>';
}
function lvAtualizarGC() {
  var w = $('v-gcwrap'); if (!w) return;
  w.innerHTML = gcSelectHtml();
  var b = $('v-bairro') ? $('v-bairro').value.trim() : '';
  if (!b) return;
  var itens = [{ chave: geoChave(b, $('v-cidade').value), bairro: b, cidade: $('v-cidade').value || cidadeIgreja() }]
    .concat(GCSativos().filter(function (g) { return g.bairro; }).map(function (g) { return { chave: geoChave(g.bairro, g.cidade), bairro: g.bairro, cidade: g.cidade || 'Matão/SP' }; }));
  buscarGeo(itens).then(function (mudou) { if (mudou && $('v-gcwrap')) $('v-gcwrap').innerHTML = gcSelectHtml(); });
}
function rLVNovo() {
var topo = lvModoCad === 'visitante' && pode('visitantes') ? inicioVoluntario(true) : '';
var h = topo + '<div class="g-tabs" role="tablist" id="lv-tabs">' + [['visitante', 'Visitante do culto'], ['membro', 'Membro sem GC']].map(function (x) {
  return '<button type="button" role="tab" aria-selected="' + (lvModoCad === x[0]) + '" data-a="lvModo" data-v="' + x[0] + '" class="g-tab' + (lvModoCad === x[0] ? ' is-active on' : '') + '">' + x[1] + '</button>'; }).join('') + '</div>';
if (lvModoCad === 'membro') {
  return h + '<div class="g-alert g-alert--warning">Cadastre aqui quem <b>já frequenta a igreja</b> e ainda <b>não está em um GC</b>. O sistema analisa sexo, idade e endereço, ' +
    'sugere o GC mais compatível e envia ao supervisor desse GC, que analisa e libera. Não depende do horário do culto.</div>' +
    '<h2 class="g-section-title">Membro da igreja sem GC</h2>' + lvForm(null) +
    '<div class="g-actions g-actions--form"><button class="g-btn g-btn--primary g-btn--lg" data-a="lvSalvarNovo">Salvar e enviar ao supervisor</button></div>';
}
var st = situacaoCadastro();
if (st.s !== 'aberto' && !cadastroForaDaJanela()) {
  var hojeL = eventosHoje();
  return h + '<div class="g-card is-closed"><h3 class="g-h3">Novos cadastros bloqueados</h3>' +
    '<div class="g-alert g-alert--danger">' + esc(msgBloqueioCadastro()) + '</div>' +
    '<div class="g-sm g-muted" style="margin-top:var(--g-s2)">O cadastro de visitantes só funciona no dia e dentro do horário do culto ou evento liberado pela liderança.</div>' +
    (hojeL.length ? '<div class="g-eyebrow" style="margin-top:var(--g-s4)">Cultos de hoje</div>' + hojeL.map(function (x) {
      return '<div class="row"><div class="info"><div class="nm">' + esc(x.titulo) + (x.inicio ? ' · ' + esc(x.inicio) + (x.fim ? '–' + esc(x.fim) : '') : '') + '</div><div class="sb">' + textoJanela(x) + '</div></div></div>';
    }).join('') : '') + '</div>' +
    '<div class="g-note">Membros que já frequentam a igreja e não estão em GC podem ser cadastrados a qualquer hora na aba <b>Membro sem GC</b>.</div>';
}
var ev = st.ev;
return h + (ev ? cabecalhoEvento(ev) : '<div class="g-alert g-alert--warning">Nenhum culto liberado agora — o cadastro ficará sem culto de referência.</div>') +
  '<div class="g-alert g-alert--info">O cadastro recebe a marcação <b>“visita igreja”</b> e segue para o supervisor direcionar ao GC mais próximo do bairro. Quem aceitar visita entra no Lar de Vida.</div>' +
  '<h2 class="g-section-title">Novo visitante' + (ev ? ' — ' + esc(ev.titulo) : '') + '</h2>' + lvForm(null) +
  '<div class="g-actions g-actions--form"><button class="g-btn g-btn--primary g-btn--lg" data-a="lvSalvarNovo">Salvar visitante</button></div>';
}
function rLVMeus() {
var l = PES().filter(function (p) { return p.criadoPor === eu().id; }).sort(function (a, b) { return String(b.prim).localeCompare(String(a.prim)) || a.nome.localeCompare(b.nome, 'pt-BR'); });
var h = '<h2 class="g-section-title">Meus cadastros (' + l.length + ')</h2><div class="g-card">';
h += l.length ? l.map(function (p) {
  var s = p.origem === 'membro igreja' ? ['p-verde', 'membro · ' + gcNome(p.gcId)] : lvSituacaoTexto(p), edita = !p.gcId;
  if (p._foraJanela) s = ['p-vermelho', 'não gravado · fora do horário'];   // CAD-VIS-1
  return '<div class="row' + (p._foraJanela ? ' cl" data-a="lvForaJanela" data-v="' + esc(p.id) : edita ? ' cl" data-a="lvEditar" data-v="' + esc(p.id) : '') + '">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
    '<div class="sb">' + br(p.prim) + (p.eventoId && eventoPor(p.eventoId) ? ' · ' + esc(eventoPor(p.eventoId).titulo) : '') + ' · ' + esc(separarBairroCidade(p.bairro, p.cidade).bairro) + ' · ' + (p.aceitaVisita === 'Sim' ? 'aceita visita' : 'sem visita') + '</div>' +
    '<span class="pill ' + s[0] + '" style="margin-top:6px;max-width:100%;overflow:hidden;text-overflow:ellipsis">' + esc(s[1]) + '</span></div></div>';   // LV-MEUS-1: situação embaixo dos dados (no celular o selo ao lado espremia o nome)
}).join('') : '<div class="g-empty">Você ainda não cadastrou visitantes.</div>';
return h + '</div><div class="meta">Dá para editar enquanto o cadastro aguarda direcionamento. Depois, o GC assume o acompanhamento.</div>';
}
/* CAD-VIS-1: cadastro recusado pela janela do culto (ex.: enviado sem sinal depois de 3 dias) fica no aparelho até quem cadastrou decidir. */
function lvForaJanela(pid) {
  var p = pessoaPor(pid); if (!p || !p._foraJanela) return;
  abrirModal('<h2 class="g-h2">Cadastro não gravado</h2>' +
    '<div class="g-alert g-alert--warning"><b>' + esc(p.nome) + '</b> foi cadastrado(a) neste aparelho' + (p.cadastradoEm ? ' em ' + dataHoraLocal(p.cadastradoEm) : '') +
    ', mas o servidor recusou: visitante do culto só é gravado no horário do culto ou evento liberado (sem sinal, até 3 dias depois).</div>' +
    '<div class="g-sm g-muted" style="margin:var(--g-s2) 0 var(--g-s4)">Supervisor, pastor ou master podem gravar fora do horário: se você tem um desses perfis, tente de novo. Se a pessoa voltar ao culto, cadastre de novo na hora.</div>' +
    '<button class="g-btn g-btn--primary" data-a="lvForaJanelaReenviar" data-v="' + esc(pid) + '">Tentar de novo</button><div class="gap"></div>' +
    '<button class="g-btn g-btn--danger" data-a="lvForaJanelaDescartar" data-v="' + esc(pid) + '">Descartar este cadastro</button><div class="gap"></div>' +
    '<button class="g-btn g-btn--outline" data-a="fechar">Voltar</button>');
}
function lvForaJanelaReenviar(pid) {
  var p = pessoaPor(pid); if (!p) return;
  delete p._foraJanela; p._pend = true; salvarDB(); fechar(); render(); sincronizar(true);
}
function lvForaJanelaDescartar(pid) {
  var p = pessoaPor(pid); if (!p) return;
  if (!confirm('Descartar o cadastro de ' + (p.nome || 'esta pessoa') + '? Ele não foi gravado no servidor e sairá deste aparelho.')) return;
  db.pessoas = db.pessoas.filter(function (x) { return x.id !== pid; });
  db.encontros.forEach(function (en) { if (en.presencas && en.presencas[pid] !== undefined) { delete en.presencas[pid]; en._pend = true; } });
  if (fotoPend[pid] || fotosP[pid]) { delete fotoPend[pid]; delete fotosP[pid]; salvarFotosP(); }
  salvarDB(); fechar(); render(); toast('Cadastro descartado.');
}

/* ═══════════════════ IGREJA: CONFIGURAÇÕES, CULTOS/EVENTOS, ACESSOS ═══════════════════ */
var IC_CULTO = '<path d="M12 2v5M9.5 4.5h5"/><path d="M4 21V11l8-4 8 4v10"/><path d="M10 21v-5h4v5"/>';
var ABA_CULTOS = { id: 'cultos', nome: 'Cultos', ic: IC_CULTO };
var TIPOS_EVENTO = ['Culto', 'Evento', 'Conferência', 'Santa Ceia', 'Batismo', 'Outro'];
var SEM_MASTER_C = ['prontuario', 'pacienteNomes', 'instFarmacia'];
var PERM_ORDEM = ['config', 'eventos', 'visitantes', 'financeiro', 'recados', 'relFin', 'rede', 'gc', 'gcEvento', 'lvDirecionar', 'lvLiberar', 'lvVisitas', 'usuarios', 'consulta', 'cursos', 'instituto', 'institutoAdmin', 'institutoCursos', 'instMercado', 'instFarmacia', 'agendaPastoral', 'prontuario', 'pacienteNomes'];
var PERM_NOME_C = {
  config: 'Configurações da igreja', eventos: 'Criar e liberar cultos/eventos', visitantes: 'Cadastrar visitantes no culto',
  financeiro: 'Lançar dízimos e ofertas do culto', recados: 'Recados e tema do culto', relFin: 'Relatório financeiro',
  rede: 'Gerenciar GCs (rede)', gc: 'GC: chamada e pessoas', gcEvento: 'GC: dados do encontro e valores',
  lvDirecionar: 'Lar de Vida: direcionar visitantes', lvLiberar: 'Lar de Vida: liberar casas',
  lvVisitas: 'Lar de Vida: registrar visitas', usuarios: 'Aprovar usuários e acessos',
  consulta: 'Consultar cadastro de pessoas (telefone, endereço)',
  cursos: 'Treinamentos/Reuniões (criar e fazer chamada)', institutoCursos: 'Instituto: cursos (criar e fazer chamada)',
  instituto: 'Instituto: ver agendas e agendar (sem ver nomes)', institutoAdmin: 'Instituto: criar agendas e horários',
  agendaPastoral: 'Agenda pastoral: agendar atendimentos', prontuario: 'Prontuário e atendimentos (somente o profissional)', pacienteNomes: 'Ver nomes dos pacientes nas agendas',
  instMercado: 'Instituto: Mercado solidário (entradas, entregas e estoque)', instFarmacia: 'Instituto: Farmácia solidária (receitas, entregas e estoque — dados de saúde)'
};
var TODAS_C = ['config', 'eventos', 'visitantes', 'financeiro', 'recados', 'relFin', 'rede', 'gc', 'gcEvento', 'lvDirecionar', 'lvLiberar', 'usuarios', 'consulta', 'cursos', 'instituto', 'institutoAdmin', 'institutoCursos', 'instMercado', 'agendaPastoral'];
var PERM_PADRAO_C = {
  master: TODAS_C, pastor: TODAS_C,
  supervisor: ['visitantes', 'rede', 'gc', 'gcEvento', 'lvDirecionar', 'lvLiberar'],
  lider: ['gc', 'gcEvento', 'lvLiberar'], discipulo: ['gc', 'lvVisitas'],
  secretaria: ['eventos', 'visitantes', 'recados', 'consulta', 'instituto', 'institutoAdmin', 'institutoCursos', 'instMercado', 'agendaPastoral'], tesouraria: ['financeiro', 'relFin'], voluntario: ['visitantes'], voluntarioLV: ['visitantes', 'lvVisitas'],
  voluntarioInst: ['instituto', 'instMercado'], profissional: ['instituto', 'prontuario'],
  voluntarioNivel: []   // PERFIS-2: nível Voluntário; os perfis somados abrem os módulos (v39AplicarJornada)
};

/* ── logo e dados da igreja (cache local) ── */
var K_IGR = 'gcbv5_igr', igr = lerJSON(K_IGR, { config: {}, logo: '', logoV: '' });
function salvarIgr() { lsSet(K_IGR, JSON.stringify(igr)); }
function igrNome() { return (igr.config && igr.config.nome) || '2Gather'; }
(function () {
  var imgs = document.querySelectorAll('img.lg-g');
  for (var i = 0; i < imgs.length; i++) imgs[i].setAttribute('data-orig', imgs[i].getAttribute('src'));
})();
/** Cor de destaque da igreja (padrão azul). Gera a versão clara para fundos. */
var COR_LEGADA = '#2F5BEA', COR_PADRAO = '#B9381E';   // ds-exception: cor salva da igreja (configuração), não é estilo · DS-1: padrão = Coral profundo da marca (texto e destaque com contraste AA)
var CORES_SUGERIDAS = ['#B9381E', '#2F5BEA', '#16A36A', '#7C3AED', '#D97706', '#DC2626', '#0F766E', '#DB2777', '#111827'];   // ds-exception: paleta que a igreja escolhe e grava na configuração
function corClara(hex, a) {
  var m = String(hex).match(/^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i); if (!m) return 'var(--pri)';
  var f = function (h) { return Math.round(parseInt(h, 16) * a + 255 * (1 - a)); };
  return 'rgb(' + f(m[1]) + ',' + f(m[2]) + ',' + f(m[3]) + ')';   // ds-exception: calcula o tom claro da cor personalizada da igreja
}
function aplicarCor(cor) {
  var r = document.documentElement.style;
  /* DS-1: sem cor própria da igreja (ou com a azul que era o padrão antigo), vale a cor de destaque da marca 2Gather (design/legacy.css) */
  if (!/^#[0-9a-f]{6}$/i.test(String(cor || '')) || String(cor).toUpperCase() === COR_LEGADA) { r.removeProperty('--pri'); r.removeProperty('--pri-s'); r.removeProperty('--pri-m'); return; }
  r.setProperty('--pri', cor); r.setProperty('--pri-s', corClara(cor, 0.12)); r.setProperty('--pri-m', corClara(cor, 0.28));
}
function aplicarLogo() {
  aplicarCor(igr.config && igr.config.cor);
  LOGO = igr.icone || igr.logo || LOGO_PADRAO;
  var imgs = document.querySelectorAll('img.lg-g');
  var loginImg = igr.logo || (MODO_PWA ? (igr.icone || ICONE_2G) : '');
  for (var i = 0; i < imgs.length; i++) {
    imgs[i].src = loginImg || imgs[i].getAttribute('data-orig');
    imgs[i].classList.toggle('lg-custom', !!loginImg && loginImg !== ICONE_2G);   // DS-1: o ícone padrão do 2Gather não repete o logo
  }
  var temNome = !!(igr.config && igr.config.nome);
  var subs = document.querySelectorAll('.sub-lg');
  for (var k = 0; k < subs.length; k++) subs[k].textContent = temNome ? igr.config.nome.toUpperCase() : '';   // DS-1: sem nome próprio, o logo 2Gather já identifica
  if (!$('h-img').getAttribute('src') || cfg.modo !== 'gc') pintarHImg(LOGO);
  // ícone da aba do navegador: o da igreja (o ícone do app instalado continua o do 2Gather)
  var links = document.querySelectorAll('link[rel="icon"]' + (MODO_PWA ? '' : ',link[rel="apple-touch-icon"]'));
  for (var j = 0; j < links.length; j++) links[j].href = igr.icone || igr.logo ? LOGO : (MODO_PWA ? 'icons/favicon-32.png' : LOGO);
  document.title = temNome ? igrNome() : '2Gather';
  pintarMarcaIgr();
}
/* INICIO-LOGO-1: logo e nome da igreja no topo do menu (e no topo do celular); o 2Gather desce para o rodapé.
   Sem logo nem nome próprios, fica como antes (2Gather no topo). */
function pintarMarcaIgr() {
  var img = igr.logo || igr.icone || '', nome = (igr.config && igr.config.nome) || '';
  var app = document.querySelector('.g-app'); if (!app) return;
  app.classList.toggle('tem-igr', !!(img || nome));
  ['g-side-igr', 'g-head-igr'].forEach(function (id) {
    var a = $(id); if (!a) return;
    var im = a.querySelector('img'); im.classList.toggle('hide', !img); if (img) im.src = img;
    a.querySelector('span').textContent = nome;
    a.setAttribute('aria-label', (nome || 'Igreja') + ' — início');
  });
}
function atualizarConfig(c) {
  if (!c) return Promise.resolve(false);
  if (igr.config && igr.config.salvoSupabase) return Promise.resolve(false);   // CONFIG-1: já migrada; a fonte antiga não sobrescreve
  igr.config = c; salvarIgr();
  if ((c.logoV || '') === (igr.logoV || '') && (c.iconeV || '') === (igr.iconeV || '')) { aplicarLogo(); return Promise.resolve(false); }
  if (!c.logoV && !c.iconeV) { igr.logo = ''; igr.logoV = ''; igr.icone = ''; igr.iconeV = ''; salvarIgr(); aplicarLogo(); return Promise.resolve(true); }
  return chamarBruto({ acao: 'logo' }).then(function (r) {
    if (r && r.ok) { igr.logo = r.logo || ''; igr.logoV = r.logoV || ''; igr.icone = r.icone || ''; igr.iconeV = r.iconeV || ''; salvarIgr(); aplicarLogo(); return true; }
    return false;
  }).catch(function () { return false; });
}

/* ── CONFIG-1: Configurações da igreja pelo Supabase (v39_config_get / v39_config_save; tela de login pela Edge auth
   'configPublica'). Enquanto o banco não tiver configuração salva (salvoEm vazio), o app segue com a fonte antiga
   (Apps Script) e o 1º "Salvar" do master migra tudo, inclusive logo e ícone (bucket 2gather-media, <igreja>/branding/). ── */
var CFG_BUCKET = '2gather-media';
var cfgInstitutos = null;   // CAD-1: [{registroId, nome, fantasia, cnpj, ie, im, presidente, responsavel, telefone, email, endereco, obs, ativa, principal}]
function cfgV39Ativo() { return cfg.token === 'supabase-v39' && !!(cfg.usuario && cfg.usuario.igrejaId); }
function cfgEncarregadoPartes(s) {   // texto livre antigo "nome · telefone · e-mail" -> 3 campos
  var o = { nome: '', fone: '', email: '' };
  String(s || '').split(/\s*[·|;]\s*|\s+-\s+/).forEach(function (x) {
    x = x.trim(); if (!x) return;
    if (!o.email && /@/.test(x)) o.email = x; else if (!o.fone && /\d{4}/.test(x) && x.replace(/\D/g, '').length >= 8) o.fone = x; else if (!o.nome) o.nome = x;
  });
  return o;
}
function cfgDoBanco(o) {
  o = o || {};
  return { nome: o.nome || '', cnpj: o.cnpj || '', razaoSocial: o.razaoSocial || '', ie: o.ie || '', im: o.im || '', fundacao: o.fundacao || '',   // CAD-1: + razão social, IE, IM
    pastorPresidente: o.pastorPresidente || '', endereco: o.endereco || {},   // CONFIG-2: estavam presos no comentário acima; a tela perdia o endereço e o pastor ao salvar/ler e o próximo Salvar gravava vazio
    cultos: o.cultos || [], bairros: o.bairros || [], cor: o.cor || '',
    encarregadoNome: o.encarregadoNome || '', encarregadoTelefone: o.encarregadoTelefone || '', encarregadoEmail: o.encarregadoEmail || '',
    encarregado: [o.encarregadoNome, o.encarregadoTelefone, o.encarregadoEmail].filter(Boolean).join(' · '),
    logoV: o.logoPath || '', iconeV: o.iconePath || '', faviconV: o.faviconPath || '',
    politicaV: (igr.config || {}).politicaV, salvoSupabase: o.salvoEm || '' };
}
function blobParaDataUrl(b) { return new Promise(function (ok, er) { var fr = new FileReader(); fr.onload = function () { ok(fr.result); }; fr.onerror = er; fr.readAsDataURL(b); }); }
function dataUrlParaBlob(u) {
  var m = String(u || '').match(/^data:([^;,]+)?(;base64)?,(.*)$/); if (!m) return null;
  var bin = m[2] ? atob(m[3]) : decodeURIComponent(m[3]), arr = new Uint8Array(bin.length);
  for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
  return new Blob([arr], { type: m[1] || 'image/png' });
}
function cfgClienteV39() { var V = window.G2_V39 || {}; return Promise.resolve(!V.client && typeof V.init === 'function' ? V.init() : null).then(function () { if (!V.client) throw new Error('Cliente Supabase indisponível.'); return V.client; }); }
function cfgBaixarImg(path) {
  if (!path) return Promise.resolve('');
  return cfgClienteV39().then(function (c) { return c.storage.from(CFG_BUCKET).download(path); })
    .then(function (r) { return r.error || !r.data ? '' : blobParaDataUrl(r.data); }).catch(function () { return ''; });
}
function cfgUrlParaDataUrl(u) { if (!u) return Promise.resolve(''); return fetch(u).then(function (r) { if (!r.ok) throw new Error(r.status); return r.blob(); }).then(blobParaDataUrl).catch(function () { return ''; }); }
/** Aplica a configuração vinda do Supabase. imgs (opcional, Edge): links assinados de logo/ícone; sem eles baixa do Storage. */
function aplicarConfigV39(c, imgs) {
  igr.config = c; salvarIgr();
  var mL = (c.logoV || '') !== (igr.logoV || ''), mI = (c.iconeV || '') !== (igr.iconeV || '');
  if (!mL && !mI) { aplicarLogo(); return Promise.resolve(false); }
  var pL = !mL ? Promise.resolve(igr.logo) : (imgs ? cfgUrlParaDataUrl(imgs.logo) : cfgBaixarImg(c.logoV));
  var pI = !mI ? Promise.resolve(igr.icone) : (imgs ? cfgUrlParaDataUrl(imgs.icone) : cfgBaixarImg(c.iconeV));
  return Promise.all([pL, pI]).then(function (x) {
    igr.logo = c.logoV ? x[0] : ''; igr.logoV = c.logoV ? (x[0] ? c.logoV : '') : '';
    igr.icone = c.iconeV ? x[1] : ''; igr.iconeV = c.iconeV ? (x[1] ? c.iconeV : '') : '';
    salvarIgr(); aplicarLogo(); return true;
  });
}
/** Depois de entrar: lê do banco. Sem configuração salva no Supabase, não mexe (segue a fonte antiga).
    CONFIG-2: uma leitura por vez; leitura que saiu antes de um "Salvar" é descartada (antes ela chegava depois e a tela
    voltava para os dados antigos até a próxima sincronização); a tela aberta só redesenha se algo mudou e, sem nada
    digitado, mostra os dados novos do banco. */
var cfgGeracao = 0, cfgLendo = null, cfgUltimaFalha = 0;
function v39CarregarConfig() {
  if (!cfgV39Ativo()) return Promise.resolve(false);
  if (cfgLendo) return cfgLendo;
  if (cfgInstitutos === null && Date.now() - cfgUltimaFalha < 30000) return Promise.resolve(false);   // falhou há pouco: não repete a cada desenho da tela
  var ger = cfgGeracao, antes = JSON.stringify(igr.config || {});
  cfgLendo = v39RpcApp('v39_config_get', { p_church_id: cfg.usuario.igrejaId }).then(function (r) {
    var instAntes = cfgInstitutos === null ? null : JSON.stringify(cfgInstitutos);
    cfgInstitutos = (r && r.institutos) || [];   // CAD-1: cadastro legal do(s) Instituto(s) (base única: Financeiro › Entidades)
    var mudouInst = instAntes !== JSON.stringify(cfgInstitutos);
    if (ger !== cfgGeracao) return mudouInst;   // CONFIG-2: houve um Salvar enquanto lia: vale o que o Salvar devolveu
    var o = r && r.config;
    if (!o || !o.salvoEm) {
      // MULTI-1: igreja do usuário sem configuração salva: não fica a marca da tela de login (link de outra igreja)
      if (igr.config && igr.config.salvoSupabase === 'edge') { v39MarcaNeutra(); return true; }
      return mudouInst;
    }
    return aplicarConfigV39(cfgDoBanco(o)).then(function (m) {
      var mudouCfg = antes !== JSON.stringify(igr.config || {});
      if (mudouCfg && cfg.aba === 'config' && cfgDraft && !cfgDraftAlterado()) { cfgPolGuardada = $('cf-nome') ? lerCfgForm() : cfgDraft; cfgDraft = null; aplicarCor(igr.config && igr.config.cor); }   // sem nada digitado: mostra o que veio do banco
      return m || mudouCfg || mudouInst;
    });
  }).then(function (m) { if (m) renderFundo(); return m; }).catch(function (e) {
    cfgUltimaFalha = Date.now();
    if (!/PGRST202|does not exist|schema cache/i.test(String((e && (e.message || e.code)) || ''))) console.warn('[2Gather][config]', e);
    return false;
  }).then(function (m) { cfgLendo = null; return m; });
  return cfgLendo;
}
/* CONFIG-2: redesenho pedido por leitura em segundo plano (sincronização, fotos, política, filiais, Instituto).
   Na tela de Configurações, com alguém digitando, espera em vez de redesenhar (antes o redesenho tirava o foco e,
   sem rascunho guardado, apagava o que tinha sido digitado: o "Salvar" gravava os valores antigos). */
var renderFundoTm = null;
function renderFundo() {
  var a = document.activeElement, m = $('main');
  if ((cfg.aba === 'config' || cfg.aba === 'lvnovo') && a && /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) && m && m.contains(a)) {   // LV-RASC-1: também no cadastro de visitante
    clearTimeout(renderFundoTm); renderFundoTm = setTimeout(renderFundo, 1500); return;
  }
  clearTimeout(renderFundoTm); renderFundoTm = null;
  render();
}
/* MULTI-1: tela de login multi-igreja.
   - Sem login: tela do 2Gather (neutra). Não se descobre a igreja pelo usuário antes da senha (a igreja de uma pessoa
     é dado sensível na LGPD e revelaria quais usuários existem).
   - Link da igreja (?igreja=<slug>, guardado no aparelho; ?igreja= vazio apaga): nome, cores e logo daquela igreja
     pela Edge auth ('configPublica' com o slug) e a igreja já marcada no Solicitar acesso (window.G2_IGREJA_LINK).
   - Depois do login: a marca da igreja do usuário (v39CarregarConfig, na sincronização).
   - Ao sair: volta à neutra (ou à do link). */
var K_IGREJA_LINK = 'gcbv5_igreja_link';
function v39SlugIgreja() {
  var q = null;
  try { q = new URLSearchParams(location.search).get('igreja'); } catch (e) { q = null; }
  if (q !== null) {
    q = String(q).trim().toLowerCase();
    if (/^[a-z0-9][a-z0-9-]{1,79}$/.test(q)) lsSet(K_IGREJA_LINK, q); else lsDel(K_IGREJA_LINK);
  }
  return lsGet(K_IGREJA_LINK) || '';
}
function v39MarcaNeutra() {
  window.G2_IGREJA_LINK = '';
  igr = { config: {}, logo: '', logoV: '', icone: '', iconeV: '' }; salvarIgr(); aplicarLogo();
}
/** Antes de entrar (tela de login). Devolve true se aplicou a marca de uma igreja (link); false = tela neutra. */
function v39ConfigPublica() {
  var slug = v39SlugIgreja();
  if (!slug) { v39MarcaNeutra(); return Promise.resolve(false); }
  var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), anon = C.supabaseAnonKey || '';
  if (!base || !anon) { v39MarcaNeutra(); return Promise.resolve(false); }
  return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
    headers: { 'Content-Type': 'application/json', 'apikey': anon, 'Authorization': 'Bearer ' + anon }, body: JSON.stringify({ acao: 'configPublica', igreja: slug }) })
    .then(function (r) { return r.ok ? r.json() : null; }).then(function (j) {
      // Edge sem MULTI-1 (não devolve igrejaId), slug desconhecido ou igreja sem cadastro liberado: neutra
      if (!j || !j.ok || !j.igrejaId) { v39MarcaNeutra(); return false; }
      v39MarcaNeutra(); window.G2_IGREJA_LINK = String(j.igrejaId);
      if (!j.config) return false;   // igreja sem configuração salva: neutra, mas já marcada no Solicitar acesso
      var c = { nome: j.config.nome || '', cor: j.config.cor || '', logoV: j.config.logoV || '', iconeV: j.config.iconeV || '',
        faviconV: j.config.faviconV || '', salvoSupabase: 'edge' };
      return aplicarConfigV39(c, { logo: j.logo || '', icone: j.icone || '' }).then(function () { return true; });
    }).catch(function () { v39MarcaNeutra(); return false; });
}
/** Salvar no Supabase: sobe as imagens novas (ou, na 1ª vez, as que vieram da v38) e grava pela RPC. */
function salvarConfigV39(c) {
  var ig = cfg.usuario.igrejaId, migra = !(igr.config && igr.config.salvoSupabase && igr.config.salvoSupabase !== 'edge');
  var sobe = function (u, nome) {
    if (u === '__remover__') return Promise.resolve('');
    var b = u ? dataUrlParaBlob(u) : null; if (!b) return Promise.resolve(undefined);
    var ext = b.type === 'image/jpeg' ? 'jpg' : b.type === 'image/webp' ? 'webp' : b.type === 'image/svg+xml' ? 'svg' : 'png';
    var path = ig + '/branding/' + nome + '-' + Date.now() + '.' + ext;
    return cfgClienteV39().then(function (cl) { return cl.storage.from(CFG_BUCKET).upload(path, b, { contentType: b.type || 'image/png', upsert: false }); })
      .then(function (r) { if (r.error) throw new Error('Não foi possível enviar a imagem: ' + (r.error.message || r.error)); return path; });
  };
  var lg = c.logo !== undefined ? c.logo : (migra && igr.logo ? igr.logo : undefined);
  var ic = c.icone !== undefined ? c.icone : (migra && igr.icone ? igr.icone : undefined);
  return Promise.all([sobe(lg, 'logo'), sobe(ic, 'icone'), sobe(c.favicon, 'favicon')]).then(function (paths) {
    var e = c.endereco || {}, p = { nome: c.nome, cnpj: c.cnpj, razaoSocial: c.razaoSocial || '', ie: c.ie || '', im: c.im || '', fundacao: c.fundacao, pastorPresidente: c.pastorPresidente,
      endereco: { cep: e.cep || '', rua: e.rua || '', numero: e.numero || '', complemento: e.complemento || '', bairro: e.bairro || '', cidade: e.cidade || '' },
      cultos: c.cultos || [], bairros: c.bairros || [], cor: c.cor || '',
      encarregadoNome: c.encarregadoNome || '', encarregadoTelefone: c.encarregadoTelefone || '', encarregadoEmail: c.encarregadoEmail || '' };
    if (paths[0] !== undefined) p.logoPath = paths[0];
    if (paths[1] !== undefined) p.iconePath = paths[1];
    if (paths[2] !== undefined) p.faviconPath = paths[2];
    return v39RpcApp('v39_config_save', { p_church_id: ig, p: p });
  }).then(function (r) { return { ok: true, config: cfgDoBanco(r && r.config) }; });
}

/* ── permissões ── */
function pode(p) {
  var u = eu();
  if (u.papel === 'master') return SEM_MASTER_C.indexOf(p) < 0;   // master: acesso total, exceto dados de saúde (só o profissional responsável)
  if (u.menuBanco && Object.prototype.hasOwnProperty.call(u.menuBanco, p)) return u.menuBanco[p] === true;   // ACESSO-MOD-2: o banco resolveu esta chave
  if (u.perms && Object.keys(u.perms).length) return !!u.perms[p];
  return (PERM_PADRAO_C[v39PapelLegado(u.papel)] || []).indexOf(p) >= 0;     // sessão antiga, antes da 1ª sincronização
}
function modoVisitante() { return !pode('gc') && !pode('rede') && !pode('lvDirecionar'); }
/* VISITA-JANELA-1 (VISITA_JANELA_1 no banco): visitante do culto só no dia e dentro da janela do culto/evento liberado. Fora da trava, como na v38,
   só a gestão (supervisor, pastor, master: 'rede' ou 'lvDirecionar'). Antes valia !modoVisitante(), e o 'gc' de discípulo e líder (que pelo
   ACESSO_MOD_2 também recebem 'visitantes') liberava o cadastro a qualquer hora. Membro sem GC continua sem depender do horário.
   VISITA-IGREJA-1: quem fica fora da trava vem do banco (app.v39_visita_livre: perfil master, pastor ou supervisor, a mesma regra que o banco
   confere ao gravar). Antes da 1ª leitura (ou banco sem a função) vale a regra das permissões. */
function cadastroForaDaJanela() {
  var u = cfg.usuario;
  if (u && typeof u.visitaLivre === 'boolean') return u.visitaLivre;
  return pode('rede') || pode('lvDirecionar');
}
function temCultos() { return pode('eventos') || pode('financeiro') || pode('recados') || pode('relFin') || podeVerValCulto(); }
/* CULTO-FIN-1 (CULTO_FIN_1 no banco): dízimos e ofertas do culto/evento só com Tesouraria e Secretaria (lançam) e Pastor (só vê); master vê tudo.
   O banco esconde os valores de quem não vê e recusa a gravação de quem não lança; aqui a tela só acompanha. */
function podeLancarValCulto() { return pode('cultoValores'); }
function podeVerValCulto() { return pode('cultoValoresVer') || pode('cultoValores'); }
function abasExtras() {
  var x = [];
  if (cfg.modo === 'ger') { x.push('gcs', 'avisos', 'relatorios'); if (pode('lvDirecionar')) x.push('lv'); if (ehAdmin()) x.push('usuarios'); }
  if (podeFin()) x.push('financeiro');
  if (cfg.modo !== 'ger' && podeVerValCulto()) x.push('relatorios');   // CULTO-FIN-1
  if (cfg.modo === 'gc') x.push('lar');
  if (cfg.modo === 'lv' && pode('visitantes')) x.push('lvnovo', 'lvmeus');
  if (cfg.modo === 'lv' && pode('lvVisitas')) x.push('lvcasas');
  x.push('avisos', 'ministerios');   // MIN-1
  if (temInst()) x.push('instituto', 'instagenda', 'instpac'); if (temInstCursos()) x.push('instcursos'); if (temEstMercado()) x.push('instmercado'); if (temEstFarmacia()) x.push('instfarmacia');
  if (pode('rede')) x.push('novo');
  if (pode('config')) x.push('config');
  if (pode('visitantes')) x.push('lvnovo', 'lvmeus');
  if (temCultos()) x.push('cultos');
  if (pode('consulta')) x.push('membros');
  if (temCursos()) x.push('cursos');
  if (window.G2_ATEND && G2_ATEND.pode()) x.push('atendimento');   // ATEND-1
  if (window.G2_MSGS && G2_MSGS.pode()) x.push('mensagens');   // ATEND-2
  return x;
}

/* ── horários de culto/evento ── */
function minStr(h) { var m = String(h || '').match(/^(\d{1,2}):(\d{2})/); return m ? (+m[1]) * 60 + (+m[2]) : null; }
function numPad(v, d) { var t = String(v == null ? '' : v).trim(); return t === '' || isNaN(+t) ? d : +t; }
function hhmm(m) { m = ((m % 1440) + 1440) % 1440; return pad(Math.floor(m / 60)) + ':' + pad(m % 60); }
function janelaEvento(e) {
  var ini = minStr(e.inicio), fim = minStr(e.fim);
  if (ini === null) return null;
  if (fim === null) fim = ini + 120;
  return { de: ini - numPad(e.antes, 60), ate: fim + numPad(e.depois, 120) };
}
function EVS() { return (db.eventos || []).filter(function (e) { return !e.deleted; }); }
function eventoPor(id) { var l = db.eventos || []; for (var i = 0; i < l.length; i++) if (l[i].id === id) return l[i]; return null; }
function eventosHoje() { return EVS().filter(function (e) { return e.liberado && e.data === hoje(); }); }
function eventoAbertoAgora() {
  var d = new Date(), m = d.getHours() * 60 + d.getMinutes();
  return eventosHoje().filter(function (e) { var j = janelaEvento(e); return !j || (m >= j.de && m <= j.ate); })[0] || null;
}
function textoJanela(e) { var j = janelaEvento(e); return j ? 'cadastro de ' + hhmm(j.de) + ' às ' + hhmm(j.ate) : 'cadastro liberado o dia todo'; }
function totalEvento(e) { return valor(e.dizimo) + valor(e.oferta) + valor(e.outras); }

/* ── aba Cultos ── */
var filtroCulto = 'cal';   // CAL-1A: abre no Calendário (Próximos, Realizados e Financeiro continuam como estavam)
/* CAL-1A: "já terminou" sai do rCultos para ser usado também pelo calendário (mesma regra) */
function eventoTerminou(e, agoraMs) {
  if (!e.data) return false;
  var ini = minStr(e.inicio), fim = minStr(e.fim);
  if (fim === null) fim = ini === null ? 24 * 60 : ini + 120;
  if (ini !== null && fim <= ini) fim += 24 * 60;             // termina depois da meia-noite
  var p = e.data.split('-');
  return new Date(+p[0], +p[1] - 1, +p[2], 0, fim).getTime() <= (agoraMs || Date.now());
}
/* CAL-1A: card do culto/evento (antes dentro do rCultos). Mesmos dados, botões e permissões; usado na lista e no clique do calendário. */
function cardEventoCulto(e, ab, agoraMs) {
  var verValor = podeVerValCulto();   // CULTO-FIN-1
  var d = parseData(e.data), aberto = ab && ab.id === e.id, trv = travado('evento', e.id);
  var st = aberto ? ['g-badge--success', 'cadastro aberto agora'] : e.liberado ? ['g-badge--coral', 'liberado'] : ['g-badge--neutral', 'cadastro fechado'];
  return '<div class="g-card' + (aberto ? ' is-live' : '') + '">' +
      '<div class="g-card__head" style="margin-bottom:0"><div style="min-width:0">' +
      '<div class="g-eyebrow">' + esc((e.tipo || 'Culto').toUpperCase()) + ' · ' + DIAS[d.getDay()].toUpperCase() + ', ' + brCompleto(e.data) +
      (e.inicio ? ' · ' + esc(e.inicio) + (e.fim ? '–' + esc(e.fim) : '') : '') + '</div>' +
      '<h3 class="g-h3" style="margin:4px 0 0">' + esc(e.titulo) + '</h3></div>' +
      '<span class="g-badge ' + st[0] + '">' + st[1] + '</span></div>' +
      '<div class="g-card__body">' +
      (e.pregador ? '<b>Pregador:</b> ' + esc(e.pregador) + '<br>' : '') +
      (e.tituloPalavra ? '<b>Palavra:</b> ' + esc(e.tituloPalavra) + '<br>' : '') +
      (e.tema ? '<b>Tema da ministração:</b> ' + esc(e.tema) + '<br>' : '') +
      linhaContagemCulto(e) +
      (verValor && totalEvento(e) ? ' · <b>Arrecadado:</b> ' + moeda(totalEvento(e)) : '') +
      (e.liberado ? '<br><span class="g-muted">' + textoJanela(e) + '</span>' : '') + linhaMensagem(e) + '</div>' +
      (e.recados ? '<div class="g-note">' + esc(e.recados) + '</div>' : '') +
      blocoTrava('evento', e.id, !eventoTerminou(e, agoraMs) && (e.data > hoje() || (e.data === hoje() && minStr(e.inicio) !== null && minStr(e.inicio) > agoraMin()))) +
      '<div class="g-actions">' +
      (verValor ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="evFicha" data-v="' + esc(e.id) + '">Ficha</button>' : '') +   // CULTO-FIN-1: Ficha só para quem vê os valores
      (pode('eventos') && !trv ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="evEditar" data-v="' + esc(e.id) + '">Editar</button>' +
        '<button type="button" class="g-btn ' + (e.liberado ? 'g-btn--danger' : 'g-btn--secondary') + ' g-btn--sm" data-a="evLiberar" data-v="' + esc(e.id) + '">' + (e.liberado ? 'Fechar cadastro' : 'Liberar cadastro') + '</button>' : '') +
      ((podeLancarValCulto() || pode('eventos')) && !trv ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="evValores" data-v="' + esc(e.id) + '">' + rotuloValCulto() + '</button>' : '') +   // CULTO-FIN-1: valores (Tesouraria/Secretaria) separados da presença (quem cuida do culto)
      (pode('recados') && !trv ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="evRecados" data-v="' + esc(e.id) + '">Recados e tema</button>' : '') +
      (pode('eventos') && (e.msgTexto || e.temImg) ? '<button type="button" class="g-btn g-btn--primary g-btn--sm" data-a="evMensagem" data-v="' + esc(e.id) + '">Mensagem WhatsApp</button>' : '') +
      '</div></div>';
}
function rCultos() {   // DS-1 Etapa 1: markup .g-* (mesmas regras, ações e permissões)
  var evs = EVS(), h = '', ab = eventoAbertoAgora();
  if (ab && pode('visitantes')) h += '<div class="g-alert g-alert--success" role="button" tabindex="0" data-a="aba" data-v="lvnovo">' +
    '<b>Cadastro de visitantes aberto:</b> ' + esc(ab.titulo) + ' · ' + textoJanela(ab) + '. Toque para cadastrar.</div>';
  if (window.G2_LOC) h += G2_LOC.bannerAprovacoes();   // CAL-1B: fila de aprovação (só para quem aprova, pelo banco)
  var btLoc = window.G2_LOC ? G2_LOC.botaoCultos() : '';   // CAL-1B: Locais (quem cadastra locais)
  if (pode('eventos')) {
    h += '<div class="g-toolbar"><button type="button" class="g-btn g-btn--primary" data-a="evNovo">+ Novo culto ou evento</button>';
    if (((igr.config || {}).cultos || []).length) h += '<button type="button" class="g-btn g-btn--outline" data-a="evSemana">Criar os cultos fixos dos próximos 7 dias</button>';
    h += btLoc + '</div>';
  } else if (btLoc) h += '<div class="g-toolbar">' + btLoc + '</div>';
  var tabs = [['cal', 'Calendário'], ['prox', 'Próximos'], ['real', 'Realizados']];   // CAL-1A: Calendário
  if (!window.G2_CAL) tabs.shift();   // módulo do calendário não carregou: fica a lista de sempre
  /* CULTO-FIN-1: a aba Financeiro saiu daqui; o resumo está em Relatórios (Financeiro dos cultos e eventos). */
  if (tabs.every(function (t) { return t[0] !== filtroCulto; })) filtroCulto = tabs[0][0];
  h += '<div class="g-tabs g-tabs--page" role="tablist">' + tabs.map(function (t) {
    var on = filtroCulto === t[0];
    return '<button type="button" role="tab" aria-selected="' + on + '" data-a="filtroCulto" data-v="' + t[0] + '" class="g-tab' + (on ? ' is-active on' : '') + '">' + t[1] + '</button>'; }).join('') + '</div>';
  if (filtroCulto === 'cal') return h + calCultos();   // CAL-1A
  if (filtroCulto === 'real') h += graficoCultos('Presença nos últimos cultos e eventos');
  var agoraMs = Date.now();
  var terminou = function (e) { return eventoTerminou(e, agoraMs); };
  var l = filtroCulto === 'prox'
    ? evs.filter(function (e) { return !terminou(e); }).sort(function (a, b) { return (a.data + a.inicio) < (b.data + b.inicio) ? -1 : 1; })
    : evs.filter(function (e) { return terminou(e); }).sort(function (a, b) { return (a.data + a.inicio) < (b.data + b.inicio) ? 1 : -1; }).slice(0, 40);
  if (!l.length) return h + '<div class="g-card"><div class="g-empty"><div class="g-empty__art"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + IC_CULTO + '</svg></div>' +
    '<h3 class="g-h3">' + (filtroCulto === 'prox' ? 'Nenhum culto ou evento agendado.' : 'Nenhum culto ou evento realizado ainda.') + '</h3></div></div>';
  carregarTravas('evento', l.map(function (e) { return e.id; }));   // TRAVA-1
  h += '<div class="g-cards g-cards--wide">';   // DS-4: duas colunas no computador
  l.forEach(function (e) { h += cardEventoCulto(e, ab, agoraMs); });   // CAL-1A: card em função própria (mesma marcação)
  h += '</div>';
  return h;
}

/* ── CAL-1A: Calendário de cultos e eventos (motor em app_v39_calendario.js) ──
   Igreja = os mesmos eventos da lista (EVS). Ministérios = os que a pessoa já vê hoje (v39_min_list) e os eventos pela
   v39_min_events, que confere ministries.view no banco; ligados de início só os ministérios em que a pessoa está na equipe.
   O clique abre o card de sempre (cardEventoCulto) num modal; o evento de ministério abre um resumo e "Abrir no ministério". */
var CAL_COR_TIPO = { 'Culto': 'var(--g-ink)', 'Evento': 'var(--g-success)', 'Conferência': 'var(--g-lavender)', 'Santa Ceia': 'var(--g-coral)', 'Batismo': 'var(--g-info)', 'Outro': 'var(--g-graphite)' };
var CAL_COR_MIN = ['var(--g-lavender)', 'var(--g-warning)', 'var(--g-info)', 'var(--g-coral-deep)', 'var(--g-success)', 'var(--g-danger)', 'var(--g-graphite)'];
var CALMIN = { igreja: null, lista: null, carregando: false, ev: {}, carregandoEv: {}, extra: null, carregandoExtra: false };
function calMinReset() { var ig = cfg.usuario && cfg.usuario.igrejaId; if (CALMIN.igreja !== ig) { CALMIN.igreja = ig; CALMIN.lista = null; CALMIN.ev = {}; CALMIN.carregandoEv = {}; CALMIN.extra = null; } }
/* CAL-1B: eventos de ministério marcados para a liderança ou para a igreja toda (aprovados) de ministérios que a pessoa não vê.
   O banco (v39_cal_eventos_ministerios) só devolve o que a pessoa pode ver; 200 dias no máximo. */
function calMinExtra() {
  if (CALMIN.extra || CALMIN.carregandoExtra || !CALMIN.igreja || !window.G2_LOC || !G2_LOC.disponivel()) return;
  CALMIN.carregandoExtra = true;
  if (!G2_LOC.onMudou) G2_LOC.onMudou = function () { CALMIN.extra = null; CALMIN.ev = {}; };
  var de = new Date(), ate = new Date(); de.setDate(de.getDate() - 60); ate.setDate(ate.getDate() + 140);
  v39RpcApp('v39_cal_eventos_ministerios', { p_church_id: CALMIN.igreja, p_de: isoData(de), p_ate: isoData(ate) }).then(function (r) { CALMIN.extra = Array.isArray(r) ? r : []; })
    .catch(function () { CALMIN.extra = []; })   // banco sem CAL_1B: fica como antes
    .then(function () { CALMIN.carregandoExtra = false; if (window.G2_CAL) G2_CAL.repintar('cultos'); });
}
function calMinLista() {
  calMinReset();
  if (CALMIN.lista || CALMIN.carregando || cfg.token !== 'supabase-v39' || !CALMIN.igreja) return;
  CALMIN.carregando = true;
  // LOG-1D: v39_min_list só existe com p_church_id; sem ele o banco respondia "função não encontrada" e a lista ficava vazia
  v39RpcApp('v39_min_list', { p_church_id: CALMIN.igreja }).then(function (r) { CALMIN.lista = (Array.isArray(r) ? r : []).filter(function (m) { return m.status === 'active'; }); })
    .catch(function () { CALMIN.lista = []; })
    .then(function () { CALMIN.carregando = false; if (window.G2_CAL) G2_CAL.repintar('cultos'); });
}
function calMinEventos(id) {
  if (CALMIN.ev[id] || CALMIN.carregandoEv[id]) return;
  CALMIN.carregandoEv[id] = true;
  v39RpcApp('v39_min_events', { p_ministry_id: id, p_de: null, p_ate: null }).then(function (r) { CALMIN.ev[id] = Array.isArray(r) ? r : []; })
    .catch(function () { CALMIN.ev[id] = []; })
    .then(function () { CALMIN.carregandoEv[id] = false; if (window.G2_CAL) G2_CAL.repintar('cultos'); });
}
function calHoraLocal(isoTs) { if (!isoTs) return ''; var d = new Date(isoTs); return isNaN(d) ? '' : pad(d.getHours()) + ':' + pad(d.getMinutes()); }
function calDiaLocal(isoTs) { if (!isoTs) return ''; var d = new Date(isoTs); return isNaN(d) ? '' : isoData(d); }
function calItemCulto(e, ab) {
  var trv = travado('evento', e.id), t = travaDe('evento', e.id);
  return { id: e.id, titulo: e.titulo || '(sem título)', data: e.data, ini: e.inicio || '', fim: e.fim || '', camada: 'igreja', tipo: e.tipo || 'Culto', local: e.local || '',
    cor: CAL_COR_TIPO[e.tipo] || 'var(--g-ink)', sub: (e.tipo || 'Culto') + (e.pregador ? ' · ' + e.pregador : ''),
    icone: ab && ab.id === e.id ? '●' : trv ? '🔒' : (t && t.status === 'completed') || e.status === 'completed' ? '✓' : e.msgStatus === 'agendada' ? '⏰' : '',
    attrs: 'data-a="calEv" data-v="' + esc(e.id) + '"',
    movel: pode('eventos') && !trv && !e.deleted && e.status !== 'completed' && e.status !== 'cancelled' && !(t && t.status === 'completed'),   // CAL-1C: mesma regra do botão Editar; encerrado não se move
    notaMover: 'Se houver eventos de ministérios ligados a ele (ensaio, sala do Kids...), eles vão junto. O banco confere se o local está livre.' };
}
/* CAL-1C: arrastar um culto/evento no calendário = salvar pelo mesmo caminho do botão Editar (salvarEventoSrv), só com data e horário novos. */
function calMoverEvento(it, novo) {
  if (it.camada !== 'igreja') return;
  var e = eventoPor(it.id); if (!e || e.deleted) return toast('Evento não encontrado. Atualize a agenda e tente novamente.');
  if (travado('evento', e.id)) return toast('Encerrado há mais de 24 horas: a edição está travada. Peça ao pastor para reabrir.');
  return salvarEventoSrv(eventoCompleto(e.id, { data: novo.data, inicio: novo.ini, fim: novo.fim }), 'Reagendado para ' + brCompleto(novo.data) + (novo.ini ? ' às ' + novo.ini : '') + ' ✓');
}
function calItemMin(m, e, cor) {
  return { id: 'm-' + e.id, titulo: e.nome || m.nome, data: calDiaLocal(e.inicio), ini: calHoraLocal(e.inicio), fim: calHoraLocal(e.fim), camada: 'min:' + m.id, tipo: m.nome, local: e.local || '',
    cor: cor, listrado: true, cancelado: e.status === 'cancelled' || e.aprovacao === 'rejected', icone: e.travado ? '🔒' : e.aprovacao === 'pending' ? '⏳' : '', sub: m.nome + (e.local ? ' · ' + e.local : ''),   // CAL-1B: ⏳ aguardando aprovação; recusado riscado
    attrs: 'data-a="calMinEv" data-v="' + esc(m.id + '|' + e.id) + '"' };
}
function calCultos() {
  if (!window.G2_CAL) return '';
  calMinLista(); calMinExtra();   // CAL-1B
  var ab = eventoAbertoAgora(), hj = parseData(hoje());
  var ids = EVS().filter(function (e) { var d = parseData(e.data); return d && Math.abs(d - hj) < 75 * 864e5; }).map(function (e) { return e.id; });
  carregarTravas('evento', ids);   // ícones ✓ / 🔒 (TRAVA-1)
  return G2_CAL.html('cultos', function () {
    var itens = EVS().filter(function (e) { return !!e.data; }).map(function (e) { return calItemCulto(e, ab); });
    var camadas = [{ id: 'igreja', nome: 'Igreja · cultos e eventos', cor: 'var(--g-ink)', grupo: 'Igreja', rotulo: pode('eventos') ? 'edita' : 'vê' }];
    (CALMIN.lista || []).forEach(function (m, i) {
      var cor = CAL_COR_MIN[i % CAL_COR_MIN.length], cam = 'min:' + m.id;
      camadas.push({ id: cam, nome: m.nome, cor: cor, grupo: 'Ministérios', ligada: !!m.meuPapel, rotulo: m.meuPapel === 'admin' || m.meuPapel === 'leader' ? 'líder' : m.meuPapel ? 'equipe' : 'vê' });
      var st = G2_CAL._ctx.cultos && G2_CAL._ctx.cultos.st, ligada = st && st.vistas[cam] ? !st.ocultos[cam] : !!m.meuPapel;
      if (ligada) calMinEventos(m.id);
      (CALMIN.ev[m.id] || []).forEach(function (e) { itens.push(calItemMin(m, e, cor)); });
    });
    var pub = (CALMIN.extra || []).filter(function (e) { return !e.daEquipe; });   // CAL-1B: de ministérios que a pessoa não vê (os outros já estão na camada do ministério)
    if (pub.length) {
      camadas.push({ id: 'pub', nome: 'Outros ministérios · liderança e igreja toda', cor: 'var(--g-coral)', grupo: 'Ministérios', rotulo: 'vê' });
      pub.forEach(function (e) { var it = calItemMin({ id: e.ministerioId, nome: e.ministerio }, e, 'var(--g-coral)'); it.camada = 'pub'; itens.push(it); });
    }
    return { itens: itens, camadas: camadas };
  }, {
    nomeArquivo: 'cultos-e-eventos', novoAttrs: pode('eventos') ? 'data-a="evNovo"' : '', novoRotulo: 'Novo culto ou evento',
    onCamada: function (id, ligada) { if (ligada && id.indexOf('min:') === 0) calMinEventos(id.slice(4)); },
    onMover: calMoverEvento,   // CAL-1C
    notaCamadas: 'Ministérios: os que você já vê hoje. Listrado = evento do ministério (edita-se na Agenda do ministério).',
    legenda: '<span>● cadastro de visitantes aberto agora</span><span>⏰ mensagem programada</span><span>✓ encerrado (ajustes em até 24 h)</span><span>🔒 travado (só o pastor reabre)</span><span>listrado = ministério</span>'
  });
}
function calEv(id) {   // CAL-1A: clique no calendário = a tela de hoje, só com este evento
  var e = eventoPor(id); if (!e || e.deleted) return toast('Evento não encontrado. Atualize a agenda e tente novamente.');
  carregarTravas('evento', [id]);
  var d = parseData(e.data), outros = EVS().filter(function (x) { return x.data === e.data && x.id !== id; }).sort(function (a, b) { return (a.inicio || '') < (b.inicio || '') ? -1 : 1; });
  var filhos = [];
  (CALMIN.lista || []).forEach(function (m) { (CALMIN.ev[m.id] || []).forEach(function (x) { if (x.cultoId === id && x.status !== 'cancelled') filhos.push({ m: m, e: x }); }); });
  var it = calItemCulto(e, null);
  abrirModal('<div class="g-sm g-muted" style="margin-bottom:8px">' + DIAS[d.getDay()] + ', ' + brCompleto(e.data) + '</div>' + cardEventoCulto(e, eventoAbertoAgora(), Date.now()) +
    (filhos.length ? '<div class="g-card" style="box-shadow:none;border:1px dashed var(--g-line-strong);margin-top:10px"><b>Ministérios neste culto</b><br>' + filhos.map(function (f) {
      return '<a href="#" data-a="calMinEv" data-v="' + esc(f.m.id + '|' + f.e.id) + '">' + esc(f.m.nome) + ' · ' + esc(f.e.nome || '') + ' · ' + calHoraLocal(f.e.inicio) + (f.e.fim ? '–' + calHoraLocal(f.e.fim) : '') + '</a>'; }).join('<br>') + '</div>' : '') +
    (outros.length ? '<div class="g-sm g-muted" style="margin-top:12px">Também neste dia: ' + outros.map(function (o) { return '<a href="#" data-a="calEv" data-v="' + esc(o.id) + '">' + esc(o.titulo) + (o.inicio ? ' (' + esc(o.inicio) + ')' : '') + '</a>'; }).join(' · ') + '</div>' : '') +
    '<div class="gap"></div><a class="g-btn g-btn--outline" href="' + esc(G2_CAL.linkGoogle(it)) + '" target="_blank" rel="noopener">Adicionar ao Google Agenda</a>' +
    '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function calMinEv(v) {   // CAL-1A: evento de ministério visto no calendário da igreja (edição continua na Agenda do ministério)
  var p = String(v || '').split('|'), m = (CALMIN.lista || []).filter(function (x) { return x.id === p[0]; })[0];
  var e = m && (CALMIN.ev[m.id] || []).filter(function (x) { return x.id === p[1]; })[0], fora = false;
  if (!e) { var xe = (CALMIN.extra || []).filter(function (x) { return x.id === p[1]; })[0]; if (xe) { e = xe; fora = !xe.daEquipe; m = m || { id: xe.ministerioId, nome: xe.ministerio }; } }   // CAL-1B
  if (!e) return toast('Evento não encontrado. Atualize a agenda e tente novamente.');
  var ST = { draft: 'rascunho', planned: 'planejado', open: 'aberto', completed: 'encerrado', cancelled: 'cancelado' }, it = calItemMin(m, e, '');
  var d = new Date(e.inicio);
  abrirModal('<div class="g-card"><div class="g-card__head" style="margin-bottom:0"><div style="min-width:0"><div class="g-eyebrow">' + esc(String(m.nome).toUpperCase()) + ' · ' + DIAS[d.getDay()].toUpperCase() + ', ' + brCompleto(it.data) + (it.ini ? ' · ' + it.ini + (it.fim ? '–' + it.fim : '') : '') + '</div>' +
    '<h3 class="g-h3" style="margin:4px 0 0">' + (e.travado ? '🔒 ' : '') + esc(e.nome) + '</h3></div><span class="g-badge g-badge--neutral">' + esc(ST[e.status] || e.status || '') + '</span></div>' +
    '<div class="g-card__body">' + (e.local || e.localNome ? '<b>Local:</b> ' + esc(e.local || e.localNome) + '<br>' : '') + (e.cultoId ? '<b>Acompanha:</b> ' + esc(e.cultoNome || 'culto') + '<br>' : '<b>Evento próprio do ministério</b><br>') +
    (window.G2_LOC ? G2_LOC.seloAprovacao(e) + '<br>' : '') +   // CAL-1B
    (e.status === 'cancelled' && e.motivoCancelamento ? '<b>Motivo:</b> ' + esc(e.motivoCancelamento) + '<br>' : '') +
    '<span class="g-muted">' + (fora ? 'Evento de outro ministério, marcado para ' + (e.visibilidade === 'leadership' ? 'a liderança' : 'a igreja toda') + '.' : 'Evento do ministério: a equipe vê; o líder ajusta na Agenda do ministério.') + '</span></div>' +
    '<div class="g-actions">' + (!fora && window.G2_MIN && G2_MIN.abrir ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="calAbrirMin" data-v="' + esc(m.id) + '">Abrir no ministério</button>' : '') +
    (e.status !== 'cancelled' ? '<a class="g-btn g-btn--outline g-btn--sm" href="' + esc(G2_CAL.linkGoogle(it)) + '" target="_blank" rel="noopener">Google Agenda</a>' : '') + '</div></div>' +
    '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}

function rRelFin() {   // CULTO-FIN-1: agora em Relatórios; a coluna GCs continua só para quem já via (relFin)
  var comGC = pode('relFin');
  var meses = mesesAtras(6), por = meses.map(function (m) {
    var r = { diz: 0, ofe: 0, out: 0, n: 0 };
    EVS().forEach(function (e) { if (String(e.data).slice(0, 7) !== m) return; r.diz += valor(e.dizimo); r.ofe += valor(e.oferta); r.out += valor(e.outras); if (totalEvento(e)) r.n++; });
    r.tot = r.diz + r.ofe + r.out;
    var g = 0; if (comGC) GCS().forEach(function (x) { g += financeiro(x.id, m).tot; }); r.gc = g;
    return r;
  });
  var at = por[5], mx = 1; por.forEach(function (x) { if (x.tot + x.gc > mx) mx = x.tot + x.gc; });
  var h = '<div class="kpis">' + kpi(moeda(at.tot + at.gc), 'Total em ' + nomeMes(meses[5]), 'dk') + kpi(moeda(at.tot), 'Cultos e eventos (' + at.n + ')') +
    kpi(moeda(at.diz), 'Dízimos nos cultos') + kpi(moeda(at.ofe + at.out), 'Ofertas e outras') + '</div>';
  h += '<h2 class="g-section-title">Últimos 6 meses</h2><div class="g-card"><div class="spark" style="margin-top:24px">' + por.map(function (x, i) {
    var t = x.tot + x.gc;
    return '<div style="height:' + Math.max(3, t / mx * 100) + '%;' + (t ? '' : 'background:var(--g-cloud)') + '"><b>' + (t ? moedaCurta(t).replace('R$ ', '') : '') + '</b><u>' + nomeMes(meses[i]) + '</u></div>';
  }).join('') + '</div><table class="tbl"><tr><th>Mês</th><th style="text-align:right">Cultos</th>' + (comGC ? '<th style="text-align:right">GCs</th><th style="text-align:right">Total</th>' : '') + '</tr>' +
    por.map(function (x, i) { return '<tr><td>' + nomeMes(meses[i]) + '</td><td class="n">' + moeda(x.tot) + '</td>' + (comGC ? '<td class="n">' + moeda(x.gc) + '</td><td class="n">' + moeda(x.tot + x.gc) + '</td>' : '') + '</tr>'; }).reverse().join('') +
    '</table>' + (comGC ? '<div style="font-size:10.5px;color:var(--g-muted);margin-top:8px">GCs = valores lançados nos encontros dos GCs que você acompanha.</div>' : '') + '</div>';
  var mesEv = EVS().filter(function (e) { return String(e.data).slice(0, 7) === meses[5]; }).sort(function (a, b) { return a.data < b.data ? -1 : 1; });
  h += '<h2 class="g-section-title">Cultos e eventos de ' + nomeMes(meses[5]) + '</h2><div class="g-card">' + (mesEv.length ? mesEv.map(function (e) {
    return '<div class="row cl" data-a="evFicha" data-v="' + esc(e.id) + '"><div class="info"><div class="nm">' + br(e.data) + ' — ' + esc(e.titulo) + '</div>' +
      '<div class="sb">Dízimos ' + moeda(valor(e.dizimo)) + ' · Ofertas ' + moeda(valor(e.oferta)) + (valor(e.outras) ? ' · Outras ' + moeda(valor(e.outras)) : '') + '</div></div>' +
      '<b style="white-space:nowrap">' + moeda(totalEvento(e)) + '</b></div>';
  }).join('') : '<div class="g-empty">Nenhum culto neste mês.</div>') + '</div>';
  return h;
}

/* ── modais de evento ── */
/* CAL-1A2: formulário no layout do print 2. Mesmos campos e mesmos ids (lerEvForm, evSalvar e os ouvintes de change não mudam);
   as seções Cadastro de visitantes e Mensagem só abrem e fecham (os campos continuam no formulário e são lidos e gravados igual). */
function evFormCab(titulo) {
  return '<div style="display:flex;align-items:center;gap:12px;margin:0 0 6px"><div aria-hidden="true" style="width:42px;height:42px;border-radius:12px;display:flex;align-items:center;justify-content:center;flex:0 0 42px;background:var(--g-coral-soft);color:var(--g-coral-deep)">' +
    '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><rect x="3" y="5" width="18" height="16" rx="3"/><path d="M8 3v4M16 3v4M3 10h18"/></svg></div>' +
    '<h2 class="g-h2" style="margin:0">' + esc(titulo) + '</h2></div>';
}
function evFormSec(titulo, resumo, aberta, corpo) {
  return '<button type="button" data-a="evSec" aria-expanded="' + (aberta ? 'true' : 'false') + '" style="display:flex;width:100%;align-items:center;justify-content:space-between;gap:8px;margin:18px 0 0;padding:12px 0 8px;background:none;border:0;border-top:1px solid var(--g-line);border-radius:0;box-shadow:none;cursor:pointer;font:inherit;font-weight:700;text-align:left;color:var(--g-ink)">' +
    '<span>' + titulo + '</span><small class="g-muted" style="font-weight:600;white-space:nowrap">' + esc(resumo) + ' <span data-seta>' + (aberta ? '▴' : '▾') + '</span></small></button>' +
    '<div class="' + (aberta ? '' : 'hide') + '">' + corpo + '</div>';
}
function evFormBotoes(id) {
  return '<div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-top:20px;padding-top:14px;border-top:1px solid var(--g-line)">' +
    '<button class="g-btn g-btn--primary" style="flex:1 1 160px" data-a="evSalvar"' + (id ? ' data-v="' + esc(id) + '"' : '') + '>' + (id ? 'Salvar' : '+ Adicionar evento') + '</button>' +
    '<button class="g-btn g-btn--outline" style="flex:1 1 120px" data-a="fechar">Cancelar</button>' +
    (id ? '<button class="g-btn g-btn--danger" style="flex:1 1 120px" data-a="evExcluir" data-v="' + esc(id) + '">Excluir</button>' : '') + '</div>';
}
function evForm(e) {
  e = e || {};
  var cultos = (igr.config || {}).cultos || [];
  var temMsg = !!(e.msgTexto || e.temImg || e.msgStatus);
  var resumoMsg = e.msgStatus === 'agendada' || e.msgStatus === 'enviando' ? 'programada' : e.msgStatus === 'enviada' ? 'enviada' : temMsg ? 'preenchida' : 'opcional';
  return (!e.id && cultos.length ? '<label>Usar culto fixo</label><select id="ev-fixo"><option value="">— preencher manualmente —</option>' +
      cultos.map(function (c, i) { return '<option value="' + i + '">' + esc(c.nome || 'Culto') + ' · ' + DIAS[+c.dia] + ' ' + esc(c.horario || '') + '</option>'; }).join('') + '</select>' : '') +
    '<label>Título *</label><input id="ev-titulo" value="' + esc(e.titulo) + '" placeholder="Ex.: Culto da Família">' +
    '<label>Tipo</label><select id="ev-tipo">' + opts(TIPOS_EVENTO.map(function (t) { return [t, t]; }), e.tipo || 'Culto') + '</select>' +
    '<div style="display:grid;grid-template-columns:minmax(0,1.4fr) minmax(0,1fr) minmax(0,1fr);gap:8px">' +
    '<div><label>Data *</label><input id="ev-data" type="date" value="' + esc(e.data || hoje()) + '"></div>' +
    '<div><label>Início</label><input id="ev-ini" type="time" value="' + esc(e.inicio) + '"></div>' +
    '<div><label>Término</label><input id="ev-fim" type="time" value="' + esc(e.fim) + '"></div></div>' +
    (e._source !== 'worship_services' && window.G2_LOC ? G2_LOC.select('ev-local', e.localId, e.local) : '') +   // CAL-1B: local do cadastro de Locais (o banco bloqueia o choque)
    '<div class="g2"><div><label>Pregador</label><input id="ev-preg" value="' + esc(e.pregador) + '"></div>' +
    '<div><label>Título da palavra</label><input id="ev-palavra" value="' + esc(e.tituloPalavra) + '" placeholder="Ex.: A fé que move montanhas"></div></div>' +
    evFormSec('Cadastro de visitantes', e.liberado ? 'liberado' : 'fechado', true,
      '<label style="margin-top:4px">Liberar cadastro de visitantes?</label><select id="ev-lib">' + opts([['false', 'Não (fechado)'], ['true', 'Sim — na janela de horário abaixo']], String(!!e.liberado)) + '</select>' +
      '<div class="g2"><div><label>Abre (min antes do início)</label><input id="ev-antes" type="number" min="0" value="' + esc(e.antes === undefined || e.antes === '' ? 60 : e.antes) + '"></div>' +
      '<div><label>Fecha (min após o término)</label><input id="ev-depois" type="number" min="0" value="' + esc(e.depois === undefined || e.depois === '' ? 120 : e.depois) + '"></div></div>' +
      '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">Os voluntários só cadastram no dia do evento e dentro desta janela.</div>') +
    '<label>Observações</label><textarea id="ev-obs" rows="2" placeholder="Adicione uma observação (opcional)">' + esc(e.obs) + '</textarea>' +
    evFormSec('Mensagem para os membros (WhatsApp)', resumoMsg, temMsg, evFormMensagem(e, true));
}
function lerEvForm() {
  var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
  return { tipo: v('ev-tipo'), data: v('ev-data'), titulo: v('ev-titulo'), inicio: v('ev-ini'), fim: v('ev-fim'), pregador: v('ev-preg'),
           tituloPalavra: v('ev-palavra'), liberado: v('ev-lib') === 'true', antes: v('ev-antes'), depois: v('ev-depois'), obs: v('ev-obs'),
           msgTexto: v('ev-msgtxt'), msgPublico: v('ev-msgpub'), msgGcId: v('ev-msgpub') === 'gc' ? v('ev-msggc') : '',
           msgAgendada: v('ev-msgquando') ? new Date(v('ev-msgquando')).toISOString() : '', _prog: v('ev-msgprog'),
           localId: window.G2_LOC ? G2_LOC.valor('ev-local') : undefined };   // CAL-1B: undefined = sem o campo (o banco mantém o local)
}
function eventoCompleto(id, patch) {
  var atual = eventoPor(id), out = {};
  if (atual) for (var k in atual) out[k] = atual[k];
  for (var p in (patch || {})) out[p] = patch[p];
  out.id = id;
  return out;
}
function statusEventoV39(ev) {
  if (ev.deleted) return 'cancelled';
  if (ev.status === 'completed') return 'completed';
  return ev.liberado ? 'open' : 'planned';
}
function salvarEventoV39(ev) {
  var H = window.G2_V39 && G2_V39.p1 && G2_V39.p1.handlers;
  var envio = {};
  for (var k in ev) envio[k] = ev[k];
  if (cfg.token === 'supabase-v39') envio.status = statusEventoV39(envio);
  if (cfg.token === 'supabase-v39' && envio._source === 'worship_services' && H && typeof H.salvarCulto === 'function') {
    return Promise.resolve(H.salvarCulto({ culto: envio })).then(function (r) { return { ok: true, evento: (r && (r.evento || r.culto)) || envio }; });
  }
  return chamar('salvarEvento', { evento: envio });
}
function salvarEventoSrv(ev, msg, depois) {   // depois(salvo): passo extra com o id já gravado (EVENTO-MSG-1: a mensagem); devolve aviso ou null
  carregando(true, 'Salvando...');
  return salvarEventoV39(ev).then(function (r) {
    var salvo = {};
    for (var ke in ev) salvo[ke] = ev[ke];
    for (var kr in (r.evento || {})) salvo[kr] = r.evento[kr];
    db.eventos = (db.eventos || []).filter(function (x) { return x.id !== salvo.id; }).concat([salvo]); salvarDB();
    if (window.G2_LOC && salvo.localId) G2_LOC.carregar(true);   // CAL-1B: contagem de reservas
    return Promise.resolve(depois ? depois(salvo) : null).then(function (aviso) { fechar(); render(); toast(aviso || msg || 'Salvo ✓', aviso ? 6500 : undefined); });
  }).catch(function (e) { toast(window.G2_LOC ? G2_LOC.msg(e) : e.message, /LOCATION_CONFLICT/.test(String(e && e.message)) ? 9000 : 4500); }).then(function () { carregando(false); });   // CAL-1B: choque de local com o texto do banco
}
function evNovo() { msgImgNova = null;
  abrirModal(evFormCab('Novo culto ou evento') + evForm(null) + evFormBotoes(null));   // CAL-1A2: layout do print 2
  if (window.G2_LOC) G2_LOC.vigiar({ sel: 'ev-local', data: 'ev-data', ini: 'ev-ini', fim: 'ev-fim' });   // CAL-1B: avisa antes de salvar se o local está ocupado
}
function evEditar(id) { msgImgNova = null;
  var e = eventoPor(id); if (!e) return;
  abrirModal(evFormCab('Editar culto/evento') + evForm(e) + evFormBotoes(id));   // CAL-1A2: Salvar, Cancelar e Excluir na mesma linha
  if (window.G2_LOC) G2_LOC.vigiar({ sel: 'ev-local', data: 'ev-data', ini: 'ev-ini', fim: 'ev-fim', evento: id });   // CAL-1B
}
function evSalvar(id) {
  var f = lerEvForm();
  if (!f.titulo) return toast('Informe o título.');
  if (!f.data) return toast('Informe a data.');
  var ant = id ? eventoPor(id) : null;
  if (id) { f.id = id; if (ant) { f._source = ant._source; if (ant.status === 'completed') f.status = 'completed'; } }
  if (f._prog === 'sim') {
    if (!f.msgTexto && !msgImgNova && !(ant && ant.temImg)) return toast('Escreva o texto ou escolha uma imagem para a mensagem.');
    if (!f.msgAgendada) return toast('Informe a data e a hora do envio da mensagem.');
    if (f.msgAgendada < new Date(Date.now() - 60000).toISOString()) return toast('A data/hora do envio já passou.');
    f.msgStatus = 'agendada';
  } else if (ant && (ant.msgStatus === 'agendada' || ant.msgStatus === 'enviando')) f.msgStatus = 'cancelada';
  delete f._prog;
  if (f.localId === undefined) delete f.localId;   // CAL-1B
  if (evMsgV39()) {   // EVENTO-MSG-1: a mensagem vai para o banco depois do evento (o salvar do evento não grava estes campos)
    var md = { texto: f.msgTexto, publico: f.msgPublico, gc: f.msgGcId, prog: f.msgStatus === 'agendada', quando: f.msgAgendada }, img = msgImgNova;
    if (md.publico === 'gc' && !md.gc) return toast('Escolha o GC da mensagem.');
    ['msgTexto', 'msgPublico', 'msgGcId', 'msgAgendada', 'msgStatus'].forEach(function (k) { delete f[k]; });
    salvarEventoSrv(f, id ? 'Evento atualizado ✓' : 'Evento criado ✓', function (salvo) { return evMsgSalvar(salvo, md, img); }).then(function () { msgImgNova = null; });
    return;
  }
  if (msgImgNova) f.msgImg = msgImgNova;
  salvarEventoSrv(f, id ? 'Evento atualizado ✓' : 'Evento criado ✓').then(function () { msgImgNova = null; });
}
function evLiberar(id) {
  var e = eventoPor(id); if (!e) return;
  salvarEventoSrv(eventoCompleto(id, { liberado: !e.liberado }), e.liberado ? 'Cadastro de visitantes fechado' : 'Cadastro de visitantes liberado ✓ (' + textoJanela(e) + ')');
}
function evExcluir(id) {
  var atual = eventoPor(id);
  if (!atual) return toast('Evento não encontrado. Atualize a agenda e tente novamente.');
  if (!confirm('Excluir o culto/evento "' + (atual.titulo || '') + '"?')) return;
  gPedirTexto({ texto: 'Informe o motivo da exclusão:', valor: 'Evento cancelado',   // PROMPT-1
    erro: function (v) { return String(v || '').trim().length < 3 ? 'Informe o motivo da exclusão com pelo menos 3 caracteres.' : ''; } }).then(function (motivo) {
    if (motivo === null) return;
    evExcluirEnviar(id, atual, String(motivo || '').trim());
  });
}
function evExcluirEnviar(id, atual, motivo) {   // PROMPT-1: resto do evExcluir(), depois do motivo
  var envio = {};
  for (var k in atual) envio[k] = atual[k];
  envio.id = id; envio.deleted = true;
  envio.reason = motivo; envio.motivo = motivo; envio.deleteReason = motivo; envio.deletionReason = motivo;
  envio.cancellation_reason = motivo; envio.exclusion_reason = motivo;
  salvarEventoSrv(envio, 'Evento excluído');
}
/* CULTO-FIN-1: o mesmo botão e o mesmo modal; cada parte aparece só para quem pode gravá-la (o banco confere de novo). */
function rotuloValCulto() { var v = podeLancarValCulto(), p = pode('eventos'); return v && p ? 'Valores e presença' : v ? 'Valores' : 'Presença'; }
function evValores(id) {
  var e = eventoPor(id); if (!e) return;
  var val = podeLancarValCulto(), pres = pode('eventos');
  if (!val && !pres) return toast('Sem permissão para lançar valores ou presença.');
  abrirModal('<h2 class="g-h2">' + rotuloValCulto() + '</h2><div class="g-sm g-muted">' + esc(e.titulo) + ' · ' + brCompleto(e.data) + '</div>' +
    (val ? '<div class="g2"><div><label>Dízimos (R$)</label><input id="ev-diz" inputmode="decimal" value="' + esc(campoMoeda(e.dizimo)) + '" placeholder="0,00"></div>' +
    '<div><label>Ofertas (R$)</label><input id="ev-ofe" inputmode="decimal" value="' + esc(campoMoeda(e.oferta)) + '" placeholder="0,00"></div></div>' +
    '<label>Outras entradas (R$)</label><input id="ev-out" inputmode="decimal" value="' + esc(campoMoeda(e.outras)) + '" placeholder="0,00">' : '') +
    (pres ? '<label>Pessoas presentes no culto</label><input id="ev-pres" type="number" min="0" inputmode="numeric" value="' + esc(e.presentes) + '" placeholder="contagem do culto">' : '') +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="evSalvarValores" data-v="' + esc(id) + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function evSalvarValores(id) {
  var atual = eventoPor(id);
  if (!atual) return toast('Evento não encontrado. Atualize a agenda e tente novamente.');
  var n = function (x) { var t = valor($(x).value); return t ? String(t) : ''; };
  var envio = {};
  for (var k in atual) envio[k] = atual[k];
  envio.id = id;
  if ($('ev-diz')) { envio.dizimo = n('ev-diz'); envio.oferta = n('ev-ofe'); envio.outras = n('ev-out'); }   // CULTO-FIN-1: só quem lança valores vê estes campos
  if ($('ev-pres')) { var pr = parseInt($('ev-pres').value, 10); envio.presentes = isNaN(pr) || pr < 0 ? '' : String(pr); }
  salvarEventoSrv(envio, rotuloValCulto() + ' salvos ✓');
}
function evRecados(id) {
  var e = eventoPor(id); if (!e) return;
  abrirModal('<h2 class="g-h2">Recados e tema</h2><div class="g-sm g-muted">' + esc(e.titulo) + ' · ' + brCompleto(e.data) + '</div>' +
    '<label>Tema da ministração</label><input id="ev-tema" value="' + esc(e.tema) + '">' +
    '<label>Recados</label><textarea id="ev-rec" rows="6" placeholder="Avisos, agenda da semana, pedidos de oração...">' + esc(e.recados) + '</textarea>' +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="evSalvarRecados" data-v="' + esc(id) + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function evSalvarRecados(id) { salvarEventoSrv(eventoCompleto(id, { tema: $('ev-tema').value.trim(), recados: $('ev-rec').value.trim() }), 'Recados salvos ✓'); }
function evFicha(id) {
  var e = eventoPor(id); if (!e) return;
  if (!podeVerValCulto()) return toast('A Ficha do culto é da Tesouraria, da Secretaria e do Pastor.');   // CULTO-FIN-1
  var verValor = true, vis = e.visitantes || [];
  var linha = function (r, v) { return v ? '<div style="display:flex;gap:10px;padding:7px 0;border-bottom:1px solid var(--g-line);font-size:13px"><span style="flex:0 0 130px;color:var(--g-muted)">' + r + '</span><span style="flex:1">' + v + '</span></div>' : ''; };
  abrirModal('<h2 class="g-h2">' + esc(e.titulo) + '</h2><div class="g-sm g-muted" style="margin-bottom:8px">' + esc(e.tipo || 'Culto') + ' · ' + DIAS[parseData(e.data).getDay()] + ', ' + brCompleto(e.data) + '</div>' +
    linha('Horário', esc([e.inicio, e.fim].filter(Boolean).join(' – '))) + linha('Pregador', esc(e.pregador)) + linha('Título da palavra', esc(e.tituloPalavra)) +
    linha('Tema da ministração', esc(e.tema)) + linha('Cadastro', e.liberado ? 'liberado · ' + textoJanela(e) : 'fechado') +
    linha('Pessoas presentes', e.presentes ? esc(e.presentes) : '') + linha('Visitantes cadastrados', String(e.nVisitantes || 0)) + linhasKidsCulto(e, linha) +
    (verValor ? linha('Dízimos', moeda(valor(e.dizimo))) + linha('Ofertas', moeda(valor(e.oferta))) + linha('Outras', moeda(valor(e.outras))) + linha('Total', '<b>' + moeda(totalEvento(e)) + '</b>') : '') +
    linha('Criado por', esc(e.criadoPor)) + linha('Observações', esc(e.obs)) +
    (e.recados ? '<h2 class="g-section-title" style="margin-left:0">Recados</h2><div style="background:var(--cc);border-radius:10px;padding:10px;font-size:13px;white-space:pre-line">' + esc(e.recados) + '</div>' : '') +
    (vis.length ? '<h2 class="g-section-title" style="margin-left:0">Visitantes cadastrados (' + vis.length + ')</h2><div class="g-card" style="box-shadow:none;border:1px solid var(--g-line)">' + vis.map(function (x) {
      return '<div class="row"><div class="av">' + ini(x.nome) + '</div><div class="info"><div class="nm">' + esc(x.nome) + '</div><div class="sb">' + esc(separarBairroCidade(x.bairro).bairro || '—') +
        ' · ' + (x.aceitaVisita === 'Sim' ? 'aceita visita' : 'sem visita') + (x.gc ? ' · já no GC' : '') + '</div></div></div>'; }).join('') + '</div>' : '') +
    '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function evSemana() {
  var cultos = (igr.config || {}).cultos || [], d0 = parseData(hoje()), novos = [];
  for (var i = 0; i < 7; i++) {
    var d = new Date(d0); d.setDate(d.getDate() + i);
    cultos.forEach(function (c) {
      if (String(c.dia) === '' || +c.dia !== d.getDay()) return;
      var data = isoData(d);
      if (EVS().some(function (e) { return e.data === data && (e.inicio || '') === (c.horario || ''); })) return;
      var ini = minStr(c.horario);
      novos.push({ tipo: 'Culto', titulo: c.nome || 'Culto', data: data, inicio: c.horario || '', fim: ini === null ? '' : hhmm(ini + 120), liberado: true, antes: 60, depois: 120 });
    });
  }
  if (!novos.length) return toast('Os cultos fixos dos próximos 7 dias já estão criados.');
  if (!confirm('Criar ' + novos.length + ' culto(s) com o cadastro de visitantes liberado?')) return;
  carregando(true, 'Criando cultos...');
  var p = Promise.resolve();
  novos.forEach(function (ev) { p = p.then(function () { return salvarEventoV39(ev).then(function (r) { db.eventos = (db.eventos || []).concat([r.evento]); }); }); });
  p.then(function () { salvarDB(); render(); toast(novos.length + ' culto(s) criado(s) ✓'); }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}

/* ── configurações da igreja ── */
var cfgDraft = null, logoNovo = null, iconeNovo = null;
function mascaraCnpj(t) {
  var d = soDigitos(t).slice(0, 14), r = d;
  if (d.length > 12) r = d.slice(0, 2) + '.' + d.slice(2, 5) + '.' + d.slice(5, 8) + '/' + d.slice(8, 12) + '-' + d.slice(12);
  else if (d.length > 8) r = d.slice(0, 2) + '.' + d.slice(2, 5) + '.' + d.slice(5, 8) + '/' + d.slice(8);
  else if (d.length > 5) r = d.slice(0, 2) + '.' + d.slice(2, 5) + '.' + d.slice(5);
  else if (d.length > 2) r = d.slice(0, 2) + '.' + d.slice(2);
  return r;
}
function lerCfgForm() {
  if (!$('cf-nome')) return cfgDraft;
  var c = { nome: $('cf-nome').value.trim(), cnpj: $('cf-cnpj').value.trim(), fundacao: $('cf-fund').value,
    razaoSocial: $('cf-razao') ? $('cf-razao').value.trim() : ((cfgDraft && cfgDraft.razaoSocial) || ''),   // CAD-1
    ie: $('cf-ie') ? $('cf-ie').value.trim() : ((cfgDraft && cfgDraft.ie) || ''), im: $('cf-im') ? $('cf-im').value.trim() : ((cfgDraft && cfgDraft.im) || ''), pastorPresidente: $('cf-pastor').value.trim(), cultos: [],
    endereco: { cep: mascaraCep($('cf-cep').value), rua: $('cf-endereco').value.trim(), numero: $('cf-numero').value.trim(), complemento: $('cf-complemento').value.trim(),
                bairro: $('cf-bairro').value.trim(), cidade: $('cf-cidade').value.trim() },
    bairros: ((cfgDraft && cfgDraft.bairros) || (igr.config && igr.config.bairros) || []).slice(),
    cor: $('cf-cor') ? $('cf-cor').value : ((cfgDraft && cfgDraft.cor) || ''),
    encarregadoNome: $('cf-enc-nome') ? $('cf-enc-nome').value.trim() : ((cfgDraft && cfgDraft.encarregadoNome) || ''),   // CONFIG-1: encarregado em 3 campos
    encarregadoTelefone: $('cf-enc-fone') ? $('cf-enc-fone').value.trim() : ((cfgDraft && cfgDraft.encarregadoTelefone) || ''),
    encarregadoEmail: $('cf-enc-email') ? $('cf-enc-email').value.trim() : ((cfgDraft && cfgDraft.encarregadoEmail) || ''),
    politica: $('cf-politica') ? $('cf-politica').value : (cfgDraft ? cfgDraft.politica : undefined),
    politicaModelo: cfgDraft ? cfgDraft.politicaModelo : '', politicaAnterior: cfgDraft ? cfgDraft.politicaAnterior : '',
    politicaVersao: cfgDraft ? cfgDraft.politicaVersao : '', politicaPublicadaEm: cfgDraft ? cfgDraft.politicaPublicadaEm : '', politicaFonte: cfgDraft ? cfgDraft.politicaFonte : '',
    politicaNovaV: $('cf-politica-versao') ? $('cf-politica-versao').value.trim() : (cfgDraft ? cfgDraft.politicaNovaV : '') };
  if (cfgDraft) { c._polCarregando = cfgDraft._polCarregando; c._orig = cfgDraft._orig; }   // CONFIG-2: sem isto cada redesenho pedia a política de novo e perdia a referência do "não alterado"
  c.encarregado = [c.encarregadoNome, c.encarregadoTelefone, c.encarregadoEmail].filter(Boolean).join(' · ');   // texto único para a fonte antiga
  var rows = document.querySelectorAll('.cf-culto');
  for (var i = 0; i < rows.length; i++) {
    var r = rows[i];
    c.cultos.push({ dia: r.querySelector('.cf-dia').value, horario: r.querySelector('.cf-hora').value, nome: r.querySelector('.cf-nomec').value.trim() });
  }
  return c;
}
/* CONFIG-2: chave dos campos de Dados da igreja, para saber se algo foi digitado (política fica de fora: é guardada à parte) */
function cfgChave(c) {
  c = c || {}; var e = c.endereco || {}, t = function (x) { return String(x == null ? '' : x).trim(); };
  return JSON.stringify([t(c.nome), soDigitos(c.cnpj || ''), t(c.razaoSocial), t(c.ie), t(c.im), t(c.fundacao), t(c.pastorPresidente),
    soDigitos(e.cep || ''), t(e.rua), t(e.numero), t(e.complemento), t(e.bairro), t(e.cidade),
    (c.cultos || []).map(function (x) { return [t(x.dia), t(x.horario).slice(0, 5), t(x.nome)]; }),
    t(c.cor || COR_PADRAO).toUpperCase(), t(c.encarregadoNome), soDigitos(c.encarregadoTelefone || ''), t(c.encarregadoEmail)]);
}
function cfgDraftAlterado() {
  if (!cfgDraft) return false;
  var atual = $('cf-nome') ? lerCfgForm() : cfgDraft;
  return !!(logoNovo || iconeNovo) || cfgChave(atual) !== cfgDraft._orig;
}
var cfgPolGuardada = null, cfgDraftDesenhado = null;   // CONFIG-2: política (e o que foi digitado nela) mantida quando a tela é refeita com os dados do banco
function rConfig() {
  if (!pode('config')) return '<div class="g-empty">Sem permissão.</div>';
  if (!cfgDraft) { var b = igr.config || {}; cfgDraft = { nome: b.nome || '', cnpj: b.cnpj ? mascaraCnpj(b.cnpj) : '', razaoSocial: b.razaoSocial || '', ie: b.ie || '', im: b.im || '', fundacao: b.fundacao || '', pastorPresidente: b.pastorPresidente || '', cultos: (b.cultos || []).slice(),
    endereco: JSON.parse(JSON.stringify(b.endereco || {})), bairros: (b.bairros || []).slice(), cor: b.cor || '' };
    var ep = (b.encarregadoNome || b.encarregadoTelefone || b.encarregadoEmail) ? { nome: b.encarregadoNome || '', fone: b.encarregadoTelefone || '', email: b.encarregadoEmail || '' } : cfgEncarregadoPartes(b.encarregado);   // CONFIG-1: texto antigo vira 3 campos
    cfgDraft.encarregadoNome = ep.nome; cfgDraft.encarregadoTelefone = ep.fone; cfgDraft.encarregadoEmail = ep.email;
    cfgDraft._orig = cfgChave(cfgDraft);
    if (cfgPolGuardada) { ['politica', 'politicaModelo', 'politicaAnterior', 'politicaVersao', 'politicaPublicadaEm', 'politicaFonte', 'politicaNovaV', '_polCarregando'].forEach(function (k) { if (cfgPolGuardada[k] !== undefined) cfgDraft[k] = cfgPolGuardada[k]; }); cfgPolGuardada = null; } }
  if (cfgDraft.politica === undefined && !cfgDraft._polCarregando) {
    cfgDraft._polCarregando = true;
    politicaTexto().then(function (r) {
      if (!cfgDraft) return;
      cfgDraft.politicaVersao = (r && r.versao) || ''; cfgDraft.politicaPublicadaEm = (r && r.publicadaEm) || ''; cfgDraft.politicaFonte = (r && r.fonte) || 'legado';
      if (r && r.ok && typeof r.modelo === 'string' && r.modelo) {   // POLITICA_1: o editor mostra o modelo com os marcadores {{...}}; quem lê vê o texto preenchido
        cfgDraft.politica = r.modelo;
      } else {
        cfgDraft.politica = r && r.ok ? r.texto : ''; cfgDraft.politicaModelo = r && r.ok && r.modelo ? r.texto : (cfgDraft.politicaModelo || '');
        if (r && r.ok && r.modelo) cfgDraft.politicaModelo = r.texto;
      }
      if (cfg.token === 'supabase-v39' && cfgDraft.politicaFonte !== 'supabase') return politicaModeloV1();   // CONFIG-1b: sem versão publicada, o editor já vem com o modelo v1
      if (cfg.aba === 'config') renderFundo();
    }).catch(function () { if (cfgDraft) cfgDraft.politica = ''; });
  }
  var c = cfgDraft, logo = logoNovo === '__remover__' ? '' : (logoNovo || igr.logo), icone = iconeNovo === '__remover__' ? '' : (iconeNovo || igr.icone);
  cfgDraftDesenhado = cfgDraft;
  var soLeitura = cfgV39Ativo() && papel() !== 'master';   // CONFIG-2: o banco (v39_config_save) só aceita o master; antes os outros preenchiam e o Salvar falhava
  return (soLeitura ? '<div class="g-alert g-alert--warning" style="margin-bottom:12px">Só o <b>master</b> salva os Dados da igreja, horários de culto e privacidade. Você pode consultar.</div>' : '') +
    '<div class="g-masonry">' +   // DS-6: cartões em 2 colunas no computador
    '<div class="g-card"><h3>Dados da igreja</h3>' +
    '<div class="g2" style="align-items:start">' +
    '<div><label>Logo (tela de login)</label><div class="fotoprev" data-a="escolherLogo" id="cf-logoprev" style="height:120px;background-size:contain;background-color:var(--g-cloud);' +
      (logo ? 'background-image:url(\'' + logo + '\');border:none;color:transparent' : '') + '">Toque para escolher</div>' +
      (logo ? '<div style="text-align:right;margin-top:6px"><span class="g-badge g-badge--neutral" data-a="removerLogo" style="cursor:pointer">remover</span></div>' : '') +
      '<div style="font-size:10.5px;color:var(--g-muted);margin-top:4px;line-height:1.4">PNG, de preferência com fundo transparente. Formato livre (horizontal ou quadrado).</div></div>' +
    '<div><label>Ícone (barra e telas internas)</label><div class="fotoprev" data-a="escolherIcone" id="cf-iconeprev" style="height:120px;width:120px;margin:0 auto;border-radius:24px;background-size:cover;background-color:var(--g-cloud);' +
      (icone ? 'background-image:url(\'' + icone + '\');border:none;color:transparent' : '') + '">Toque para escolher</div>' +
      (icone ? '<div style="text-align:right;margin-top:6px"><span class="g-badge g-badge--neutral" data-a="removerIcone" style="cursor:pointer">remover</span></div>' : '') +
      '<div style="font-size:10.5px;color:var(--g-muted);margin-top:4px;line-height:1.4">Imagem quadrada (é recortada no centro). Aparece na barra superior, nos GCs sem foto e na aba do navegador.</div></div></div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:8px;line-height:1.5">Depois de salvar, o nome e as imagens da igreja passam a aparecer para todos. Sem ícone, o app usa o logo; sem os dois, usa o 2Gather.</div>' +
    '<div class="g-field-label" id="cf-cor-rot">Cor da igreja</div><div class="cores" role="group" aria-labelledby="cf-cor-rot" data-ds-exception="cores que a igreja pode escolher">' + CORES_SUGERIDAS.map(function (k) {
      return '<span data-a="cfCor" data-v="' + k + '" role="button" aria-label="Cor ' + k + '" style="background:' + k + '" class="' + (String(c.cor || COR_PADRAO).toUpperCase() === k ? 'on' : '') + '"></span>';
    }).join('') + '<input type="color" id="cf-cor" value="' + esc(c.cor || COR_PADRAO) + '" title="Outra cor" aria-label="Outra cor"></div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">Cor de destaque de botões, ícones e marcações para todos os usuários. Padrão: azul.</div>' +
    '<label>Nome da igreja</label><input id="cf-nome" value="' + esc(c.nome) + '" placeholder="Ex.: Viver Church Matão">' +
    (cfg.token === 'supabase-v39' ? '<label>Razão social</label><input id="cf-razao" value="' + esc(c.razaoSocial) + '" placeholder="Como está no CNPJ">' : '') +
    '<div class="g2"><div><label>CNPJ</label><input id="cf-cnpj" inputmode="numeric" value="' + esc(c.cnpj) + '" placeholder="00.000.000/0000-00"></div>' +
    '<div><label>Data de fundação</label><input id="cf-fund" type="date" value="' + esc(c.fundacao) + '"></div></div>' +
    (cfg.token === 'supabase-v39' ? '<div class="g2"><div><label>Inscrição estadual</label><input id="cf-ie" value="' + esc(c.ie) + '"></div>' +
      '<div><label>Inscrição municipal</label><input id="cf-im" value="' + esc(c.im) + '"></div></div>' +
      '<div style="font-size:11px;color:var(--g-muted);margin-top:6px;line-height:1.5">Cadastro legal único: o mesmo CNPJ, razão social e endereço aparecem no Financeiro (Entidades), nos relatórios e na política de privacidade.</div>' : '') +
    '<label>Pastor presidente</label><input id="cf-pastor" value="' + esc(c.pastorPresidente) + '"></div>' + blocoConfigEndereco(c) + blocoConfigInstitutos() + blocoConfigFiliais() +
    '<div class="g-card"><h3>Horários de culto</h3>' + (c.cultos.length ? c.cultos.map(function (x, i) {
      return '<div class="cf-culto" style="border:1.5px solid var(--g-line);border-radius:12px;padding:4px 10px 10px;margin-bottom:8px">' +
        '<div class="g2"><div><label>Dia</label><select class="cf-dia">' + opts(DIAS.map(function (d, j) { return [String(j), d]; }), x.dia) + '</select></div>' +
        '<div><label>Hora</label><input class="cf-hora" type="time" value="' + esc(x.horario) + '"></div></div>' +
        '<label>Nome do culto</label><div style="display:flex;gap:8px"><input class="cf-nomec" value="' + esc(x.nome) + '" placeholder="Culto da Família">' +
        '<button class="g-btn g-btn--danger g-btn--sm" data-a="cfRemCulto" data-v="' + i + '" style="padding:0 14px">×</button></div></div>';
    }).join('') : '<div class="g-empty" style="padding:10px">Nenhum culto fixo cadastrado.</div>') +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfAddCulto">+ Adicionar horário</button>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:8px">Usados para criar os cultos da semana com um toque, na aba Cultos.</div></div>' +
    (cfg.token === 'supabase-v39' && window.G2_LOC ? G2_LOC.cartaoConfig() : '') +   // CAL-1B: Configurações › Locais
    '<div class="g-card"><h3>Privacidade e LGPD</h3>' +
    '<label>Responsável pelos dados (encarregado) — nome</label><input id="cf-enc-nome" value="' + esc(c.encarregadoNome) + '" placeholder="Ex.: Maria Souza">' +
    '<div class="g2"><div><label>Telefone do encarregado</label><input id="cf-enc-fone" inputmode="tel" value="' + esc(c.encarregadoTelefone) + '" placeholder="(16) 99999-0000"></div>' +
    '<div><label>E-mail do encarregado</label><input id="cf-enc-email" type="email" value="' + esc(c.encarregadoEmail) + '" placeholder="dados@igreja.org"></div></div>' +
    '<label>Política de privacidade</label>' +
    (c.politica === undefined ? '<div class="g-empty" style="padding:10px">Carregando...</div>'
      : '<textarea id="cf-politica" rows="12" style="font-size:13px;line-height:1.5">' + esc(c.politica) + '</textarea>') +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:6px;line-height:1.5">É um <b>modelo</b> — revise com um advogado antes de divulgar. Ao alterar o texto, todos os usuários precisarão aceitar a nova versão no próximo acesso.</div>' +
    (cfg.token === 'supabase-v39' ? '<div style="font-size:11px;color:var(--g-muted);margin-top:4px;line-height:1.5">Marcadores preenchidos com o cadastro da igreja (Financeiro › Entidades): <code>{{IGREJA_NOME}}</code> <code>{{IGREJA_CNPJ}}</code> <code>{{IGREJA_ENDERECO}}</code> <code>{{ENCARREGADO_NOME}}</code> <code>{{ENCARREGADO_EMAIL}}</code> <code>{{ENCARREGADO_TELEFONE}}</code>. Atualizar o cadastro muda o texto exibido sem nova versão.</div>' : '') +
    (c.politicaModelo || c.politicaAnterior ? '<div style="text-align:right;margin-top:6px">' +
      (c.politicaAnterior ? '<span class="g-badge g-badge--neutral" data-a="cfPoliticaAnterior" style="cursor:pointer;margin-right:6px">usar texto anterior</span>' : '') +
      (c.politicaModelo ? '<span class="g-badge g-badge--neutral" data-a="cfModeloPolitica" style="cursor:pointer">restaurar modelo</span>' : '') + '</div>' : '') +
    blocoPublicarPolitica(c) + blocoRestringidas() + '</div>' +
    blocoJornadaCfg() +
    (cfg.token === 'supabase-v39' && papel() === 'master' ? '<div class="g-card"><h3>Perfis e acessos</h3>' +   // USUARIOS-8: perfil e acesso num lugar só (Configurações)
      '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin-bottom:8px">Perfis por ministério e função, usuários e o cadastro de novos usuários ficam agora em <b>Configurações › Perfis e acessos</b>.</div>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-a="aba" data-v="conta">Ir para Perfis e acessos</button></div>' : '') +
    '</div><div class="g-actions g-actions--form g-actions--sticky"><button class="g-btn g-btn--primary g-btn--lg" data-a="cfSalvar">Salvar configurações</button></div>';
}
/* CAD-IGREJA-1: esta igreja aparece no campo "Igreja" da tela Solicitar acesso? (só master; salvo à parte, na hora) */
var cadIgr = { igreja: '', dados: null, carregando: false };
function blocoCadIgreja() {
  if (cfg.token !== 'supabase-v39' || papel() !== 'master') return '';
  var ig = cfg.usuario && cfg.usuario.igrejaId;
  if (cadIgr.igreja !== ig) { cadIgr = { igreja: ig, dados: null, carregando: false }; }
  if (!cadIgr.dados && !cadIgr.carregando) {
    cadIgr.carregando = true;
    v39RpcApp('v39_signup_church_get', { p_church_id: ig }).then(function (r) { cadIgr.dados = r || {}; })
      .catch(function (e) { cadIgr.dados = { erro: /PGRST202|find the function|does not exist/i.test(String(e && (e.message || e.details))) ? 'ausente' : 'falha' }; })
      .then(function () { cadIgr.carregando = false; if (cfg.aba === 'config') renderFundo(); });
  }
  var d = cadIgr.dados, corpo;
  if (!d) corpo = '<div class="g-empty" style="padding:10px">Carregando...</div>';
  else if (d.erro === 'ausente') return '';   // banco sem CAD_IGREJA_1: card não aparece
  else if (d.erro) corpo = '<div class="g-empty" style="padding:10px">Não foi possível carregar.</div>';
  else corpo = '<div style="font-size:13.5px;font-weight:600">Aceita cadastro pela tela Solicitar acesso: <span class="pill ' + (d.aceita ? 'p-verde' : 'p-cinza') + '">' + (d.aceita ? 'sim' : 'não') + '</span></div>' +
    '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin-top:6px">' + (d.temPolitica
      ? (d.aparece ? 'Esta igreja <b>aparece</b> no campo "Igreja" do cadastro (Política de Privacidade versão ' + esc(d.versaoPolitica || '') + ').' : 'Esta igreja <b>não aparece</b> no cadastro.')
      : 'Publique a Política de Privacidade desta igreja (quadro Privacidade e LGPD) antes de aceitar cadastros.') +
    ' Com uma igreja só liberada, o campo "Igreja" fica escondido.</div>' +
    (d.aceita || d.temPolitica ? '<button class="g-btn ' + (d.aceita ? 'g-btn--outline' : 'g-btn--primary') + ' g-btn--sm" data-a="cfCadIgreja" data-v="' + (d.aceita ? 'nao' : 'sim') + '" style="margin-top:8px">' + (d.aceita ? 'Tirar do cadastro' : 'Liberar no cadastro') + '</button>' : '');
  return '<div class="g-card"><h3>Cadastro de novos usuários</h3>' + corpo + '</div>';
}
/* SYNC-V39-17: etapas da jornada (salvas à parte, com o botão do próprio quadro) */
var jorDraft = null;
function jorLer() {
  if (!jorDraft) return;
  var ins = document.querySelectorAll('.cf-jor');
  for (var i = 0; i < ins.length; i++) { var et = jorDraft.etapas[+ins[i].getAttribute('data-i')]; if (et) et.nome = ins[i].value; }   // CONFIG-2: sem quebrar se a lista mudou
  ['visitante', 'promovido', 'membro'].forEach(function (k) { var el = $('cf-jor-' + k); if (el) jorDraft[k] = +el.value; });
}
function blocoJornadaCfg() {
  if (!jorDraft) jorDraft = { etapas: ETAPAS.filter(function (e) { return e !== 'Instituto'; }).map(function (e) { return { nome: e, orig: e }; }),
    visitante: Math.max(0, ETAPAS.indexOf(JV())), promovido: Math.max(0, ETAPAS.indexOf(JP())), membro: Math.max(0, ETAPAS.indexOf(JM())) };
  var ed = JORNADA.podeEditar, d = jorDraft, opE = d.etapas.map(function (e, i) { return [String(i), e.nome || '(sem nome)']; });
  var h = '<div class="g-card"><h3>Jornada da pessoa</h3><div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin-bottom:6px">Etapas usadas na ficha e nos relatórios. A etapa <b>Instituto</b> é fixa (pessoas atendidas pelo Instituto). Etapa com pessoas não pode ser excluída: renomeie ou mova as pessoas antes.</div>' +
    d.etapas.map(function (e, i) {
      var n = (JORNADA.emUso || {})[e.orig] || 0;
      return '<div style="display:flex;gap:6px;align-items:center;margin-bottom:6px"><input class="cf-jor" data-i="' + i + '" aria-label="Nome da etapa ' + (i + 1) + '" value="' + esc(e.nome) + '" maxlength="60"' + (ed ? '' : ' disabled') + ' style="flex:1">' +
        (n ? '<span class="g-badge g-badge--neutral" title="pessoas nesta etapa">' + n + '</span>' : '') +
        (ed ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfJorMover" data-v="' + i + '|-1" style="padding:0 10px"' + (i ? '' : ' disabled') + ' aria-label="Subir">↑</button>' +
              '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfJorMover" data-v="' + i + '|1" style="padding:0 10px"' + (i < d.etapas.length - 1 ? '' : ' disabled') + ' aria-label="Descer">↓</button>' +
              '<button class="g-btn g-btn--danger g-btn--sm" data-a="cfJorRem" data-v="' + i + '" style="padding:0 12px"' + (n ? ' disabled title="Há pessoas nesta etapa"' : '') + ' aria-label="Excluir">×</button>' : '') + '</div>';
    }).join('') +
    '<div style="display:flex;gap:6px;align-items:center;margin-bottom:6px"><input value="Instituto" aria-label="Etapa fixa Instituto" disabled style="flex:1"><span class="g-badge g-badge--neutral">fixa</span></div>' +
    (ed ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfJorAdd">+ Adicionar etapa</button>' : '') +
    '<div class="g2" style="margin-top:6px"><div><label>Etapa de quem visita</label><select id="cf-jor-visitante"' + (ed ? '' : ' disabled') + '>' + opts(opE, String(d.visitante)) + '</select></div>' +
    '<div><label>Após a ' + VISITAS_PARA_ATIVO + 'ª presença</label><select id="cf-jor-promovido"' + (ed ? '' : ' disabled') + '>' + opts(opE, String(d.promovido)) + '</select></div></div>' +
    '<label>Etapa de quem é cadastrado como membro</label><select id="cf-jor-membro"' + (ed ? '' : ' disabled') + '>' + opts(opE, String(d.membro)) + '</select>' +
    (ed ? '<div style="height:10px"></div><button class="g-btn g-btn--outline" data-a="cfJorSalvar">Salvar etapas da jornada</button>' : '<div style="font-size:11px;color:var(--g-muted);margin-top:8px">Somente master, pastor ou secretaria alteram as etapas.</div>') + '</div>';
  return h;
}
function cfJorSalvar() {
  jorLer();
  var d = jorDraft, nomes = d.etapas.map(function (e) { return String(e.nome || '').trim(); });
  if (nomes.some(function (n) { return !n; })) return toast('Preencha o nome de todas as etapas (ou exclua as vazias).');
  if (nomes.some(function (n, i) { return nomes.indexOf(n) !== i; })) return toast('Há etapas com o mesmo nome.');
  if (nomes.indexOf('Instituto') >= 0) return toast('“Instituto” já é uma etapa fixa.');
  var ren = d.etapas.filter(function (e) { return e.orig && e.orig !== String(e.nome).trim(); }).map(function (e) { return { de: e.orig, para: String(e.nome).trim() }; });
  cfgDraft = lerCfgForm(); carregando(true, 'Salvando etapas...');
  v39RpcApp('v39_journey_stages_save', { p_church_id: cfg.usuario && cfg.usuario.igrejaId, p: { etapas: nomes, visitante: nomes[d.visitante], promovido: nomes[d.promovido], membro: nomes[d.membro], renomear: ren } })
    .then(function (r) {
      aplicarJornada(r);
      (db.pessoas || []).forEach(function (p) { ren.forEach(function (x) { if (p.jornada === x.de) p.jornada = x.para; }); });
      salvarDB(); jorDraft = null; toast('Etapas da jornada salvas ✓'); render();
    })
    .catch(function (e) {
      var t = String((e && (e.message || e.details)) || '');
      toast(/JOURNEY_STAGE_IN_USE|Ha pessoas/.test(t) ? t.replace(/^.*?Ha pessoas/, 'Há pessoas') : /PERMISSION/.test(t) ? 'Somente master, pastor ou secretaria alteram a jornada.' : 'Não foi possível salvar: ' + t, 7000);
    }).then(function () { carregando(false); });
}
function processarLogo(file) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var max = 360, url = '';
      for (var t = 0; t < 7; t++) {
        var k = Math.min(1, max / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
        cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
        url = cv.toDataURL('image/png');
        if (url.length > 45000) url = cv.toDataURL('image/jpeg', 0.8);
        if (url.length < 45000) break;
        max = Math.round(max * 0.8);
      }
      if (url.length >= 45000) return toast('Não foi possível reduzir este logo. Tente outra imagem.');
      cfgDraft = lerCfgForm(); logoNovo = url; render();
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}
function cfSalvar() {
  var c = lerCfgForm();
  if (!c) return;
  if (!String(c.nome || '').trim()) return toast('Informe o nome da igreja.', 4000);   // CONFIG-2: o banco recusa sem nome; avisa antes de enviar
  var dCnpj = soDigitos(c.cnpj); if (dCnpj && dCnpj.length !== 14) return toast('CNPJ deve ter 14 números (ou deixe em branco).', 4500);
  if (c.encarregadoEmail && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(c.encarregadoEmail)) return toast('E-mail do encarregado inválido.', 4500);
  c.cultos = c.cultos.filter(function (x) { return x.horario || x.nome; });
  if (logoNovo) c.logo = logoNovo;
  if (iconeNovo) c.icone = iconeNovo;
  delete c.politicaModelo; delete c.politicaAnterior; delete c._polCarregando;
  delete c.politicaVersao; delete c.politicaPublicadaEm; delete c.politicaFonte; delete c.politicaNovaV;   // LGPD-1: a política v39 é publicada em separado (lgpdPublicar)
  var icF = iconeNovo === '__remover__' ? '' : (iconeNovo || igr.icone), lgF = logoNovo === '__remover__' ? '' : (logoNovo || igr.logo);
  var srcFav = (iconeNovo || logoNovo) ? (icF || lgF) : '';      // ícone da aba só é regerado quando alguma imagem muda
  if (srcFav && !c._favOk) {
    return gerarFavicon(srcFav).then(function (f) { c.favicon = f; c._favOk = 1; enviarCfg(c); }).catch(function () { c._favOk = 1; enviarCfg(c); });
  }
  enviarCfg(c);
}
function gerarFavicon(src) {
  return new Promise(function (res, rej) {
    var img = new Image();
    img.onload = function () {
      var cv = document.createElement('canvas'); cv.width = 64; cv.height = 64;
      var cx = cv.getContext('2d'), k = Math.min(64 / img.width, 64 / img.height), w = img.width * k, h = img.height * k;
      cx.drawImage(img, (64 - w) / 2, (64 - h) / 2, w, h);
      res(cv.toDataURL('image/png'));
    };
    img.onerror = rej; img.src = src;
  });
}
function enviarCfg(c) {
  delete c._favOk;
  if (c.politica === undefined) delete c.politica;
  var verAntes = (igr.config || {}).politicaV;
  cfgGeracao++;   // CONFIG-2: leitura do banco que já estava a caminho não sobrescreve o que este Salvar gravar
  carregando(true, 'Salvando...');
  var envio = cfgV39Ativo() ? salvarConfigV39(c)   // CONFIG-1: v39 grava no Supabase (antes: 'salvarConfig' não mapeado)
    : chamar('salvarConfig', { config: c }, function (i, n) { $('carregando-txt').textContent = 'Enviando logo ' + i + '/' + n + '...'; });
  envio.then(function (r) {
    igr.config = r.config;
    if (logoNovo === '__remover__') { igr.logo = ''; igr.logoV = ''; } else if (logoNovo) { igr.logo = logoNovo; igr.logoV = r.config.logoV; }
    if (iconeNovo === '__remover__') { igr.icone = ''; igr.iconeV = ''; } else if (iconeNovo) { igr.icone = iconeNovo; igr.iconeV = r.config.iconeV; }
    if (r.config.salvoSupabase) { if (igr.logo) igr.logoV = r.config.logoV; if (igr.icone) igr.iconeV = r.config.iconeV; }   // 1ª gravação: logo/ícone da v38 subiram
    salvarIgr(); aplicarLogo(); logoNovo = null; iconeNovo = null; cfgDraft = null;
    toast(r.config.politicaV !== verAntes ? 'Configurações salvas ✓ — nova versão da política: todos aceitarão no próximo acesso' : 'Configurações salvas ✓', 4500); render();
    if (r.config.politicaV !== verAntes) { cfg.usuario.consent = false; salvarCfg(); setTimeout(verificarConsentimento, 600); }
  }).catch(function (e) {
    var t = String((e && (e.message || e.code)) || '');
    toast(/PERMISSION_DENIED|So o master/i.test(t) ? 'Só o master salva as configurações da igreja.' : /CAMPO_INVALIDO|22007/.test(String(e && e.code)) || /inv[aá]lid/i.test(t) ? t : 'Não foi possível salvar: ' + (t || 'tente de novo.'), 6000);   // CONFIG-2: antes a mensagem podia sair vazia
  }).then(function () { carregando(false); });
}

/* LGPD-1: publicar versão da política (v39_privacy_policy_publish). O banco exige privacy.manage (master). */
function podePublicarPolitica() {
  return cfg.token === 'supabase-v39' && (papel() === 'master' || (eu().permissoes || []).indexOf('privacy.manage') >= 0);
}
function proximaVersaoPolitica(v) { var n = parseInt(v, 10); return !v ? '1' : (String(n) === String(v).trim() ? String(n + 1) : ''); }
/* CONFIG-1b: modelo v1 com marcadores {{...}} (v39/politica_modelo_v1.txt, cópia de docs/politica_privacidade_v1_modelo.txt).
   Usado no editor enquanto não há versão publicada no Supabase; o texto anterior (v38), se houver, fica em "usar texto anterior". */
function politicaModeloV1() {
  return fetch('./politica_modelo_v1.txt?v=CONFIG-1b', { cache: 'no-cache' }).then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.text(); })
    .then(function (t) {
      if (!cfgDraft || !String(t || '').trim()) return;
      if (String(cfgDraft.politica || '').trim() && cfgDraft.politica !== t) cfgDraft.politicaAnterior = cfgDraft.politica;
      cfgDraft.politica = t; cfgDraft.politicaModelo = t;
    }).catch(function (e) { console.warn('[2Gather] modelo da política indisponível', e); })
    .then(function () { if (cfg.aba === 'config') renderFundo(); });
}
/* CAD-1: cadastro legal do(s) Instituto(s) em Configurações. Base única: Financeiro › Entidades (v39_fin_entities);
   a tela do Instituto e o Financeiro mostram e editam o mesmo registro. */
function blocoConfigInstitutos() {
  if (cfg.token !== 'supabase-v39') return '';
  if (cfgInstitutos === null) { v39CarregarConfig(); return '<div class="g-card"><h3>Instituto</h3><div class="g-empty" style="padding:10px">Carregando...</div></div>'; }
  var M = window.G2_FIN_ENT, ed = !!(M && typeof M.abrirForm === 'function');
  return '<div class="g-card"><h3>Instituto</h3>' + (cfgInstitutos.length ? cfgInstitutos.map(function (e) {
      var a = e.endereco || {}, end = [[a.rua, a.numero].filter(Boolean).join(', '), a.bairro, [a.cidade, a.uf].filter(Boolean).join('/')].filter(Boolean).join(' · ');
      return '<div style="border:1.5px solid var(--g-line);border-radius:12px;padding:8px 10px;margin-bottom:8px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:start">' +
        '<div><b>' + esc(e.fantasia || e.nome) + '</b>' + (e.ativa === false ? ' <span class="g-badge g-badge--neutral">inativo</span>' : '') +
        '<div style="font-size:12px;color:var(--g-muted);line-height:1.5">' + esc(e.nome) + '<br>' + (e.cnpj ? 'CNPJ ' + esc(mascaraCnpj(e.cnpj)) : 'Sem CNPJ próprio (usa o da igreja)') +
        (e.responsavel ? ' · Responsável: ' + esc(e.responsavel) : '') + (end ? '<br>' + esc(end) : '') + '</div></div>' +
        (ed ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfInstEditar" data-v="' + esc(e.registroId) + '">Editar</button>' : '') + '</div></div>';
    }).join('') : '<div class="g-empty" style="padding:10px">Nenhum Instituto cadastrado.</div>') +
    (ed ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfInstNovo">+ Instituto</button>' : '') +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:8px;line-height:1.5">É o mesmo cadastro do Financeiro (Entidades) e dos documentos do Instituto (receita, prontuário). O nome de exibição e a logo dos documentos ficam na tela do Instituto.</div></div>';
}
function cfgInstAbrir(id) {
  var M = window.G2_FIN_ENT; if (!M || typeof M.abrirForm !== 'function') return toast('Atualize o app para editar o Instituto.', 4000);
  var e = id ? (cfgInstitutos || []).filter(function (x) { return x.registroId === id; })[0] : null;
  if (id && !e) return;
  cfgDraft = lerCfgForm();
  M.abrirForm(e ? Object.assign({ tipo: 'institute' }, e) : null, function () { cfgInstitutos = null; v39CarregarConfig(); toast('Instituto salvo ✓', 3000); });
}
/* ── FIL-1: filiais (derivações do CNPJ da matriz). Cada filial é outra igreja no 2Gather (dados segregados);
   os masters da matriz entram em todas automaticamente (banco: FIL_1). ── */
var K_IGREJA_ATIVA = 'gcbv5_igreja_ativa', cfgFiliais = null;
var FIL_MSG = { PERMISSION_DENIED: 'Só o master da matriz cria ou altera filiais.', BRANCH_LEVEL: 'Filial não pode ter filial: entre na matriz para criar.',
  BRANCH_NAME_INVALID: 'Informe o nome da filial (3 a 120 letras).', BRANCH_INVALID: 'Dados inválidos.', BRANCH_CNPJ_INVALID: 'CNPJ inválido: confira os números.',
  BRANCH_MATRIZ_SEM_CNPJ: 'Cadastre o CNPJ da matriz antes (Dados da igreja).', BRANCH_CNPJ_RAIZ: 'O CNPJ da filial precisa ter a mesma raiz (8 primeiros números) da matriz.',
  BRANCH_CNPJ_EM_USO: 'Este CNPJ já pertence a outra igreja.', BRANCH_NOT_FOUND: 'Filial não encontrada. Atualize a tela.', REASON_REQUIRED: 'Informe o motivo (mínimo de 10 caracteres).',
  ACCESS_DENIED: 'Sem acesso a esta igreja.' };
function filMsg(e) { var t = String((e && (e.message || e.code)) || ''); return FIL_MSG[t] || (/PGRST202|find the function/i.test(t) ? 'O servidor ainda não tem as filiais (rode o FIL_1).' : (t || 'Não foi possível concluir.')); }
function carregarFiliais() {
  if (!cfgV39Ativo()) return;
  cfgFiliais = cfgFiliais || { carregando: true };
  v39RpcApp('v39_branch_list', { p_church_id: cfg.usuario.igrejaId }).then(function (r) { cfgFiliais = r || { filiais: [] }; })
    .catch(function (e) { var t = String((e && (e.message || e.code)) || ''); cfgFiliais = /PGRST202|find the function/i.test(t) ? { indisponivel: true } : { erro: filMsg(e) }; })
    .then(function () { if (cfg.aba === 'config') renderFundo(); });
}
function blocoConfigFiliais() {
  if (cfg.token !== 'supabase-v39') return '';
  if (cfgFiliais === null) { carregarFiliais(); return ''; }
  var F = cfgFiliais; if (F.indisponivel || F.carregando) return '';
  if (F.erro) return '<div class="g-card"><h3>Filiais</h3><div class="g-empty" style="padding:10px">' + esc(F.erro) + '</div></div>';
  var atual = F.atual, mz = F.matriz || {}, naMatriz = atual === mz.id, l = F.filiais || [];
  if (!l.length && !F.podeCriar) return '';
  var h = '<div class="g-card"><h3>Filiais (derivações do CNPJ)</h3>' +
    '<div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin-bottom:8px">Matriz: <b>' + esc(mz.nome || '') + '</b>' + (mz.cnpj ? ' · CNPJ ' + esc(mascaraCnpj(mz.cnpj)) : '') +
    (naMatriz ? ' <span class="g-badge g-badge--success">você está aqui</span>' : (mz.tenhoAcesso ? ' <button class="g-btn g-btn--outline g-btn--sm" data-a="filEntrar" data-v="' + esc(mz.id) + '">Entrar na matriz</button>' : '')) + '</div>';
  h += l.length ? l.map(function (f) {
    var aqui = f.id === atual, ativa = f.status === 'active';
    return '<div style="border:1.5px solid var(--g-line);border-radius:12px;padding:8px 10px;margin-bottom:8px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:start">' +
      '<div><b>' + esc(f.nome) + '</b>' + (aqui ? ' <span class="g-badge g-badge--success">você está aqui</span>' : '') + (ativa ? '' : ' <span class="g-badge g-badge--neutral">inativa</span>') +
      '<div style="font-size:12px;color:var(--g-muted);line-height:1.5">' + (f.cnpj ? 'CNPJ ' + esc(mascaraCnpj(f.cnpj)) : 'Sem CNPJ próprio') +
      ([f.cidade, f.uf].filter(Boolean).length ? ' · ' + esc([f.cidade, f.uf].filter(Boolean).join('/')) : '') + (f.tenhoAcesso ? '' : ' · sem acesso') + '</div></div>' +
      '<div style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end">' +
      (f.tenhoAcesso && ativa && !aqui ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="filEntrar" data-v="' + esc(f.id) + '">Entrar</button>' : '') +
      (F.podeCriar && naMatriz ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="filStatus" data-v="' + esc(f.id) + '|' + (ativa ? 'inactive' : 'active') + '">' + (ativa ? 'Inativar' : 'Reativar') + '</button>' : '') +
      '</div></div></div>';
  }).join('') : '<div class="g-empty" style="padding:10px">Nenhuma filial cadastrada.</div>';
  if (F.podeCriar && naMatriz) h += '<button class="g-btn g-btn--outline g-btn--sm" data-a="filNova">+ Filial</button>';
  return h + '<div style="font-size:11px;color:var(--g-muted);margin-top:8px;line-height:1.5">Cada filial é uma igreja no 2Gather, com membros, GCs, usuários e financeiro próprios. Os masters da matriz entram em todas; os demais usuários só onde forem liberados (tela de Usuários dentro da filial).</div></div>';
}
function filNova() {
  var mz = (cfgFiliais && cfgFiliais.matriz) || {}, raiz = soDigitos(mz.cnpj || '').slice(0, 8);
  abrirModal('<h2 class="g-h2">Nova filial</h2><div class="sb" style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:4px 0">A filial é criada como outra igreja, ligada a esta matriz. Depois, entre nela para completar os dados em Configurações.</div>' +
    '<label>Nome da filial *</label><input id="fl-nome" placeholder="Ex.: Viver Church Araraquara">' +
    '<label>Razão social</label><input id="fl-razao" placeholder="Como está no CNPJ (opcional)">' +
    '<label>CNPJ (opcional)</label><input id="fl-cnpj" inputmode="numeric" value="' + esc(raiz ? mascaraCnpj(raiz) : '') + '" placeholder="00.000.000/0002-00">' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">Derivação do CNPJ da matriz: os 8 primeiros números são os mesmos' + (raiz ? ' (' + esc(mascaraCnpj(raiz)) + ')' : '') + '. Deixe só a raiz para criar sem CNPJ.</div>' +
    '<label>CEP</label><input id="fl-cep" inputmode="numeric" maxlength="9" placeholder="00000-000"><div id="fl-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
    '<label>Endereço</label><input id="fl-endereco"><div class="g2"><div><label>Número</label><input id="fl-numero"></div><div><label>Bairro</label><input id="fl-bairro"></div></div>' +
    '<label>Cidade/UF</label><input id="fl-cidade" placeholder="Ex.: Araraquara/SP">' +
    '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="filSalvar" style="width:100%">Criar filial</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar" style="width:100%">Cancelar</button>');
}
function filPayload(get) {
  var cn = soDigitos(get('fl-cnpj')); if (cn.length === 8) cn = '';   // só a raiz pré-preenchida = sem CNPJ
  var cid = get('fl-cidade'), m = cid.match(/^(.*?)\s*[\/-]\s*([A-Za-z]{2})$/);
  return { nome: get('fl-nome'), razaoSocial: get('fl-razao'), cnpj: cn,
    endereco: { cep: mascaraCep(get('fl-cep')), rua: get('fl-endereco'), numero: get('fl-numero'), bairro: get('fl-bairro'), cidade: m ? m[1] : cid, uf: m ? m[2].toUpperCase() : '' } };
}
function filSalvar() {
  var p = filPayload(function (id) { var e = $(id); return e ? e.value.trim() : ''; });
  if (p.nome.length < 3) return toast('Informe o nome da filial.');
  if (p.cnpj && p.cnpj.length !== 14) return toast('CNPJ deve ter 14 números (ou deixe só a raiz para criar sem CNPJ).', 5000);
  carregando(true, 'Criando filial...');
  v39RpcApp('v39_branch_create', { p_church_id: cfg.usuario.igrejaId, p: p }).then(function (r) {
    cfgFiliais = (r && r.lista) || null; fechar(); toast('Filial criada ✓ Use "Entrar" para abrir e completar os dados.', 5000); render();
  }).catch(function (e) { toast(filMsg(e), 6000); }).then(function () { carregando(false); });
}
function filStatus(v) {
  var x = String(v || '').split('|'), f = ((cfgFiliais && cfgFiliais.filiais) || []).filter(function (y) { return y.id === x[0]; })[0]; if (!f) return;
  abrirModal('<h2 class="g-h2">' + (x[1] === 'inactive' ? 'Inativar' : 'Reativar') + ' filial</h2><div class="sb" style="margin:4px 0">' + esc(f.nome) + '</div>' +
    (x[1] === 'inactive' ? '<div style="font-size:12px;color:var(--g-muted);line-height:1.5">Nada é apagado. A filial deixa de aparecer para entrar até ser reativada.</div>' : '') +
    '<label>Motivo *</label><textarea id="fl-motivo" rows="3" placeholder="Mínimo de 10 caracteres"></textarea>' +
    '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="filStatusOk" data-v="' + esc(v) + '" style="width:100%">Confirmar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar" style="width:100%">Cancelar</button>');
}
function filStatusOk(v) {
  var x = String(v || '').split('|'), mot = $('fl-motivo') ? $('fl-motivo').value.trim() : '';
  if (mot.length < 10) return toast('Informe o motivo (mínimo de 10 caracteres).');
  carregando(true, 'Salvando...');
  v39RpcApp('v39_branch_set_status', { p_church_id: cfg.usuario.igrejaId, p_branch_id: x[0], p_status: x[1], p_reason: mot }).then(function (r) {
    cfgFiliais = (r && r.lista) || null; fechar(); render();
  }).catch(function (e) { toast(filMsg(e), 6000); }).then(function () { carregando(false); });
}
/* FIL-2: escolher a igreja (matriz ou filial) pelo menu do usuário. Só master; lista só onde há acesso ativo. */
function abrirTrocaIgreja() {
  if (eu().papel !== 'master') return toast('Só o master troca de igreja por aqui.', 4000);
  abrirModal('<h2 class="g-h2">Trocar de igreja</h2><div id="ti-lista"><div class="g-empty" style="padding:10px">Carregando...</div></div>' +
    '<div style="height:12px"></div><button class="g-btn g-btn--outline" data-a="fechar" style="width:100%">Fechar</button>');
  v39RpcApp('v39_branch_list', { p_church_id: cfg.usuario.igrejaId }).then(function (r) {
    cfgFiliais = r || cfgFiliais;
    var el = $('ti-lista'); if (!el) return;
    el.innerHTML = htmlTrocaIgreja(r || {});
  }).catch(function (e) { var el = $('ti-lista'); if (el) el.innerHTML = '<div class="g-empty" style="padding:10px">' + esc(filMsg(e)) + '</div>'; });
}
function htmlTrocaIgreja(F) {
  var atual = F.atual, mz = F.matriz || {}, itens = [];
  if (mz.id && mz.tenhoAcesso) itens.push({ id: mz.id, nome: mz.nome, cnpj: mz.cnpj, tipo: 'Matriz' });
  (F.filiais || []).forEach(function (f) { if (f.tenhoAcesso && f.status === 'active') itens.push({ id: f.id, nome: f.nome, cnpj: f.cnpj, tipo: 'Filial', local: [f.cidade, f.uf].filter(Boolean).join('/') }); });
  if (itens.length < 2) return '<div class="g-empty" style="padding:10px">Você só tem acesso a esta igreja. As filiais são criadas em Configurações › Filiais.</div>';
  return '<div style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:4px 0 8px">Ao trocar, o app recarrega com os dados da igreja escolhida.</div>' +
    itens.map(function (x) {
      var aqui = x.id === atual;
      return '<div style="border:1.5px solid ' + (aqui ? 'var(--pri)' : 'var(--g-line)') + ';border-radius:12px;padding:8px 10px;margin-bottom:8px;display:flex;justify-content:space-between;gap:8px;align-items:center">' +
        '<div style="min-width:0"><b>' + esc(x.nome) + '</b> <span class="pill ' + (x.tipo === 'Matriz' ? 'p-dour' : 'p-verde') + '">' + x.tipo + '</span>' +
        '<div style="font-size:12px;color:var(--g-muted)">' + (x.cnpj ? 'CNPJ ' + esc(mascaraCnpj(x.cnpj)) : 'Sem CNPJ próprio') + (x.local ? ' · ' + esc(x.local) : '') + '</div></div>' +
        (aqui ? '<span class="g-badge g-badge--success">você está aqui</span>' : '<button class="g-btn g-btn--primary g-btn--sm" data-a="filEntrar" data-v="' + esc(x.id) + '">Entrar</button>') + '</div>';
    }).join('');
}
/** Troca a igreja da sessão (matriz/filial): só sem alterações pendentes; limpa os dados locais e recarrega com o perfil daquela igreja. */
function v39TrocarIgreja(id) {
  if (!id || !cfg.usuario || id === cfg.usuario.igrejaId) return;
  if ((db && db.pendentes > 0) || sincronizando) return toast('Há alterações ainda não enviadas. Aguarde a sincronização antes de trocar de igreja.', 5000);
  var V = window.G2_V39 || {};
  carregando(true, 'Trocando de igreja...');
  Promise.resolve(typeof V.sessionContext === 'function' ? V.sessionContext() : null).then(function (ctx) {
    if (!ctx || !ctx.userAccount) throw new Error('Sessão expirada. Entre novamente.');
    var acc = (ctx.churches || []).filter(function (x) { return x && x.church_id === id && x.status === 'active'; })[0];
    if (!acc) throw new Error('Você não tem acesso ativo a esta igreja.');
    var ant = cfg.usuario, u = v39LegacyUsuario(ant.usuario, { data: {}, context: ctx, session: { user: ctx.authUser } }, id);
    u.trocarSenha = !!ant.trocarSenha; u.consent = ant.consent;   // SENHA-OBRIG-1 if (ant.consentEm) u.consentEm = ant.consentEm;
    lsSet(K_IGREJA_ATIVA, id);
    db = { pessoas: [], encontros: [], gcs: [], equipe: [], pendentes: 0 }; fotos = {}; salvarDB(); salvarFotos();
    igr = { config: {}, logo: '', logoV: '' }; salvarIgr();
    cfg.usuario = u; cfg.ultima = ''; cfg.hashSync = ''; cfg.gcAtual = ''; cfg.aba = '';
    cfg.modo = ['master', 'pastor', 'supervisor'].indexOf(u.papel) >= 0 || ehGestor() ? 'ger' : 'gc';
    salvarCfg();
    location.reload();
  }).catch(function (e) { carregando(false); toast((e && e.message) || 'Não foi possível trocar de igreja.', 5000); });
}
function blocoPublicarPolitica(c) {
  if (!podePublicarPolitica() || c.politica === undefined) return '';
  var novaV = c.politicaNovaV !== undefined && c.politicaNovaV !== '' ? c.politicaNovaV : proximaVersaoPolitica(c.politicaVersao);
  return '<div style="margin-top:12px;padding-top:10px;border-top:1px solid var(--cc)">' +
    '<div style="font-size:12px;color:var(--g-muted);line-height:1.5">' + (c.politicaVersao && c.politicaFonte === 'supabase'
      ? 'Versão vigente: <b>' + esc(c.politicaVersao) + '</b>' + (c.politicaPublicadaEm ? ' · publicada em ' + dataHoraLocal(c.politicaPublicadaEm) : '')
      : 'Nenhuma versão publicada no Supabase ainda (o texto acima é o anterior/modelo).') + '</div>' +
    '<label>Nova versão</label><input id="cf-politica-versao" value="' + esc(novaV) + '" placeholder="Ex.: 2" maxlength="40">' +
    '<div style="font-size:11px;color:var(--g-muted);margin:6px 0 8px;line-height:1.5">Publica o texto acima como nova versão. A versão publicada não pode ser alterada depois, e todos os usuários aceitarão no próximo acesso. "Salvar configurações" não publica a política.</div>' +
    '<button class="g-btn g-btn--outline" data-a="lgpdPublicar">Publicar nova versão da política</button></div>';
}
function lgpdPublicar() {
  var txt = $('cf-politica') ? $('cf-politica').value : '', ver = $('cf-politica-versao') ? $('cf-politica-versao').value.trim() : '';
  if (!txt.trim()) return toast('Escreva o texto da política.', 4000);
  if (!ver) return toast('Informe o número da nova versão (ex.: 2).', 4000);
  if (!confirm('Publicar a versão ' + ver + ' da política de privacidade?\n\nEla não poderá ser alterada depois, e todos os usuários precisarão aceitá-la no próximo acesso.')) return;
  carregando(true, 'Publicando...');
  chamar('publicarPolitica', { versao: ver, texto: txt }).then(function (r) {
    if (cfgDraft) { cfgDraft.politica = txt; cfgDraft.politicaVersao = r.versao || ver; cfgDraft.politicaFonte = 'supabase'; cfgDraft.politicaPublicadaEm = agora(); cfgDraft.politicaNovaV = ''; }
    toast('Política publicada ✓ — versão ' + (r.versao || ver) + ': todos aceitarão no próximo acesso', 4500); render();
    cfg.usuario.consent = false; salvarCfg(); setTimeout(verificarConsentimento, 600);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}

/* LGPD-2 (D4): "Pessoas restringidas" — retirar a restrição (v39_privacy_restriction_lift, exige privacy.manage no banco).
   Aparece no card "Privacidade e LGPD" para quem pode gerir a privacidade (mesmo critério de publicar a política) e
   só se o banco devolver a lista: RPC ausente ou sem permissão -> a área fica vazia. Retirar NÃO reativa o acesso ao app. */
var restrLgpd = { estado: '', itens: [] };   // '' = não carregado; 'carregando'; 'ok'; 'oculto'
function lgpdStatusTxt(s) {
  var m = { active: 'Ativo', visitor: 'Em visita', visiting: 'Em visita', inactive: 'Inativo', away: 'Afastado', moved: 'Mudou de GC', institute: 'Instituto', deceased: 'Falecido' };
  return m[String(s || '').toLowerCase()] || s || 'anterior';
}
function blocoRestringidas() {
  if (!podePublicarPolitica() || !window.G2_LGPD || typeof G2_LGPD.restringidas !== 'function') return '';
  if (!restrLgpd.estado) setTimeout(function () { carregarRestringidas(false); }, 0);
  return '<div id="lgpd-restr">' + htmlRestringidas() + '</div>';
}
function htmlRestringidas() {
  if (restrLgpd.estado !== 'ok') return '';
  var l = restrLgpd.itens;
  return '<div style="margin-top:12px;padding-top:10px;border-top:1px solid var(--cc)"><b style="font-size:13px">Pessoas restringidas</b>' +
    '<div style="font-size:11px;color:var(--g-muted);margin:4px 0 8px;line-height:1.5">Pessoas com o tratamento restrito a pedido do titular. Retirar a restrição traz a pessoa de volta às listas; prontuário e receitas não mudam e o acesso ao app não é reativado.</div>' +
    (l.length ? l.map(function (x) {
      return '<div class="row" style="padding:8px 0;align-items:flex-start"><div class="info"><div class="nm">' + esc(x.nome || 'Pessoa') + '</div>' +
        '<div class="sb" style="margin:0">Restringida em ' + (dataHoraLocal(x.restritoEm) || '—') + ' · status anterior: ' + esc(lgpdStatusTxt(x.statusAnterior)) + '</div>' +
        (x.motivo ? '<div class="sb" style="margin:0">Motivo do pedido: ' + esc(x.motivo) + '</div>' : '') + '</div>' +
        '<button class="g-btn g-btn--outline g-btn--sm" data-a="lgpdRetirarRestricao" data-v="' + esc(x.pessoaId) + '">Retirar restrição</button></div>';
    }).join('') : '<div class="g-empty" style="padding:10px">Nenhuma pessoa restringida.</div>') + '</div>';
}
function carregarRestringidas(forcar) {
  if (!window.G2_LGPD || typeof G2_LGPD.restringidas !== 'function') return Promise.resolve();
  if (restrLgpd.estado === 'carregando' && !forcar) return Promise.resolve();
  restrLgpd.estado = 'carregando';
  return G2_LGPD.restringidas().then(function (l) {
    if (l === null) { restrLgpd = { estado: 'oculto', itens: [] }; } else restrLgpd = { estado: 'ok', itens: l };
  }).catch(function (e) { console.warn('[2Gather][lgpd] pessoas restringidas', e); restrLgpd = { estado: 'oculto', itens: [] }; })
    .then(function () { var el = $('lgpd-restr'); if (el) el.innerHTML = htmlRestringidas(); });
}
function lgpdRetirarRestricao(pid) {
  var x = restrLgpd.itens.filter(function (i) { return i.pessoaId === pid; })[0]; if (!x) return;
  var min = G2_LGPD.motivoMinimo || 10;
  gPedirTexto({ texto: 'Retirar a restrição de ' + (x.nome || 'esta pessoa') + '.\n\nInforme o motivo (mínimo de ' + min + ' caracteres). Não escreva dados de saúde: o motivo fica gravado na auditoria.', valor: '',   // PROMPT-1
    erro: function (v) { return String(v).trim().length < min ? (G2_LGPD.mensagem('RESTRICTION_LIFT_REASON_REQUIRED') || 'Informe o motivo (mínimo de ' + min + ' caracteres).') : ''; } }).then(function (motivo) {
    if (motivo === null) return;
    lgpdRetirarRestricaoEnviar(pid, x, String(motivo).trim());
  });
}
function lgpdRetirarRestricaoEnviar(pid, x, motivo) {   // PROMPT-1: resto do lgpdRetirarRestricao(), depois do motivo
  if (!confirm('Retirar a restrição de ' + (x.nome || 'esta pessoa') + '?\n\nA pessoa volta às listas com o status ' + lgpdStatusTxt(x.statusAnterior) + '. ' +
    'O acesso ao app NÃO é reativado. Prontuário e receitas não mudam.')) return;
  carregando(true, 'Retirando restrição...');
  G2_LGPD.retirarRestricao(pid, motivo).then(function () {
    var p = pessoaPor(pid); if (p) { delete p.restritoLgpd; salvarDB(); }
    restrLgpd.itens = restrLgpd.itens.filter(function (i) { return i.pessoaId !== pid; });
    var el = $('lgpd-restr'); if (el) el.innerHTML = htmlRestringidas();
    toast('Restrição retirada ✓ — ' + (x.nome || 'a pessoa') + ' volta às listas após a atualização. O acesso ao app continua desligado.', 6000);
    sincronizar(false);
  }).catch(function (e) {
    toast(e.message, 5500);
    if (e && e.code === 'PERSON_NOT_RESTRICTED') carregarRestringidas(true);
  }).then(function () { carregando(false); });
}

/* ── encontro do GC (criado sozinho no dia; o líder completa os dados) ── */
function hojeEhEncontro(g) { return !!g && g.diaSemana !== '' && g.diaSemana != null && +g.diaSemana === new Date().getDay(); }
function diaEncontroHoje(gcId) { return encAbertoGC(achaEnc(gcId, hoje())); }
function garantirEncontroHoje(g) { return g ? achaEnc(g.id, hoje()) : null; }
function blocoEncontroHoje(g) {
  var e = garantirEncontroHoje(g);
  if (!e) {
    if (g && podeGC(g.id, 'abrir') && hojeEhEncontro(g))
      return '<div class="g-card" style="border-left:5px solid var(--amarelo)"><b>Hoje é dia de encontro.</b><div style="font-size:12.5px;color:var(--g-muted);margin-top:4px;line-height:1.5">Crie o encontro (tema, escala) para liberar a chamada aos discípulos.</div>' +
        '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--sm" data-a="encEditar" data-v="' + esc(hoje()) + '">Criar encontro de hoje</button></div>';
    return '';
  }
  var falta = [];
  if (!e.anfitriao) falta.push('pregador'); if (!e.tema) falta.push('tema');
  return '<div class="g-card" style="border-left:5px solid var(--dourado)"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start">' +
    '<div><div style="font-size:11px;color:var(--g-muted);font-weight:800;letter-spacing:.6px">ENCONTRO DE HOJE' + (e.horario ? ' · ' + esc(e.horario) : '') + '</div>' +
    '<div style="font-size:13px;color:var(--g-ink);margin-top:4px;line-height:1.55">' +
    '<b>Pregador:</b> ' + esc(e.anfitriao || '—') + '<br><b>Tema:</b> ' + esc(e.tema || '—') + '<br><b>Presentes:</b> ' + presentes(e) + '</div></div>' +
    '<span class="pill ' + (falta.length ? 'p-amarelo' : 'p-verde') + '">' + (falta.length ? 'falta ' + falta.join(' e ') : 'dados completos') + '</span></div>' +
    (e.recados ? '<div style="background:var(--cc);border-radius:10px;padding:9px 10px;font-size:12.5px;margin-top:8px;white-space:pre-line"><b>Recados:</b> ' + esc(e.recados) + '</div>' : '') +
    '<div style="display:flex;gap:7px;margin-top:10px;flex-wrap:wrap">' +
    (podeEditarEnc(e) ? '<button class="g-btn g-btn--primary g-btn--sm" data-a="encEditar" data-v="' + esc(e.data) + '">Editar encontro e escala</button>' : '') +
    (podeChamada(e) ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="encChamada" data-v="' + esc(e.data) + '">Fazer chamada</button>'
      : '<span class="g-badge g-badge--neutral">chamada ' + textoJanelaGC(e) + '</span>') + '</div></div>';
}
function encEditar(data) {
  var g = gcPor(gcA()), e = achaEnc(gcA(), data);
  if (e ? !podeEditarEnc(e) : !podeGC(gcA(), 'abrir')) {   // GC_PERM_1
    return toast(e ? 'Você pode editar este encontro só no horário dele (' + textoJanelaGC(e) + ').' : 'Só o líder abre encontro novo.', 4000);
  }
  var verV = podeGC(gcA(), 'valores'), abre = podeGC(gcA(), 'abrir');
  if (!e) { e = { data: data, gcId: gcA(), tema: '', anfitriao: '', presencas: {}, lista: { add: [], rem: [] }, horario: (g && g.horario) || '', recados: '', deleted: false }; db.encontros.push(e); }
  abrirModal('<h2 class="g-h2">Dados do encontro</h2><div class="g-sm g-muted">' + esc(gcNome(gcA())) + ' · ' + brCompleto(data) + '</div>' +
    '<div class="g2"><div><label>Horário</label><input id="en-hora" type="time" value="' + esc(e.horario) + '"></div>' +
    '<div><label>Pregador</label><input id="en-preg" value="' + esc(e.anfitriao) + '"></div></div>' +
    '<label>Tema / estudo</label><input id="en-tema" value="' + esc(e.tema) + '">' +
    '<label>Recados</label><textarea id="en-rec" rows="3">' + esc(e.recados) + '</textarea>' + escalaCampos(e, gcA()) +
    (data > hoje() || !verV ? '<input type="hidden" id="en-diz" value=""><input type="hidden" id="en-ofe" value="">'
      : '<div class="g2"><div><label>Dízimos (R$)</label><input id="en-diz" inputmode="decimal" value="' + esc(campoMoeda(e.dizimo)) + '" placeholder="0,00"></div>' +
        '<div><label>Ofertas (R$)</label><input id="en-ofe" inputmode="decimal" value="' + esc(campoMoeda(e.oferta)) + '" placeholder="0,00"></div></div>') +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="encSalvar" data-v="' + esc(data) + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>' +
    (data > hoje() && abre ? '<div class="gap"></div><button class="g-btn g-btn--danger" data-a="encCancelar" data-v="' + esc(data) + '">Cancelar este encontro</button>' : ''));
}
function encSalvar(data) {
  var e = achaEnc(gcA(), data); if (!e) return;
  var escNova = lerEscala(), novos = novosNaEscala(e.escala, escNova);
  e.escala = escNova;
  e.horario = $('en-hora').value; e.anfitriao = $('en-preg').value.trim(); e.tema = $('en-tema').value.trim(); e.recados = $('en-rec').value.trim();
  if (!e.anfitriao && escNova.pregador) e.anfitriao = nomeEquipe(gcA(), escNova.pregador);
  if (podeGC(gcA(), 'valores')) { e.dizimo = valor($('en-diz').value) ? String(valor($('en-diz').value)) : ''; e.oferta = valor($('en-ofe').value) ? String(valor($('en-ofe').value)) : ''; }   // GC_PERM_1: sem "Dízimos e ofertas" não mexe nos valores
  e.updatedAt = agora(); e._pend = true; chDraft = null;
  cfg.dataChamada = data; cfg.dataChamadaGC = gcA(); salvarCfg();
  salvarDB(); fechar(); render(); sincronizar(false); toast('Encontro salvo ✓');
  if (novos.length) setTimeout(function () { avisarEscalaModal(data, novos); }, 350);
}

/* ── visão geral da igreja (painel do pastor) ── */
function blocoVisaoIgreja(gcs, enxuto) {
  var ids = gcs.map(function (g) { return g.id; }), at = function (p) { return p.status === 'Ativo' || p.status === 'Em visita'; };
  var todas = PES().filter(at);
  var nosGC = todas.filter(function (p) { return p.gcId && ids.indexOf(p.gcId) >= 0; }), semGC = todas.filter(pessoaSemGC);
  // visitante = ainda em visita; quem passou a Ativo (3 presenças ou Lar de Vida concluído) conta como membro
  var ehMembro = function (p) { return p.status === 'Ativo'; };
  var mem = todas.filter(ehMembro).length, vis = todas.length - mem;
  // números macro da igreja (não só dos GCs)
  var P = periodoBI();
  var membrosAtivos = PES().filter(function (p) { return p.status === 'Ativo'; }).length;
  var visIgreja = function (f) { return PES().filter(function (p) { return p.origem === 'visita igreja' && f(p.prim); }).length; };
  var entradas = function (f) {
    var t = 0;
    EVS().forEach(function (e) { if (f(e.data)) t += totalEvento(e); });
    ENC().forEach(function (e) { if (ids.indexOf(e.gcId) >= 0 && f(e.data)) t += valor(e.dizimo) + valor(e.oferta); });
    return t;
  };
  var vMes = visIgreja(P.noPer), vAnt = visIgreja(P.noAnt);
  var verFin = pode('relFin'), eMes = verFin ? entradas(P.noPer) : 0, eAnt = verFin ? entradas(P.noAnt) : 0;
  var novosMem = PES().filter(function (p) { return p.status === 'Ativo' && P.noPer(p.prim); }).length;
  var comp = function (a, b, din) {
    if (!b) return '';
    var d = Math.round((a - b) / b * 100);
    return '<br><span style="font-size:10.5px;color:' + (d >= 0 ? 'var(--verde)' : 'var(--vermelho)') + '">' + (d >= 0 ? '▲ ' : '▼ ') + Math.abs(d) + '% vs ' + esc(P.antRot) +
      ' (' + (din ? moedaCurta(b) : b) + ')</span>';
  };
  var h = (enxuto ? '' : '<h2 class="g-section-title">Visão geral da igreja</h2>') + '<div class="kpis">' +
    kpi(membrosAtivos, 'Membros ativos cadastrados' + (novosMem ? '<br><span style="font-size:12px;color:var(--g-lavender)">' + novosMem + ' com 1ª participação no período</span>' : ''), 'dk') +
    kpi(vMes, 'Visitantes da igreja — ' + esc(P.rot) + comp(vMes, vAnt, false)) +
    kpi(nosGC.length, 'Pessoas em GCs') +
    kpi(verFin ? moedaCurta(eMes) : '—', (verFin ? 'Total de entradas — ' + esc(P.rot) + ' (cultos + GCs)' + comp(eMes, eAnt, true) : 'Total de entradas (sem acesso ao financeiro)')) + '</div>' +
    '<details style="font-size:11.5px;color:var(--g-muted);line-height:1.55;margin:6px 4px 0"><summary style="cursor:pointer;font-weight:700;color:var(--g-muted)">ⓘ Como é calculado</summary><div style="margin-top:6px">' +
    '• <b>Período:</b> os números com período usam o filtro do topo; a comparação é com o período anterior de mesma duração.<br>' +
    '• <b>Membros ativos e Pessoas em GCs:</b> retrato de hoje (não mudam com o período).<br>' +
    '• <b>Visitantes da igreja:</b> origem “visita igreja” com 1ª participação no período. Visitantes de GC não entram.<br>' +
    '• <b>Total de entradas:</b> dízimos, ofertas e outras entradas dos cultos/eventos + valores lançados nos encontros dos GCs, no período.' +
    (semGC.length ? '<br>• Há <b>' + semGC.length + '</b> pessoa(s) ativa(s) ainda sem GC.' : '') + '</div></details>';
  // presença separada: GCs e cultos/eventos
  h += '<div class="g-duo">' + '<div>' + graficoGCSemanas(ids, 'Presença nos GCs — ' + P.rot, P) + '</div>' +   // DS-4: lado a lado no computador
    '<div>' + graficoCultos('Presença nos cultos e eventos — ' + P.rot, P) + '</div></div>';
  // GCs: membros e visitantes (só em Relatórios)
  if (!enxuto) h += '<h2 class="g-section-title">GCs — membros e visitantes</h2><div class="g-card" style="padding:8px 10px;overflow-x:auto"><table class="tbl"><tr><th>GC</th>' +
    '<th style="text-align:right">Membros</th><th style="text-align:right">Visitantes</th><th style="text-align:right">Lar de Vida</th></tr>' +
    gcs.map(function (g) {
      var ps = PES(g.id).filter(at), m2 = ps.filter(ehMembro).length;
      return { g: g, m: m2, v: ps.length - m2, lv: ps.filter(function (p) { return p.lvStatus === 'acompanhando'; }).length };
    }).sort(function (a, b) { return (b.m + b.v) - (a.m + a.v); }).map(function (x) {
      return '<tr class="cl" data-a="abrirGC" data-v="' + esc(x.g.id) + '"><td><b>' + esc(x.g.nome) + '</b><div style="font-size:10.5px;color:var(--g-muted)">' + esc(x.g.tipoGC || '') + '</div></td>' +
        '<td class="n">' + x.m + '</td><td class="n">' + x.v + '</td><td class="n">' + x.lv + '</td></tr>';
    }).join('') + '<tr><td><b>Total</b></td><td class="n">' + nosGC.filter(ehMembro).length + '</td><td class="n">' + nosGC.filter(function (p) { return !ehMembro(p); }).length +
    '</td><td class="n">' + nosGC.filter(function (p) { return p.lvStatus === 'acompanhando'; }).length + '</td></tr></table></div>';
  // Lar de Vida (só em Relatórios)
  if (!enxuto) {
  var visitas = 0, visMes = 0, emCasa = 0, ac = 0, enc = 0, fic = 0;
  PES().forEach(function (p) {
    lvVis(p).forEach(function (v) { if (v.realizada === 'Sim') { visitas++; if (P.noPer(v.data)) { visMes++; if (v.estava === 'Sim') emCasa++; } } });
    if (p.lvStatus === 'acompanhando') ac++;
    if (p.lvStatus === 'encerrado' && P.noPer(p.lvEncerradoEm)) { enc++; if (p.lvResultado === 'Ficou') fic++; }
  });
  h += '<h2 class="g-section-title">Lar de Vida</h2><div class="g-card"><div class="mini" style="margin:0 0 10px">' +
    '<div><b>' + visMes + '</b><span>visitas no período</span></div><div><b>' + visitas + '</b><span>visitas (total)</span></div>' +
    '<div><b>' + ac + '</b><span>casas ativas</span></div><div><b>' + (enc ? pct(fic / enc) : '—') + '</b><span>conversão</span></div></div>' +
    barra('Acompanhamentos encerrados no período', enc, Math.max(enc, 1)) + barra('Viraram membros (ficaram)', fic, Math.max(enc, 1), 'var(--verde)') +
    '<div style="font-size:11px;color:var(--g-muted)">Conversão = ficaram ÷ acompanhamentos encerrados no período. Casas ativas = hoje. ' + emCasa + ' visita(s) do período com a pessoa em casa.</div></div>';
  }
  // arrecadação cultos + GCs
  if (pode('relFin')) {
    var meses = mesesDoPeriodo(P, 6), por = meses.map(function (m) {
      var c = 0, g = 0, n = 0, pr = 0, np = 0;
      EVS().forEach(function (e) { if (String(e.data).slice(0, 7) !== m) return; c += totalEvento(e); if (e.presentes) { pr += +e.presentes; np++; } });
      ids.forEach(function (id) { g += financeiro(id, m).tot; });
      return { c: c, g: g, t: c + g, pm: np ? pr / np : 0 };
    });
    var mx = 1; por.forEach(function (x) { if (x.t > mx) mx = x.t; });
    var atual = { c: 0, g: 0, t: 0, pm: 0 }, pr = 0, np = 0;
    EVS().forEach(function (e) { if (!P.noPer(e.data)) return; atual.c += totalEvento(e); if (e.presentes) { pr += +e.presentes; np++; } });
    ENC().forEach(function (e) { if (P.noPer(e.data) && ids.indexOf(e.gcId) >= 0) atual.g += valor(e.dizimo) + valor(e.oferta); });
    atual.t = atual.c + atual.g; atual.pm = np ? pr / np : 0;
    var ateAno = P.ate < hoje() ? P.ate : hoje(), ano = ateAno.slice(0, 4), anoTot = 0;
    EVS().forEach(function (e) { if (String(e.data).slice(0, 4) === ano && e.data <= ateAno) anoTot += totalEvento(e); });
    ENC().forEach(function (e) { if (String(e.data).slice(0, 4) === ano && e.data <= ateAno && ids.indexOf(e.gcId) >= 0) anoTot += valor(e.dizimo) + valor(e.oferta); });
    h += '<h2 class="g-section-title">Arrecadação — cultos e GCs</h2><div class="g-card"><div class="kpis" style="margin-bottom:6px">' +
      kpi(moeda(atual.t), 'Total — ' + esc(P.rot), 'dk') + kpi(moeda(anoTot), 'Acumulado ' + ano + ' até ' + br(ateAno)) +
      kpi(moeda(atual.c), 'Cultos e eventos') + kpi(moeda(atual.g), 'GCs') + '</div>' +
      '<div class="spark" style="margin-top:24px">' + por.map(function (x, i) {
        var hp = Math.max(3, x.t / mx * 100);   // DS-1: barra empilhada sem gradiente (Cultos embaixo, GCs em Ink)
        return '<div style="height:' + hp + '%;background:var(--g-chart-1);box-shadow:inset 0 -' + (x.t ? Math.round(110 * hp / 100 * x.c / x.t) : 0) + 'px 0 var(--dourado);' +
          (x.t ? '' : 'background:var(--g-cloud)') + '"><b>' + (x.t ? moedaCurta(x.t).replace('R$ ', '') : '') + '</b><u>' + nomeMes(meses[i]) + '</u></div>';
      }).join('') + '</div><div class="leg" style="margin-top:22px"><span><i class="dot" style="background:var(--dourado)"></i>Cultos</span><span><i class="dot" style="background:var(--g-ink)"></i>GCs</span>' +
      (atual.pm ? '<span>Média de presentes nos cultos do período: <b>' + Math.round(atual.pm) + '</b></span>' : '') + '</div></div>';
  }
  if (!enxuto) h += blocoMapa(ids, 'Distribuição geográfica — pessoas e GCs', { semGC: true, gcs: true, tipos: true });   // MAPA-TIPOS-1
  else if (pode('relFin')) h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="aba" data-v="financeiro">Abrir o consolidado financeiro</button>';
  return h;
}

/* ═══════════════════ v17: BAIRROS PADRONIZADOS, CONSULTA DE PESSOAS, GRÁFICOS DE PRESENÇA ═══════════════════ */

/* ── bairros da cidade (lista das Configurações) ── */
function enderecoIgreja() { return (igr.config && igr.config.endereco) || {}; }
function cidadeIgreja() { return enderecoIgreja().cidade || 'Matão/SP'; }
function listaBairros() { return ((igr.config && igr.config.bairros) || []).slice(); }
function bairroDaLista(nome) {
  var n = normalizar(nome); if (!n) return '';
  var l = listaBairros();
  for (var i = 0; i < l.length; i++) if (normalizar(l[i]) === n) return l[i];
  return '';
}
/** Campo de bairro: lista para escolher (padronizado) + "outro" para digitar. O valor fica sempre em #px-bairro. */
function campoBairro(px, valor, obrig, dis, ph) {
  var l = listaBairros(), rot = '<label>Bairro' + (obrig ? ' *' : '') + '</label>';
  var dl = '<datalist id="' + px + '-bairros-dl">' + bairrosConhecidos().map(function (b) { return '<option value="' + esc(b) + '">'; }).join('') + '</datalist>';   // CAD-1: busca na cidade da igreja
  if (!l.length) return rot + '<input id="' + px + '-bairro" list="' + px + '-bairros-dl" autocomplete="off" value="' + esc(valor) + '" placeholder="' + (ph || 'Ex.: Bela Vista') + '"' + (dis || '') + '>' + dl;
  var achado = bairroDaLista(valor), outro = !!valor && !achado;
  return rot + '<select id="' + px + '-bairrosel"' + (dis || '') + '><option value="">— selecionar —</option>' +
    l.map(function (b) { return '<option value="' + esc(b) + '"' + (b === achado ? ' selected' : '') + '>' + esc(b) + '</option>'; }).join('') +
    '<option value="__outro__"' + (outro ? ' selected' : '') + '>Mora em outra cidade…</option></select>' +   // BAI-1: na cidade da igreja, só a lista
    '<input id="' + px + '-bairro" list="' + px + '-bairros-dl" autocomplete="off" class="' + (outro ? '' : 'hide') + '" style="margin-top:6px" value="' + esc(achado || valor || '') + '" placeholder="Bairro (só para quem mora fora de ' + esc(cidadeIgreja()) + ')"' + (dis || '') + '>' + dl;
}
/** Mantém a lista e o campo de texto em sincronia (ex.: depois do CEP preencher o bairro). */
function bairroSync(px) {
  var sel = $(px + '-bairrosel'), inp = $(px + '-bairro');
  if (!sel || !inp) return;
  var achado = bairroDaLista(inp.value);
  if (achado) { sel.value = achado; inp.value = achado; inp.classList.add('hide'); }
  else if (inp.value.trim()) { sel.value = '__outro__'; inp.classList.remove('hide'); }
  else { sel.value = ''; inp.classList.add('hide'); }
}
function bairroEscolhido(sel) {
  var px = sel.id.replace('-bairrosel', ''), inp = $(px + '-bairro'); if (!inp) return;
  if (sel.value === '__outro__') { inp.value = ''; inp.classList.remove('hide'); inp.focus(); }
  else { inp.value = sel.value; inp.classList.add('hide'); }
  if (px === 'v' && lvModoCad === 'membro') lvAtualizarGC();
}
/** "jardim são josé" → "Jardim São José" (preposições em minúsculo). */
function tituloBairro(t) {
  var pequenas = { de: 1, da: 1, do: 1, das: 1, dos: 1, e: 1 };
  return String(t || '').trim().replace(/\s+/g, ' ').toLowerCase().split(' ').map(function (w, i) {
    if (i > 0 && pequenas[w]) return w;
    return w.charAt(0).toUpperCase() + w.slice(1);
  }).join(' ');
}
/** Bairros já usados nos cadastros (pessoas e GCs) da cidade da igreja, com a grafia mais usada. */
function bairrosDosCadastros() {
  var cid = chaveCidade(cidadeIgreja()), cont = {};
  var add = function (bairro, cidade) {
    var e = separarBairroCidade(bairro, cidade);
    if (!e.bairro || chaveCidade(e.cidade || cidadeIgreja()) !== cid) return;
    var nome = tituloBairro(bairroPorExtenso(e.bairro)), k = normalizar(nome);
    cont[k] = cont[k] || {}; cont[k][nome] = (cont[k][nome] || 0) + 1;
  };
  PES().forEach(function (p) { add(p.bairro, p.cidade); });
  GCS().forEach(function (g) { add(g.bairro, g.cidade); });
  return Object.keys(cont).map(function (k) {
    var v = cont[k]; return Object.keys(v).sort(function (a, b) { return v[b] - v[a]; })[0];
  });
}
/** Corrige a grafia dos cadastros para o nome da lista (ex.: "jd bela vista" → "Jardim Bela Vista"). */
function corrigirGrafiaBairros() {
  var n = 0;
  PES().forEach(function (p) {
    var e = separarBairroCidade(p.bairro, p.cidade);
    if (!e.bairro || chaveCidade(e.cidade || cidadeIgreja()) !== chaveCidade(cidadeIgreja())) return;
    var dCep = soDigitos(p.cep), correios = dCep.length === 8 ? cepBairroCorreios[dCep] : '';   // BAI-1: Correios pelo CEP; senão, a lista
    var certo = correios || bairroDaLista(bairroPorExtenso(e.bairro));
    if (certo && (certo !== p.bairro || !p.cidade)) {
      p.bairro = certo; if (!p.cidade) p.cidade = cidadeIgreja();
      p.updatedAt = agora(); p._pend = true; n++;
    }
  });
  if (!n) return toast('Nenhum cadastro precisou de correção.');
  salvarDB(); sincronizar(false); render();
  toast(n + ' cadastro(s) com a grafia do bairro corrigida ✓', 4000);
}

/* ── configurações: endereço da igreja + lista de bairros ── */
function blocoConfigEndereco(c) {
  var e = c.endereco || {};
  return '<div class="g-card"><h3>Endereço da igreja</h3>' +
    '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:2px">A cidade da igreja é a referência para a lista de bairros e para os cadastros novos.</div>' +
    '<label>CEP</label><input id="cf-cep" inputmode="numeric" maxlength="9" placeholder="00000-000" value="' + esc(mascaraCep(e.cep)) + '">' +
    '<div id="cf-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
    '<label>Rua</label><input id="cf-endereco" value="' + esc(e.rua) + '">' +
    '<div class="g2"><div><label>Número</label><input id="cf-numero" value="' + esc(e.numero) + '"></div>' +
    '<div><label>Complemento</label><input id="cf-complemento" value="' + esc(e.complemento) + '"></div></div>' +
    '<div class="g2"><div><label>Bairro</label><input id="cf-bairro" value="' + esc(e.bairro) + '"></div>' +
    '<div><label>Cidade</label><input id="cf-cidade" value="' + esc(e.cidade || 'Matão/SP') + '"></div></div></div>' +
    '<div class="g-card"><h3>Bairros de ' + esc(e.cidade || 'Matão/SP') + ' (' + (c.bairros || []).length + ')</h3>' +
    '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.5">Fonte: <b>Correios</b>. Com o CEP, o bairro vem dos Correios e não é digitado; sem CEP, escolhe-se desta lista. Monte a lista pelos CEPs dos cadastros e revise.</div>' +
    '<div style="display:flex;flex-wrap:wrap;gap:6px;margin:10px 0;max-height:220px;overflow-y:auto">' +
    ((c.bairros || []).length ? c.bairros.map(function (b, i) {
      return '<span class="g-badge g-badge--coral" style="font-size:12px;padding:5px 6px 5px 10px">' + esc(b) +
        ' <b data-a="cfRemBairro" data-v="' + i + '" style="cursor:pointer;margin-left:4px;color:var(--g-warning-ink)">×</b></span>';
    }).join('') : '<div class="g-empty" style="padding:8px">Nenhum bairro cadastrado ainda.</div>') + '</div>' +
    '<label>Adicionar bairros (um por linha)</label><textarea id="cf-novosbairros" rows="3" placeholder="Bela Vista&#10;Centro&#10;Jardim Paraíso"></textarea>' +
    '<div style="display:flex;flex-wrap:wrap;gap:7px;margin-top:8px">' +
    '<button class="g-btn g-btn--primary g-btn--sm" data-a="cfBairrosCorreios">Montar pela base dos Correios</button>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfAddBairros">+ Adicionar</button>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfImportBairros">Importar dos cadastros</button>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="cfCorrigirBairros">Corrigir grafia nos cadastros</button></div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:6px">“Montar pela base dos Correios” consulta os CEPs já cadastrados e usa o nome oficial dos Correios. Depois de salvar, “Corrigir grafia” ajusta os cadastros antigos (pelo CEP, quando houver; senão, pela lista).</div></div>';
}
function cfAddBairros() {
  cfgDraft = lerCfgForm();
  var novos = String($('cf-novosbairros').value || '').split(/[\n;]+/).map(function (x) { return tituloBairro(bairroPorExtenso(x.trim())); }).filter(Boolean);
  var ja = {}; (cfgDraft.bairros || []).forEach(function (b) { ja[normalizar(b)] = 1; });
  var n = 0; novos.forEach(function (b) { if (!ja[normalizar(b)]) { cfgDraft.bairros.push(b); ja[normalizar(b)] = 1; n++; } });
  cfgDraft.bairros.sort(function (a, b) { return a.localeCompare(b, 'pt-BR'); });
  render(); toast(n ? n + ' bairro(s) adicionado(s). Lembre de salvar.' : 'Nenhum bairro novo.');
}
function cfImportBairros() {
  cfgDraft = lerCfgForm();
  var ja = {}; (cfgDraft.bairros || []).forEach(function (b) { ja[normalizar(b)] = 1; });
  var n = 0; bairrosDosCadastros().forEach(function (b) { if (!ja[normalizar(b)]) { cfgDraft.bairros.push(b); ja[normalizar(b)] = 1; n++; } });
  cfgDraft.bairros.sort(function (a, b) { return a.localeCompare(b, 'pt-BR'); });
  render(); toast(n ? n + ' bairro(s) importado(s) dos cadastros. Revise e salve.' : 'Nenhum bairro novo nos cadastros.');
}

/* ── consulta de pessoas (pastor, secretaria, master) ── */
/* ── gráficos empilhados: membros × visitantes ── */
function graficoPilha(itens, nota) {
  var mx = 1; itens.forEach(function (x) { if (x.m + x.v > mx) mx = x.m + x.v; });
  return '<div class="pilha">' + itens.map(function (x) {
    var t = x.m + x.v, alt = t ? Math.max(4, t / mx * 100) : 3;
    return '<div class="col" title="' + esc(x.tit || '') + '"><div class="stk" style="height:' + alt + '%">' +
      (t ? '<i style="height:' + (x.m / t * 100) + '%;background:var(--g-ink)"></i><i style="height:' + (x.v / t * 100) + '%;background:var(--dourado)"></i>' : '') +
      '</div><b style="bottom:calc(' + alt + '% + 2px)">' + (t ? t + (x.semConta ? '*' : '') : '') + '</b><u>' + esc(x.rot) + '</u></div>';
  }).join('') + '</div><div class="leg" style="margin-top:20px"><span><i class="dot" style="background:var(--g-ink)"></i>Membros</span>' +
    '<span><i class="dot" style="background:var(--dourado)"></i>Visitantes</span>' + (nota ? '<span style="color:var(--g-muted);font-weight:500">' + nota + '</span>' : '') + '</div>';
}
/** Ordem de presença de cada pessoa (para saber se, naquele encontro, ainda era visitante). */
function mapaPresencas() {
  var m = {};
  encOrd().forEach(function (e) { for (var k in e.presencas) if (e.presencas[k] === 'P') (m[k] = m[k] || []).push(e.data); });
  return m;
}
function contaMV(e, mp) {
  var r = { m: 0, v: 0 };
  for (var k in e.presencas) {
    if (e.presencas[k] !== 'P') continue;
    var p = pessoaPor(k), ord = (mp[k] || []).indexOf(e.data);
    var vis = p && p.tipo === 'Visitante' && (p.status === 'Em visita' || (ord >= 0 && ord < VISITAS_PARA_ATIVO - 1));
    if (vis) r.v++; else r.m++;
  }
  return r;
}
function graficoGCSemanas(gcIds, titulo, P) {
  var semanas = [], mp = mapaPresencas(), por = {}, gcsSem = {};
  var fim = P ? (P.ate < hoje() ? P.ate : hoje()) : hoje(), d0 = parseData(semanaDe(fim));
  var ini = P ? semanaDe(P.de) : null, maxS = 16;
  for (var i = 0; i < maxS; i++) {
    var d = new Date(d0); d.setDate(d.getDate() - 7 * i); var iso = isoData(d);
    if (ini ? iso < ini : i >= 8) break;
    semanas.unshift(iso);
  }
  if (P && semanas.length < 4) { semanas = []; for (var k = 3; k >= 0; k--) { var d2 = new Date(d0); d2.setDate(d2.getDate() - 7 * k); semanas.push(isoData(d2)); } }
  ENC().forEach(function (e) {
    if (!marcados(e) || gcIds.indexOf(e.gcId) < 0) return;
    var s = semanaDe(e.data), c = contaMV(e, mp);
    por[s] = por[s] || { m: 0, v: 0 }; por[s].m += c.m; por[s].v += c.v;
    gcsSem[s] = gcsSem[s] || {}; gcsSem[s][e.gcId] = 1;
  });
  var at = semanas[semanas.length - 1];
  return '<h2 class="g-section-title">' + titulo + '</h2><div class="g-card">' +
    graficoPilha(semanas.map(function (s) { var x = por[s] || { m: 0, v: 0 }; return { rot: br(s), m: x.m, v: x.v, tit: 'semana de ' + br(s) }; })) +
    '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">GCs com chamada na última semana do gráfico: <b>' + Object.keys(gcsSem[at] || {}).length + ' de ' + gcIds.length + '</b>' +
    (P && diasPeriodo(P.de, P.ate) > 112 ? ' · mostrando as últimas 16 semanas do período' : '') + '</div></div>';
}
function graficoGCEncontros(gcId) {
  var es = encOrd(gcId).filter(function (e) { return marcados(e); }).slice(-8), mp = mapaPresencas();
  if (!es.length) return '<h2 class="g-section-title">Presença por encontro</h2><div class="g-card"><div class="g-empty">Nenhuma chamada lançada ainda.</div></div>';
  return '<h2 class="g-section-title">Presença por encontro</h2><div class="g-card">' +
    graficoPilha(es.map(function (e) { var c = contaMV(e, mp); return { rot: br(e.data), m: c.m, v: c.v }; })) + '</div>';
}
/* ── consulta de pessoas (pastor, secretaria, master) — com filtros ── */
var buscaM = '', filtroM = 'todos', fM = { gc: '', bairro: '', sexo: '', idMin: '', idMax: '', aniv: '', jornada: '', origem: '', lv: '', aceita: '', semFone: '', ordem: 'nome' }, fMAberto = false;
function ultimaPresenca(p) {
  var u = '';
  ENC(p.gcId).forEach(function (e) { if (e.presencas[p.id] === 'P' && e.data > u) u = e.data; });
  return u;
}
function contaFiltrosM() { var n = 0; for (var k in fM) if (k !== 'ordem' && fM[k]) n++; return n; }
/* GC-LISTA-1: a ficha traz gcLiderId (GC ativo que a pessoa lidera; banco GC_LISTA_1). gcId continua só de participante.
   Sem o GC_LISTA_1 no banco, gcLiderId não vem e tudo fica como antes. */
function pessoaSemGC(p) { return !p.gcId && !p.gcLiderId; }
function gcDaPessoaTexto(p) {
  if (p.gcId) return gcNome(p.gcId);
  if (p.gcLiderId) return 'líder · ' + gcNome(p.gcLiderId);
  return 'sem GC';
}
function pessoasConsulta() {
  var q = normalizar(buscaM), qd = soDigitos(buscaM), mesAt = new Date().getMonth() + 1;
  var l = PES().filter(function (p) {
    if (filtroM === 'membros' && p.status !== 'Ativo') return false;
    if (filtroM === 'visitantes' && p.status !== 'Em visita') return false;
    if (filtroM === 'semgc' && !pessoaSemGC(p)) return false;   // GC-LISTA-1: líder de GC não é "sem GC"
    if (filtroM === 'inativos' && (p.status === 'Ativo' || p.status === 'Em visita' || p.status === 'Instituto')) return false;   // PESSOAS-INST-1: Instituto não é inativo
    if (filtroM === 'instituto' && p.status !== 'Instituto') return false;
    if (fM.gc && (fM.gc === '__sem__' ? !pessoaSemGC(p) : p.gcId !== fM.gc && p.gcLiderId !== fM.gc)) return false;
    if (fM.bairro && normalizar(separarBairroCidade(p.bairro, p.cidade).bairro) !== normalizar(fM.bairro)) return false;
    if (fM.sexo && (fM.sexo === '__sem__' ? !!p.sexo : p.sexo !== fM.sexo)) return false;
    if (fM.idMin !== '' || fM.idMax !== '') {
      var i = idadeDe(p); if (i === null) return false;
      if (fM.idMin !== '' && i < +fM.idMin) return false;
      if (fM.idMax !== '' && i > +fM.idMax) return false;
    }
    if (fM.aniv && !(p.nasc && parseInt(p.nasc.slice(5, 7), 10) === mesAt)) return false;
    if (fM.jornada && p.jornada !== fM.jornada) return false;
    if (fM.origem && (fM.origem === '__sem__' ? !!p.origem : p.origem !== fM.origem)) return false;
    if (fM.lv) {
      if (fM.lv === 'nenhum' && p.lvStatus) return false;
      if (fM.lv === 'ficou' && !(p.lvStatus === 'encerrado' && p.lvResultado === 'Ficou')) return false;
      if (['pendente', 'acompanhando', 'encerrado'].indexOf(fM.lv) >= 0 && p.lvStatus !== fM.lv) return false;
    }
    if (fM.aceita && (p.aceitaVisita || 'Não') !== fM.aceita) return false;
    if (fM.semFone && soDigitos(p.fone).length >= 8) return false;
    if (!q) return true;
    var txt = normalizar([p.nome, p.apelido, p.bairro, p.endereco, gcNome(p.gcId), (contaDaPessoa(p) || {}).usuario || ''].join(' '));   // PESSOAS-USU-1: busca também pelo usuário
    return txt.indexOf(q) >= 0 || (qd.length >= 4 && soDigitos(p.fone).indexOf(qd) >= 0);
  });
  var diaAniv = function (p) { return p.nasc ? p.nasc.slice(5, 10) : '99-99'; };
  l.sort(function (a, b) {
    if (fM.ordem === 'recentes') return String(b.prim || '').localeCompare(String(a.prim || '')) || a.nome.localeCompare(b.nome, 'pt-BR');
    if (fM.ordem === 'aniversario') return diaAniv(a).localeCompare(diaAniv(b)) || a.nome.localeCompare(b.nome, 'pt-BR');
    return a.nome.localeCompare(b.nome, 'pt-BR');
  });
  return l;
}
function blocoFiltrosM() {
  var gcs = [['', 'Todos'], ['__sem__', 'Sem GC']].concat(GCS().map(function (g) { return [g.id, g.nome]; }));
  var bs = listaBairros(); if (!bs.length) bs = bairrosDosCadastros().sort(function (a, b) { return a.localeCompare(b, 'pt-BR'); });
  var n = contaFiltrosM();
  var h = '<div class="g-card" style="padding:10px 14px"><div data-a="togFiltrosM" style="display:flex;justify-content:space-between;align-items:center;cursor:pointer">' +
    '<b style="font-size:13.5px">Filtros' + (n ? ' <span class="g-badge g-badge--coral">' + n + ' ativo(s)</span>' : '') + '</b><span style="color:var(--g-muted);font-size:12px">' + (fMAberto ? 'ocultar ▲' : 'mostrar ▼') + '</span></div>';
  if (!fMAberto) return h + '</div>';
  var sel = function (id, rot, lista, v) { return '<div><label>' + rot + '</label><select class="fm" data-k="' + id + '">' + opts(lista, v) + '</select></div>'; };
  h += '<div class="g2">' + sel('gc', 'GC', gcs, fM.gc) + sel('bairro', 'Bairro', [['', 'Todos']].concat(bs.map(function (b) { return [b, b]; })), fM.bairro) + '</div>' +
    '<div class="g2">' + sel('sexo', 'Sexo', [['', 'Todos'], ['Masculino', 'Masculino'], ['Feminino', 'Feminino'], ['__sem__', 'Não informado']], fM.sexo) +
    sel('jornada', 'Etapa da jornada', [['', 'Todas']].concat(ETAPAS.map(function (e) { return [e, e]; })), fM.jornada) + '</div>' +
    '<div class="g2"><div><label>Idade de</label><input class="fm" data-k="idMin" type="number" min="0" inputmode="numeric" value="' + esc(fM.idMin) + '" placeholder="mín."></div>' +
    '<div><label>até</label><input class="fm" data-k="idMax" type="number" min="0" inputmode="numeric" value="' + esc(fM.idMax) + '" placeholder="máx."></div></div>' +
    '<div class="g2">' + sel('origem', 'Origem', [['', 'Todas'], ['visita GC', 'Visita GC'], ['membro GC', 'Membro GC'], ['visita igreja', 'Visita igreja'], ['membro igreja', 'Membro igreja'], ['__sem__', 'Sem origem']], fM.origem) +
    sel('lv', 'Lar de Vida', [['', 'Todos'], ['nenhum', 'Sem Lar de Vida'], ['pendente', 'Aguardando'], ['acompanhando', 'Em acompanhamento'], ['encerrado', 'Encerrado'], ['ficou', 'Encerrado — ficou']], fM.lv) + '</div>' +
    '<div class="g2">' + sel('aceita', 'Aceita visita', [['', 'Todos'], ['Sim', 'Sim'], ['Não', 'Não']], fM.aceita) +
    sel('ordem', 'Ordenar por', [['nome', 'Nome'], ['recentes', 'Cadastro mais recente'], ['aniversario', 'Data de aniversário']], fM.ordem) + '</div>' +
    '<div style="display:flex;flex-wrap:wrap;gap:14px;margin-top:10px;font-size:13px;font-weight:600">' +
    '<label style="display:flex;align-items:center;gap:7px;margin:0;color:var(--g-ink)"><input type="checkbox" class="fm" data-k="aniv" style="width:18px;height:18px"' + (fM.aniv ? ' checked' : '') + '>Aniversariantes do mês</label>' +
    '<label style="display:flex;align-items:center;gap:7px;margin:0;color:var(--g-ink)"><input type="checkbox" class="fm" data-k="semFone" style="width:18px;height:18px"' + (fM.semFone ? ' checked' : '') + '>Sem telefone</label></div>' +
    (n ? '<div style="text-align:right;margin-top:8px"><span class="g-badge g-badge--neutral" data-a="limparFiltrosM" style="cursor:pointer">limpar filtros</span></div>' : '');
  return h + '</div>';
}
/* PESSOAS-USU-1 (03/12/2026): usuário de acesso ao app junto aos dados da pessoa (lista e ficha em Pessoas).
   Vem de app.list_active_users, que já exige a permissão access.user.view no banco (a mesma da tela Usuários):
   quem não tem essa permissão não recebe nada e a tela fica como era. Não amplia acesso. */
var contasPessoas = null, contasPessoasCarregando = false;
function carregarContasPessoas() {
  if (contasPessoas || contasPessoasCarregando || !pode('usuarios') || typeof v39RpcApp !== 'function' || !(cfg.usuario && cfg.usuario.igrejaId)) return;
  contasPessoasCarregando = true;
  var mapa = {}, ig = cfg.usuario.igrejaId;
  function pagina(off) {
    return v39RpcApp('list_active_users', { p_church_id: ig, p_search: null, p_profile_code: null, p_gc_id: null, p_limit: 200, p_offset: off }).then(function (r) {
      var it = (r && r.items) || [];
      it.forEach(function (u) { if (u.person_id && u.username) mapa[u.person_id] = { usuario: u.username, conta: u.account_status, acesso: u.access_status,
        id: u.user_account_id || '', perfis: Array.isArray(u.profiles) ? u.profiles : [] }; });   // PESSOAS-NIVEL-1: id e perfis (o nível vem primeiro)
      if (it.length === 200 && off < 5000) return pagina(off + 200);
    });
  }
  pagina(0).then(function () { contasPessoas = mapa; if (cfg.aba === 'membros') render(); if ($('f-nivel-box') && editP) pintarNivelPessoa(editP); })
    .catch(function (e) { console.warn('[2Gather][pessoas] usuários não carregados', e); contasPessoas = {}; })
    .then(function () { contasPessoasCarregando = false; });
}
function contaDaPessoa(p) { return (contasPessoas && p && contasPessoas[p.id]) || null; }
/* PESSOAS-NIVEL-1 (CAD_LIDER_1, Diogo 08/12/2026): "Nível na igreja" na ficha da pessoa (Pessoas › Editar), para corrigir quem escolheu
   o nível errado no cadastro. Só aparece para quem vê os usuários (pode('usuarios'), a mesma regra da lista de contas) e só para pessoa
   com usuário no app. Grava na hora pelo banco (change_user_profile: motivo, access.user.change_profile, master/pastor só pelo master,
   nunca o próprio nível), antes dos demais campos da ficha. Nada muda para quem não tem a permissão. */
var niveisApp = null;
function carregarNiveisApp() {
  if (niveisApp) return Promise.resolve(niveisApp);
  return v39RpcApp('v39_list_access_profiles', {}).then(function (l) {
    niveisApp = (Array.isArray(l) ? l : []).filter(function (n) { return n.grupo === 'jornada' || n.code === 'master'; })
      .sort(function (a, b) { return (+(a.ordem || 99)) - (+(b.ordem || 99)); });
    return niveisApp;
  });
}
function nivelDaConta(c) {
  var l = (c && c.perfis) || [], cods = (niveisApp || []).map(function (n) { return n.code; });
  for (var i = 0; i < l.length; i++) if (!cods.length || cods.indexOf(l[i]) >= 0) return l[i];
  return '';
}
function nomeNivelApp(code) { var n = (niveisApp || []).filter(function (x) { return x.code === code; })[0]; return n ? (n.name || n.code) : code; }
function pintarNivelPessoa(pid) {
  var box = $('f-nivel-box'); if (!box) return;
  var p = pessoaPor(pid), c = p ? contaDaPessoa(p) : null;
  if (!c || !c.id) { box.innerHTML = ''; return; }
  carregarNiveisApp().then(function (l) {
    if (!$('f-nivel-box') || editP !== pid) return;
    var atual = nivelDaConta(c), souMaster = papel() === 'master', proprio = c.id === eu().id;
    var lista = l.filter(function (n) { return n.code !== 'master' || atual === 'master' || souMaster; });
    var travado = !!box.getAttribute('data-ro') || proprio || ((atual === 'master' || atual === 'pastor') && !souMaster);
    var dica = proprio ? 'Você não pode trocar o próprio nível.' : travado && !box.getAttribute('data-ro') ? 'Só o master troca o nível de pastor ou master.'
      : 'Corrija aqui se a pessoa escolheu o nível errado no cadastro. Ao salvar, pedimos o motivo; vale no próximo acesso dela.';
    box.innerHTML = '<label for="f-nivel">Nível na igreja <span style="font-weight:500;color:var(--g-muted)">(acesso ao app · usuário ' + esc(c.usuario) + ')</span></label>' +
      '<select id="f-nivel" data-atual="' + esc(atual) + '"' + (travado ? ' disabled' : '') + '>' +
      (atual && !lista.some(function (n) { return n.code === atual; }) ? '<option value="' + esc(atual) + '" selected>' + esc(nomeNivelApp(atual)) + '</option>' : '') +
      (!atual ? '<option value="" selected>— sem nível —</option>' : '') +
      lista.map(function (n) { return '<option value="' + esc(n.code) + '"' + (n.code === atual ? ' selected' : '') + '>' + esc(n.name || n.code) + '</option>'; }).join('') +
      '</select><div class="g-hint">' + esc(dica) + '</div>';
  }).catch(function (e) { console.warn('[2Gather][pessoas] níveis não carregados', e); box.innerHTML = ''; });
}
/** Grava a troca de nível (se houve) e depois segue. Devolve true quando assumiu o fluxo (pediu motivo). */
function trocarNivelAntes(ant, depois) {
  var nv = $('f-nivel'), c = ant ? contaDaPessoa(ant) : null;
  if (!nv || nv.disabled || !c || !c.id || !nv.value || nv.value === nv.getAttribute('data-atual')) return false;
  var novo = nv.value;
  gPedirTexto({ texto: 'Motivo da troca de nível de ' + pri(ant.nome) + ' para "' + nomeNivelApp(novo) + '":', valor: '',
    erro: function (v) { return String(v || '').trim().length < 3 ? 'Informe o motivo (mínimo de 3 caracteres).' : ''; } }).then(function (m) {
    if (m === null) return; m = m.trim();
    carregando(true, 'Trocando o nível...');
    v39RpcApp('change_user_profile', { p_user_account_id: c.id, p_church_id: cfg.usuario && cfg.usuario.igrejaId, p_profile_code: novo, p_reason: m }).then(function () {
      var ve = nivelDaConta(c); c.perfis = [novo].concat((c.perfis || []).filter(function (x) { return x !== novo && x !== ve; }));
      nv.setAttribute('data-atual', novo);
      toast('Nível alterado para ' + nomeNivelApp(novo) + ' ✓. Vale no próximo acesso da pessoa.', 4500);
      carregando(false); depois();
    }).catch(function (e) {
      carregando(false);
      var cod = String((e && (e.message || e.code)) || '');
      toast(({ PERMISSION_DENIED: 'Você não tem permissão para trocar o nível.', SELF_ACTION_FORBIDDEN: 'Você não pode trocar o próprio nível.',
               MASTER_ONLY: 'Somente o master dá ou tira o nível master.', PROFILE_CHANGE_RESTRICTED: 'Somente o master dá o nível pastor ou altera um pastor.',
               PROFILE_UNCHANGED: 'A pessoa já tem este nível.', USER_ACCESS_NOT_FOUND: 'Esta pessoa não tem acesso ativo nesta igreja.',
               REASON_REQUIRED: 'Informe o motivo.' })[cod] || cod || 'Não foi possível trocar o nível.', 6000);
    });
  });
  return true;
}
function textoConta(c) {
  if (!c) return '';
  var susp = c.conta !== 'active' || c.acesso !== 'active';
  var nv = niveisApp ? nivelDaConta(c) : '';   // PESSOAS-NIVEL-1: nível junto do usuário (quando a lista de níveis já veio)
  return 'usuário ' + esc(c.usuario) + (susp ? ' (suspenso)' : '') + (nv ? ' · nível ' + esc(nomeNivelApp(nv)) : '');
}
function rConsulta() {
  carregarContasPessoas();
  if (!pode('consulta')) return '<div class="g-empty">Sem permissão.</div>';
  var l = pessoasConsulta(), todas = PES();
  var at = function (p) { return p.status === 'Ativo' || p.status === 'Em visita'; };
  var cnt = { todos: todas.length, membros: todas.filter(function (p) { return p.status === 'Ativo'; }).length, visitantes: todas.filter(function (p) { return p.status === 'Em visita'; }).length,
              semgc: todas.filter(function (p) { return pessoaSemGC(p) && at(p); }).length, inativos: todas.filter(function (p) { return !at(p) && p.status !== 'Instituto'; }).length,
              instituto: todas.filter(function (p) { return p.status === 'Instituto'; }).length };   // PESSOAS-INST-1: atendidos do Instituto num filtro próprio
  var h = '<div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg>' +
    '<input id="busca-m" aria-label="Buscar pessoas" placeholder="Buscar nome, telefone, bairro, rua ou GC" value="' + esc(buscaM) + '" autocomplete="off"></div>';
  h += '<div class="chips">' + [['todos', 'Todos'], ['membros', 'Membros'], ['visitantes', 'Visitantes'], ['semgc', 'Sem GC']].concat(cnt.instituto || filtroM === 'instituto' ? [['instituto', 'Instituto']] : []).concat([['inativos', 'Inativos']]).map(function (x) {
    return '<button data-a="filtroM" data-v="' + x[0] + '" class="' + (filtroM === x[0] ? 'on' : '') + '">' + x[1] + ' <span>' + cnt[x[0]] + '</span></button>'; }).join('') + '</div>';
  h += blocoFiltrosM();
  h += '<h2 class="g-section-title" style="margin-top:6px">' + l.length + ' resultado(s)' + (l.length > 150 ? ' — mostrando 150' : '') + '</h2><div class="g-card lp">';
  h += l.length ? l.slice(0, 150).map(function (p) {
    var end = separarBairroCidade(p.bairro, p.cidade), idade = idadeDe(p), st = p.gcId ? statsDe(p) : null, ult = p.gcId ? ultimaPresenca(p) : '';
    var aniv = fM.ordem === 'aniversario' && p.nasc ? ' · aniv. ' + p.nasc.slice(8, 10) + '/' + p.nasc.slice(5, 7) : '';
    return '<div class="row cl" data-a="fichaPessoa" data-v="' + esc(p.id) + '">' + avatarP(p, fotoP(p.id) ? ' data-a="verFotoPessoa" data-v="' + esc(p.id) + '" title="Ver foto" style="cursor:zoom-in"' : '') + '<div class="info">' +
      '<div class="nm">' + esc(p.nome) + (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div>' +
      '<div class="sb">' + esc(p.fone || 'sem telefone') + ' · ' + esc(end.bairro || 'sem bairro') + ' · ' + esc(gcDaPessoaTexto(p)) + '</div>' +
      '<div class="sb">' + (idade !== null ? idade + ' anos' : 'idade —') + aniv +
      (st && st.mar ? ' · ' + pct(st.pct) + ' presença no GC' : p.gcId ? ' · sem chamada' : '') + (ult ? ' · última ' + br(ult) : '') + '</div>' +
      (contaDaPessoa(p) ? '<div class="sb" style="color:var(--pri)">🔑 ' + textoConta(contaDaPessoa(p)) + '</div>' : '') + '</div>' +   // PESSOAS-USU-1
      '<span class="pill ' + (p.status === 'Ativo' ? 'p-verde' : p.status === 'Em visita' ? 'p-dour' : 'p-cinza') + '">' + esc(p.status === 'Ativo' ? 'membro' : p.status === 'Em visita' ? 'visitante' : p.status) + '</span></div>';
  }).join('') : '<div class="g-empty">Ninguém encontrado com esses filtros.</div>';
  h += '</div><button class="g-btn g-btn--outline" data-a="csvConsulta">Exportar resultado (.csv)</button>';
  return h;
}
function fichaPessoa(id) {
  var p = pessoaPor(id); if (!p) return;
  var end = separarBairroCidade(p.bairro, p.cidade), f = fone(p.fone), idade = idadeDe(p), g = gcPor(p.gcId);
  var rua = [p.endereco, p.numero].filter(Boolean).join(', ') + (p.complemento ? ' - ' + p.complemento : '');
  var mapaUrl = rua || end.bairro ? 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent([rua, end.bairro, end.cidade || cidadeIgreja()].filter(Boolean).join(', ')) : '';
  var podeEditar = podeAlterarPessoa(p) && (!p.gcId || !!gcPor(p.gcId)) && !p.anonimizadoEm && !p.restritoLgpd;   // QA63-01: restrito (LGPD) também trava
  var kv = function (r, v) { return v ? '<div class="kv"><span>' + r + '</span><b>' + v + '</b></div>' : ''; };
  var at = function (ic, rot, href, acao, val) {
    var dis = !href && !acao;
    return (href ? '<a class="qa" href="' + href + '" target="_blank" rel="noopener">' : '<button class="qa"' + (acao ? ' data-a="' + acao + '" data-v="' + esc(val) + '"' : ' disabled') + '>') +
      '<svg viewBox="0 0 24 24">' + ic + '</svg><span>' + rot + '</span>' + (href ? '</a>' : '</button>');
  };
  var s2 = p.gcId ? statsDe(p) : null;
  // jornada em linha do tempo
  var tl = [];
  if (p.visitaIgrejaEm) tl.push(['ok', '1ª visita ao culto', brCompleto(p.visitaIgrejaEm)]);
  if (p.prim && p.gcId) tl.push(['ok', 'Entrou no ' + esc(g ? g.nome : 'GC'), brCompleto(p.prim) + (p.direcionadoPor ? ' · ' + esc(p.direcionadoPor) : '')]);
  if (p.lvInicio) tl.push([p.lvStatus === 'encerrado' ? 'ok' : '', 'Lar de Vida ' + (p.lvStatus === 'encerrado' ? 'concluído' : 'em andamento (' + lvVis(p).length + '/' + LV_SEMANAS + ')'),
    brCompleto(p.lvInicio) + (p.lvStatus === 'encerrado' && p.lvResultado ? ' · ' + esc(String(p.lvResultado).toLowerCase()) : '')]);
  var ie = ETAPAS.indexOf(p.jornada);
  if (ie >= 0) tl.push(['ok', 'Jornada: ' + esc(p.jornada.replace(/^\d+\.\s*/, '')), 'etapa atual']);
  if (ie >= 0 && ie < ETAPAS.length - 1) tl.push(['', esc(ETAPAS[ie + 1].replace(/^\d+\.\s*/, '')), 'próxima etapa']);
  var fotoOk = podeFotoPessoa(p);
    abrirModal('<div class="perfil"><div class="fp-click"' + (fotoP(p.id) ? ' data-a="verFotoPessoa" data-v="' + esc(p.id) + '" title="Ver foto"' : fotoOk ? ' data-a="fotoDireta" data-v="' + esc(p.id) + '" title="Trocar foto"' : ' style="cursor:default"') + '>' + avatarP(p) + (fotoOk ? '<span>📷</span>' : '') + '</div><h2>' + esc(p.nome) + '</h2>' +
    (p.apelido ? '<div class="apel">“' + esc(p.apelido) + '”</div>' : '') +
    '<p>' + esc([p.status === 'Em visita' ? 'Visitante' : p.status === 'Ativo' ? (p.tipo || 'Membro') : p.status, g ? g.nome : (p.gcId ? '' : gcDaPessoaTexto(p)), p.prim ? 'desde ' + br(p.prim) : ''].filter(Boolean).join(' · ')) + '</p>' +
    '<div class="pills">' + (p.origem ? '<span class="g-badge g-badge--neutral">' + esc(p.origem) + '</span>' : '') + lvResumoPill(p) + pillIgreja(p) + '</div></div>' +
    '<div class="qas">' +
      at('<path d="M21 11.5a8.4 8.4 0 0 1-12.4 7.4L3 21l2.1-5.6A8.4 8.4 0 1 1 21 11.5z"/>', 'WhatsApp', f ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f : '') +
      at('<path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1.9.4 1.8.7 2.7a2 2 0 0 1-.5 2.1L8.1 9.8a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.7.7a2 2 0 0 1 1.8 2z"/>', 'Ligar', f ? 'tel:' + f : '') +
      at('<path d="M21 10c0 7-9 13-9 13S3 17 3 10a9 9 0 0 1 18 0z"/><circle cx="12" cy="10" r="3"/>', 'Mapa', mapaUrl) +
      at('<path d="M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>', 'Editar', '', podeEditar ? 'perfilEditar' : '', p.id) +
    '</div>' + (p.status === 'Em visita' ? etqAuto('visitante_boas_vindas') : '') +
    '<div class="stats" style="margin-top:12px">' +
      statCard('Presença no GC', s2 && s2.mar ? pct(s2.pct) : '—', s2 && s2.mar ? s2.mar + ' encontro(s) marcados' : (p.gcId ? 'sem chamada ainda' : 'sem GC'), s2 && s2.mar ? 'up' : '') +
      statCard('Visitas ao culto', +p.visitasIgreja || 0, p.visitaIgrejaEm ? '1ª em ' + br(p.visitaIgrejaEm) : 'nenhuma registrada') + '</div>' +
    '<h2 class="g-section-title">Dados</h2><div class="g-card kvs">' +
      kv('Código', esc(p.codigo || 'gerado ao sincronizar')) + kv('Telefone', esc(p.fone)) + kv('Endereço', esc([rua, end.bairro].filter(Boolean).join(' · '))) + kv('Cidade', esc(end.cidade)) +
      kv('Nascimento', p.nasc ? br(p.nasc) + (idade !== null ? ' · ' + idade + ' anos' : '') : '') + kv('Sexo', esc(p.sexo)) +
      kv('Líder do GC', esc(g ? g.liderNome : '')) + kv('Como conheceu', esc(textoCanal(p))) + kv('Convidado por', esc(p.conv)) +
      kv('Aceita visita', esc(p.aceitaVisita)) + kv('Frequenta igreja', p.frequentaIgreja === 'Sim' ? esc(p.igrejaQual || 'sim') : '') +
      kv('Observações', esc(p.obs)) +
      kv('Cadastrado por', esc((p.criadoPorNome || (p.criadoPor === eu().id ? eu().nome : '') || '—') + (p.criadoEm ? ' em ' + brCompleto(String(p.criadoEm).slice(0, 10)) : (p.prim ? ' · 1ª participação ' + brCompleto(p.prim) : '')))) +
      (contaDaPessoa(p) ? kv('Acesso ao app', textoConta(contaDaPessoa(p))) : p.usuarioId ? kv('Acesso ao app', 'usuário vinculado') : '') +   // PESSOAS-USU-1
      kv('Uso dos dados', p.anonimizadoEm ? 'anonimizado em ' + br(String(p.anonimizadoEm).slice(0, 10))
        : p.restritoLgpd ? 'restrito a pedido do titular (prontuário/receita sob guarda legal)' : textoConsent(p)) + '</div>' +
    (tl.length ? '<h2 class="g-section-title">Jornada</h2><div class="g-card"><div class="tl">' + tl.map(function (x) {
      return '<div class="' + x[0] + '"><b>' + x[1] + '</b><small>' + x[2] + '</small></div>'; }).join('') + '</div></div>' : '') +
    (window.G2_KIDS && typeof G2_KIDS.blocoVinculos === 'function' && !p.anonimizadoEm && !p.restritoLgpd ? G2_KIDS.blocoVinculos(p.id) : '') +   // KIDS-5: família (vínculos)
    (papel() === 'master' && !p.anonimizadoEm && !p.restritoLgpd ? '<button class="g-btn g-btn--danger" data-a="anonimizar" data-v="' + esc(p.id) + '">Anonimizar dados (pedido do titular)</button><div class="gap"></div>' : '') +
    '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function csvConsulta() {
  var hd = ['Nome', 'Apelido', 'Status', 'Tipo', 'Telefone', 'Endereco', 'Numero', 'Complemento', 'Bairro', 'Cidade', 'CEP', 'Nascimento', 'Idade', 'Aniversario',
            'Sexo', 'GC', 'Lider do GC', 'Origem', 'Jornada', '1a participacao', '% presenca GC', 'Ultima presenca', 'Lar de Vida', 'Aceita visita',
            'Frequenta outra igreja', 'Convidado por', 'Discipulador', 'Observacoes'];
  var rows = pessoasConsulta().map(function (p) {
    var e = separarBairroCidade(p.bairro, p.cidade), g = gcPor(p.gcId), st = p.gcId ? statsDe(p) : null, i = idadeDe(p);
    var lv = p.lvStatus === 'acompanhando' ? 'em acompanhamento ' + lvVis(p).length + '/' + LV_SEMANAS : p.lvStatus === 'encerrado' ? 'encerrado - ' + (p.lvResultado || '') : p.lvStatus === 'pendente' ? 'aguardando' : '';
    return [p.nome, p.apelido, p.status, p.tipo, p.fone, p.endereco, p.numero, p.complemento, e.bairro, e.cidade, p.cep, p.nasc, i === null ? '' : i,
            p.nasc ? p.nasc.slice(8, 10) + '/' + p.nasc.slice(5, 7) : '', p.sexo, g ? g.nome : '', g ? g.liderNome : '', p.origem, p.jornada, p.prim,
            st && st.mar ? pct(st.pct) : '', p.gcId ? ultimaPresenca(p) : '', lv, p.aceitaVisita, p.frequentaIgreja === 'Sim' ? (p.igrejaQual || 'Sim') : '',
            p.conv, p.disc, p.obs];
  });
  var csv = [hd].concat(rows).map(function (r) { return r.map(function (c) { return '"' + String(c == null ? '' : c).replace(/"/g, '""') + '"'; }).join(';'); }).join('\n');
  var b = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' }), a = document.createElement('a');
  chamar('registrarEvento', { tipo: 'exportou CSV', detalhe: 'consulta de pessoas · ' + rows.length + ' pessoa(s)' }).catch(function () {});
  a.href = URL.createObjectURL(b); a.download = 'cadastro-pessoas-' + hoje() + '.csv';
  document.body.appendChild(a); a.click(); document.body.removeChild(a);
}

/* ── gráfico de cultos/eventos: com filtro por tipo e regras visíveis ── */
var filtroTipoCulto = '';
function graficoCultos(titulo, P) {
  var hj = hoje(), tipos = {}, dentro = function (e) { return e.data <= hj && (!P || P.noPer(e.data)); };
  EVS().forEach(function (e) { if (dentro(e)) tipos[e.tipo || 'Culto'] = 1; });
  var lim = P ? 12 : 8;
  var evs = EVS().filter(function (e) { return dentro(e) && (e.presentes || e.nVisitantes) && (!filtroTipoCulto || (e.tipo || 'Culto') === filtroTipoCulto); })
    .sort(function (a, b) { return (a.data + a.inicio) < (b.data + b.inicio) ? -1 : 1; }).slice(-lim);
  var h = '<h2 class="g-section-title">' + titulo + '</h2><div class="g-card">';
  var lt = Object.keys(tipos);
  if (lt.length > 1) h += '<div class="tabs" style="margin-bottom:4px">' + [['', 'Todos']].concat(lt.map(function (t) { return [t, t]; })).map(function (x) {
    return '<button data-a="filtroTipoCulto" data-v="' + esc(x[0]) + '" class="' + (filtroTipoCulto === x[0] ? 'on' : '') + '">' + esc(x[1]) + '</button>'; }).join('') + '</div>';
  var regras = '<details style="margin-top:8px;font-size:11.5px;color:var(--g-muted);line-height:1.55"><summary style="cursor:pointer;font-weight:700;color:var(--g-muted)">ⓘ Como é calculado</summary>' +
    '<div style="margin-top:6px">' +
    '• <b>Quais entram:</b> ' + (P ? 'os cultos/eventos do período (até 12, os mais recentes)' : 'os últimos 8 cultos/eventos até hoje') + ' que têm <b>pessoas presentes</b> lançadas ou ao menos um visitante cadastrado' + (filtroTipoCulto ? ' (filtro: ' + esc(filtroTipoCulto) + ')' : '') + '.<br>' +
    '• <b>Visitantes</b> (dourado): visitantes cadastrados naquele culto, dentro da janela de horário. Cadastros excluídos não contam.<br>' +
    '• <b>Membros</b> (preto): pessoas presentes lançadas − visitantes, nunca abaixo de zero.<br>' +
    '• <b>Sem contagem de presentes</b>: a barra mostra só os visitantes e aparece com <b>*</b>.<br>' +
    '• <b>Média de presentes</b>: só dos cultos com contagem lançada.<br>' +
    '• <b>Não contam como visitante</b>: membros cadastrados em “Membro sem GC” e quem já estava num GC e foi registrado como visita à igreja.</div></details>';
  if (!evs.length) return h + '<div class="g-empty">Nenhum culto com presença lançada' + (P ? ' no período' : '') + '.<br>Lance as <b>pessoas presentes</b> em Cultos → Valores e presença.</div>' + regras + '</div>';
  var semConta = false, totP = 0, nP = 0, totV = 0;
  var itens = evs.map(function (e) {
    var v = +e.nVisitantes || 0, p = parseInt(e.presentes, 10), sc = isNaN(p);
    if (sc) { semConta = true; p = v; } else { totP += p; nP++; }
    totV += v;
    return { rot: br(e.data), m: Math.max(0, p - v), v: Math.min(v, p), semConta: sc, tit: e.titulo };
  });
  h += graficoPilha(itens, semConta ? '* sem contagem de presentes' : '');
  h += '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px;line-height:1.5">Média de presentes: <b>' + (nP ? Math.round(totP / nP) : '—') + '</b> · ' +
    'Visitantes cadastrados nesses cultos: <b>' + totV + '</b></div>' + regras + '</div>';
  return h;
}

/* ═══════════════════ CURSOS, REUNIÕES E TREINAMENTOS ═══════════════════ */
var TIPOS_REUNIAO = ['Curso', 'Reunião', 'Treinamento'];
var RECORRENCIAS = [['unica', 'Única'], ['diaria', 'Diária'], ['semanal', 'Semanal'], ['quinzenal', 'Quinzenal'], ['mensal', 'Mensal']];
var cursoAberto = '', filtroCurso = 'ativos', rnDraft = null, buscaPart = '';
function REUS(mod) { mod = mod === undefined ? modCursos() : mod; return (db.reunioes || []).filter(function (r) { return !r.deleted && (r.modulo || '') === mod; }); }
function reuniaoPor(id) { var l = db.reunioes || []; for (var i = 0; i < l.length; i++) if (l[i].id === id) return l[i]; return null; }
function aulasDe(rid) { return (db.aulas || []).filter(function (a) { return !a.deleted && a.reuniaoId === rid; }).sort(function (a, b) { return a.data < b.data ? -1 : 1; }); }
function aulaPor(id) { var l = db.aulas || []; for (var i = 0; i < l.length; i++) if (l[i].id === id) return l[i]; return null; }
function temCursos() { return pode('cursos') || REUS('').length > 0; }
function proximaAula(rid) { var hj = hoje(); return aulasDe(rid).filter(function (a) { return a.data >= hj; })[0] || null; }
function aulasHojeMinhas(mod) { mod = mod === undefined ? modCursos() : mod; var hj = hoje(); return (db.aulas || []).filter(function (a) { var r = a.deleted ? null : reuniaoPor(a.reuniaoId); return !!r && a.data === hj && (r.modulo || '') === mod; }); }
function presencaPart(rid, chave) {
  var p = 0, m = 0;
  aulasDe(rid).forEach(function (a) { var x = (a.presencas || {})[chave]; if (x) { m++; if (x === 'P') p++; } });
  return { p: p, m: m };
}
function quandoTexto(r) {
  var rec = RECORRENCIAS.filter(function (x) { return x[0] === (r.recorrencia || 'unica'); })[0];
  var d = parseData(r.data);
  return (rec ? rec[1] : 'Única') + (r.recorrencia && r.recorrencia !== 'unica' ? ' · desde ' : ' · ') + (d ? DIAS[d.getDay()] + ', ' : '') + brCompleto(r.data) +
    (r.inicio ? ' · ' + esc(r.inicio) + (r.fim ? '–' + esc(r.fim) : '') : '');
}
function msgConvite(r, p) {
  var ds = aulasDe(r.id).filter(function (a) { return a.data >= hoje(); }).slice(0, 6), d0 = parseData(r.data);
  var txt = 'Olá, ' + (p.apelido || pri(p.nome)) + '! Você foi convidado(a) para o ' + (r.tipo || 'encontro').toLowerCase() + ' *' + r.titulo + '*' +
    (igrNome() ? ' da ' + igrNome() : '') + '.\n\n' +
    (r.tema ? '📖 Tema: ' + r.tema + '\n' : '') +
    '📍 Local: ' + (r.local || 'a definir') + '\n' +
    '📅 ' + (d0 ? DIAS[d0.getDay()] + ', ' : '') + brCompleto(r.data) + (r.inicio ? ' às ' + r.inicio + (r.fim ? ' (até ' + r.fim + ')' : '') : '') + '\n';
  if (r.recorrencia && r.recorrencia !== 'unica' && ds.length > 1) txt += '🔁 Próximas datas: ' + ds.map(function (a) { return br(a.data); }).join(', ') + (aulasDe(r.id).length > ds.length ? '…' : '') + '\n';
  if (r.obs) txt += '\n' + r.obs + '\n';
  return txt + '\nContamos com você! 🙏';
}
function linkWA(fn, txt) { var f = fone(fn); return f.length >= 10 ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent(txt) : ''; }
function rCursos_v36() {
  if (cursoAberto && reuniaoPor(cursoAberto)) return rCursoDetalhe(reuniaoPor(cursoAberto));
  cursoAberto = '';
  var gere = pode('cursos'), hj = hoje(), h = '';
  var hojeL = aulasHojeMinhas();
  if (hojeL.length) h += '<div class="g-card" style="border-left:5px solid var(--dourado)"><h3>Chamadas de hoje</h3>' + hojeL.map(function (a) {
    var r = reuniaoPor(a.reuniaoId), n = Object.keys(a.presencas || {}).length;
    return '<div class="row cl" data-a="rnChamada" data-v="' + esc(a.id) + '"><div class="info"><div class="nm">' + esc(r.titulo) + (a.inicio ? ' · ' + esc(a.inicio) : '') + '</div>' +
      '<div class="sb">' + esc(r.local || '') + ' · ' + (r.participantes || []).length + ' participante(s)</div></div>' +
      '<span class="pill ' + (n ? 'p-verde' : 'p-amarelo') + '">' + (n ? 'chamada feita' : 'fazer chamada') + '</span></div>';
  }).join('') + '</div>';
  if (gere) h += '<button class="g-btn g-btn--secondary" data-a="rnNovo">+ Novo curso, reunião ou treinamento</button><div class="gap"></div>';
  var l = REUS().filter(function (r) {
    var ult = aulasDe(r.id).slice(-1)[0], fim = ult ? ult.data : r.data;
    return filtroCurso === 'ativos' ? fim >= hj : fim < hj;
  }).sort(function (a, b) { var pa = proximaAula(a.id), pb = proximaAula(b.id); return String(pa ? pa.data : a.data).localeCompare(String(pb ? pb.data : b.data)); });
  h += '<div class="tabs">' + [['ativos', 'Em andamento'], ['encerrados', 'Encerrados']].map(function (x) {
    return '<button data-a="filtroCurso" data-v="' + x[0] + '" class="' + (filtroCurso === x[0] ? 'on' : '') + '">' + x[1] + '</button>'; }).join('') + '</div>';
  if (!l.length) return h + '<div class="g-card"><div class="g-empty">' + (filtroCurso === 'ativos' ? (gere ? 'Nenhum curso ou reunião em andamento.' : 'Você não é responsável por nenhuma chamada em andamento.') : 'Nenhum encerrado.') + '</div></div>';
  l.forEach(function (r) {
    var as = aulasDe(r.id), feitas = as.filter(function (a) { return Object.keys(a.presencas || {}).length; }), prox = proximaAula(r.id);
    var tp = 0, tm = 0; feitas.forEach(function (a) { for (var k in a.presencas) { tm++; if (a.presencas[k] === 'P') tp++; } });
    var pend = gere ? (r.participantes || []).filter(function (p) { return !p.enviadoEm; }).length : 0;
    h += '<div class="g-card cl" data-a="rnAbrir" data-v="' + esc(r.id) + '" style="cursor:pointer">' +
      '<div style="display:flex;justify-content:space-between;gap:8px"><div style="min-width:0"><div style="font-size:11px;color:var(--g-muted);font-weight:800;letter-spacing:.6px">' + esc((r.tipo || 'Reunião').toUpperCase()) + '</div>' +
      '<div style="font-size:16px;font-weight:800;margin-top:2px">' + esc(r.titulo) + '</div></div>' +
      (prox ? '<span class="g-badge g-badge--coral">' + (prox.data === hj ? 'hoje' : 'próx. ' + br(prox.data)) + '</span>' : '<span class="g-badge g-badge--neutral">encerrado</span>') + '</div>' +
      '<div style="font-size:12.5px;color:var(--g-muted);margin-top:6px;line-height:1.55">' + (r.tema ? '<b>Tema:</b> ' + esc(r.tema) + '<br>' : '') +
      '<b>Local:</b> ' + esc(r.local || '—') + '<br>' + quandoTexto(r) + '</div>' +
      '<div class="mini"><div><b>' + (r.participantes || []).length + '</b><span>participantes</span></div><div><b>' + feitas.length + '/' + as.length + '</b><span>chamadas</span></div>' +
      '<div><b>' + (tm ? pct(tp / tm) : '—') + '</b><span>presença</span></div><div><b style="color:' + (pend ? 'var(--vermelho)' : '') + '">' + (gere ? pend : '—') + '</b><span>convites a enviar</span></div></div></div>';
  });
  return h;
}
function rCursoDetalhe(r) {
  var gere = pode(r.modulo === 'inst' ? 'institutoCursos' : 'cursos'), hj = hoje(), as = aulasDe(r.id), parts = (r.participantes || []).slice().sort(function (a, b) { return a.nome.localeCompare(b.nome, 'pt-BR'); });
  var h = '<button class="g-btn g-btn--outline g-btn--sm" data-a="rnVoltar" style="margin-bottom:12px">‹ ' + (r.modulo === 'inst' ? 'Cursos' : 'Treinamentos/Reuniões') + '</button>' +
    '<div class="g-card"><div style="font-size:11px;color:var(--g-muted);font-weight:800;letter-spacing:.6px">' + esc((r.tipo || 'Reunião').toUpperCase()) + '</div>' +
    '<div style="font-size:18px;font-weight:800;margin:2px 0 6px">' + esc(r.titulo) + '</div>' +
    '<div style="font-size:13px;color:var(--g-muted);line-height:1.6">' + (r.tema ? '<b>Tema:</b> ' + esc(r.tema) + '<br>' : '') + '<b>Local:</b> ' + esc(r.local || '—') + '<br>' + quandoTexto(r) +
    (r.responsaveis ? '<br><b>Chamada:</b> ' + esc(nomesResp(r)) : '') + (r.obs ? '<br><span style="color:var(--g-muted)">' + esc(r.obs) + '</span>' : '') + '</div>' +
    (gere ? '<div class="acoes" style="margin-top:10px"><button class="g-btn g-btn--outline g-btn--sm" data-a="rnEditar" data-v="' + esc(r.id) + '">Editar</button>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-a="rnPart" data-v="' + esc(r.id) + '">+ Participantes</button></div>' : '') + '</div>';
  h += '<h2 class="g-section-title">Datas e chamadas (' + as.length + ')</h2><div class="g-card">' + (as.length ? as.map(function (a) {
    var n = Object.keys(a.presencas || {}).length, p = 0; for (var k in a.presencas) if (a.presencas[k] === 'P') p++;
    var futuro = a.data > hj;
    return '<div class="row cl" data-a="rnChamada" data-v="' + esc(a.id) + '"><div class="av" style="flex-direction:column;font-size:10.5px;line-height:1.1"><b style="font-size:14px">' + a.data.slice(8, 10) + '</b>' + MESES[parseData(a.data).getMonth()] + '</div>' +
      '<div class="info"><div class="nm">' + DIAS[parseData(a.data).getDay()] + (a.inicio ? ' · ' + esc(a.inicio) : '') + (a.tema ? ' — ' + esc(a.tema) : '') + '</div>' +
      '<div class="sb">' + (n ? p + ' presente(s) de ' + parts.length + (a.feitoPor ? ' · por ' + esc(a.feitoPor) : '') : futuro ? 'agendado' : 'sem chamada') + '</div></div>' +
      '<span class="pill ' + (n ? 'p-verde' : a.data === hj ? 'p-amarelo' : futuro ? 'p-cinza' : 'p-vermelho') + '">' + (n ? pct(p / Math.max(parts.length, 1)) : a.data === hj ? 'hoje' : futuro ? 'futuro' : 'pendente') + '</span></div>';
  }).join('') : '<div class="g-empty">Nenhuma data gerada.</div>') + '</div>';
  var pend = parts.filter(function (p) { return !p.enviadoEm; });
  h += '<h2 class="g-section-title">Participantes (' + parts.length + ')</h2>';
  if (gere && pend.length) h += '<div class="g-alert g-alert--danger" data-a="rnConvites" data-v="' + esc(r.id) + '" style="cursor:pointer"><b>' + pend.length + ' convite(s) ainda não enviado(s).</b> Toque para enviar pelo WhatsApp.</div>';
  h += '<div class="g-card">' + (parts.length ? parts.map(function (p) {
    var st = presencaPart(r.id, p.chave);
    return '<div class="row">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div>' +
      '<div class="sb">' + (st.m ? st.p + ' de ' + st.m + ' · ' + pct(st.p / st.m) + ' presença' : 'sem chamada ainda') +
      (gere ? ' · ' + (p.enviadoEm ? 'convite enviado ' + br(p.enviadoEm.slice(0, 10)) : '<b style="color:var(--vermelho)">convite pendente</b>') : '') + '</div></div>' +
      (gere && linkWA(p.fone, '') ? '<a class="wa" data-a="rnEnviar" data-v="' + esc(r.id) + '|' + esc(p.chave) + '" href="' + linkWA(p.fone, msgConvite(r, p)) + '" target="_blank" rel="noopener">' + (p.enviadoEm ? 'Reenviar' : 'Convidar') + '</a>'
        : gere ? '<span class="g-badge g-badge--neutral">sem nº</span>' : '') +
      (gere ? '<button class="g-btn g-btn--danger g-btn--sm" data-a="rnRemPart" data-v="' + esc(r.id) + '|' + esc(p.chave) + '" style="padding:6px 9px;margin-left:4px">×</button>' : '') + '</div>';
  }).join('') : '<div class="g-empty">Nenhum participante. ' + (gere ? 'Toque em “+ Participantes”.' : '') + '</div>') + '</div>';
  return h;
}
function nomesResp(r) {
  var ids = String(r.responsaveis || '').split(',').filter(Boolean), eq = {};
  (db.equipe || []).concat(db.equipeInst || []).forEach(function (u) { eq[u.id] = u.nome; });
  return ids.map(function (id) { return eq[id] || (id === eu().id ? eu().nome : 'líder'); }).join(', ');
}
/* formulário */
function rnForm(r) {
  r = r || {};
  var eq = (modDe(r) === 'inst' ? (db.equipeInst || []) : (db.equipe || [])).filter(function (u) { return u.papel !== 'voluntario'; }).sort(function (a, b) { return a.nome.localeCompare(b.nome, 'pt-BR'); });
  var resp = String(r.responsaveis || '').split(',').filter(Boolean);
  var rec = r.recorrencia || 'unica';
  return '<div class="g2"><div><label>Tipo</label><select id="rn-tipo">' + opts(tiposReuniao(r.tipo, modDe(r)).map(function (t) { return [t, t]; }), r.tipo || (modDe(r) === 'inst' ? 'Curso' : 'Reunião')) + '</select></div>' +
    '<div><label>Recorrência</label><select id="rn-rec">' + opts(RECORRENCIAS, rec) + '</select></div></div>' +
    '<label>Título *</label><input id="rn-titulo" value="' + esc(r.titulo) + '" placeholder="' + (modDe(r) === 'inst' ? 'Ex.: Inglês básico' : 'Ex.: Treinamento de líderes') + '">' +
    '<label>Tema / assunto</label><input id="rn-tema" value="' + esc(r.tema) + '">' +
    '<label>Local</label><input id="rn-local" value="' + esc(r.local) + '" placeholder="Ex.: Templo — sala 2">' +
    '<div class="g2"><div><label>' + (rec === 'unica' ? 'Data *' : '1º encontro *') + '</label><input id="rn-data" type="date" value="' + esc(r.data || hoje()) + '"></div>' +
    '<div class="g2" style="gap:0 6px"><div><label>Início</label><input id="rn-ini" type="time" value="' + esc(r.inicio) + '"></div><div><label>Fim</label><input id="rn-fim" type="time" value="' + esc(r.fim) + '"></div></div></div>' +
    '<div id="rn-recwrap" class="' + (rec === 'unica' ? 'hide' : '') + '"><div class="g2"><div><label>Até a data</label><input id="rn-ate" type="date" value="' + esc(r.ate) + '"></div>' +
    '<div><label>ou nº de encontros</label><input id="rn-qtd" type="number" min="1" max="60" inputmode="numeric" value="' + esc(r.qtd) + '" placeholder="ex.: 8"></div></div>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:4px">O app gera uma chamada para cada data (máximo 60). Datas sem chamada são ajustadas se você mudar a recorrência.</div></div>' +
    '<label>Quem pode fazer a chamada (além de quem tem acesso a ' + (modDe(r) === 'inst' ? 'Cursos do Instituto' : 'Treinamentos/Reuniões') + ')</label><div style="border:1.5px solid var(--g-line);border-radius:11px;padding:2px 10px;max-height:180px;overflow-y:auto">' +
    (eq.length ? eq.map(function (u) {
      return '<label style="display:flex;align-items:center;gap:10px;margin:0;padding:8px 2px;border-bottom:1px solid var(--g-line);font-size:13px;color:var(--g-ink);font-weight:600">' +
        '<input type="checkbox" class="rn-resp" value="' + esc(u.id) + '" style="width:19px;height:19px;flex:0 0 19px"' + (resp.indexOf(u.id) >= 0 ? ' checked' : '') + '>' +
        '<span style="flex:1">' + esc(u.nome) + ' <span style="color:var(--g-muted);font-weight:500;font-size:11px">· ' + esc(PAPEL_NOME[u.papel] || '') + '</span></span></label>';
    }).join('') : '<div style="font-size:12px;color:var(--g-muted);padding:8px 0">Nenhum usuário.</div>') + '</div>' +
    '<label>Observações (vão no convite)</label><textarea id="rn-obs" rows="2" placeholder="Ex.: traga sua Bíblia e caderno">' + esc(r.obs) + '</textarea>';
}
function lerRnForm() {
  var v = function (id) { var el = $(id); return el ? el.value.trim() : ''; };
  var cks = document.querySelectorAll('.rn-resp'), resp = [];
  for (var i = 0; i < cks.length; i++) if (cks[i].checked) resp.push(cks[i].value);
  var rec = v('rn-rec');
  return { tipo: v('rn-tipo'), titulo: v('rn-titulo'), tema: v('rn-tema'), local: v('rn-local'), data: v('rn-data'), inicio: v('rn-ini'), fim: v('rn-fim'),
           recorrencia: rec, ate: rec === 'unica' ? '' : v('rn-ate'), qtd: rec === 'unica' ? '' : v('rn-qtd'), responsaveis: resp.join(','), obs: v('rn-obs') };
}
function rnNovo() {
  abrirModal('<h2 class="g-h2">' + (modCursos() === 'inst' ? 'Novo curso' : 'Nova reunião ou treinamento') + '</h2>' + rnForm(null) +
    '<div style="font-size:11.5px;color:var(--g-muted);margin-top:10px">Depois de salvar, você escolhe os participantes e envia os convites pelo WhatsApp.</div>' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="rnSalvar">Salvar e escolher participantes</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function rnEditar(id) {
  var r = reuniaoPor(id); if (!r) return;
  abrirModal('<h2 class="g-h2">Editar</h2>' + rnForm(r) + '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="rnSalvar" data-v="' + esc(id) + '">Salvar</button><div class="gap"></div>' +
    '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button><div class="gap"></div><button class="g-btn g-btn--danger" data-a="rnExcluir" data-v="' + esc(id) + '">Excluir</button>');
}
function salvarReuniaoSrv(dados, msg) {
  carregando(true, 'Salvando...');
  return chamar('salvarReuniao', { reuniao: dados }, function (i, n) { $('carregando-txt').textContent = 'Enviando ' + i + '/' + n + '...'; }).then(function (r) {
    db.reunioes = (db.reunioes || []).filter(function (x) { return x.id !== r.reuniao.id; }).concat([r.reuniao]);
    db.aulas = (db.aulas || []).filter(function (a) { return a.reuniaoId !== r.reuniao.id; }).concat(r.aulas || []);
    salvarDB(); if (msg) toast(msg);
    return r.reuniao;
  }).catch(function (e) { toast(e.message, 4500); throw e; }).then(function (x) { carregando(false); return x; }, function (e) { carregando(false); throw e; });
}
function rnSalvar(id) {
  var f = lerRnForm();
  if (!f.titulo) return toast('Informe o título.');
  if (!f.data) return toast('Informe a data.');
  if (f.recorrencia !== 'unica' && !f.ate && !f.qtd) return toast('Informe até quando ou quantos encontros.');
  if (f.ate && f.ate < f.data) return toast('A data final é antes do 1º encontro.'); f.modulo = modCursos();
  if (id) f.id = id;
  salvarReuniaoSrv(f, id ? 'Atualizado ✓' : null).then(function (r) {
    fechar(); cursoAberto = r.id; render();
    if (!id) { toast(aulasDe(r.id).length + ' data(s) gerada(s) ✓ Agora escolha os participantes.', 4000); rnPart(r.id); }
  }).catch(function () {});
}
function rnExcluir(id) {
  if (!confirm('Excluir ' + ((reuniaoPor(id) || {}).modulo === 'inst' ? 'este curso' : 'este treinamento/reunião') + ' e todas as chamadas?')) return;
  salvarReuniaoSrv({ id: id, deleted: true }, 'Excluído').then(function () { fechar(); cursoAberto = ''; db.reunioes = db.reunioes.filter(function (x) { return x.id !== id; }); salvarDB(); render(); }).catch(function () {});
}
/* participantes */
var partSel = {};
function candidatosPart() {
  var out = [], vistos = {};
  PES().forEach(function (p) {
    if (p.status === 'Inativo') return;
    out.push({ chave: 'p:' + p.id, nome: p.nome, apelido: p.apelido || '', fone: p.fone || '', origem: 'pessoa', gcId: p.gcId, sub: (p.gcId ? gcNome(p.gcId) : 'sem GC') + ' · ' + (p.status === 'Ativo' ? 'membro' : 'visitante') });
    vistos[normalizar(p.nome)] = 1;
  });
  (db.equipe || []).forEach(function (u) {
    out.push({ chave: 'u:' + u.id, nome: u.nome, apelido: '', fone: u.fone || '', origem: 'usuario', gcId: u.gcId, sub: (PAPEL_NOME[u.papel] || '') + (u.gcId ? ' · ' + gcNome(u.gcId) : '') + ' · usuário do app' });
  });
  return out.sort(function (a, b) { return a.nome.localeCompare(b.nome, 'pt-BR'); });
}
function rnPart(id) { if ((reuniaoPor(id) || {}).modulo === 'inst') return rnPartInst(id);
  var r = reuniaoPor(id); if (!r) return;
  partSel = {}; (r.participantes || []).forEach(function (p) { partSel[p.chave] = p; });
  buscaPart = '';
  abrirModal('<h2 class="g-h2">Participantes</h2><div class="g-sm g-muted">' + esc(r.titulo) + '</div>' +
    '<div class="g2"><div><label>Adicionar todos de um GC</label><select id="rn-gcadd"><option value="">— escolher GC —</option>' + GCS().map(function (g) { return '<option value="' + esc(g.id) + '">' + esc(g.nome) + '</option>'; }).join('') + '</select></div>' +
    '<div><label>Adicionar líderes</label><button class="g-btn g-btn--outline" data-a="rnAddLideres" style="padding:11px">Todos os líderes</button></div></div>' +
    '<input id="busca-part" placeholder="Buscar pessoa ou usuário..." style="margin:12px 0 6px">' +
    '<div id="rn-contsel" style="font-size:12px;color:var(--g-muted);font-weight:700;margin:4px 2px 6px"></div>' +
    '<div id="lista-part" style="max-height:42vh;overflow-y:auto;border:1.5px solid var(--g-line);border-radius:11px;padding:0 10px"></div>' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="rnSalvarPart" data-v="' + esc(id) + '">Salvar participantes</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  pintarPart();
}
function pintarPart() {
  var el = $('lista-part'); if (!el) return;
  var q = normalizar(buscaPart), l = candidatosPart().filter(function (c) { return !q || normalizar(c.nome + ' ' + c.apelido + ' ' + c.sub).indexOf(q) >= 0; });
  var sel = l.filter(function (c) { return partSel[c.chave]; }), nao = l.filter(function (c) { return !partSel[c.chave]; });
  el.innerHTML = sel.concat(nao).slice(0, 200).map(function (c) {
    return '<label style="display:flex;align-items:center;gap:10px;margin:0;padding:9px 2px;border-bottom:1px solid var(--g-line);font-size:13px;color:var(--g-ink);font-weight:600">' +
      '<input type="checkbox" class="rn-part" value="' + esc(c.chave) + '" style="width:19px;height:19px;flex:0 0 19px"' + (partSel[c.chave] ? ' checked' : '') + '>' +
      '<span style="flex:1;min-width:0">' + esc(c.nome) + '<span style="display:block;color:var(--g-muted);font-weight:500;font-size:11px">' + esc(c.sub) + (c.fone ? '' : ' · sem telefone') + '</span></span></label>';
  }).join('') || '<div class="g-empty">Ninguém encontrado.</div>';
  $('rn-contsel').textContent = Object.keys(partSel).length + ' selecionado(s)';
}
function partToggle(chave, on) {
  if (on) { var c = candidatosPart().filter(function (x) { return x.chave === chave; })[0]; if (c) partSel[chave] = c; }
  else delete partSel[chave];
  $('rn-contsel').textContent = Object.keys(partSel).length + ' selecionado(s)';
}
function rnSalvarPart(id) {
  var r = reuniaoPor(id); if (!r) return;
  var antes = {}; (r.participantes || []).forEach(function (p) { antes[p.chave] = 1; });
  var lista = Object.keys(partSel).map(function (k) { var p = partSel[k]; return { chave: p.chave, nome: p.nome, apelido: p.apelido || '', fone: p.fone || '', origem: p.origem || '' }; });
  var novos = lista.filter(function (p) { return !antes[p.chave]; }).map(function (p) { return p.chave; });
  salvarReuniaoSrv({ id: id, participantes: lista }, null).then(function (rr) {
    fechar(); render();
    if (novos.length) rnConvites(rr.id, novos); else toast('Participantes salvos ✓');
  }).catch(function () {});
}
function rnRemPart(v) {
  var p = v.split('|'), r = reuniaoPor(p[0]); if (!r) return;
  var x = (r.participantes || []).filter(function (q) { return q.chave === p[1]; })[0];
  if (!x || !confirm('Remover ' + x.nome + ' deste ' + (r.tipo || 'encontro').toLowerCase() + '?')) return;
  salvarReuniaoSrv({ id: r.id, participantes: r.participantes.filter(function (q) { return q.chave !== p[1]; }) }, 'Participante removido').then(render).catch(function () {});
}
/* convites pelo WhatsApp (semiautomático) */
function rnConvites(id, chaves) {
  var r = reuniaoPor(id); if (!r) return;
  var l = (r.participantes || []).filter(function (p) { return chaves ? chaves.indexOf(p.chave) >= 0 : !p.enviadoEm; });
  if (!l.length) return toast('Todos os convites já foram enviados.');
  abrirModal('<h2 class="g-h2">Enviar convites</h2><div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">Toque em <b>Enviar</b> em cada pessoa: o WhatsApp abre com a mensagem pronta. ' +
    'Ao voltar para o app, o convite fica marcado como enviado.</div>' + etqAuto('treinamento_convite') +
    '<details style="margin-bottom:10px;font-size:12px;color:var(--g-muted)"><summary style="cursor:pointer;font-weight:700">Ver mensagem</summary><div style="white-space:pre-line;background:var(--cc);border-radius:10px;padding:10px;margin-top:6px">' +
    esc(msgConvite(r, l[0])) + '</div></details>' +
    '<div class="g-card" style="box-shadow:none;border:1px solid var(--g-line);max-height:46vh;overflow-y:auto">' + l.map(function (p) {
      var w = linkWA(p.fone, msgConvite(r, p));
      return '<div class="row" id="cv-' + esc(p.chave.replace(':', '_')) + '">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
        '<div class="sb">' + esc(p.fone || 'sem telefone') + (p.enviadoEm ? ' · já enviado' : '') + '</div></div>' +
        (w ? '<a class="wa" data-a="rnEnviar" data-v="' + esc(r.id) + '|' + esc(p.chave) + '" href="' + w + '" target="_blank" rel="noopener">Enviar</a>' : '<span class="g-badge g-badge--neutral">sem nº</span>') + '</div>';
    }).join('') + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Concluir</button>');
}
var envioPend = {}, envioT = null;
function rnEnviar(v) {
  var p = v.split('|'), rid = p[0], ch = p[1];
  var r = reuniaoPor(rid);
  if (r) (r.participantes || []).forEach(function (x) { if (x.chave === ch) x.enviadoEm = agora(); });
  salvarDB();
  var linha = $('cv-' + ch.replace(':', '_'));
  if (linha) { var a = linha.querySelector('a.wa'); if (a) { a.textContent = 'Enviado ✓'; a.style.background = 'var(--g-success)'; } }
  (envioPend[rid] = envioPend[rid] || {})[ch] = 1;
  clearTimeout(envioT);
  envioT = setTimeout(function () {
    Object.keys(envioPend).forEach(function (id) {
      var chs = Object.keys(envioPend[id]); delete envioPend[id];
      chamar('conviteEnviado', { reuniaoId: id, chaves: chs }).catch(function () {});
    });
    if (!$('modal').classList.contains('on')) render();
  }, 1200);
}
/* chamada de uma data */
var chamRn = null;
function rnChamada(aid) {
  var a = aulaPor(aid), r = a && reuniaoPor(a.reuniaoId); if (!a || !r) return;
  chamRn = { id: a.id, reuniaoId: r.id, presencas: JSON.parse(JSON.stringify(a.presencas || {})) };
  var parts = (r.participantes || []).slice().sort(function (x, y) { return x.nome.localeCompare(y.nome, 'pt-BR'); });
  var futuro = a.data > hoje();
  abrirModal('<h2 class="g-h2">Chamada</h2><div class="g-sm g-muted">' + esc(r.titulo) + ' · ' + DIAS[parseData(a.data).getDay()] + ', ' + brCompleto(a.data) + (a.inicio ? ' · ' + esc(a.inicio) : '') + '</div>' +
    (futuro ? '<div class="g-alert g-alert--warning" style="margin-top:10px">Esta data ainda não chegou. A chamada pode ser lançada no dia.</div>' : '') +
    '<label>Tema do dia</label><input id="au-tema" value="' + esc(a.tema || r.tema || '') + '">' +
    '<h2 class="g-section-title" style="margin-left:0">Presença · <span id="au-cont"></span></h2>' +
    '<div style="display:flex;gap:7px;margin-bottom:6px"><span class="g-badge g-badge--success" data-a="auTodos" data-v="P" style="cursor:pointer">todos presentes</span>' +
    '<span class="g-badge g-badge--neutral" data-a="auTodos" data-v="" style="cursor:pointer">limpar</span></div>' +
    '<div id="au-lista">' + (parts.length ? parts.map(function (p) {
      var m = chamRn.presencas[p.chave] || '';
      return '<div class="chamada"><div class="nm2"><b>' + esc(p.apelido ? p.apelido + ' · ' + p.nome : p.nome) + '</b></div><div class="tg">' + ['P', 'F', 'J'].map(function (x) {
        return '<button class="' + x.toLowerCase() + (m === x ? ' on' : '') + '" data-a="auMarcar" data-v="' + esc(p.chave) + '" data-m="' + x + '"' + (futuro ? ' disabled' : '') + '>' + x + '</button>'; }).join('') + '</div></div>';
    }).join('') : '<div class="g-empty">Nenhum participante.</div>') + '</div>' +
    '<label>Observações</label><textarea id="au-obs" rows="2">' + esc(a.obs) + '</textarea>' +
    '<div style="height:14px"></div>' + (futuro ? '' : '<button class="g-btn g-btn--primary" data-a="auSalvar">Salvar chamada</button><div class="gap"></div>') +
    '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  contarAu();
}
function contarAu() { var p = 0, n = 0; for (var k in chamRn.presencas) { n++; if (chamRn.presencas[k] === 'P') p++; } var el = $('au-cont'); if (el) el.textContent = p + ' presente(s), ' + n + ' marcado(s)'; }
function auMarcar(ch, btn) {
  var m = btn.getAttribute('data-m');
  if (chamRn.presencas[ch] === m) delete chamRn.presencas[ch]; else chamRn.presencas[ch] = m;
  var bs = btn.parentElement.querySelectorAll('button');
  for (var i = 0; i < bs.length; i++) bs[i].classList.toggle('on', bs[i].getAttribute('data-m') === chamRn.presencas[ch]);
  contarAu();
}
function auTodos(v) {
  var r = reuniaoPor(chamRn.reuniaoId); chamRn.presencas = {};
  if (v) (r.participantes || []).forEach(function (p) { chamRn.presencas[p.chave] = v; });
  var bs = document.querySelectorAll('#au-lista .tg button');
  for (var i = 0; i < bs.length; i++) bs[i].classList.toggle('on', !!v && bs[i].getAttribute('data-m') === v);
  contarAu();
}
function auSalvar() {
  var dados = { id: chamRn.id, reuniaoId: chamRn.reuniaoId, presencas: chamRn.presencas, tema: $('au-tema').value.trim(), obs: $('au-obs').value.trim() };
  carregando(true, 'Salvando chamada...');
  chamar('salvarAula', { aula: dados }).then(function (r) {
    db.aulas = (db.aulas || []).filter(function (a) { return a.id !== r.aula.id; }).concat([r.aula]); salvarDB();
    fechar(); render();
    var p = 0; for (var k in r.aula.presencas) if (r.aula.presencas[k] === 'P') p++;
    toast('Chamada salva · ' + p + ' presente(s) ✓');
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function blocoCursosHoje(mod) {
  var l = aulasHojeMinhas(mod === undefined ? '' : mod); if (!l.length) return '';
  return '<div class="g-card" style="border-left:5px solid var(--azul)"><h3 style="margin-bottom:4px">' + (mod === 'inst' ? 'Cursos de hoje' : 'Treinamentos e reuniões de hoje') + '</h3>' + l.map(function (a) {
    var r = reuniaoPor(a.reuniaoId), n = Object.keys(a.presencas || {}).length;
    return '<div class="row cl" data-a="rnChamada" data-v="' + esc(a.id) + '"><div class="info"><div class="nm">' + esc(r.titulo) + (a.inicio ? ' · ' + esc(a.inicio) : '') + '</div>' +
      '<div class="sb">' + esc(r.local || '') + '</div></div><span class="pill ' + (n ? 'p-verde' : 'p-amarelo') + '">' + (n ? 'chamada feita' : 'fazer chamada') + '</span></div>';
  }).join('') + '</div>';
}

/* ═══════════════════ v24: BASE ÚNICA, COMO CONHECEU, ORGANOGRAMA ═══════════════════ */

/* ── como conheceu / recebeu o convite ── */
function campoCanal(px, p, dis, rot) {
  var atual = p ? (p.canal || '') : '', lista = CANAIS.map(function (c) { return [c, c]; });
  if (atual && CANAIS.indexOf(atual) < 0) lista.push([atual, atual + ' (antigo)']);
  return '<label>' + (rot || 'Como conheceu / recebeu o convite') + '</label><select id="' + px + '-canal"' + dis + '>' +
    opts([['', '— selecionar —']].concat(lista), atual) + '</select>' +
    '<div id="' + px + '-canalwrap" class="' + (atual === 'Outros' ? '' : 'hide') + '"><label>Qual? (informe)</label>' +
    '<input id="' + px + '-canaloutro" value="' + esc(p ? p.canalOutro : '') + '" placeholder="Ex.: passou na frente da igreja"' + dis + '></div>';
}
function textoCanal(p) { if (p.canal === 'kids') return 'Kids'; if (p.canal === 'kids_concluido') return 'Kids (saiu aos 12)'; return p.canal === 'Outros' && p.canalOutro ? 'Outros — ' + p.canalOutro : (p.canal || ''); }

/* ── base única: consulta antes de cadastrar no GC ── */
function blocoCorrespondencias(itens, botoes) {
  return itens.map(function (x) {
    return '<div class="g-card" style="box-shadow:none;border:1.5px solid ' + (x.forte ? 'var(--vermelho)' : 'var(--g-line)') + '">' +
      '<div class="nm" style="font-weight:800">' + esc(x.nome) + (x.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(x.apelido) + '”</span>' : '') + '</div>' +
      '<div class="sb" style="font-size:12px;color:var(--g-muted);margin-top:3px;line-height:1.5">' + esc(x.gc) + (x.lider ? ' · líder ' + esc(x.lider) : '') +
      (x.bairro ? ' · ' + esc(x.bairro) : '') + (x.fone4 ? ' · tel. final ' + esc(x.fone4) : '') +
      (x.visitasIgreja ? ' · ' + x.visitasIgreja + ' visita(s) ao culto' : '') + '</div>' +
      (x.gcId ? '<div class="g-badge g-badge--success" style="margin-top:6px">Já participa do ' + esc(x.gc) + (x.soGC ? ' · vai só no GC' : '') + '</div>' : '') +   // GC-VIS-1
      (x.forte ? '<div style="font-size:11.5px;color:var(--vermelho);font-weight:700;margin-top:4px">Mesmo nome e ' + (x.mesmoFone ? 'mesmo telefone' : 'mesma data de nascimento') + ' — é a mesma pessoa.</div>'
        : x.mesmoFone ? '<div style="font-size:11.5px;color:var(--g-warning-ink);margin-top:4px">Mesmo telefone (pode ser alguém da família).</div>' : '') +
      botoes(x) + '</div>';
  }).join('');
}
var gcPendente = null;
function checarAntesGC(o, seguir) {
  carregando(true, 'Consultando a base...');
  chamar('checarPessoa', { nome: o.nome, fone: o.fone, nasc: o.nasc }).then(function (r) {
    carregando(false);
    var itens = (r.itens || []).filter(function (x) { return x.id !== o.id; });
    if (!itens.length) return seguir();
    gcPendente = { o: o, seguir: seguir };
    var forte = itens.some(function (x) { return x.forte; }), gid = o.gcId;
    abrirModal('<h2 class="g-h2">Esta pessoa já está na base?</h2><div style="font-size:13px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">Encontramos ' +
      (itens.length > 1 ? 'cadastros parecidos' : 'um cadastro parecido') + ' com <b>' + esc(o.nome) + '</b>:</div>' +
      blocoCorrespondencias(itens, function (x) {
        if (x.gcId === gid) return '<div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-a="gcAbrirExistente" data-v="' + esc(x.id) + '">Já está no seu GC — abrir cadastro</button>';
        if (!x.gcId) return '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--sm" data-a="gcAssociar" data-v="' + esc(x.id) + '">É esta pessoa — associar ao ' + esc(gcNome(gid)) + '</button>';
        return '<div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-a="gcAssociar" data-v="' + esc(x.id) + '">É esta pessoa — pedir transferência para o ' + esc(gcNome(gid)) + '</button>';
      }) +
      (forte ? '<div class="g-alert g-alert--danger">Há um cadastro igual (mesmo nome e telefone/nascimento). Não é possível cadastrar de novo — use o cadastro existente.</div>'
             : '<button class="g-btn g-btn--outline" data-a="gcForcarNovo">Não é nenhuma delas — cadastrar como nova pessoa</button><div class="gap"></div>') +
      '<button class="g-btn g-btn--outline" data-a="fechar">Voltar</button>');
  }).catch(function () { carregando(false); seguir(); });     // sem internet: o servidor confere ao sincronizar
}
function gcAssociar(pid) {
  var gid = gcPendente ? gcPendente.o.gcId : gcA(), marcarP = ctxPessoa && ctxPessoa.addChamada;
  carregando(true, 'Associando...');
  chamar('associarGC', { pessoaId: pid, gcId: gid }).then(function (r) {
    gcPendente = null; fechar();
    if (r.transferencia) { toast('Pedido de transferência enviado ao supervisor do ' + (r.origem || 'GC de origem') + ' ✓', 5000); return; }
    if (r.pessoa) {
      db.pessoas = db.pessoas.filter(function (x) { return x.id !== r.pessoa.id; }).concat([r.pessoa]); salvarDB();
      if (marcarP) incluirNaChamada(r.pessoa.id, true);
    }
    ctxPessoa = {}; render(); sincronizar(false);
    toast(nomeChamado(r.pessoa || {}) + (r.jaNoGC ? ' já estava no GC.' : ' associado(a) ao ' + gcNome(gid) + ' ✓' + (marcarP ? ' e marcado(a) presente' : '')), 4500);
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}

/* ═══════════════════ ORGANOGRAMA ═══════════════════ */
var orgAbertos = { igreja: 1, pastor: 1 };
function orgStatsGC(g) {
  var ps = PES(g.id).filter(function (p) { return p.status === 'Ativo' || p.status === 'Em visita'; });
  return { part: ps.length, mem: ps.filter(function (p) { return p.status === 'Ativo'; }).length,
           vis: ps.filter(function (p) { return p.status === 'Em visita'; }).length,
           lv: ps.filter(function (p) { return p.lvStatus === 'acompanhando'; }).length, gcs: 1 };
}
function orgSoma(lista) {
  var t = { part: 0, mem: 0, vis: 0, lv: 0, gcs: 0 };
  lista.forEach(function (x) { for (var k in t) t[k] += x[k] || 0; });
  return t;
}
function orgChips(st, campos) {
  var rot = { part: 'participantes', gcs: 'GCs', lv: 'Lar de Vida', mem: 'membros', vis: 'visitantes', fila: 'sem GC', casas: 'casas LV' };
  return '<div style="display:flex;flex-wrap:wrap;gap:5px;margin-top:6px">' + campos.map(function (k) {
    return '<span style="background:var(--cc);border-radius:8px;padding:3px 7px;font-size:11px;color:var(--g-muted)"><b style="color:var(--g-ink);font-size:12.5px">' + (st[k] || 0) + '</b> ' + rot[k] + '</span>';
  }).join('') + '</div>';
}
function orgNo(id, cor, titulo, sub, corpo, filhos, extraClick) {
  var aberto = !!orgAbertos[id], temFilhos = !!filhos;
  return '<div style="margin:6px 0 0">' +
    '<div class="g-card" style="margin:0;padding:10px 12px;border-left:5px solid ' + cor + ';' + (temFilhos ? 'cursor:pointer' : '') + '"' + (temFilhos ? ' data-a="orgTog" data-v="' + esc(id) + '"' : '') + '>' +
    '<div style="display:flex;justify-content:space-between;align-items:flex-start;gap:8px"><div style="min-width:0">' +
    '<div style="font-size:10px;letter-spacing:1px;color:var(--g-muted);font-weight:800">' + sub + '</div>' +
    '<div style="font-size:14.5px;font-weight:800;margin-top:1px">' + titulo + '</div></div>' +
    (temFilhos ? '<span style="font-size:12px;color:var(--g-muted);white-space:nowrap">' + (aberto ? '▲' : '▼') + '</span>' : '') + '</div>' + corpo +
    (extraClick || '') + '</div>' +
    (temFilhos && aberto ? '<div style="margin-left:14px;padding-left:10px;border-left:2px dashed var(--g-line)">' + filhos() + '</div>' : '') + '</div>';
}
function orgDiscipulos(g) {
  var ds = discipulosDoGC(g);
  if (!ds.length) return '<div style="font-size:11.5px;color:var(--g-muted);padding:8px 4px">Nenhum discípulo no cadastro do GC.</div>';
  return ds.map(function (d) {
    var casas = lvCasasDe(d.id).length;
    return orgNo('d_' + g.id + '_' + d.id, 'var(--g-muted)', esc(d.nome), 'DISCÍPULO', orgChips({ casas: casas }, ['casas']), null);
  }).join('');
}
function orgGC(g) {
  var st = orgStatsGC(g);
  return orgNo('g_' + g.id, 'var(--azul)', esc(g.liderNome || 'Líder não definido') + ' <span style="font-weight:600;color:var(--g-muted);font-size:12.5px">· ' + esc(g.nome) + '</span>',
    'LÍDER · ' + esc((g.tipoGC || 'GC').toUpperCase()), orgChips(st, ['part', 'mem', 'vis', 'lv']) +
    '<div style="text-align:right;margin-top:6px"><span class="g-badge g-badge--neutral" data-a="abrirGC" data-v="' + esc(g.id) + '" style="cursor:pointer">abrir GC</span></div>',
    function () { return orgDiscipulos(g); });
}
function orgSupervisores(gcs) {
  var grupos = {}, ordem = [];
  gcs.forEach(function (g) {
    var k = g.supervisorId || '_sem';
    if (!grupos[k]) { grupos[k] = { nome: g.supervisorNome || (k === '_sem' ? 'Sem supervisor' : 'Supervisor'), gcs: [] }; ordem.push(k); }
    grupos[k].gcs.push(g);
  });
  ordem.sort(function (a, b) { return a === '_sem' ? 1 : b === '_sem' ? -1 : grupos[a].nome.localeCompare(grupos[b].nome, 'pt-BR'); });
  return ordem.map(function (k) {
    var gr = grupos[k], st = orgSoma(gr.gcs.map(orgStatsGC));
    var fila = PES().filter(function (p) { return !p.gcId && p.status !== 'Inativo' && p.supRespId === k && !ehKids(p); }).length;
    st.fila = fila;
    return orgNo('s_' + k, k === '_sem' ? 'var(--vermelho)' : 'var(--verde)', esc(gr.nome), 'SUPERVISOR',
      orgChips(st, ['gcs', 'part', 'mem', 'lv'].concat(fila ? ['fila'] : [])),
      function () { return gr.gcs.sort(function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); }).map(orgGC).join(''); });
  }).join('');
}
function blocoOrganograma() {
  var gcs = GCSativos(), h = '<div class="sec">Organograma</div>';
  if (cfg.modo === 'gc') {                           // líder: o próprio GC
    var g = gcPor(gcA()); if (!g) return '';
    orgAbertos['g_' + g.id] = orgAbertos['g_' + g.id] === undefined ? 1 : orgAbertos['g_' + g.id];
    return h + orgGC(g) + '<div style="height:6px"></div>';
  }
  if (!ehDecisor()) return h + orgSupervisores(gcs) + '<div style="height:6px"></div>';   // supervisor: os próprios GCs
  // pastor / master: igreja inteira
  var todas = PES().filter(function (p) { return p.status === 'Ativo' || p.status === 'Em visita'; });
  var stGC = orgSoma(gcs.map(orgStatsGC));
  var igreja = { part: todas.length, mem: todas.filter(function (p) { return p.status === 'Ativo'; }).length,
                 vis: todas.filter(function (p) { return p.status === 'Em visita'; }).length, gcs: gcs.length, lv: stGC.lv,
                 fila: PES().filter(function (p) { return !p.gcId && p.status !== 'Inativo' && !ehKids(p); }).length };
  var pastores = (db.equipe || []).filter(function (u) { return u.papel === 'pastor'; }).map(function (u) { return u.nome; });
  if (!pastores.length && igr.config && igr.config.pastorPresidente) pastores = [igr.config.pastorPresidente];
  var corpoPastor = '<div style="font-size:11px;color:var(--g-muted);font-weight:700;margin-top:8px">IGREJA</div>' +
      orgChips({ mem: igreja.mem, vis: igreja.vis, fila: igreja.fila }, ['mem', 'vis', 'fila']) +
      '<div style="font-size:11px;color:var(--g-muted);font-weight:700;margin-top:8px">GCs</div>' + orgChips(stGC, ['gcs', 'part', 'mem', 'lv']) +
      '<div style="font-size:11px;color:var(--g-muted);font-weight:700;margin-top:8px">CONSOLIDADO (IGREJA + GCs)</div>' + orgChips(igreja, ['part', 'mem', 'gcs', 'lv']);
  return h + orgNo('igreja', 'var(--dourado)', esc(igrNome()), 'IGREJA', orgChips(igreja, ['part', 'gcs', 'lv', 'mem']),
    function () {
      return orgNo('pastor', 'var(--g-ink)', esc(pastores.join(', ') || 'Pastor'), 'PASTOR', corpoPastor, function () { return orgSupervisores(gcs); });
    }) + '<div style="height:6px"></div>';
}

/* ═══════════════════ v25: MENSAGENS DOS CULTOS/EVENTOS (WhatsApp) ═══════════════════ */
var msgImgNova = null, msgImgCache = {}, msgLista = null;
var MSG_PUBLICOS = [['membros', 'Membros ativos'], ['todos', 'Membros e visitantes'], ['visitantes', 'Só visitantes'], ['gc', 'Um GC específico']];
/* EVENTO-MSG-1 (ATEND_WA_4): na v39 a mensagem do culto/evento fica em app.church_event_messages e a imagem no Storage
   (2gather-media/<igreja>/eventos/<id>/). O envio programado vira um Comunicado do módulo Mensagens, com as mesmas travas
   da fila (janela de horário, limites, SAIR e chave geral); "Enviar agora" usa o número da igreja conectado no Atendimento.
   Lista de transmissão e envio um a um continuam pelo WhatsApp do aparelho, como na v38. */
var EVMSG = { mapa: {}, canal: {}, em: 0, carregando: false, falta: false }, msgModo = '';
var PUB_V39 = { membros: 'members', todos: 'all', visitantes: 'visitors', gc: 'gc' };
function evMsgV39() { return cfg.token === 'supabase-v39' && !!(cfg.usuario && cfg.usuario.igrejaId); }
function evMsgOrigem(e) { return e && e._source === 'worship_services' ? 'worship_service' : 'church_event'; }
function evMsgDe(e) { return e && e.id ? EVMSG.mapa[evMsgOrigem(e) + '|' + e.id] || null : null; }
function evMsgErro(m) {
  var c = (String(m || '').match(/^([A-Z_]+)/) || [])[1];
  return ({ PERMISSION_DENIED: 'Você não tem permissão para cultos e eventos.', IMAGE_INVALID: 'Imagem inválida: escolha de novo.',
    IMAGE_NOT_FOUND: 'A imagem não subiu: escolha de novo.', WHEN_INVALID: 'A data/hora do envio já passou.',
    REQUIRED_FIELD: 'Escreva o texto ou escolha uma imagem para a mensagem.', TEXT_INVALID: 'Texto longo demais (até 1000 caracteres).',
    NO_CHANNEL: 'Nenhum número de WhatsApp conectado (módulo Atendimento › Conexão).', AUDIENCE_INVALID: 'Escolha um GC ativo.',
    NOT_FOUND: 'Salve o culto/evento e a mensagem antes.', MODE_INVALID: 'Modo de envio inválido.' })[c] || m || 'Não foi possível concluir.';
}
function evMsgRpc(nome, args) {
  return v39Cliente().then(function (c) {
    var b = c.schema('app');
    return (b.__rpcOriginal || b.rpc).call(b, nome, args || {});
  }).then(function (r) {
    if (r && r.error) {
      var m = String(r.error.message || ''), cod = String(r.error.code || '');
      if (cod === 'PGRST202' || /Could not find the function|does not exist/.test(m)) EVMSG.falta = true;
      throw new Error(EVMSG.falta ? 'A mensagem do evento precisa da atualização ATEND_WA_4 no servidor.' : evMsgErro(m));
    }
    return r ? r.data : null;
  });
}
function evMsgCanal(r) { if (r) EVMSG.canal = { numeroConectado: !!r.numeroConectado, pausada: !!r.pausada, filaLigada: !!r.filaLigada }; }
/** Lê do banco as mensagens dos cultos/eventos (no máximo a cada minuto) e redesenha se algo mudou. */
function evMsgCarregar(forcar) {
  if (!evMsgV39() || EVMSG.carregando || EVMSG.falta || !pode('eventos')) return Promise.resolve();
  if (!forcar && Date.now() - EVMSG.em < 60000) return Promise.resolve();
  EVMSG.carregando = true; EVMSG.em = Date.now();
  return evMsgRpc('event_messages_list', { p_church_id: cfg.usuario.igrejaId }).then(function (r) {
    var n = {}; ((r && r.itens) || []).forEach(function (m) { n[m.origem + '|' + m.id] = m; });
    var mudou = JSON.stringify(n) !== JSON.stringify(EVMSG.mapa);
    EVMSG.mapa = n; evMsgCanal(r);
    if (mudou && !$('modal').classList.contains('on')) render();
  }).catch(function (e) { console.warn('[2Gather][evento-msg]', e.message); }).then(function () { EVMSG.carregando = false; });
}
/** Copia a mensagem guardada para os campos que a tela já usa (msgTexto, temImg, msgStatus...). */
function evMsgAplicar() {
  if (!evMsgV39()) return;
  if (Date.now() - EVMSG.em >= 60000 && !EVMSG.falta && pode('eventos')) setTimeout(function () { evMsgCarregar(); }, 0);
  (db.eventos || []).forEach(function (e) {
    var m = evMsgDe(e); if (!m) return;
    var pg = m.programado, man = m.manual, pub = 'membros';
    for (var k in PUB_V39) if (PUB_V39[k] === m.publico) pub = k;
    e.msgTexto = m.texto || ''; e.temImg = !!m.imagem; e.msgImgPath = m.imagem || ''; e.msgPublico = pub; e.msgGcId = m.publico === 'gc' ? (m.publicoRef || '') : '';
    e.msgStatus = ''; e.msgAgendada = ''; e.msgEnviados = 0; e.msgFalhas = 0; e.msgEnviadoEm = ''; e.msgErro = '';
    var ativo = pg && (pg.status === 'scheduled' || pg.status === 'sending');
    if (pg) {
      e.msgAgendada = pg.quando || ''; e.msgEnviados = +pg.enviadas || 0; e.msgFalhas = +pg.falhas || 0;
      e.msgStatus = { scheduled: 'agendada', sending: 'enviando', sent: 'enviada', cancelled: 'cancelada' }[pg.status] || '';
      if (pg.status === 'sent') e.msgEnviadoEm = pg.fim || pg.quando;
    }
    if (man && !ativo && (!pg || pg.status === 'cancelled' || new Date(man.em) > new Date(pg.fim || pg.quando || 0))) {
      e.msgStatus = 'enviada'; e.msgEnviadoEm = man.em; e.msgEnviados = +man.quantidade || 0; e.msgFalhas = 0; e.msgErro = 'envio assistido';
    }
  });
}
function evMsgSubirImg(ig, id, dataUrl) {
  var caminho = ig + '/eventos/' + id + '/msg-' + Date.now() + '.jpg';
  return v39Cliente().then(function (c) {
    return c.storage.from('2gather-media').upload(caminho, v39DataUrlBlob(dataUrl), { contentType: 'image/jpeg', upsert: false });
  }).then(function (u) { if (u && u.error) throw new Error('A imagem não subiu: ' + (u.error.message || 'erro')); return caminho; });
}
/** Grava a mensagem depois que o culto/evento foi salvo (precisa do id). Devolve o aviso para o toast, ou null. */
function evMsgSalvar(salvo, md, imgNova) {
  if (!evMsgV39() || !salvo || !salvo.id) return Promise.resolve(null);
  var origem = evMsgOrigem(salvo), id = salvo.id, ig = cfg.usuario.igrejaId, tinha = evMsgDe(salvo);
  var temImgNova = !!(imgNova && imgNova !== '__remover__');
  if (!tinha && !md.texto && !temImgNova && !md.prog) return Promise.resolve(null);
  if (EVMSG.falta) return Promise.resolve('Evento salvo. A mensagem precisa da atualização ATEND_WA_4 no servidor.');
  var subir = temImgNova ? evMsgSubirImg(ig, id, imgNova) : Promise.resolve(imgNova === '__remover__' ? '' : null);
  return subir.then(function (caminho) {
    var p = { origem: origem, id: id, texto: md.texto || '', publico: PUB_V39[md.publico] || 'members',
              publicoRef: md.publico === 'gc' ? (md.gc || '') : '', programar: !!md.prog, quando: md.prog ? md.quando : '' };
    if (caminho !== null) p.imagem = caminho;
    return evMsgRpc('event_message_save', { p_church_id: ig, p: p });
  }).then(function (r) {
    if (r && r.mensagem) EVMSG.mapa[origem + '|' + id] = r.mensagem;
    evMsgCanal(r);
    if (temImgNova) msgImgCache[id] = imgNova; else if (imgNova === '__remover__') delete msgImgCache[id];
    var a = r && r.acao;
    if (a === 'programado' || a === 'reprogramado')
      return r.numeroConectado ? 'Salvo ✓ Mensagem programada: sai pelo número da igreja no horário, nas regras do módulo Mensagens.'
                               : 'Salvo ✓ Mensagem programada. Nenhum número de WhatsApp conectado: no horário, use o botão “Mensagem WhatsApp”.';
    if (a === 'enviando') return 'Salvo ✓ O envio desta mensagem já começou: as mudanças não valem para ele.';
    if (a === 'cancelado') return 'Salvo ✓ Envio programado da mensagem cancelado.';
    return null;
  }).catch(function (e) { return 'Evento salvo, mas a mensagem não: ' + e.message; });
}
function isoLocalInput(iso) {
  if (!iso) return '';
  var d = new Date(iso); if (isNaN(d)) return '';
  return isoData(d) + 'T' + pad(d.getHours()) + ':' + pad(d.getMinutes());
}
function evFormMensagem(e, semTitulo) {   // CAL-1A2: semTitulo quando vem dentro da seção do formulário
  var prog = e.msgStatus === 'agendada' || e.msgStatus === 'enviando';
  var sugest = e.data ? e.data + 'T' + (e.inicio ? (function () { var m = minStr(e.inicio) - 180; return hhmm(Math.max(m, 480)); })() : '09:00') : '';
  var img = msgImgNova && msgImgNova !== '__remover__' ? msgImgNova : (e.id && e.temImg ? (msgImgCache[e.id] || '') : '');
  if (e.id && e.temImg && !msgImgCache[e.id] && msgImgNova === null) carregarImgMsg(e.id);
  return (semTitulo ? '' : '<h2 class="g-section-title" style="margin-left:0">Mensagem para os membros (WhatsApp)</h2>') +
    '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin-bottom:4px">Imagem (arte do culto) e texto do convite. Vão só para quem <b>autorizou o uso dos dados</b> e tem telefone.</div>' +
    '<label>Imagem</label><div class="fotoprev" data-a="evEscolherImg" id="ev-msgimgprev" style="height:170px;background-size:contain;background-color:var(--g-cloud);' +
      (img ? "background-image:url('" + img + "');border:none;color:transparent" : '') + '">' + (e.temImg && !img && msgImgNova === null ? 'Carregando imagem...' : 'Toque para escolher a imagem') + '</div>' +
    '<div id="ev-msgimgrem" style="text-align:right;margin-top:6px" class="' + (img || (e.temImg && msgImgNova === null) ? '' : 'hide') + '"><span class="g-badge g-badge--neutral" data-a="evRemImg" style="cursor:pointer">remover imagem</span></div>' +
    '<label>Texto da mensagem</label><textarea id="ev-msgtxt" rows="5" maxlength="1000" placeholder="Ex.: Neste domingo, 19h, Culto da Família! Traga sua família e amigos. 🙏">' + esc(e.msgTexto) + '</textarea>' +
    '<div class="g2"><div><label>Para quem</label><select id="ev-msgpub">' + opts(MSG_PUBLICOS, e.msgPublico || 'membros') + '</select></div>' +
    '<div id="ev-msggcwrap" class="' + (e.msgPublico === 'gc' ? '' : 'hide') + '"><label>GC</label><select id="ev-msggc">' + opts(GCS().map(function (g) { return [g.id, g.nome]; }), e.msgGcId) + '</select></div></div>' +
    '<label>Envio programado</label><select id="ev-msgprog">' + opts([['nao', 'Não programar (enviar manualmente)'], ['sim', 'Programar envio automático']], prog ? 'sim' : 'nao') + '</select>' +
    '<div id="ev-msgquandowrap" class="' + (prog ? '' : 'hide') + '"><label>Data e hora do envio</label><input id="ev-msgquando" type="datetime-local" value="' + esc(isoLocalInput(e.msgAgendada) || sugest) + '">' +
    (evMsgV39() ? evAvisoEnvio() :
    '<div style="font-size:11px;color:' + (db.waApi ? 'var(--g-success)' : 'var(--g-warning-ink)') + ';margin-top:4px;line-height:1.45">' +
    (db.waApi ? 'API oficial do WhatsApp configurada: o envio sai sozinho no horário (verificado a cada 10 minutos).'
              : 'A API oficial do WhatsApp ainda não está configurada: no horário, use o botão “Mensagem WhatsApp” do evento para enviar (lista de transmissão ou um a um).') + '</div>') + '</div>' +
    (e.msgStatus ? '<div style="font-size:11.5px;color:var(--g-muted);margin-top:8px">' + textoStatusMsg(e) + '</div>' : '');
}
function evAvisoEnvio() {
  var c = EVMSG.canal || {}, ok = c.numeroConectado && !c.pausada;
  var t = EVMSG.falta ? 'A mensagem do evento precisa da atualização ATEND_WA_4 no servidor.'
    : !c.numeroConectado ? 'Nenhum número de WhatsApp conectado (módulo Atendimento › Conexão): no horário, use o botão “Mensagem WhatsApp” do evento (lista de transmissão ou um a um).'
    : c.pausada ? 'Os envios automáticos estão pausados no módulo Mensagens: a mensagem fica esperando até religar.'
    : 'Número de WhatsApp da igreja conectado: o envio sai sozinho no horário, em lotes, dentro da janela e dos limites do módulo Mensagens.';
  return '<div style="font-size:11px;color:' + (ok ? 'var(--g-success)' : 'var(--g-warning-ink)') + ';margin-top:4px;line-height:1.45">' + t + '</div>';
}
function textoStatusMsg(e) {
  var st = e.msgStatus;
  if (st === 'agendada') return '⏰ Envio programado para ' + dataHoraLocal(e.msgAgendada) + ' · ' + nomePublico(e);
  if (st === 'enviando') return '📤 Enviando: ' + (e.msgEnviados || 0) + ' enviada(s)' + (+e.msgFalhas ? ', ' + e.msgFalhas + ' falha(s)' : '');
  if (st === 'enviada') return '✅ Enviada em ' + dataHoraLocal(e.msgEnviadoEm) + ' · ' + (e.msgEnviados || 0) + ' pessoa(s)' + (+e.msgFalhas ? ' · ' + e.msgFalhas + ' falha(s)' : '') + (e.msgErro === 'envio assistido' ? ' (envio assistido)' : '');
  if (st === 'falhou') return '⚠️ Envio falhou: ' + esc(e.msgErro || 'erro na API');
  if (st === 'cancelada') return 'Envio programado cancelado.';
  return '';
}
function nomePublico(e) {
  var p = MSG_PUBLICOS.filter(function (x) { return x[0] === (e.msgPublico || 'membros'); })[0];
  return (p ? p[1] : 'Membros') + (e.msgPublico === 'gc' && e.msgGcId ? ' — ' + gcNome(e.msgGcId) : '');
}
function linhaMensagem(e) {
  if (!e.msgTexto && !e.temImg) return '';
  return '<br><b>Mensagem:</b> ' + (e.temImg ? '🖼️ ' : '') + (textoStatusMsg(e) || 'pronta, ainda não enviada');
}
function carregarImgMsg(id) {
  var ev = eventoPor(id);
  if (evMsgV39()) {
    if (!ev || !ev.msgImgPath) return;
    v39Cliente().then(function (c) { return c.storage.from('2gather-media').download(ev.msgImgPath); }).then(function (r) {
      if (!r || r.error || !r.data) throw new Error('sem imagem');
      return new Promise(function (ok) { var fr = new FileReader(); fr.onload = function () { ok(fr.result); }; fr.readAsDataURL(r.data); });
    }).then(function (url) {
      msgImgCache[id] = url;
      if (msgImgNova === null && $('ev-msgimgprev')) pintarImgMsg(url);
      if ($('msg-prev')) $('msg-prev').style.backgroundImage = "url('" + url + "')";
    }).catch(function () { if (msgImgNova === null && $('ev-msgimgprev')) pintarImgMsg(''); });
    return;
  }
  chamar('midiaEvento', { id: id }).then(function (r) {
    msgImgCache[id] = r.img;
    if (msgImgNova === null && $('ev-msgimgprev')) pintarImgMsg(r.img);
    if ($('msg-prev')) $('msg-prev').style.backgroundImage = "url('" + r.img + "')";
  }).catch(function () {});
}
function pintarImgMsg(url) {
  var p = $('ev-msgimgprev'); if (!p) return;
  p.style.backgroundImage = url ? "url('" + url + "')" : ''; p.style.border = url ? 'none' : ''; p.style.color = url ? 'transparent' : '';
  p.textContent = url ? '' : 'Toque para escolher a imagem';
  var r = $('ev-msgimgrem'); if (r) r.classList.toggle('hide', !url);
}
/** Reduz a imagem no aparelho (até 1280 px, JPEG) antes de enviar. */
function processarImgMsg(file) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var max = 1280, q = 0.82, url = '';
      for (var t = 0; t < 6; t++) {
        var k = Math.min(1, max / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
        var cx = cv.getContext('2d'); cx.fillStyle = '#fff'; cx.fillRect(0, 0, cv.width, cv.height); cx.drawImage(img, 0, 0, cv.width, cv.height);
        url = cv.toDataURL('image/jpeg', q);
        if (url.length < 900000) break;
        max = Math.round(max * 0.85); q = Math.max(0.6, q - 0.06);
      }
      msgImgNova = url; pintarImgMsg(url);
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}
function textoPessoal(e, nome) { return 'Olá, ' + (nome || '') + '! 👋\n\n' + (e.msgTexto || ''); }
/* ── tela de envio ── */
function evMensagem(id) {
  var e = eventoPor(id); if (!e) return;
  msgLista = null;
  abrirModal('<h2 class="g-h2">Mensagem WhatsApp</h2><div class="g-sm g-muted">' + esc(e.titulo) + ' · ' + brCompleto(e.data) + '</div>' +
    (e.temImg ? '<div id="msg-prev" class="fotoprev" style="height:200px;background-size:contain;background-color:var(--g-cloud);border:none;margin-top:10px;' +
      (msgImgCache[id] ? "background-image:url('" + msgImgCache[id] + "')" : '') + '"></div>' : '') +
    (e.msgTexto ? '<div style="white-space:pre-line;background:var(--cc);border-radius:12px;padding:10px 12px;font-size:13px;margin-top:10px">' + esc(e.msgTexto) + '</div>' : '') +
    '<div id="msg-info" style="font-size:12.5px;color:var(--g-muted);margin:10px 2px">Calculando destinatários...</div>' +
    (e.msgStatus ? '<div style="font-size:12px;color:var(--g-muted);margin-bottom:8px">' + textoStatusMsg(e) + '</div>' : '') +
    etqAuto('evento_lembrete') + '<div id="msg-botoes"></div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  if (e.temImg && !msgImgCache[id]) carregarImgMsg(id);
  var dest = evMsgV39()
    ? evMsgRpc('event_message_recipients', { p_church_id: cfg.usuario.igrejaId, p_origem: evMsgOrigem(e), p_id: id }).then(function (r) {
        evMsgCanal(r);
        return { itens: ((r && r.itens) || []).map(function (p) { return { id: p.id, nome: p.nome || '', apelido: p.apelido || '', fone: p.fone }; }),
                 api: !!(r && r.numeroConectado), pausada: !!(r && r.pausada), v39: true };
      })
    : chamar('msgDestinatarios', { id: id });
  dest.then(function (r) {
    msgLista = r.itens || [];
    $('msg-info').innerHTML = '<b>' + msgLista.length + '</b> pessoa(s) com autorização e telefone · ' + esc(nomePublico(e));
    $('msg-botoes').innerHTML =
      (r.api && r.v39 ? '<button class="g-btn g-btn--primary" data-a="msgApi" data-v="' + esc(id) + '">Enviar agora pelo número da igreja (' + msgLista.length + ')</button>' +
        '<div style="font-size:11px;color:var(--g-muted);margin:5px 2px 10px;line-height:1.45">Sai em lotes, dentro da janela de horário e dos limites do módulo Mensagens.' +
        (r.pausada ? ' <b>Os envios automáticos estão pausados</b>: a mensagem espera até religar.' : '') + '</div>'
      : r.api ? '<button class="g-btn g-btn--primary" data-a="msgApi" data-v="' + esc(id) + '">Enviar agora pela API oficial (' + msgLista.length + ')</button><div class="gap"></div>' : '') +
      '<button class="g-btn g-btn--secondary" data-a="msgCompartilhar" data-v="' + esc(id) + '">Compartilhar imagem + texto (lista de transmissão)</button>' +
      '<div style="font-size:11px;color:var(--g-muted);margin:5px 2px 10px;line-height:1.45">Abre o WhatsApp com a arte e o texto prontos. Escolha a sua <b>lista de transmissão</b> (ou o grupo da igreja) e envie de uma vez.</div>' +
      '<button class="g-btn g-btn--outline" data-a="msgIndividual" data-v="' + esc(id) + '">Enviar um a um (texto personalizado)</button>';
  }).catch(function (er) { $('msg-info').textContent = er.message; });
}
function msgApi(id) {
  var e = eventoPor(id); if (!e) return;
  if (evMsgV39()) {
    if (!confirm('Enviar agora para ' + (msgLista ? msgLista.length : '') + ' pessoa(s) pelo número de WhatsApp da igreja?\nSai em lotes, respeitando a janela de horário e os limites do módulo Mensagens.')) return;
    carregando(true, 'Colocando na fila...');
    evMsgRpc('event_message_send_now', { p_church_id: cfg.usuario.igrejaId, p_origem: evMsgOrigem(e), p_id: id }).then(function (r) {
      if (r && r.mensagem) EVMSG.mapa[evMsgOrigem(e) + '|' + id] = r.mensagem;
      evMsgCanal(r); fechar(); render();
      toast(r && r.acao === 'enviando' ? 'Esta mensagem já está sendo enviada.' : 'Na fila ✓ A mensagem sai em lotes pelo número da igreja. Acompanhe no evento ou em Mensagens › Comunicados.', 7000);
    }).catch(function (er) { toast(er.message, 6000); }).then(function () { carregando(false); });
    return;
  }
  if (!confirm('Enviar agora para ' + (msgLista ? msgLista.length : '') + ' pessoa(s) pela API oficial do WhatsApp?\nCada mensagem é cobrada pela Meta conforme a categoria do modelo.')) return;
  carregando(true, 'Enviando...');
  chamar('msgEnviarAgora', { id: id }).then(function (r) {
    fechar(); sincronizar(false);
    toast(r.fim ? 'Enviado ✓ ' + r.enviados + ' mensagem(ns)' + (r.falhas ? ', ' + r.falhas + ' falha(s): ' + r.erro : '')
                : r.enviados + ' enviada(s) até agora — o restante continua automaticamente nos próximos minutos.', 7000);
  }).catch(function (er) { toast(er.message, 6000); }).then(function () { carregando(false); });
}
function msgCompartilhar(id) {
  var e = eventoPor(id); if (!e) return;
  msgModo = 'lista';
  var txt = e.msgTexto || e.titulo, img = msgImgCache[id];
  var copiar = function () { try { navigator.clipboard.writeText(txt); } catch (x) {} };
  if (img && navigator.canShare) {
    fetch(img).then(function (r) { return r.blob(); }).then(function (b) {
      var f = new File([b], 'convite.jpg', { type: b.type || 'image/jpeg' });
      if (navigator.canShare({ files: [f] })) {
        copiar();
        return navigator.share({ files: [f], text: txt }).then(function () { msgPerguntarFeito(id); });
      }
      throw new Error('sem suporte');
    }).catch(function (er) { if (er && er.name === 'AbortError') return; msgBaixar(e, img, txt); });
    return;
  }
  if (!img) { window.open('https://wa.me/?text=' + encodeURIComponent(txt), '_blank'); msgPerguntarFeito(id); return; }
  msgBaixar(e, img, txt);
}
function msgBaixar(e, img, txt) {
  var a = document.createElement('a'); a.href = img; a.download = (e.titulo || 'convite').replace(/\s+/g, '_') + '.jpg';
  document.body.appendChild(a); a.click(); document.body.removeChild(a);
  try { navigator.clipboard.writeText(txt); } catch (x) {}
  toast('Imagem baixada e texto copiado. No WhatsApp, abra a lista de transmissão, anexe a imagem e cole o texto.', 7000);
}
function msgPerguntarFeito(id) {
  setTimeout(function () {
    if (confirm('Conseguiu enviar a mensagem? Marcar como enviada?')) msgFeito(id);
  }, 1200);
}
function msgIndividual(id) {
  var e = eventoPor(id); if (!e || !msgLista) return;
  msgModo = 'um_a_um';
  abrirModal('<h2 class="g-h2">Enviar um a um</h2><div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">Toque em <b>Enviar</b>: o WhatsApp abre com o texto personalizado. ' +
    (e.temImg ? 'A imagem não vai pelo link — para mandar a arte, use “Compartilhar”.' : '') + '</div>' +
    '<div class="g-card" style="box-shadow:none;border:1px solid var(--g-line);max-height:52vh;overflow-y:auto">' + (msgLista.length ? msgLista.map(function (p) {
      return '<div class="row">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + esc(p.fone) + '</div></div>' +
        '<a class="wa" target="_blank" rel="noopener" href="https://wa.me/' + p.fone + '?text=' + encodeURIComponent(textoPessoal(e, p.apelido || pri(p.nome))) + '" data-a="waFeito">Enviar</a></div>';
    }).join('') : '<div class="g-empty">Ninguém com autorização e telefone neste público.</div>') + '</div>' +
    '<div class="gap"></div><button class="g-btn g-btn--primary" data-a="msgFeito" data-v="' + esc(id) + '">Concluir e marcar como enviada</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function msgFeito(id) {
  var e = eventoPor(id);
  if (evMsgV39() && e) {
    carregando(true, 'Registrando...');
    evMsgRpc('event_message_mark_manual', { p_church_id: cfg.usuario.igrejaId, p_origem: evMsgOrigem(e), p_id: id, p_modo: msgModo || 'lista', p_qtd: msgLista ? msgLista.length : 0 })
      .then(function (r) { if (r && r.mensagem) EVMSG.mapa[evMsgOrigem(e) + '|' + id] = r.mensagem; fechar(); render(); toast('Mensagem marcada como enviada ✓'); })
      .catch(function (er) { toast(er.message, 4500); }).then(function () { carregando(false); });
    return;
  }
  carregando(true, 'Registrando...');
  chamar('msgMarcarEnvio', { id: id, qtd: msgLista ? msgLista.length : 0 }).then(function () { fechar(); sincronizar(false); toast('Mensagem marcada como enviada ✓'); })
    .catch(function (er) { toast(er.message, 4500); }).then(function () { carregando(false); });
}

/* ═══════════════════ v28: ENCONTROS DO GC (chamada vinculada ao encontro), ESCALA, RECUPERAR ACESSO ═══════════════════ */
var FUNCOES_GC = [['louvor', 'Louvor'], ['dizimos', 'Dízimos/Ofertas'], ['dinamica', 'Dinâmicas'], ['recados', 'Recados'], ['pregador', 'Pregador'], ['oracao', 'Oração Final']];
function nomeFuncao(f) { for (var i = 0; i < FUNCOES_GC.length; i++) if (FUNCOES_GC[i][0] === f) return FUNCOES_GC[i][1]; return f; }
function agoraMin() { var d = new Date(); return d.getHours() * 60 + d.getMinutes(); }
/** Janela da chamada do GC: no dia do encontro, 1h antes do horário até 2h depois (sem horário: o dia todo). GC-FALTAS-1: 2h depois o banco finaliza o encontro sozinho (antes 4h). */
function encAbertoGC(e) {
  if (!e || e.deleted || e.data !== hoje()) return false;
  var ini = minStr(e.horario); if (ini === null) return true;
  var m = agoraMin(); return m >= ini - 60 && m <= ini + 120;
}
function textoJanelaGC(e) {
  var ini = minStr(e && e.horario);
  return ini === null ? 'durante todo o dia do encontro' : 'das ' + hhmm(ini - 60) + ' às ' + hhmm(ini + 120) + ' do dia ' + br(e.data);
}
/** Quem cuida do encontro (líder) lança em qualquer data até hoje; os demais só dentro da janela do encontro. */
function podeChamada(e) {
  if (!e || e.deleted) return false;
  var g = e.gcId || gcA();
  if (!podeGC(g, 'chamada')) return false;              // GC_PERM_1: "Fazer a chamada" (padrão do GC ou liberação do líder)
  if (podeGC(g, 'abrir')) return e.data <= hoje();      // quem abre encontro lança em qualquer data até hoje
  return encAbertoGC(e);
}
/* ── GC_PERM_1: permissões do GC por vínculo (o banco decide em app.v39_gc_my_access; aqui só mostra/esconde) ──
   ver · encontros · chamada · editarEnc · abrir · situacao · valores · dadosGC.
   Enquanto o banco não respondeu (ou sem Supabase), usa a regra anterior do app. */
var GC_PERM_COD = { ver: 'gcs.view', encontros: 'gcs.meetings.view', chamada: 'gcs.attendance.manage', editarEnc: 'gcs.meetings.update',
  abrir: 'gcs.meetings.create', situacao: 'gcs.manage_memberships', valores: 'gcs.financial.report', dadosGC: 'gcs.update' };
var ACESSO_GC = {}, acessoGCBusca = {};
function carregarAcessoGC(gcId, forcar) {
  if (cfg.token !== 'supabase-v39' || !v39Uuid(gcId)) return;
  var t = Date.now(); if (!forcar && acessoGCBusca[gcId] && t - acessoGCBusca[gcId] < 120000) return;
  acessoGCBusca[gcId] = t;
  v39RpcApp('v39_gc_my_access', { p_growth_group_id: gcId }).then(function (r) {
    var antes = JSON.stringify(ACESSO_GC[gcId] || null);
    ACESSO_GC[gcId] = r && r.permissoes ? r : { papel: null, permissoes: {} };
    if (JSON.stringify(ACESSO_GC[gcId]) !== antes) render();
  }).catch(function (e) {
    if (/PGRST202|does not exist|schema cache/i.test(String((e && (e.message || e.code)) || ''))) return;   // banco sem GC_PERM_1: segue a regra anterior
    console.warn('[2Gather][GC] acesso do GC', e);
  });
}
function papelGC(gcId) { var a = ACESSO_GC[gcId]; return a ? a.papel || null : undefined; }
function podeGC(gcId, k) {
  var a = ACESSO_GC[gcId]; carregarAcessoGC(gcId);
  if (a && a.permissoes) return !!a.permissoes[GC_PERM_COD[k]];
  if (k === 'ver' || k === 'encontros' || k === 'chamada' || k === 'situacao') return pode('gc') || pode('gcEvento');
  if (k === 'dadosGC') return podeEditarGC(gcPor(gcId));
  return pode('gcEvento');                               // abrir · editarEnc · valores
}
/** Editar o encontro (tema, recados, escala): quem abre encontro, ou quem edita o encontro no horário dele. */
function podeEditarEnc(e) {
  if (!e || e.deleted) return false;
  var g = e.gcId || gcA();
  return podeGC(g, 'abrir') || (podeGC(g, 'editarEnc') && !!(v39Uuid(e.meetingId) || v39Uuid(e.id)) && encAbertoGC(e));
}
/* ── TRAVA-1: encerrar encontro do GC / culto e travar a edição 24h depois (v39_registro_travas/encerrar/reabrir).
   O banco é quem trava (gatilhos); aqui só mostra o estado, os botões e deixa a tela em leitura. ── */
var TRAVAS = { gc: {}, evento: {} }, travasBusca = { gc: {}, evento: {} };
function trvAtivo() { return cfg.token === 'supabase-v39' && !!(cfg.usuario && cfg.usuario.igrejaId); }
function carregarTravas(tipo, ids) {
  if (!trvAtivo()) return;
  var agoraT = Date.now(), falta = (ids || []).filter(function (id) { return v39Uuid(id) && !(travasBusca[tipo][id] && agoraT - travasBusca[tipo][id] < 60000); });
  if (!falta.length) return;
  falta.forEach(function (id) { travasBusca[tipo][id] = agoraT; });
  v39RpcApp('v39_registro_travas', { p_church_id: cfg.usuario.igrejaId, p_tipo: tipo, p_ids: falta }).then(function (m) {
    var mudou = false;
    Object.keys(m || {}).forEach(function (id) { TRAVAS[tipo][id] = m[id]; mudou = true; });
    if (mudou) render();
  }).catch(function (e) {
    if (/PGRST202|does not exist|schema cache/i.test(String((e && (e.message || e.code)) || ''))) return;   // banco ainda sem a TRAVA24_1: segue como antes
    console.warn('[2Gather][trava]', e);
  });
}
function travaDe(tipo, id) { return (TRAVAS[tipo] || {})[id] || null; }
function travado(tipo, id) { var t = travaDe(tipo, id); return !!(t && t.travado); }
function dataHoraTrv(s) { var d = new Date(s); return !s || isNaN(d) ? '' : pad(d.getDate()) + '/' + pad(d.getMonth() + 1) + ' às ' + pad(d.getHours()) + ':' + pad(d.getMinutes()); }
function podeEncerrar(tipo) { return tipo === 'gc' ? (pode('gc') || pode('gcEvento') || ehDecisor()) : (pode('eventos') || pode('financeiro') || ehDecisor()); }
function msgErroTrv(e) { var c = String((e && (e.message || e.code)) || ''); return ({ REGISTRO_TRAVADO: 'Encerrado há mais de 24 horas: a edição está travada. Peça ao pastor para reabrir.', REGISTRO_CANCELADO: 'Registro cancelado não pode ser encerrado nem reaberto.', REGISTRO_FUTURO: 'Ainda não aconteceu: só dá para encerrar a partir do dia (culto: depois do início).', PERMISSION_DENIED: 'Você não tem permissão para esta ação.', REASON_REQUIRED: 'Informe o motivo (mínimo de 10 caracteres).' })[c] || (e && e.message) || 'Não foi possível concluir.'; }
/** Linha de estado + botões (Encerrar / Reabrir). Vazio se o banco ainda não respondeu ou o registro está cancelado. */
function blocoTrava(tipo, id, futuro) {   // futuro: ainda não aconteceu (sem botão Encerrar; o banco também recusa com REGISTRO_FUTURO)
  var t = travaDe(tipo, id), nome = tipo === 'gc' ? 'encontro' : (((eventoPor(id) || {}).tipo || 'culto').toLowerCase());
  if (!t || t.status === 'cancelled') return '';
  if (t.travado) return '<div class="trv trv-on">🔒 <b>Encerrado</b> · edição travada desde ' + dataHoraTrv(t.travaEm) + '.' +
    (ehDecisor() ? ' <button class="g-btn g-btn--outline g-btn--sm" data-a="trvReabrir" data-v="' + tipo + '|' + esc(id) + '">Reabrir</button>' : ' Para corrigir, peça ao pastor para reabrir.') + '</div>';
  if (t.status === 'completed') return '<div class="trv">✓ Encerrado em ' + dataHoraTrv(t.encerradoEm) + ' · ajustes até ' + dataHoraTrv(t.travaEm) + '</div>';
  return '<div class="trv">' + (podeEncerrar(tipo) && !futuro ? '<button class="g-btn g-btn--secondary g-btn--sm" data-a="trvEncerrar" data-v="' + tipo + '|' + esc(id) + '">Encerrar ' + esc(nome) + '</button> ' : '') +
    '<span>' + (t.reabertoEm ? 'Reaberto · ' : '') + 'trava automática em ' + dataHoraTrv(t.travaEm) + '</span></div>';
}
/* KIDS-3: Kids no culto — "Kids: N" separado e somado no total exibido (o número digitado não muda); criança visitante conta nos visitantes */
function kidsDoCulto(e) { return e && window.G2_KIDS && typeof G2_KIDS.cultoKids === 'function' ? G2_KIDS.cultoKids(e.id) : null; }
function linhaContagemCulto(e) {
  var k = kidsDoCulto(e), kv = k ? (+k.visitantes || 0) : 0, kn = k ? (+k.kids || 0) : 0, p = parseInt(e.presentes, 10);
  return '<b>Visitantes:</b> ' + ((+e.nVisitantes || 0) + kv) + (kv ? ' <span style="color:var(--g-muted)">(' + kv + ' do Kids)</span>' : '') +
    (e.presentes ? ' · <b>Presentes:</b> ' + esc(e.presentes) : '') + (kn ? ' · <b>Kids:</b> ' + kn + (isNaN(p) ? '' : ' · <b>Total:</b> ' + (p + kn)) : '');
}
function linhasKidsCulto(e, linha) {
  var k = kidsDoCulto(e); if (!k || !(+k.kids)) return '';
  var p = parseInt(e.presentes, 10);
  return linha('Crianças no Kids', k.kids + (k.visitantes ? ' (' + k.visitantes + ' visitante' + (k.visitantes > 1 ? 's' : '') + ')' : '') + (k.faltamRetirar ? ' · <b style="color:var(--g-danger)">' + k.faltamRetirar + ' ainda sem retirada</b>' : '')) +
    (isNaN(p) ? '' : linha('Total com o Kids', '<b>' + (p + (+k.kids)) + '</b>'));
}
function trvEncerrar(v) {
  var p = String(v).split('|'), tipo = p[0], id = p[1];
  // KIDS-3: avisa (não bloqueia) se há criança no Kids sem retirada neste culto
  if (tipo !== 'gc' && window.G2_KIDS && typeof G2_KIDS.pendentesCulto === 'function') {
    carregando(true, 'Conferindo o Kids...');
    G2_KIDS.pendentesCulto(id).then(function (k) { carregando(false); trvEncerrarConfirmar(tipo, id, k); }, function () { carregando(false); trvEncerrarConfirmar(tipo, id, null); });
    return;
  }
  trvEncerrarConfirmar(tipo, id, null);
}
function trvEncerrarConfirmar(tipo, id, k) {
  var aviso = k && +k.faltamRetirar ? '\n\nATENÇÃO: ' + k.faltamRetirar + ' criança(s) ainda no Kids sem retirada' + (k.pendentes && k.pendentes.length ? ':\n- ' + k.pendentes.join('\n- ') : '.') : '';
  // TRAVA24_3: reaberto pelo pastor e encerrado de novo trava na hora (o banco é quem trava)
  var reab = !!(TRAVAS[tipo][id] && TRAVAS[tipo][id].reabertoEm);
  if (!confirm('Encerrar ' + (tipo === 'gc' ? 'o encontro' : 'o culto/evento') + '?\n\n' + (reab ? 'Ele foi reaberto para correção: ao encerrar, a edição trava na hora (só o pastor reabre de novo).' : 'Depois de 24 horas ninguém mais consegue editar (só o pastor reabre).') + aviso)) return;
  carregando(true, 'Encerrando...');
  v39RpcApp('v39_registro_encerrar', { p_church_id: cfg.usuario.igrejaId, p_tipo: tipo, p_id: id }).then(function (r) {
    var jaTrava = !!(r.travaEm && r.encerradoEm && new Date(r.travaEm).getTime() <= new Date(r.encerradoEm).getTime());   // TRAVA24_3: encerrado após reabrir
    TRAVAS[tipo][id] = Object.assign({}, TRAVAS[tipo][id] || {}, { status: r.status, encerradoEm: r.encerradoEm, travaEm: r.travaEm, travado: jaTrava });
    toast(jaTrava ? 'Encerrado ✓ · edição travada.' : 'Encerrado ✓ · ajustes até ' + dataHoraTrv(r.travaEm), 4000); render();
  }).catch(function (e) { toast(msgErroTrv(e), 5000); }).then(function () { carregando(false); });
}
function trvReabrir(v) {
  abrirModal('<h2 class="g-h2">Reabrir para correção</h2><div style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:4px 0 8px">A edição fica liberada por 24 horas; ao encerrar de novo, trava na hora. O motivo fica registrado na auditoria.</div>' +
    '<label>Motivo (mínimo de 10 caracteres)</label><textarea id="trv-mot" rows="3" placeholder="Ex.: faltou lançar a presença de um visitante"></textarea>' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="trvReabrirOk" data-v="' + esc(v) + '">Reabrir</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function trvReabrirOk(v) {
  var p = String(v).split('|'), tipo = p[0], id = p[1], motivo = ($('trv-mot') ? $('trv-mot').value : '').trim();
  if (motivo.length < 10) return toast('Informe o motivo com pelo menos 10 caracteres.', 4000);
  carregando(true, 'Reabrindo...');
  v39RpcApp('v39_registro_reabrir', { p_church_id: cfg.usuario.igrejaId, p_tipo: tipo, p_id: id, p_motivo: motivo }).then(function (r) {
    TRAVAS[tipo][id] = Object.assign({}, TRAVAS[tipo][id] || {}, { status: r.status, encerradoEm: null, travaEm: r.travaEm, travado: false, reabertoEm: new Date().toISOString() });
    fechar(); toast('Reaberto ✓ · edição liberada até ' + dataHoraTrv(r.travaEm), 4500); render();
  }).catch(function (e) { toast(msgErroTrv(e), 5000); }).then(function () { carregando(false); });
}
/* ── equipe do GC (líder + discípulos) para a escala ── */
function equipeDoGC(gcId) {
  var l = (db.equipeGC || []).filter(function (x) { return x.gcId === gcId; });
  if (l.length) return l;
  var g = gcPor(gcId), out = [];
  if (g && g.liderId) out.push({ id: g.liderId, nome: g.liderNome || 'Líder', fone: '', funcao: 'Líder' });
  /* GC-ESCALA-2: na v39 a escala usa todos os participantes do GC com acesso ao app (g.discipulos, de v39_gc_discipulos.membros),
     não só os liberados para visitar o Lar de Vida (lvResp). O banco (v39_gc_escala_salvar) já aceita qualquer conta ativa da igreja. */
  var ds = discipulosDoGC(g);
  if (g && cfg.token === 'supabase-v39') {
    var ids = String(g.discipulos || '').split(',').filter(Boolean), nomes = String(g.discipulosNomes || '').split(', ');
    var mem = ids.map(function (id, i) { return { id: id, nome: nomes[i] || 'Discípulo' }; });
    ds.forEach(function (d) { if (!mem.some(function (m) { return m.id === d.id; })) mem.push(d); });
    ds = mem;
  }
  ds.forEach(function (d) { if (d.id !== (g && g.liderId)) out.push({ id: d.id, nome: d.nome, fone: '', funcao: 'Discípulo' }); });
  return out;
}
function nomeEquipe(gcId, uid) { var x = equipeDoGC(gcId).filter(function (p) { return p.id === uid; })[0]; return x ? x.nome : ''; }
function escalaCampos(e, gcId) {
  var eq = equipeDoGC(gcId), es = (e && e.escala) || {};
  var op = [['', '— ninguém —']].concat(eq.map(function (p) { return [p.id, p.nome + (p.funcao === 'Líder' ? ' (líder)' : '')]; }));
  return '<div class="sec" style="margin-left:0">Escala do encontro</div>' +
    '<div style="font-size:11.5px;color:var(--g-muted);margin:-2px 0 4px;line-height:1.45">Quem for escalado recebe o aviso no painel do app' + (db.waApi ? ' e no WhatsApp' : '') + '.</div>' +
    '<div class="g2">' + FUNCOES_GC.map(function (f) {
      return '<div><label>' + f[1] + '</label><select class="es-sel" data-f="' + f[0] + '">' + opts(op, es[f[0]] || '') + '</select></div>';
    }).join('') + '</div>' +
    (eq.length ? '' : '<div style="font-size:11.5px;color:var(--g-warning-ink);margin-top:6px">Nenhum discípulo vinculado a este GC ainda (cadastre em Editar GC).</div>');
}
function lerEscala() {
  var o = {}, sels = document.querySelectorAll('.es-sel');
  for (var i = 0; i < sels.length; i++) if (sels[i].value) o[sels[i].getAttribute('data-f')] = sels[i].value;
  return o;
}
function novosNaEscala(antes, depois) {
  antes = antes || {}; var out = [];
  FUNCOES_GC.forEach(function (f) { if (depois[f[0]] && depois[f[0]] !== antes[f[0]]) out.push({ funcao: f[0], uid: depois[f[0]] }); });
  return out;
}
function textoEscala(e, funcao, nome) {
  var d = parseData(e.data);
  return 'Olá, ' + pri(nome) + '! Você está na escala de *' + nomeFuncao(funcao) + '* no encontro do ' + gcNome(e.gcId) + ' — ' +
    DIAS[d.getDay()].toLowerCase() + ', ' + br(e.data) + (e.horario ? ' às ' + e.horario : '') + (e.tema ? '. Tema: ' + e.tema : '') + '. Contamos com você! 🙏';
}
/** Envio assistido: abre o WhatsApp de cada escalado com a mensagem pronta (com a API oficial, o servidor envia sozinho). */
function avisarEscalaModal(data, lista) {
  var e = achaEnc(gcA(), data); if (!e) return;
  lista = lista || FUNCOES_GC.filter(function (f) { return e.escala && e.escala[f[0]]; }).map(function (f) { return { funcao: f[0], uid: e.escala[f[0]] }; });
  if (!lista.length) return toast('Ninguém escalado neste encontro.');
  var eq = equipeDoGC(e.gcId);
  abrirModal('<h2 class="g-h2">Avisar a escala</h2><div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin:4px 0 10px">' +
    (db.waApi ? 'A API do WhatsApp está ativa: o aviso já foi enviado automaticamente. Use os botões abaixo só se quiser reforçar.' :
      'O aviso já aparece no painel de cada pessoa. Toque em <b>Enviar</b> para mandar também pelo WhatsApp.') + '</div>' + etqAuto('escala_lembrete') +
    '<div class="g-card" style="box-shadow:none;border:1px solid var(--g-line)">' + lista.map(function (x) {
      var p = eq.filter(function (q) { return q.id === x.uid; })[0] || { nome: 'Pessoa', fone: '' }, f = fone(p.fone);
      var w = f ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent(textoEscala(e, x.funcao, p.nome)) : '';
      return '<div class="row">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + nomeFuncao(x.funcao) + '</div></div>' +
        (w ? '<a class="wa" target="_blank" rel="noopener" href="' + w + '" data-a="waFeito">Enviar</a>' : '<span class="g-badge g-badge--neutral">sem nº</span>') + '</div>';
    }).join('') + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Concluir</button>');
}
/* ── aba Encontros ── */
function statusEnc(e) {
  if (marcados(e)) return ['p-verde', 'chamada feita · ' + presentes(e)];
  if (e.data > hoje()) return ['p-cinza', 'agendado'];
  if (encAbertoGC(e)) return ['p-dour', 'chamada aberta'];
  if (e.data === hoje()) return ['p-amarelo', 'hoje · abre ' + (minStr(e.horario) === null ? 'o dia todo' : hhmm(minStr(e.horario) - 60))];
  return ['p-vermelho', 'sem chamada'];
}
function listaEncontros(id, sel) {
  var hj = hoje(), todos = encOrd(id);
  var prox = todos.filter(function (e) { return e.data >= hj; }).slice(0, 6);
  var pass = todos.filter(function (e) { return e.data < hj; }).slice(-5).reverse();
  var linha = function (e) {
    var d = parseData(e.data), st = statusEnc(e), on = e.data === sel;
    return '<div class="row cl" data-a="encSel" data-v="' + esc(e.data) + '" style="' + (on ? 'background:var(--g-warning-soft);border-radius:10px;padding-left:6px;padding-right:6px' : '') + '">' +
      '<div class="av" style="flex-direction:column;font-size:10.5px;line-height:1.1"><b style="font-size:14px">' + e.data.slice(8, 10) + '</b>' + MESES[d.getMonth()] + '</div>' +
      '<div class="info"><div class="nm">' + DIAS[d.getDay()] + (e.horario ? ' · ' + esc(e.horario) : '') + (e.tema ? ' — ' + esc(e.tema) : '') + '</div>' +
      '<div class="sb">' + (e.anfitriao ? 'Pregador: ' + esc(e.anfitriao) : 'pregador a definir') + '</div></div>' +
      '<span class="pill ' + st[0] + '">' + st[1] + '</span></div>';
  };
  var h = '<h2 class="g-section-title" style="margin-top:0">Encontros</h2><div class="g-card">' +
    (prox.length ? prox.map(linha).join('') : '<div class="g-empty" style="padding:10px">Nenhum encontro de hoje em diante.' + (podeGC(id, 'abrir') ? '' : ' O líder cria os encontros.') + '</div>') +
    (pass.length ? '<div style="font-size:10.5px;color:var(--g-muted);font-weight:800;letter-spacing:.6px;margin:10px 0 2px">ANTERIORES</div>' + pass.map(linha).join('') : '') +
    (podeGC(id, 'abrir') ? '<div class="g2" style="margin-top:10px"><button class="g-btn g-btn--outline" data-a="encAgendar">+ Novo encontro</button>' +
      '<div><input type="date" id="ch-outra" aria-label="Encontro de outra data" max="' + hj + '" title="Encontro de outra data"></div></div>' +
      '<div style="font-size:10.5px;color:var(--g-muted);margin-top:4px">Use a data para abrir ou lançar um encontro passado.</div>' : '') + '</div>';
  return h;
}
function cartaoEncontro(e) {
  var es = e.escala || {}, temEsc = FUNCOES_GC.some(function (f) { return es[f[0]]; });
  return '<div class="g-card" style="border-left:5px solid var(--dourado)">' +
    '<div style="font-size:11px;color:var(--g-muted);font-weight:800;letter-spacing:.6px">' + DIAS[parseData(e.data).getDay()].toUpperCase() + ', ' + brCompleto(e.data) + (e.horario ? ' · ' + esc(e.horario) : '') + '</div>' +
    '<div style="font-size:13px;color:var(--g-ink);margin-top:6px;line-height:1.6"><b>Tema:</b> ' + esc(e.tema || '—') + '<br><b>Pregador:</b> ' + esc(e.anfitriao || '—') + '</div>' +
    (temEsc ? '<div style="display:flex;flex-wrap:wrap;gap:5px;margin-top:8px">' + FUNCOES_GC.filter(function (f) { return es[f[0]]; }).map(function (f) {
      var meu = es[f[0]] === eu().id;
      return '<span style="background:' + (meu ? 'var(--g-warning-soft)' : 'var(--cc)') + ';border-radius:8px;padding:4px 8px;font-size:11.5px"><b>' + f[1] + ':</b> ' + esc(nomeEquipe(e.gcId, es[f[0]]) || '—') + '</span>';
    }).join('') + '</div>' : '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">Escala ainda não definida.</div>') +
    (e.recados ? '<div style="background:var(--cc);border-radius:10px;padding:9px 10px;font-size:12.5px;margin-top:8px;white-space:pre-line"><b>Recados:</b> ' + esc(e.recados) + '</div>' : '') +
    (podeEditarEnc(e) && !travado('gc', e.id) ? '<div style="display:flex;gap:7px;margin-top:10px;flex-wrap:wrap"><button class="g-btn g-btn--primary g-btn--sm" data-a="encEditar" data-v="' + esc(e.data) + '">Editar encontro e escala</button>' +
      (temEsc ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="avisarEscala" data-v="' + esc(e.data) + '">Avisar escala no WhatsApp</button>' : '') + '</div>' : '') + '</div>';
}
function blocoMinhasEscalas() {
  var me = eu().id, hj = hoje(), l = [];
  ENC().forEach(function (e) {
    if (e.data < hj || !e.escala) return;
    FUNCOES_GC.forEach(function (f) { if (e.escala[f[0]] === me) l.push({ e: e, f: f[1] }); });
  });
  if (!l.length) return '';
  l.sort(function (a, b) { return a.e.data < b.e.data ? -1 : 1; });
  return '<div class="g-card" style="border-left:5px solid var(--dourado);background:var(--g-cloud)"><h3 style="margin-bottom:4px">Minhas escalas</h3>' + l.slice(0, 6).map(function (x) {
    return '<div class="row" style="padding:7px 0"><div class="info"><div class="nm">' + esc(x.f) + ' · ' + esc(gcNome(x.e.gcId)) + '</div>' +
      '<div class="sb">' + DIAS[parseData(x.e.data).getDay()] + ', ' + br(x.e.data) + (x.e.horario ? ' às ' + esc(x.e.horario) : '') + (x.e.tema ? ' · ' + esc(x.e.tema) : '') + '</div></div>' +
      (x.e.data === hj ? '<span class="g-badge g-badge--coral">hoje</span>' : '') + '</div>';
  }).join('') + '</div>';
}
/* ── recuperar acesso ── */
function abrirRecuperar() {
  abrirModal('<h2 class="g-h2">Esqueci a senha ou o usuário</h2><div style="font-size:12.5px;color:var(--g-muted);line-height:1.5;margin:4px 0 6px">Informe o <b>e-mail</b> do seu cadastro (ou o seu usuário). ' +
    (V39_SEM_APPS_SCRIPT ? 'Enviamos um <b>link para o e-mail cadastrado</b> criar uma senha nova. O pedido também fica registrado para a liderança.</div>' :
    'Vamos enviar seu usuário e uma <b>senha temporária</b>, válida por 24 horas. Ao entrar, o app pede para você criar uma senha nova.</div>') +
    '<label>E-mail ou usuário</label><input id="rc-chave" autocapitalize="none" autocorrect="off" spellcheck="false" placeholder="nome@email.com">' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="recEnviar">Enviar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Voltar</button>' +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:10px;line-height:1.45">Sem e-mail no cadastro? Peça à liderança para corrigir seus dados ou redefinir sua senha.</div>');
}
/* APPS-SCRIPT-0 / EMAIL-1: a Edge auth 'recuperar' registra o pedido à liderança e manda o link de nova senha
   (por e-mail ou por usuário; resposta sempre igual, sem revelar se o cadastro existe). O link abre a tela
   "Definir nova senha" (app_v39_password_recovery.js). Edge antiga (sem o campo "link"): o próprio app manda o link
   quando foi digitado um e-mail. */
function v39LinkSenhaPorEmail(email) {
  var V = window.G2_V39 || {};
  if (!V39_SEM_APPS_SCRIPT || !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return Promise.resolve(false);
  var pronto = (V.client && V.client.auth) ? Promise.resolve() : Promise.resolve(typeof V.init === 'function' ? V.init() : null);
  return pronto.then(function () {
    if (!V.client || !V.client.auth) return false;
    return V.client.auth.resetPasswordForEmail(email, { redirectTo: new URL('./', location.href).href }).then(function (r) {
      if (r && r.error) console.warn('[2Gather][senha] link por e-mail', r.error.message || r.error);
      return !(r && r.error);
    });
  }).catch(function (e) { console.warn('[2Gather][senha] link por e-mail', e); return false; });
}
function recEnviar() {
  var c = ($('rc-chave').value || '').trim();
  if (c.length < 3) return toast('Informe o e-mail ou o usuário.');
  carregando(true, 'Enviando...');
  chamarBruto({ acao: 'recuperar', chave: c }).then(function (r) {
    if (!r || !r.ok) throw new Error((r && r.erro) || 'Não foi possível enviar agora.');
    if (r.link) return r.msg;
    return v39LinkSenhaPorEmail(c).then(function (link) {
      return link ? 'Se houver cadastro com esse e-mail, enviamos um link para você criar uma senha nova. Confira também a caixa de spam. O link vale por pouco tempo.' : r.msg;
    });
  }).then(function (msg) {
    abrirModal('<h2 class="g-h2">Verifique seu e-mail</h2><div class="ok-box">' + esc(msg) + '</div><div class="gap"></div><button class="g-btn g-btn--primary" data-a="fechar">Entendi</button>');
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}
var senhaObrig = false;
/* SENHA-OBRIG-1: com a senha temporária, o app não segue sem a senha nova. Além das travas no abrirModal/fecharModalSo, este vigia
   reabre a janela se outra tela, módulo ou janela a tirar da frente (ex.: aviso, política, menu). Só sai por "Salvar e continuar" ou "Sair". */
setInterval(function () {
  if (!cfg.token || !cfg.usuario || !cfg.usuario.trocarSenha) return;
  if (senhaObrig && $('ns-n') && $('modal').classList.contains('on')) return;
  if ($('carregando') && $('carregando').classList.contains('on')) return;   // saindo ou salvando: espera
  senhaObrig = false; verificarSenhaTemp();
}, 1500);
function verificarSenhaTemp() {
  if (!cfg.token || !cfg.usuario || !cfg.usuario.trocarSenha || senhaObrig) return;
  senhaObrig = true;
  abrirModal('<h2 class="g-h2">Crie sua nova senha</h2><div class="g-alert g-alert--warning" style="margin-top:6px">Você entrou com uma <b>senha temporária</b>. Para continuar, defina uma senha nova (mínimo 6 caracteres).</div>' +
    '<label>Nova senha</label><input id="ns-n" type="password" autocomplete="new-password"><label>Confirmar nova senha</label><input id="ns-c" type="password" autocomplete="new-password">' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="salvarSenhaNova">Salvar e continuar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="sairSenhaTemp">Sair</button>');
}
function salvarSenhaNova() {
  var n = $('ns-n').value, c = $('ns-c').value, us = eu().usuario;
  if (n.length < 6) return toast('A senha precisa ter pelo menos 6 caracteres.');
  if (n !== c) return toast('As senhas não conferem.');
  carregando(true, 'Salvando...');
  (cfg.token === 'supabase-v39' ? v39TrocarSenha('', n) : chamar('trocarSenha', { atual: '', nova: hashSenha(us, n) })).then(function () {
    senhaObrig = false; cfg.usuario.trocarSenha = false; salvarCfg(); fechar(); toast('Senha criada ✓ Bem-vindo(a)!'); sincronizar(false);
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}

/* ═══════════════════ v31: INÍCIO PERSONALIZADO POR PERFIL ═══════════════════ */
function saudacao() {
  var h = new Date().getHours(), s = h < 12 ? 'Bom dia' : h < 18 ? 'Boa tarde' : 'Boa noite';
  var n = pri(eu().nome || ''), pap = papel() === 'pastor' ? 'Pr. ' : '';
  return s + (n ? ', ' + pap + n : '');
}
function dataLonga(iso) {
  var d = parseData(iso || hoje());
  return DIAS[d.getDay()] + ', ' + d.getDate() + ' de ' + ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'][d.getMonth()];
}
function topoInicio(sub) {
  return '<div class="ini-ola">' + esc(saudacao()) + '</div><div class="ini-sub">' + sub + '</div>';
}
/** Cartão escuro em destaque: o que importa agora. botoes = [[texto, acao, valor, claro?]] */
function heroCard(peq, grande, linha, botoes) {
  return '<div class="hero"><small>' + peq + '</small><div class="big">' + grande + '</div>' + (linha ? '<div class="mt">' + linha + '</div>' : '') +
    (botoes && botoes.length ? '<div class="acts">' + botoes.map(function (b) {
      return '<button class="hbtn' + (b[3] ? ' w' : '') + '" data-a="' + b[1] + '"' + (b[2] != null ? ' data-v="' + esc(b[2]) + '"' : '') + '>' + b[0] + '</button>';
    }).join('') + '</div>' : '') + '</div>';
}
function statCard(rot, val, det, cls) {
  return '<div class="st"><small>' + rot + '</small><b>' + val + '</b>' + (det ? '<div class="d ' + (cls || '') + '">' + det + '</div>' : '') + '</div>';
}
/** Linha de lista com número/ícone colorido. */
function linhaAtencao(n, cor, titulo, sub, chip, chipCls, acao, valor) {
  return '<div class="row' + (acao ? ' cl' : '') + '"' + (acao ? ' data-a="' + acao + '"' + (valor != null ? ' data-v="' + esc(valor) + '"' : '') : '') + '>' +
    '<div class="av" style="background:var(--g-coral-soft);color:var(--g-coral-deep)" data-tom="' + cor + '">' + n + '</div><div class="info"><div class="nm">' + titulo + '</div><div class="sb">' + sub + '</div></div>' +
    (chip ? '<span class="pill ' + chipCls + '">' + chip + '</span>' : '') + '</div>';
}
function proximoCulto() {
  var hj = hoje(), agoraM = new Date().getHours() * 60 + new Date().getMinutes();
  return EVS().filter(function (e) {
    if (e.data < hj) return false;
    if (e.data > hj) return true;
    var f = minStr(e.fim) !== null ? minStr(e.fim) : (minStr(e.inicio) !== null ? minStr(e.inicio) + 120 : 1440);
    return f >= agoraM;
  }).sort(function (a, b) { return (a.data + (a.inicio || '')) < (b.data + (b.inicio || '')) ? -1 : 1; })[0] || null;
}
function quandoTxt(iso, hora) {
  if (!iso) return hora ? esc(hora) : '';
  var d = parseData(iso); if (!d) return hora ? esc(hora) : '';
  var hj = hoje(), am = parseData(hj); am.setDate(am.getDate() + 1);
  return (iso === hj ? 'Hoje' : iso === isoData(am) ? 'Amanhã' : DIAS[d.getDay()] + ' · ' + br(iso)) + (hora ? ' · ' + esc(hora) : '');
}
function proximoEncGC(gcId) { var hj = hoje(); return encOrd(gcId).filter(function (e) { return e.data >= hj; })[0] || null; }
function minhasEscalas() {
  var me = eu().id, hj = hoje(), l = [];
  ENC().forEach(function (e) {
    if (e.data < hj || !e.escala) return;
    FUNCOES_GC.forEach(function (f) { if (e.escala[f[0]] === me) l.push({ e: e, f: f[1] }); });
  });
  return l.sort(function (a, b) { return a.e.data < b.e.data ? -1 : 1; });
}
function gradeEscala(e) {
  var es = (e && e.escala) || {};
  return '<div class="esc">' + FUNCOES_GC.map(function (f) {
    var uid = es[f[0]], nm = uid ? nomeEquipe(e.gcId, uid) : '', meu = uid && uid === eu().id;
    return '<div class="' + (meu ? 'me' : '') + '"><small>' + f[1].toUpperCase() + '</small><b' + (nm ? '' : ' style="color:var(--tx3)"') + '>' +
      (nm ? esc(meu ? pri(nm) + ' (você)' : nm) : 'a definir') + '</b></div>';
  }).join('') + '</div>';
}
function aniversarioEm(p, dias) {
  if (!p.nasc || p.nasc.length < 10) return null;
  var hj = parseData(hoje());
  for (var i = 0; i <= dias; i++) {
    var d = new Date(hj); d.setDate(d.getDate() + i);
    if (pad(d.getMonth() + 1) === p.nasc.slice(5, 7) && pad(d.getDate()) === p.nasc.slice(8, 10)) return i;
  }
  return null;
}
/* ── ANIV-1: lembrete de aniversários no painel de Avisos (hoje e próximos 7 dias) com botão do WhatsApp ──
   Usa só as pessoas que o usuário já recebe do banco (PES, que tira anonimizada/restrita pela LGPD); sem permissão nova.
   Gestor com acesso a Membros vê a igreja; os demais, só os GCs a que têm acesso. Membros = status Ativo. */
var ANIV_DIAS = 7, K_ANIV_ENV = 'g2_aniv_env';
function anivPessoas() {
  if (cfg.modo === 'gc') return PES(gcA());
  if (ehGestor() || pode('consulta')) return PES();
  var ids = GCSativos().map(function (g) { return g.id; });
  return PES().filter(function (p) { return p.gcId && ids.indexOf(p.gcId) >= 0; });
}
function anivLista(pes) {
  return (pes || anivPessoas()).filter(function (p) { return p.status === 'Ativo' && aniversarioEm(p, ANIV_DIAS) !== null; })
    .map(function (p) { return { p: p, d: aniversarioEm(p, ANIV_DIAS) }; })
    .sort(function (a, b) { return a.d - b.d || a.p.nome.localeCompare(b.p.nome, 'pt-BR'); });
}
function anivIdade(p, d) {
  var ano = parseInt(String(p.nasc).slice(0, 4), 10), dt = parseData(hoje()); dt.setDate(dt.getDate() + d);
  var n = dt.getFullYear() - ano;
  return ano > 1900 && n > 0 && n < 120 ? n : null;
}
function anivChave(p, d) { var dt = parseData(hoje()); dt.setDate(dt.getDate() + d); return p.id + ':' + dt.getFullYear(); }
function anivEnviados() { try { return JSON.parse(localStorage.getItem(K_ANIV_ENV) || '{}') || {}; } catch (e) { return {}; } }
function anivMarcar(chave) {
  var m = anivEnviados(), ano = new Date().getFullYear();
  Object.keys(m).forEach(function (k) { if (+k.split(':')[1] < ano - 1) delete m[k]; });
  m[chave] = Date.now();
  try { localStorage.setItem(K_ANIV_ENV, JSON.stringify(m)); } catch (e) {}
}
function anivMsg(p) {
  if (cfg.modo === 'gc' || !(ehGestor() || pode('consulta'))) { if (p.gcId && gcNome(p.gcId)) return msgDe(p, 'aniversario'); }
  return 'Feliz aniversário, ' + nomeChamado(p) + '! Que Deus te abençoe muito neste novo ano de vida. Toda a família ' + igrNome() + ' celebra com você!';
}
function blocoAniversarios() {
  var l = anivLista(); if (!l.length) return '';
  var env = anivEnviados(), hj = l.filter(function (x) { return x.d === 0; }).length;
  return '<h2 class="g-section-title">🎂 Aniversários' + (hj ? ' · ' + hj + ' hoje' : ' da semana') + '</h2>' + etqAuto('aniversario') + '<div class="g-card"' + (hj ? ' style="border-left:5px solid var(--g-success)"' : '') + '>' +
    l.map(function (x) {
      var p = x.p, f = fone(p.fone), ch = anivChave(p, x.d), id = anivIdade(p, x.d);
      var lk = f ? 'https://wa.me/' + (f.length <= 11 ? '55' : '') + f + '?text=' + encodeURIComponent(anivMsg(p)) : '';
      var quando = x.d === 0 ? '<b style="color:var(--g-success-ink)">hoje</b>' : x.d === 1 ? 'amanhã' : 'em ' + x.d + ' dias';
      var sub = quando + ' · ' + br(p.nasc) + (id ? ' · faz ' + id + ' anos' : '') + (cfg.modo !== 'gc' && p.gcId && gcNome(p.gcId) ? ' · ' + esc(gcNome(p.gcId)) : '');
      var bt = !lk ? '<span class="g-badge g-badge--neutral">sem nº</span>'
        : '<a class="wa" href="' + lk + '" target="_blank" rel="noopener" data-a="anivEnviar" data-v="' + esc(ch) + '"' + (env[ch] ? ' style="background:var(--g-success)"' : '') + '>' +
          (env[ch] ? 'Enviado ✓' : x.d === 0 ? 'Parabenizar' : 'WhatsApp') + '</a>';
      return '<div class="row">' + avatarP(p) + '<div class="info" data-a="abrirPessoa" data-v="' + esc(p.id) + '" style="cursor:pointer"><div class="nm">' + esc(p.nome) +
        (p.apelido ? ' <span style="color:var(--g-warning-ink);font-weight:600">“' + esc(p.apelido) + '”</span>' : '') + '</div><div class="sb">' + sub + '</div></div>' + bt + '</div>';
    }).join('') + '<div style="font-size:11.5px;color:var(--g-muted);margin-top:8px">O botão abre o WhatsApp com a mensagem pronta; você confere e envia. “Enviado ✓” fica marcado só neste aparelho.</div></div>';
}

/* ── PASTOR / MASTER / SUPERVISOR ── */
function inicioGestor() {
  var gcs = GCSativos(), ids = gcs.map(function (g) { return g.id; }), cu = proximoCulto(), h = '';
  h += topoInicio(dataLonga() + (cu && cu.data === hoje() ? ' · ' + esc(cu.titulo) + (cu.inicio ? ' às ' + esc(cu.inicio) : '') : ''));
  if (cu) {
    var aberto = eventoAbertoAgora();
    h += heroCard(cu.data === hoje() ? 'HOJE' : 'PRÓXIMO CULTO', esc(cu.titulo), quandoTxt(cu.data, cu.inicio) +
      (cu.liberado ? ' · ' + (aberto && aberto.id === cu.id ? 'cadastro de visitantes aberto' : textoJanela(cu)) : ''),
      [['Ver culto', 'aba', 'cultos', true]].concat(pode('eventos') && (cu.msgTexto || cu.temImg) ? [['Mensagem', 'evMensagem', cu.id]] : []));
  } else if (pode('eventos')) {
    h += heroCard('AGENDA', 'Nenhum culto agendado', 'Crie os cultos da semana para liberar o cadastro de visitantes.', [['Abrir cultos', 'aba', 'cultos', true]]);
  }
  // números
  var P = typeof periodoBI === 'function' ? periodoBI() : null;
  var ativos = PES().filter(function (p) { return p.status === 'Ativo'; }).length;
  var visMes = PES().filter(function (p) { return p.status !== 'Inativo' && p.prim && p.prim.slice(0, 7) === hoje().slice(0, 7) && (p.status === 'Em visita' || p.origem); }).length;
  var emGC = PES().filter(function (p) { return p.gcId && ids.indexOf(p.gcId) >= 0 && (p.status === 'Ativo' || p.status === 'Em visita'); }).length;
  var atrasadas = PES().filter(lvAtrasada).length;
  if (!(pode('relFin') || pode('usuarios'))) h += '<div class="stats">' + statCard('Membros ativos', ativos) + statCard('Visitantes no mês', visMes) +
    statCard('Pessoas em GCs', emGC, gcs.length + ' GC(s) ativos') +
    statCard('Lar de Vida', PES().filter(function (p) { return p.lvStatus === 'acompanhando'; }).length, atrasadas ? atrasadas + ' visita(s) atrasada(s)' : 'casas em acompanhamento', atrasadas ? 'dn' : '') + '</div>';
  h += '<h2 class="g-section-title">Módulos</h2>' + blocoModulos();
  // atenção
  var at = [];
  var fila = pode('lvDirecionar') ? lvFila() : [];
  var doPastor = fila.filter(function (p) { return p.supRespId === '__pastor__'; }).length;
  if (ehDecisor() && doPastor) at.push(linhaAtencao(doPastor, 'var(--vermelho)', 'Visitantes na fila do pastor', 'sem GC compatível ou devolvidos', 'decidir', 'p-vermelho', 'aba', 'lv'));
  var meus = fila.length - (ehDecisor() ? doPastor : 0);
  if (meus > 0) at.push(linhaAtencao(meus, 'var(--pri)', ehDecisor() ? 'Visitantes sem GC' : 'Visitantes encaminhados a você', 'direcionar ao GC', 'direcionar', 'p-dour', 'aba', 'lv'));
  if (atrasadas) at.push(linhaAtencao(atrasadas, 'var(--amarelo)', 'Visitas do Lar de Vida atrasadas', 'mais de 7 dias sem visita', 'atrasado', 'p-amarelo', 'aba', 'lv'));
  if (ehAdmin() && db.pendentes) at.push(linhaAtencao(db.pendentes, 'var(--g-ink)', 'Cadastros aguardando aprovação', 'novos usuários', 'aprovar', 'p-cinza', 'aba', 'usuarios'));
  var alN = alertasNaoLidos(null).length;
  if (alN) at.push(linhaAtencao(alN, 'var(--azul)', 'Avisos não lidos', 'escalas, transferências e visitas', 'ver', 'p-dour', 'nav', 'avisos'));
  var semCh = gcs.filter(function (g) { var u = encOrd(g.id).filter(function (e) { return e.data < hoje() && e.data >= isoData(new Date(Date.now() - 8 * 864e5)); }); return u.length && !u.some(marcados); }).length;
  if (semCh) at.push(linhaAtencao(semCh, 'var(--g-muted)', 'GCs sem chamada na última semana', 'encontro criado sem presença lançada', '', '', 'aba', 'gcs'));
  h += '<h2 class="g-section-title">Precisa da sua atenção</h2>' + (at.length ? '<div class="g-card" style="padding:4px 16px">' + at.join('') + '</div>'
    : '<div class="g-card"><div class="g-empty" style="padding:6px">Tudo em dia por aqui. 🙌</div></div>');
  var esc1 = minhasEscalas();
  if (esc1.length) h += blocoMinhasEscalas();
  h += blocoCursosHoje();
  if (ehAdmin()) h += avisoServidor();
  return h;
}

/* ── LÍDER ── */
function inicioLider(g) {
  var id = g.id, e = achaEnc(id, hoje()) || proximoEncGC(id), h = '', pes = PES(id), encs = encOrd(id);
  h += topoInicio(e ? (e.data === hoje() ? 'Hoje tem encontro' : 'Próximo encontro: ' + quandoTxt(e.data).toLowerCase()) : esc(g.nome));
  if (e) {
    var bts = [];
    if (podeChamada(e)) bts.push(['Fazer chamada', 'encChamada', e.data, true]);
    if (podeEditarEnc(e)) bts.push(['Editar encontro e escala', 'encEditar', e.data, !podeChamada(e)]);
    h += heroCard(quandoTxt(e.data, e.horario).toUpperCase(), esc(e.tema || 'Encontro do ' + g.nome),
      ((e.anfitriao || (e.escala && e.escala.pregador && nomeEquipe(id, e.escala.pregador))) ? 'Pregador: ' + esc(e.anfitriao || nomeEquipe(id, e.escala.pregador)) : 'pregador a definir') + (podeChamada(e) ? ' · chamada aberta' : ''), bts);
    h += '<div class="sec sec-l"><span>Escala do encontro</span>' + (FUNCOES_GC.some(function (f) { return e.escala && e.escala[f[0]]; }) ? '<a data-a="avisarEscala" data-v="' + esc(e.data) + '">Avisar no WhatsApp</a>' : '') + '</div>' +
      '<div class="g-card">' + gradeEscala(e) + '</div>';
  } else {
    h += heroCard('ENCONTROS', 'Nenhum encontro criado', podeGC(id, 'abrir') ? 'Crie o próximo encontro para liberar a chamada e montar a escala.' : 'O líder cria os encontros.', podeGC(id, 'abrir') ? [['Criar encontro', 'encAgendar', null, true]] : []);
  }
  var m = metricas(id);
  h += '<div class="stats">' + statCard('Pessoas ativas', m.ativos, m.novos ? '▲ ' + m.novos + ' no mês' : '', 'up') +
    statCard('Presença média', m.pres === null ? '—' : pct(m.pres), num1(m.media) + ' por encontro') + '</div>';
  // cuidar esta semana
  var c = [];
  pes.filter(function (p) { return statusDe(p, encs).s === 'contatar'; }).slice(0, 4).forEach(function (p) {
    c.push(linhaAtencao(ini(p.nome), 'var(--g-warning-ink)', esc(p.nome), statusDe(p, encs).faltas + ' faltas seguidas', 'contatar', 'p-vermelho', 'abrirPessoa', p.id));
  });
  pes.filter(function (p) { return p.status === 'Em visita'; }).slice(0, 3).forEach(function (p) {
    c.push(linhaAtencao(ini(p.nome), 'var(--pri)', esc(p.nome), (visitasDe(p) ? 'visitante · ' + visitasDe(p) + ' presença(s)' : 'visitante novo'), 'visitante', 'p-amarelo', 'abrirPessoa', p.id));
  });
  pes.filter(function (p) { return p.status === 'Ativo' && aniversarioEm(p, 7) !== null; }).sort(function (a, b) { return aniversarioEm(a, 7) - aniversarioEm(b, 7); }).slice(0, 3).forEach(function (p) {
    var d = aniversarioEm(p, 7);
    c.push(linhaAtencao(ini(p.nome), 'var(--g-success)', esc(p.nome), 'aniversário ' + (d === 0 ? 'hoje 🎂' : d === 1 ? 'amanhã 🎂' : 'em ' + d + ' dias'), 'parabenizar', 'p-verde', 'abrirPessoa', p.id));
  });
  var lib = pes.filter(function (p) { return p.lvStatus === 'pendente'; });
  if (pode('lvLiberar') && lib.length) c.unshift(linhaAtencao(lib.length, 'var(--verde)', 'Lar de Vida para liberar', lib.slice(0, 2).map(function (p) { return esc(nomeChamado(p)); }).join(', ') + (lib.length > 2 ? '…' : ''), 'liberar', 'p-dour', 'aba', 'lar'));
  var atr = pes.filter(lvAtrasada).length;
  if (atr) c.unshift(linhaAtencao(atr, 'var(--amarelo)', 'Visitas atrasadas no Lar de Vida', 'discípulos com prazo vencido', 'ver', 'p-amarelo', 'aba', 'lar'));
  h += '<h2 class="g-section-title">Cuidar esta semana</h2>' + (c.length ? '<div class="g-card" style="padding:4px 16px">' + c.join('') + '</div>'
    : '<div class="g-card"><div class="g-empty" style="padding:6px">Ninguém precisando de atenção especial agora. 🙌</div></div>');
  h += blocoMinhasEscalas() + blocoAlertas([id], false);
  h += '<h2 class="g-section-title">Módulos</h2>' + blocoModulos();
  return h;
}

/* ── DISCÍPULO ── */
function inicioDiscipulo(g) {
  var id = g.id, esc1 = minhasEscalas(), casas = lvCasasDe(eu().id), h = '';
  var prox = esc1[0], e = achaEnc(id, hoje()) || proximoEncGC(id);
  var partes = []; if (esc1.length) partes.push(esc1.length + ' escala' + (esc1.length > 1 ? 's' : ''));
  if (casas.length) partes.push(casas.length + ' casa' + (casas.length > 1 ? 's' : '') + ' no Lar de Vida');
  h += topoInicio(partes.length ? 'Você tem ' + partes.join(' e ') : esc(g.nome));
  if (prox) {
    h += heroCard('SUA ESCALA · ' + quandoTxt(prox.e.data, prox.e.horario).toUpperCase(), esc(prox.f),
      'Encontro do ' + esc(gcNome(prox.e.gcId)) + (prox.e.tema ? ' · ' + esc(prox.e.tema) : ''),
      [[podeChamada(prox.e) ? 'Fazer chamada' : 'Ver encontro', 'encChamada', prox.e.data, true]]);
  } else if (e) {
    h += heroCard('PRÓXIMO ENCONTRO · ' + quandoTxt(e.data, e.horario).toUpperCase(), esc(e.tema || 'Encontro do ' + g.nome),
      e.anfitriao ? 'Pregador: ' + esc(e.anfitriao) : '', [[podeChamada(e) ? 'Fazer chamada' : 'Ver encontro', 'encChamada', e.data, true]]);
  }
  if (casas.length) {
    h += '<div class="sec sec-l"><span>Minhas casas · Lar de Vida</span><a data-a="aba" data-v="lar">Ver todas</a></div>';
    casas.slice().sort(function (a, b) { return String(lvPrazo(a)).localeCompare(String(lvPrazo(b))); }).slice(0, 3).forEach(function (p) {
      var n = lvVis(p).length, end = separarBairroCidade(p.bairro, p.cidade);
      h += '<div class="g-card"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div style="min-width:0"><b style="font-size:15px">' + esc(p.nome) + '</b>' +
        '<div style="font-size:12.5px;color:var(--tx2)">' + esc([p.endereco, end.bairro].filter(Boolean).join(' · ') || 'endereço não informado') + '</div></div>' + lvPrazoPill(p) + '</div>' +
        lvDots(p) + '<div style="display:flex;gap:8px;margin-top:6px">' +
        (n < LV_SEMANAS ? '<button class="g-btn g-btn--secondary g-btn--sm" style="flex:1" data-a="lvRegistrar" data-v="' + esc(p.id) + '">Registrar visita ' + (n + 1) + '</button>' : '<button class="g-btn g-btn--secondary g-btn--sm" style="flex:1" data-a="lvEncerrar" data-v="' + esc(p.id) + '">Encerrar acompanhamento</button>') +
        (fone(p.fone) ? '<a class="g-btn g-btn--outline g-btn--sm" style="text-decoration:none;text-align:center" target="_blank" rel="noopener" href="https://wa.me/' + (fone(p.fone).length <= 11 ? '55' : '') + fone(p.fone) + '">WhatsApp</a>' : '') + '</div></div>';
    });
  }
  // meu GC
  var me = PES(id).filter(function (p) { return normalizar(p.nome) === normalizar(eu().nome); })[0], st = me ? statsDe(me) : null;
  var g2 = gcPor(id), px = proximoEncontro(g2);
  h += '<h2 class="g-section-title">Meu GC</h2><div class="stats">' +
    statCard('Minha presença', st && st.mar ? pct(st.pct) : '—', st && st.mar ? 'nos encontros lançados' : 'sem chamadas ainda', 'up') +
    statCard('Próximo encontro', e ? (e.data === hoje() ? 'Hoje' : DIAS[parseData(e.data).getDay()].slice(0, 3) + ' ' + br(e.data)) : (px ? br(px) : '—'),
      e && e.horario ? 'às ' + esc(e.horario) + (g2 && g2.endereco ? ' · ' + esc(g2.endereco) : '') : (g2 && g2.endereco ? esc(g2.endereco) : '')) + '</div>';
  if (e && !podeChamada(e)) {
    h += '<div class="g-card" style="display:flex;gap:12px;align-items:center"><div class="hvolta" style="box-shadow:none;background:var(--bg)"><svg viewBox="0 0 24 24"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg></div>' +
      '<div><b style="font-size:14px">Chamada fechada</b><div style="font-size:12.5px;color:var(--tx2)">Abre ' + textoJanelaGC(e) + '</div></div></div>';
  }
  h += blocoAlertas([id], false);
  h += '<h2 class="g-section-title">Atalhos</h2>' + blocoModulos();
  return h;
}

/* ── VOLUNTÁRIO (recepção do culto) ── */
function inicioVoluntario(naTelaCadastro) {
  var ev = eventoAbertoAgora(), st = situacaoCadastro(), hj = hoje(), h = '';
  var meusHoje = PES().filter(function (p) { return p.criadoPor === eu().id && (p.prim === hj || (Array.isArray(p.visitasIgrejaDatas) && p.visitasIgrejaDatas.some(function (v) { return v.d === hj; }))); });
  var doCulto = ev ? PES().filter(function (p) { return p.eventoId === ev.id || (Array.isArray(p.visitasIgrejaDatas) && p.visitasIgrejaDatas.some(function (v) { return v.ev === ev.id; })); }) : meusHoje;
  h += '<div class="ini-ola">Bom culto' + (pri(eu().nome) ? ', ' + esc(pri(eu().nome)) : '') + '!</div>';
  h += '<div class="ini-sub">' + (ev ? esc(ev.titulo) + ' · ' + (ev.inicio ? 'hoje ' + esc(ev.inicio) + ' · ' : '') + textoJanela(ev) : st.s === 'aberto' ? 'Cadastro aberto' : 'Nenhum culto com cadastro aberto agora') + '</div>';
  if (st.s === 'aberto' || cadastroForaDaJanela()) {
    h += '<div class="big-cta" data-a="lvIrForm"><div class="bi"><svg viewBox="0 0 24 24"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M19 8v6M22 11h-6"/></svg></div>' +
      '<div><b>Cadastrar visitante</b><span>toque para começar · leva 1 minuto</span></div></div>';
  }
  var kpi = function (v, rot) { return '<div class="g-card g-kpi"><div class="g-kpi__value">' + v + '</div><div class="g-kpi__label">' + rot + '</div></div>'; };
  h += '<div class="g-grid g-grid--3 g-grid--kpis" style="margin-top:var(--g-s3)">' + kpi(doCulto.length, 'visitantes ' + (ev ? 'neste culto' : 'hoje')) +
    kpi(doCulto.filter(function (p) { return p.aceitaVisita === 'Sim'; }).length, 'aceitam visita') +
    kpi(doCulto.filter(function (p) { return +p.visitasIgreja >= 2; }).length, 'voltaram') + '</div>';
  /* DS-5: na tela de cadastro a aba "Membro sem GC" logo abaixo já faz o mesmo; o atalho fica só no Início */
  if (!naTelaCadastro) h += '<div class="g-list" style="margin-top:var(--g-s3)"><button type="button" class="g-list__item" data-a="lvModo" data-v="membro"><span class="g-list__icon"><svg viewBox="0 0 24 24" aria-hidden="true">' + IC_PESSOAS + '</svg></span>' +
    '<span class="g-list__body"><span class="g-list__title">Membro sem GC</span><span class="g-list__meta">já frequenta a igreja e quer entrar num GC</span></span><span class="g-list__chev" aria-hidden="true">›</span></button></div>';
  if (meusHoje.length) {
    h += '<div class="sec sec-l"><span>Cadastrados hoje</span><a data-a="nav" data-v="lvmeus">Ver todos</a></div><div class="g-card" style="padding:4px 16px">' +
      meusHoje.slice(0, 6).map(function (p) {
        var vol = +p.visitasIgreja >= 2;
        return '<div class="row">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' +
          esc(separarBairroCidade(p.bairro, p.cidade).bairro || '—') + (p.aceitaVisita === 'Sim' ? ' · aceita visita' : '') + '</div></div>' +
          '<span class="pill ' + (vol ? 'p-dour' : 'p-verde') + '">' + (vol ? p.visitasIgreja + 'ª visita' : 'novo') + '</span></div>';
      }).join('') + '</div>';
  }
  return h + '<div id="ini-form"></div>';
}

/* ═══════════════════ v33: RELATÓRIOS E FINANCEIRO ═══════════════════ */
var IC_REL = '<path d="M3 3v18h18"/><path d="M7 15l4-4 3 3 5-6"/>';
function podeFin() { return pode('relFin') || pode('financeiro'); }
/** Página de relatórios: todos os indicadores consolidados (o Início fica enxuto). */
/* CULTO-FIN-1: o resumo que ficava na aba Financeiro de Cultos (só para quem vê os valores do culto). */
function blocoFinCultos() {
  return podeVerValCulto() ? '<h2 class="g-section-title">Financeiro dos cultos e eventos</h2>' + rRelFin() : '';
}
function rRelatorios() {
  if (cfg.modo !== 'ger') {   // CULTO-FIN-1: fora do modo gestor, Relatórios mostra só o financeiro dos cultos (Tesouraria e Secretaria)
    if (!podeVerValCulto()) return '<div class="g-card"><div class="g-empty">Sem acesso aos relatórios.</div></div>';
    return '<div class="ini-ola" style="font-size:22px">Relatórios</div><div class="ini-sub">Dízimos, ofertas e outras entradas dos cultos e eventos.</div>' + blocoFinCultos();
  }
  var gcs = GCSativos(), ids = gcs.map(function (g) { return g.id; }), visaoPastor = pode('relFin') || pode('usuarios');
  var h = '<div class="ini-ola" style="font-size:22px">Relatórios</div><div class="ini-sub">Indicadores da igreja, dos GCs e do Lar de Vida no período escolhido.</div>' + barraPeriodo();
  h += blocoOrganograma();
  if (visaoPastor) h += blocoVisaoIgreja(gcs, false);
  else h += graficoGCSemanas(ids, 'Presença nos GCs — últimas 8 semanas');
  var ms = gcs.map(function (g) { return { g: g, m: metricas(g.id) }; });
  var tot = { ativos: 0, media: 0, tp: 0, tm: 0, alertas: 0, novos: 0, vcom: 0, vret: 0, vis: 0 };
  ms.forEach(function (x) {
    tot.ativos += x.m.ativos; tot.media += x.m.media; tot.tp += x.m.tp; tot.tm += x.m.tm; tot.alertas += x.m.alertas;
    tot.novos += x.m.novos; tot.vcom += x.m.vcom; tot.vret += x.m.vret; tot.vis += x.m.visitantes;
  });
  h += '<h2 class="g-section-title">Rede de GCs</h2><div class="kpis">' +
    kpi(gcs.length, 'GCs ativos', 'dk') + kpi(tot.ativos, 'Pessoas ativas na rede') +
    kpi(num1(tot.media), 'Presentes por semana (média)') + kpi(tot.tm ? pct(tot.tp / tot.tm) : '—', '% de presença da rede') +
    kpi(tot.vcom ? pct(tot.vret / tot.vcom) : '—', 'Retorno do visitante') + kpi(tot.novos, 'Novos no mês') +
    kpi(tot.vis, 'Visitantes ativos') + kpi(tot.alertas, 'Pessoas com 2+ faltas', 'al') + '</div>';
  h += '<h2 class="g-section-title">Comparativo por GC</h2><div class="g-card" style="padding:8px 10px;overflow-x:auto">';
  if (!ms.length) h += '<div class="g-empty">Nenhum GC cadastrado.</div>';
  else {
    h += '<table class="tbl"><tr><th>GC</th><th style="text-align:right">Ativos</th><th style="text-align:right">Média</th><th style="text-align:right">Pres.</th><th style="text-align:right">Alertas</th><th style="text-align:right">Última</th></tr>';
    ms.slice().sort(function (a, b) { return b.m.ativos - a.m.ativos; }).forEach(function (x) {
      var atraso = x.m.diasSem === null || x.m.diasSem > 10;
      h += '<tr class="cl" data-a="abrirGC" data-v="' + esc(x.g.id) + '"><td><b>' + esc(x.g.nome) + '</b><div style="font-size:10.5px;color:var(--g-muted)">' + esc(x.g.liderNome || 'sem líder') + '</div></td>' +
        '<td class="n">' + x.m.ativos + '</td><td class="n">' + num1(x.m.media) + '</td><td class="n">' + (x.m.pres === null ? '—' : pct(x.m.pres)) + '</td>' +
        '<td class="n" style="color:' + (x.m.alertas ? 'var(--vermelho)' : 'var(--g-muted)') + '">' + x.m.alertas + '</td>' +
        '<td class="n" style="color:' + (atraso ? 'var(--vermelho)' : 'var(--g-muted)') + '">' + (x.m.ultimo ? br(x.m.ultimo) : '—') + '</td></tr>';
    });
    h += '</table><div style="font-size:10.5px;color:var(--g-muted);margin-top:8px;line-height:1.5">Média = presentes nas últimas 4 chamadas · Pres. = presença nas últimas 8 · Última em vermelho = mais de 10 dias sem chamada.</div>';
  }
  h += '</div>';
  var semChamada = ms.filter(function (x) { return x.m.diasSem === null || x.m.diasSem > 10; }), semLider = gcs.filter(function (g) { return !g.liderNome; });
  if (semChamada.length || semLider.length) {
    h += '<h2 class="g-section-title">Pontos de atenção</h2><div class="g-card" style="padding:4px 16px">' +
      semChamada.map(function (x) { return linhaAtencao('!', 'var(--vermelho)', esc(x.g.nome), 'sem chamada há mais de 10 dias', '', '', 'abrirGC', x.g.id); }).join('') +
      semLider.map(function (g) { return linhaAtencao('!', 'var(--amarelo)', esc(g.nome), 'GC sem líder definido', '', '', 'editarGC', g.id); }).join('') + '</div>';
  }
  var pes = PES().filter(function (p) { return gcPor(p.gcId) && !gcPor(p.gcId).deleted; }), t = pes.length || 1;
  h += '<h2 class="g-section-title">Jornada do Membro — rede</h2><div class="g-card">' +
    ETAPAS.map(function (e) { return barra(e, pes.filter(function (p) { return p.jornada === e; }).length, t); }).join('') + '</div>';
  h += blocoLVResumo(ids, false);
  h += '<h2 class="g-section-title">Pessoas por GC</h2><div class="g-card">' + ms.map(function (x) { return barra(esc(x.g.nome), x.m.ativos, tot.ativos || 1); }).join('') + '</div>';
  var cl = (function () { var m = {}; PES().forEach(function (p) { if (p.canal) m[p.canal] = (m[p.canal] || 0) + 1; }); return Object.keys(m).map(function (k) { return [k, m[k]]; }); })().sort(function (a, b) { return b[1] - a[1]; });
  var tc = cl.reduce(function (s2, x) { return s2 + x[1]; }, 0) || 1;
  h += '<h2 class="g-section-title">Como conheceram / receberam o convite</h2><div class="g-card">' + (cl.length ? cl.map(function (x) { return barra(esc(x[0]), x[1], tc); }).join('') : '<div class="g-empty">Sem dados ainda.</div>') + '</div>';
  if (!visaoPastor) h += blocoMapa(ids, 'Mapa de calor — rede');
  h += blocoFinCultos();   // CULTO-FIN-1
  if (podeFin()) h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="aba" data-v="financeiro">Abrir o consolidado financeiro</button>';
  return h;
}

/** Consolidado financeiro: só valores e gráficos (cultos/eventos + GCs). */
function somaFin(ids, f) {
  var r = { diz: 0, ofe: 0, out: 0, cul: 0, gc: 0, nCul: 0, porTipo: {}, porGC: {} };
  EVS().forEach(function (e) {
    if (!f(e.data)) return;
    var d = valor(e.dizimo), o = valor(e.oferta), x = valor(e.outras), tt = d + o + x;
    r.diz += d; r.ofe += o; r.out += x; r.cul += tt; if (tt) r.nCul++;
    var tp = e.tipo || 'Culto'; r.porTipo[tp] = (r.porTipo[tp] || 0) + tt;
  });
  ENC().forEach(function (e) {
    if (ids.indexOf(e.gcId) < 0 || !f(e.data)) return;
    var d = valor(e.dizimo), o = valor(e.oferta);
    r.diz += d; r.ofe += o; r.gc += d + o; r.porGC[e.gcId] = (r.porGC[e.gcId] || 0) + d + o;
  });
  r.t = r.cul + r.gc;
  return r;
}
function varPct(a, b) {
  if (!b) return '';
  var d = Math.round((a - b) / b * 100);
  return (d >= 0 ? '▲ ' : '▼ ') + Math.abs(d) + '%';
}
function rFinanceiro() {
  if (!podeFin()) return '<div class="g-card"><div class="g-empty">Sem acesso ao financeiro.</div></div>';
  var P = periodoBI(), gcs = GCSativos(), ids = gcs.map(function (g) { return g.id; });
  var a = somaFin(ids, P.noPer), b = somaFin(ids, P.noAnt);
  var ateAno = P.ate < hoje() ? P.ate : hoje(), ano = ateAno.slice(0, 4);
  var acum = somaFin(ids, function (d) { d = String(d || ''); return d.slice(0, 4) === ano && d <= ateAno; });
  var h = '<div class="ini-ola" style="font-size:22px">Financeiro</div><div class="ini-sub">Entradas consolidadas de cultos, eventos e GCs.</div>' + barraPeriodo();
  var vp = varPct(a.t, b.t);
  h += '<div class="hero"><small>TOTAL DE ENTRADAS · ' + esc(String(P.rot).toUpperCase()) + '</small><div class="big">' + moeda(a.t) + '</div>' +
    '<div class="mt">' + (vp ? vp + ' vs ' + esc(P.antRot) + ' (' + moeda(b.t) + ')' : 'sem lançamentos no período anterior') + ' · acumulado ' + ano + ': ' + moeda(acum.t) + '</div></div>';
  h += '<div class="stats">' +
    statCard('Dízimos', moeda(a.diz), varPct(a.diz, b.diz) || '—', a.diz >= b.diz ? 'up' : 'dn') +
    statCard('Ofertas', moeda(a.ofe), varPct(a.ofe, b.ofe) || '—', a.ofe >= b.ofe ? 'up' : 'dn') +
    statCard('Outras entradas', moeda(a.out), varPct(a.out, b.out) || '—', a.out >= b.out ? 'up' : 'dn') +
    statCard('Média por culto', a.nCul ? moeda(a.cul / a.nCul) : '—', a.nCul + ' culto(s) com lançamento') + '</div>';
  // origem
  var tt = a.t || 1;
  h += '<h2 class="g-section-title">Origem das entradas</h2><div class="g-card">' +
    barra('Cultos e eventos · ' + moeda(a.cul), a.cul, tt, 'var(--pri)') + barra('GCs · ' + moeda(a.gc), a.gc, tt, 'var(--tx)') +
    '<div style="height:6px"></div>' + barra('Dízimos · ' + moeda(a.diz), a.diz, tt, 'var(--verde)') + barra('Ofertas · ' + moeda(a.ofe), a.ofe, tt, 'var(--amarelo)') +
    (a.out ? barra('Outras · ' + moeda(a.out), a.out, tt, 'var(--pri)') : '') + '</div>';
  // 12 meses
  var meses = mesesAtras(12, ateAno), por = meses.map(function (m) { return somaFin(ids, function (d) { return String(d || '').slice(0, 7) === m; }); });
  var mx = 1; por.forEach(function (x) { if (x.t > mx) mx = x.t; });
  var melhor = por.reduce(function (bi, x, i) { return x.t > por[bi].t ? i : bi; }, 0);
  h += '<h2 class="g-section-title">Últimos 12 meses</h2><div class="g-card"><div class="fin12">' + por.map(function (x, i) {
    var pc = x.t ? x.cul / x.t * 100 : 0;
    return '<div class="col' + (meses[i] === ateAno.slice(0, 7) ? ' on' : '') + '" title="' + nomeMes(meses[i]) + ': ' + moeda(x.t) + '"><b>' + (x.t ? moedaCurta(x.t).replace('R$ ', '') : '') + '</b>' +
      '<div class="bx" style="height:' + Math.max(2, x.t / mx * 100) + '%"><i style="height:' + (100 - pc) + '%"></i></div><u>' + MESES[+meses[i].slice(5, 7) - 1] + '</u></div>';
  }).join('') + '</div><div class="leg"><span><i class="dot" style="background:var(--pri)"></i>Cultos e eventos</span><span><i class="dot" style="background:var(--tx)"></i>GCs</span>' +
    (por[melhor].t ? '<span>Maior mês: <b>' + nomeMes(meses[melhor]) + '</b> · ' + moeda(por[melhor].t) + '</span>' : '') + '</div></div>';
  // por GC
  var rk = gcs.map(function (g) { return { g: g, v: a.porGC[g.id] || 0 }; }).sort(function (x, y) { return y.v - x.v; });
  var tg = a.gc || 1;
  h += '<h2 class="g-section-title">Por GC · ' + esc(P.rot) + '</h2><div class="g-card">' + (a.gc ? rk.map(function (x) { return barra(esc(x.g.nome) + ' · ' + moeda(x.v), x.v, tg, 'var(--tx)'); }).join('')
    : '<div class="g-empty">Nenhum valor lançado nos GCs no período.</div>') + '</div>';
  // por tipo
  var tps = Object.keys(a.porTipo).filter(function (k) { return a.porTipo[k]; }).sort(function (x, y) { return a.porTipo[y] - a.porTipo[x]; });
  h += '<h2 class="g-section-title">Por tipo de culto/evento · ' + esc(P.rot) + '</h2><div class="g-card">' + (tps.length ? tps.map(function (k) { return barra(esc(k) + ' · ' + moeda(a.porTipo[k]), a.porTipo[k], a.cul || 1, 'var(--pri)'); }).join('')
    : '<div class="g-empty">Nenhum valor lançado nos cultos no período.</div>') + '</div>';
  // tabela mensal
  h += '<h2 class="g-section-title">Resumo mensal</h2><div class="g-card" style="padding:8px 10px;overflow-x:auto"><table class="tbl"><tr><th>Mês</th><th style="text-align:right">Cultos</th><th style="text-align:right">GCs</th><th style="text-align:right">Total</th></tr>' +
    meses.slice().reverse().map(function (m, i) { var x = por[meses.length - 1 - i]; return '<tr><td><b>' + nomeMes(m) + '</b></td><td class="n">' + moeda(x.cul) + '</td><td class="n">' + moeda(x.gc) + '</td><td class="n"><b>' + moeda(x.t) + '</b></td></tr>'; }).join('') +
    '</table></div><div class="meta">Valores lançados nos cultos/eventos (dízimos, ofertas e outras entradas) e nos encontros dos GCs.</div>';
  return h;
}

/* ═══════════════════ v34: MURAL (recados e oração) + NOTIFICAÇÕES DO APARELHO ═══════════════════ */
var muralTipo = 'recado', muralFiltro = 'todos';
function tempoRel(iso) {
  var m = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (m < 1) return 'agora'; if (m < 60) return m + ' min'; var h = Math.round(m / 60); if (h < 24) return h + ' h';
  var d = Math.round(h / 24); return d === 1 ? 'ontem' : d + ' dias';
}
function diasRestam(iso) { return Math.max(0, 15 - Math.floor((Date.now() - new Date(iso).getTime()) / 86400000)); }
function blocoMural() {
  var l = (db.mural || []).filter(function (m) { return muralFiltro === 'todos' || m.tipo === muralFiltro; });
  var nO = (db.mural || []).filter(function (m) { return m.tipo === 'oracao'; }).length, nR = (db.mural || []).length - nO;
  var h = '<div class="sec sec-l"><span>Mural da igreja</span><span style="font-size:11.5px;color:var(--tx3);font-weight:600">apaga em 15 dias</span></div>' +
    '<div class="g-card mural-novo"><div class="chips" style="margin:0 0 8px">' +
      '<button data-a="muralTipo" data-v="recado" class="' + (muralTipo === 'recado' ? 'on' : '') + '">💬 Recado</button>' +
      '<button data-a="muralTipo" data-v="oracao" class="' + (muralTipo === 'oracao' ? 'on' : '') + '">🙏 Pedido de oração</button></div>' +
    '<textarea id="mural-txt" aria-label="Mensagem do mural" rows="3" maxlength="600" placeholder="' + (muralTipo === 'oracao' ? 'Compartilhe seu motivo de oração…' : 'Escreva um recado para a igreja…') + '"></textarea>' +
    '<button class="g-btn g-btn--primary" data-a="muralPostar" style="margin-top:8px">Publicar</button>' +
    '<div style="font-size:11px;color:var(--tx3);margin-top:6px;line-height:1.4">Todos os usuários veem o mural. Só você, o pastor ou o master podem apagar sua mensagem.</div></div>';
  h += '<div class="chips">' + [['todos', 'Todos', nO + nR], ['recado', 'Recados', nR], ['oracao', 'Oração', nO]].map(function (x) {
    return '<button data-a="muralFiltro" data-v="' + x[0] + '" class="' + (muralFiltro === x[0] ? 'on' : '') + '">' + x[1] + ' <span>' + x[2] + '</span></button>'; }).join('') + '</div>';
  h += l.length ? l.map(function (m) {
    var or = m.tipo === 'oracao';
    return '<div class="g-card mural-it' + (or ? ' or' : '') + '"><div class="mh"><div class="av" style="' + corAvatar(m.autorNome) + '">' + ini(m.autorNome) + '</div>' +
      '<div class="info"><div class="nm">' + esc(m.autorNome) + (m.meu ? ' <span class="apel">(você)</span>' : '') + '</div><div class="sb">' + (or ? '🙏 pedido de oração' : '💬 recado') + ' · ' + tempoRel(m.criadoEm) + '</div></div>' +
      (m.podeApagar ? '<button class="mx" data-a="muralApagar" data-v="' + esc(m.id) + '" title="Apagar">×</button>' : '') + '</div>' +
      '<div class="mt-txt">' + esc(m.texto) + '</div>' +
      '<div class="mf"><div class="mreac">' + (or ? '<button class="orar' + (m.oreiEu ? ' on' : '') + '" data-a="muralOrar" data-v="' + esc(m.id) + '">🙏 ' + (m.oreiEu ? 'Orei' : 'Vou orar') + (m.oracoes ? ' · ' + m.oracoes : '') + '</button>' : '') +
      muralBotoesReacao(m) + '</div>' +
      '<span class="ate">some em ' + diasRestam(m.criadoEm) + ' dia(s)</span></div></div>';
  }).join('') : '<div class="g-card"><div class="g-empty">Nenhuma mensagem ' + (muralFiltro === 'oracao' ? 'de oração ' : '') + 'no mural.</div></div>';
  return h;
}
/* MURAL-REACAO-1: Curti e Amei em todas as mensagens (estilo Instagram). Uma reação por pessoa: tocar de novo tira; tocar na outra troca.
   Sem a RPC nova no banco (MURAL_REACAO_1), os botões não aparecem (a lista não traz "curtidas"). */
function muralBotoesReacao(m) {
  if (m.curtidas === undefined && m.amei === undefined) return '';
  var b = function (r, ico, txt, n) {
    var on = m.minhaReacao === r;
    return '<button class="reac reac-' + r + (on ? ' on' : '') + '" data-a="muralReagir" data-v="' + r + '|' + esc(m.id) + '" aria-pressed="' + on + '" aria-label="' + txt + (n ? ' (' + n + ')' : '') + '">' +
      '<span class="ri" aria-hidden="true">' + ico + '</span>' + (n ? '<span class="rn">' + n + '</span>' : '') + '</button>';
  };
  return b('curti', '👍', 'Curti', +m.curtidas || 0) + b('amei', m.minhaReacao === 'amei' ? '❤️' : '🤍', 'Amei', +m.amei || 0);
}
function muralReagir(v) {
  var i = String(v || '').indexOf('|'), r = String(v).slice(0, i), id = String(v).slice(i + 1);
  var m = (db.mural || []).filter(function (x) { return x.id === id; })[0]; if (!m || (r !== 'curti' && r !== 'amei')) return;
  var antes = { curtidas: +m.curtidas || 0, amei: +m.amei || 0, minhaReacao: m.minhaReacao || '' };
  var campo = function (x) { return x === 'curti' ? 'curtidas' : 'amei'; };
  if (antes.minhaReacao) m[campo(antes.minhaReacao)] = Math.max(0, (+m[campo(antes.minhaReacao)] || 0) - 1);
  if (antes.minhaReacao === r) m.minhaReacao = ''; else { m.minhaReacao = r; m[campo(r)] = (+m[campo(r)] || 0) + 1; }
  render();                                                  // resposta na hora; o banco confirma em seguida
  chamar('muralReagir', { id: id, reacao: r }).then(function (res) { if (res && res.mural) { db.mural = res.mural; salvarDB(); render(); } })
    .catch(function (e) { m.curtidas = antes.curtidas; m.amei = antes.amei; m.minhaReacao = antes.minhaReacao; render(); toast(e.message, 4500); });
}
function muralAcao(acao, dados, ok) {
  carregando(true, 'Enviando...');
  chamar(acao, dados).then(function (r) { db.mural = r.mural || db.mural; salvarDB(); marcarVistos(); render(); if (ok) toast(ok); })
    .catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}

/* ── notificações do aparelho (central do celular / computador) ── */
var notifVistos = null;
function lerVistos() { if (notifVistos) return notifVistos; try { notifVistos = JSON.parse(localStorage.getItem('g2_vistos') || '{}'); } catch (e) { notifVistos = {}; } return notifVistos; }
function salvarVistos() { try { localStorage.setItem('g2_vistos', JSON.stringify(notifVistos || {})); } catch (e) {} }
function notifSuportada() { return typeof Notification !== 'undefined'; }
function notifStatus() { return notifSuportada() ? Notification.permission : 'indisponivel'; }
function itensNotificaveis() {
  var out = [];
  (db.alertas || []).filter(function (a) { return !a.lido; }).forEach(function (a) { out.push({ id: 'a:' + a.id, titulo: tituloAviso(a), corpo: a.mensagem, aba: 'avisos' }); });
  (db.mural || []).filter(function (m) { return !m.meu; }).forEach(function (m) {
    out.push({ id: 'm:' + m.id, titulo: (m.tipo === 'oracao' ? '🙏 Pedido de oração · ' : '💬 Recado · ') + m.autorNome, corpo: m.texto, aba: 'avisos' });
  });
  try {   // ANIV-1: aniversário de hoje vai para a central de notificações uma vez por ano
    anivLista().filter(function (x) { return x.d === 0; }).forEach(function (x) {
      out.push({ id: 'n:' + anivChave(x.p, 0), titulo: '🎂 Aniversário hoje · ' + x.p.nome, corpo: 'Toque para abrir os Avisos e enviar os parabéns pelo WhatsApp.', aba: cfg.modo === 'gc' ? 'alertas' : 'avisos' });
    });
  } catch (e) {}
  return out;
}
function tituloAviso(a) {
  return ({ escala: '🎵 Você está na escala', lvAtraso: '🏠 Lar de Vida atrasado', visitaIgreja: '⛪ Visitou a igreja', novoMembro: '👋 Novo membro no GC',
            visitasSemGC: '🚶 Visitante sem GC', transferencia: '🔁 Pedido de transferência', associado: '✅ Visitante associado' })[a.tipo] || '🔔 ' + igrNome();
}
/** Após cada sincronização: mostra na central de notificações o que é novo (e atualiza o número no ícone). */
function notificarNovos() {
  var vistos = lerVistos(), itens = itensNotificaveis(), primeira = !vistos._init, novos = [];
  itens.forEach(function (x) { if (!vistos[x.id]) { novos.push(x); vistos[x.id] = Date.now(); } });
  vistos._init = 1;
  var lim = Date.now() - 20 * 86400000; Object.keys(vistos).forEach(function (k) { if (k !== '_init' && vistos[k] < lim) delete vistos[k]; });
  salvarVistos();
  var n = (db.alertas || []).filter(function (a) { return !a.lido; }).length;
  try { if (navigator.setAppBadge) { if (n) navigator.setAppBadge(n); else navigator.clearAppBadge(); } } catch (e) {}
  if (primeira || !novos.length || notifStatus() !== 'granted') return;
  var mostrar = function (t, o) {
    if (navigator.serviceWorker && navigator.serviceWorker.ready && MODO_PWA) navigator.serviceWorker.ready.then(function (reg) { reg.showNotification(t, o); }).catch(function () { try { new Notification(t, o); } catch (e) {} });
    else { try { new Notification(t, o); } catch (e) {} }
  };
  var ic = MODO_PWA ? 'icons/icon-192.png' : undefined;
  if (novos.length > 3) mostrar(igrNome(), { body: novos.length + ' novos avisos e mensagens no app.', icon: ic, badge: ic, tag: 'g2-lote', data: { aba: 'avisos' } });
  else novos.forEach(function (x) { mostrar(x.titulo, { body: String(x.corpo || '').slice(0, 180), icon: ic, badge: ic, tag: x.id, data: { aba: x.aba } }); });
}
function marcarVistos() { var v = lerVistos(); itensNotificaveis().forEach(function (x) { v[x.id] = v[x.id] || Date.now(); }); v._init = 1; salvarVistos(); }
function blocoNotif() {
  var st = notifStatus();
  if (st === 'granted' || st === 'indisponivel') return '';
  if (st === 'denied') return '<div class="g-alert g-alert--warning" style="font-size:12.5px">As notificações estão bloqueadas neste aparelho. Para receber os avisos na central do celular/computador, libere em <b>Configurações do navegador → Notificações</b>.</div>';
  return '<div class="g-card notif-cta"><div style="flex:1"><b>Receber avisos no celular</b><div style="font-size:12.5px;color:var(--tx2);margin-top:2px">Escalas, Lar de Vida, recados e pedidos de oração aparecem na central de notificações.</div></div>' +
    '<button class="g-btn g-btn--secondary g-btn--sm" data-a="notifAtivar">Ativar</button></div>';
}
function notifAtivar() {
  if (!notifSuportada()) return toast('Este navegador não permite notificações.' + (/iPhone|iPad/.test(navigator.userAgent) ? ' No iPhone, instale o app (Compartilhar → Adicionar à Tela de Início) e abra por ele.' : ''), 6000);
  Notification.requestPermission().then(function (p) {
    if (p === 'granted') { marcarVistos(); toast('Notificações ativadas ✓'); try { new Notification(igrNome(), { body: 'Você vai receber os avisos por aqui.', icon: MODO_PWA ? 'icons/icon-192.png' : undefined }); } catch (e) {} }
    render();
  });
}

/* ═══════════════════ v35: FOTOS DAS PESSOAS, CÓDIGO, VOLUNTÁRIO LAR DE VIDA ═══════════════════ */
var K_FOTOSP = 'gcbv5_fotosp', K_FOTOPEND = 'gcbv5_fotopend';
var fotosP = lerJSON(K_FOTOSP, {}), fotoPend = lerJSON(K_FOTOPEND, {}), fpAlvo = null, fotoNovaP = null;
function salvarFotosP() { lsSet(K_FOTOSP, JSON.stringify(fotosP)); lsSet(K_FOTOPEND, JSON.stringify(fotoPend)); }
function fotoP(id) { return id && fotosP[id] && fotosP[id].data ? fotosP[id].data : ''; }
/** Avatar da pessoa: foto (se houver) ou iniciais coloridas. */
function avatarP(p, extra) {
  var f = p && fotoP(p.id);
  return f ? '<img class="av" src="' + f + '" alt=""' + (extra || '') + '>'
           : '<div class="av" style="' + corAvatar(p && p.nome) + '"' + (extra || '') + '>' + ini(p && p.nome) + '</div>';
}
function avatarU(u) { return u.pessoaId && fotoP(u.pessoaId) ? '<img class="av" src="' + fotoP(u.pessoaId) + '" alt="">' : '<div class="av" style="' + corAvatar(u.nome) + '">' + ini(u.nome) + '</div>'; }
/** Busca no servidor as fotos novas ou alteradas (em lote). */
function buscarFotosPessoas() {
  var falta = PES().filter(function (p) { return p.temFoto && (!fotosP[p.id] || fotosP[p.id].v !== p.fotoV) && !fotoPend[p.id]; }).map(function (p) { return p.id; });
  var mudou = false;
  PES().forEach(function (p) { if (!p.temFoto && fotosP[p.id] && !fotoPend[p.id]) { delete fotosP[p.id]; mudou = true; } });
  if (mudou) salvarFotosP();
  if (!falta.length) return Promise.resolve(mudou);
  return (cfg.token === 'supabase-v39' ? v39BaixarFotos(falta.slice(0, 80)) : chamar('fotosPessoas', { ids: falta.slice(0, 80) })).then(function (r) {
    (r.itens || []).forEach(function (x) { fotosP[x.id] = { v: x.fotoV, data: x.foto }; });
    salvarFotosP(); return true;
  }).catch(function () { return mudou; });
}
/** Envia as fotos tiradas/escolhidas que ainda não subiram (o cadastro precisa existir no servidor). */
function enviarFotosPend() {
  var ids = Object.keys(fotoPend), p = Promise.resolve(), falhas = 0;
  ids.forEach(function (id) {
    p = p.then(function () {
      var trava = travaLgpd(pessoaPor(id));                                  // QA63R-04: cadastro travado (LGPD): não envia, tira da fila
      if (trava) { delete fotoPend[id]; if (fotosP[id] && fotosP[id].v === 'local') delete fotosP[id]; salvarFotosP(); toast('A foto não foi salva: ' + msgTravaLgpd(trava), 6000); return; }
      return (cfg.token === 'supabase-v39' ? v39SalvarFoto(id, fotoPend[id]) : chamar('salvarFotoPessoa', { id: id, foto: fotoPend[id] })).then(function (r) {
        if (fotoPend[id] === '__remover__') delete fotosP[id]; else fotosP[id] = { v: r.fotoV, data: fotoPend[id] };
        delete fotoPend[id]; salvarFotosP();
      }).catch(function (e) {
        falhas++;
        if (/não encontrado/i.test(e.message)) return;                       // cadastro ainda não chegou ao servidor: tenta de novo depois
        delete fotoPend[id]; if (fotosP[id] && fotosP[id].v === 'local') delete fotosP[id];
        var codF = /PERSON_ANONYMIZED|PERSON_RESTRICTED/.exec(String((e && (e.code || '')) + ' ' + (e && (e.details || '')) + ' ' + (e && e.message || '')));
        salvarFotosP(); toast('A foto não foi salva: ' + (codF ? msgTravaLgpd(codF[0]) : (e && e.message || 'erro desconhecido')), 6000);
      });
    });
  });
  return p.then(function () { return falhas; });
}
/** Reduz a foto no aparelho (recorte quadrado) antes de enviar.
    MEMBROS-FOTO-1: antes o recorte era sempre o centro da imagem; agora o usuário enquadra o rosto (arrasta e aproxima) e confirma.
    Na v39 a foto vai ao Storage (limite 5 MB), então sai com até 480 px; na v38 (Apps Script) continua 360 px / 45 KB. */
function processarFotoPessoa(file, pronto) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      fpEnquadrar(img, function (sx, sy, m) {
        var v39 = cfg.token === 'supabase-v39', lim = v39 ? 70000 : 45000, l = v39 ? 480 : 360, q = 0.82, url = '';
        for (var t = 0; t < 8; t++) {
          var cv = document.createElement('canvas'); cv.width = l; cv.height = l;
          var cx = cv.getContext('2d'); cx.fillStyle = '#fff'; cx.fillRect(0, 0, l, l); cx.drawImage(img, sx, sy, m, m, 0, 0, l, l);
          url = cv.toDataURL('image/jpeg', q);
          if (url.length < lim) break;
          l = Math.round(l * 0.85); q = Math.max(0.55, q - 0.05);
        }
        if (url.length >= lim) return toast('Não foi possível reduzir esta foto. Tente outra.');
        pronto(url);
      });
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}
/** Campo de foto dos formulários: prévia + Tirar foto (câmera) + Galeria. */
var SVG_CAMERA = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 8a2 2 0 0 1 2-2h2l2-2h6l2 2h2a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><circle cx="12" cy="13" r="3.5"/></svg>';
function campoFotoPessoa(pid) {
  var CAM = SVG_CAMERA;
  var f = fotoNovaP && fotoNovaP !== '__remover__' ? fotoNovaP : (fotoNovaP === '__remover__' ? '' : fotoP(pid));
  var GAL = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="9" cy="10" r="2"/><path d="m21 16-5-5-9 9"/></svg>';
  return '<div class="g-field-label">Foto</div><div class="fp-campo"><div class="fp-prev" id="fp-prev" data-a="fpVer" title="Ver foto" role="img" aria-label="' + (f ? 'Foto da pessoa' : 'Sem foto') + '" style="' + (f ? "background-image:url('" + f + "')" : '') + '">' + (f ? '' : CAM) + '</div>' +
    '<div class="fp-bts"><button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="fpCam">' + CAM + 'Tirar foto</button><button type="button" class="g-btn g-btn--outline g-btn--sm" data-a="fpGal">' + GAL + 'Galeria</button>' +
    (f ? '<button type="button" class="g-btn g-btn--ghost g-btn--sm g-btn--danger-text" data-a="fpRem">Remover</button>' : '') +
    '<div class="g-hint">A foto aparece para quem cuida da pessoa (GC, supervisor e Lar de Vida). O uso da imagem faz parte da autorização LGPD.</div></div></div>';
}
function pintarFotoCampo(url) {
  var p = $('fp-prev'); if (!p) return;
  p.style.backgroundImage = url ? "url('" + url + "')" : ''; p.innerHTML = url ? '' : SVG_CAMERA;
}
/** Guarda a foto escolhida no formulário para o cadastro salvo (sobe depois da sincronização). */
function aplicarFotoNova(pid) {
  if (!fotoNovaP || !pid) { fotoNovaP = null; return; }
  fotoPend[pid] = fotoNovaP;
  if (fotoNovaP === '__remover__') delete fotosP[pid]; else fotosP[pid] = { v: 'local', data: fotoNovaP };
  fotoNovaP = null; salvarFotosP();
}
/** Trocar a foto direto pela ficha / perfil. */
function trocarFotoDireta(pid) {
  var pAlvo = pessoaPor(pid);
  if (pAlvo && travaLgpd(pAlvo)) return toast(msgTravaLgpd(travaLgpd(pAlvo)), 5500);       // QA63R-04
  if (pAlvo && !podeFotoPessoa(pAlvo)) return toast('Somente secretaria, pastor ou master alteram a foto deste cadastro. Quem cadastrou pode corrigir nas primeiras ' + EDICAO_HORAS + ' horas.', 5500);
  fpAlvo = { pid: pid, direto: true };
  abrirModal('<h2 class="g-h2">Foto</h2><div style="text-align:center;margin:10px 0">' + avatarP(pessoaPor(pid) || { id: pid, nome: eu().nome }, ' style="width:110px;height:110px;margin:0 auto;font-size:34px"') + '</div>' +
    '<button class="g-btn g-btn--primary" data-a="fpCam">📷 Tirar foto agora</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fpGal">🖼️ Escolher da galeria</button><div class="gap"></div>' +
    (fotoP(pid) ? '<button class="g-btn g-btn--danger" data-a="fpRem">Remover foto</button><div class="gap"></div>' : '') + '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function fotoEscolhida(url) {
  if (fpAlvo && fpAlvo.direto) {
    var pid = fpAlvo.pid; fpAlvo = null; fechar();
    fotoPend[pid] = url; if (url === '__remover__') delete fotosP[pid]; else fotosP[pid] = { v: 'local', data: url };
    salvarFotosP(); render();
    carregando(true, 'Enviando foto...');
    enviarFotosPend().then(function (falhas) {
      carregando(false); render();
      if (!falhas) toast(url === '__remover__' ? 'Foto removida ✓' : 'Foto salva ✓');
      else if (fotoPend[pid]) toast('A foto será enviada assim que o cadastro desta pessoa chegar ao servidor.', 5000);
    });
    return;
  }
  fotoNovaP = url; pintarFotoCampo(url === '__remover__' ? '' : url);
}
/* MEMBROS-FOTO-1: enquadrar a foto no rosto. Camada própria por cima do app (não troca o modal aberto: o formulário de cadastro continua
   preenchido por baixo). Arrastar move; dois dedos, a roda do mouse ou o controle deslizante aproximam. O círculo mostra como o avatar fica;
   o quadrado inteiro é o que é salvo e aparece ao tocar na foto. pronto(sx, sy, lado) recebe o recorte em pixels da imagem original. */
function fpEnquadrar(img, pronto) {
  var velho = $('fp-crop'); if (velho) velho.remove();
  var W = img.naturalWidth || img.width, H = img.naturalHeight || img.height;
  if (!W || !H) return toast('Arquivo de imagem inválido.');
  var S = Math.max(200, Math.min(340, (window.innerWidth || 360) - 48)), base = S / Math.min(W, H), z = 1, ZMAX = 5, x = 0, y = 0;
  var ov = document.createElement('div'); ov.id = 'fp-crop'; ov.className = 'fpc';
  ov.innerHTML = '<div class="fpc-box"><div class="fpc-tt">Enquadre o rosto</div>' +
    '<div class="fpc-palco" id="fpc-palco" style="width:' + S + 'px;height:' + S + 'px"><img id="fpc-img" alt="" draggable="false"><div class="fpc-mask"></div></div>' +
    '<div class="fpc-zoom"><span>−</span><input type="range" id="fpc-zoom" min="1" max="' + ZMAX + '" step="0.01" value="1" aria-label="Aproximar"><span>+</span></div>' +
    '<div class="fpc-dica">Arraste a foto para centralizar o rosto no círculo. Use o controle ou dois dedos para aproximar.</div>' +
    '<div class="fpc-bts"><button class="g-btn g-btn--outline" id="fpc-cancel" type="button">Cancelar</button><button class="g-btn g-btn--primary" id="fpc-ok" type="button">Usar esta foto</button></div></div>';
  document.body.appendChild(ov);
  var el = $('fpc-img'), palco = $('fpc-palco'), zoom = $('fpc-zoom');
  el.src = img.src; el.style.width = W + 'px'; el.style.height = H + 'px';
  function esc0() { return base * z; }
  function limitar() { var k = esc0(); x = Math.min(0, Math.max(S - W * k, x)); y = Math.min(0, Math.max(S - H * k, y)); }
  function pintar() { limitar(); el.style.transform = 'translate(' + x + 'px,' + y + 'px) scale(' + esc0() + ')'; }
  function aproximar(nz, px, py) {                        // mantém parado o ponto (px, py) do palco
    nz = Math.min(ZMAX, Math.max(1, nz)); var k0 = esc0(), k1 = base * nz;
    x = px - (px - x) * k1 / k0; y = py - (py - y) * k1 / k0; z = nz; zoom.value = String(z); pintar();
  }
  x = (S - W * base) / 2; y = (S - H * base) * 0.3;        // retrato: o rosto costuma ficar no terço de cima
  pintar();
  var ptrs = {}, ult = null, dist0 = 0, z0 = 1;
  function pos(e) { var r = palco.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top }; }
  function lista() { return Object.keys(ptrs).map(function (k) { return ptrs[k]; }); }
  palco.addEventListener('pointerdown', function (e) {
    e.preventDefault(); try { palco.setPointerCapture(e.pointerId); } catch (eC) { /* segue */ }
    ptrs[e.pointerId] = pos(e); var l = lista();
    if (l.length === 1) ult = l[0];
    if (l.length === 2) { dist0 = Math.hypot(l[0].x - l[1].x, l[0].y - l[1].y) || 1; z0 = z; }
  });
  palco.addEventListener('pointermove', function (e) {
    if (!ptrs[e.pointerId]) return;
    e.preventDefault(); ptrs[e.pointerId] = pos(e); var l = lista();
    if (l.length === 1 && ult) { x += l[0].x - ult.x; y += l[0].y - ult.y; ult = l[0]; pintar(); }
    else if (l.length >= 2) { var d = Math.hypot(l[0].x - l[1].x, l[0].y - l[1].y); aproximar(z0 * d / dist0, (l[0].x + l[1].x) / 2, (l[0].y + l[1].y) / 2); }
  });
  function soltar(e) { delete ptrs[e.pointerId]; var l = lista(); ult = l.length === 1 ? l[0] : null; if (l.length < 2) { dist0 = 0; } }
  palco.addEventListener('pointerup', soltar); palco.addEventListener('pointercancel', soltar);
  palco.addEventListener('wheel', function (e) { e.preventDefault(); var p = pos(e); aproximar(z * (e.deltaY < 0 ? 1.1 : 1 / 1.1), p.x, p.y); }, { passive: false });
  zoom.addEventListener('input', function () { aproximar(+zoom.value, S / 2, S / 2); });
  function fecharCrop() { ov.remove(); }
  $('fpc-cancel').addEventListener('click', fecharCrop);
  $('fpc-ok').addEventListener('click', function () {
    var k = esc0(), lado = S / k, sx = Math.max(0, -x / k), sy = Math.max(0, -y / k);
    lado = Math.min(lado, W - sx, H - sy);
    fecharCrop(); pronto(sx, sy, lado);
  });
}
/* MEMBROS-FOTO-1: tocar na foto abre a foto inteira (o quadrado salvo, sem o corte redondo do avatar). */
function verFotoUrl(url, nome, pid) {
  if (!url) return;
  var velho = $('fp-ver'); if (velho) velho.remove();
  var p = pid ? pessoaPor(pid) : null, troca = !!(p && podeFotoPessoa(p));
  var ov = document.createElement('div'); ov.id = 'fp-ver'; ov.className = 'fpv';
  ov.innerHTML = '<div class="fpv-box"><img alt="" src="' + url + '">' + (nome ? '<div class="fpv-nm">' + esc(nome) + '</div>' : '') +
    '<div class="fpv-bts">' + (troca ? '<button class="g-btn g-btn--outline" id="fpv-trocar" type="button">Trocar foto</button>' : '') +
    '<button class="g-btn g-btn--primary" id="fpv-fechar" type="button">Fechar</button></div></div>';
  document.body.appendChild(ov);
  ov.addEventListener('click', function (e) { if (e.target === ov) ov.remove(); });
  $('fpv-fechar').addEventListener('click', function () { ov.remove(); });
  if (troca) $('fpv-trocar').addEventListener('click', function () { ov.remove(); trocarFotoDireta(pid); });
}
function verFotoPessoa(pid) {
  var f = fotoP(pid), p = pessoaPor(pid);
  if (!f) { if (p && podeFotoPessoa(p)) trocarFotoDireta(pid); return; }
  verFotoUrl(f, p ? p.nome : '', pid);
}
/* foto do formulário (ainda não salva ou já salva) */
function verFotoCampo() {
  var f = fotoNovaP && fotoNovaP !== '__remover__' ? fotoNovaP : (fotoNovaP === '__remover__' ? '' : fotoP(fpAlvo && fpAlvo.pid));
  if (f) verFotoUrl(f, '', ''); else $('fp-cam').click();
}
/* ── voluntário do Lar de Vida ── */
function nomeResponsavelLV(g, id) {
  var d = discipulosDoGC(g).filter(function (x) { return x.id === id; })[0] || (db.voluntariosLV || []).filter(function (x) { return x.id === id; })[0];
  return d ? d.nome : '';
}
function rLVVol() {
  var me = eu().id, casas = lvCasasDe(me).sort(function (a, b) { return String(lvPrazo(a)).localeCompare(String(lvPrazo(b))); });
  var enc = PES().filter(function (p) { return p.lvDiscipuloId === me && p.lvStatus === 'encerrado'; });
  var atr = casas.filter(lvAtrasada).length;
  var h = '<div class="ini-ola" style="font-size:22px">Lar de Vida</div><div class="ini-sub">Suas casas: uma visita por semana, durante ' + LV_SEMANAS + ' semanas. Registre a data, se a pessoa estava em casa e o tema.</div>' +
    '<div class="stats">' + statCard('Casas comigo', casas.length + '/' + LV_CASAS) + statCard('Visitas atrasadas', atr, atr ? 'registre o quanto antes' : 'tudo em dia', atr ? 'dn' : 'up') + '</div>';
  carregarFaltas(false); h += blocoFaltas(null, true);   // GC-FALTAS-1
  h += '<h2 class="g-section-title">Minhas casas</h2>' + etqAuto('lv_convite_visita') + etqAuto('lv_visita_combinada') + (casas.length ? casas.map(function (p) { return lvCard(p, true, false); }).join('')
    : '<div class="g-card"><div class="g-empty">Nenhuma casa liberada para você ainda.<br>O líder do GC escolhe você ao liberar as visitas.</div></div>');
  if (enc.length) h += '<h2 class="g-section-title">Encerradas (' + enc.length + ')</h2><div class="g-card lp">' + enc.map(function (p) {
    return '<div class="row cl" data-a="lvHistorico" data-v="' + esc(p.id) + '">' + avatarP(p) + '<div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + br(p.lvEncerradoEm) + ' · ' + esc(gcNome(p.gcId)) + '</div></div>' +
      '<span class="pill ' + (p.lvResultado === 'Ficou' ? 'p-verde' : 'p-cinza') + '">' + esc(p.lvResultado || '—') + '</span></div>'; }).join('') + '</div>';
  return h;
}

/* ═══════════════════ v36: MÓDULO INSTITUTO — agendas, atendimentos e prontuário ═══════════════════ */
var IC_INST = '<path d="M12 21s-7-4.4-9-9.2C1.8 8.6 3.6 5 7 5c2 0 3.4 1.1 5 3 1.6-1.9 3-3 5-3 3.4 0 5.2 3.6 4 6.8C19 16.6 12 21 12 21z"/><path d="M12 9v6M9 12h6"/>';
var instD = { t: 0, carregando: false, agendas: [], ags: [], pac: {}, profissionais: [], perm: {}, hoje: '' };
var instSel = { agenda: '', data: '', ini: '' }, instFl = null, instCd = null, instAgForm = null, instBuscaT = null;
function instLimpar() { instCtxCache = null; instPac = { q: '', itens: null, carregando: false, erro: '', semSql: false }; instD = { t: 0, carregando: false, agendas: [], ags: [], pac: {}, profissionais: [], elegiveis: [], perm: {}, hoje: '' }; instSel = { agenda: '', data: '', ini: '' }; instFl = null; instCd = null; instAgForm = null; estLimpar(); }
function temInst() { return pode('instituto') || pode('agendaPastoral') || pode('prontuario') || temInstCursos() || temEstMercado() || temEstFarmacia(); }
function agendaPor(id) { return instD.agendas.filter(function (a) { return a.id === id; })[0] || null; }
function podeAgendarNa(ag) { return ag && (ag.dono || (ag.tipo === 'pastoral' ? pode('agendaPastoral') : pode('instituto'))); }
/** Dados do Instituto ficam só na memória (nunca no armazenamento do aparelho): são dados sensíveis. */
function carregarInst(forcar) {
  if (!(pode('instituto') || pode('agendaPastoral') || pode('prontuario') || pode('institutoCursos'))) { instD.t = instD.t || Date.now(); return Promise.resolve(); }
  if (instD.carregando || (!forcar && instD.t && Date.now() - instD.t < 45000)) return Promise.resolve();
  if (cfg.token === 'supabase-v39' && window.G2_V39 && G2_V39.p1 && typeof G2_V39.p1.isRead === 'function' && !G2_V39.p1.isRead('instDados')) return Promise.resolve();   // módulo do Instituto ainda carregando: __gc.instRecarregar() refaz quando ele ficar pronto
  instD.carregando = true;
  return chamar('instDados', instD.periodo || {}).then(function (r) {   // INST-9: período maior quando a agenda navega além do padrão do servidor
    instD.agendas = r.agendas || []; instD.ags = r.agendamentos || []; instD.pac = r.pacientes || {}; instD.profissionais = r.profissionais || [];
    instD.perm = r.perm || {}; instD.elegiveis = r.elegiveis || []; instD.hoje = r.hoje || hoje(); instD.t = Date.now();
  }).catch(function (e) { toast(e.message, 5000); instD.t = Date.now(); })
    .then(function () { instD.carregando = false; if (['instituto', 'instagenda'].indexOf(cfg.aba) >= 0) render(); });
}
/* ── grade de horários ── */
function slotsDoDia(ag, iso) {
  var dow = parseData(iso).getDay(), dur = ag.duracaoMin || 30, out = [];
  if ((ag.bloqueios || []).indexOf(iso) >= 0) return out;
  (ag.horarios || []).filter(function (h) { return +h.dow === dow; }).forEach(function (h) {
    for (var m = minStr(h.ini); m !== null && m + dur <= minStr(h.fim); m += dur) { var x = hhmm(m); if (out.indexOf(x) < 0) out.push(x); }
  });
  return out.sort();
}
function atendDe(agId, iso) { return instD.ags.filter(function (a) { return a.agendaId === agId && a.data === iso; }); }
function ocupanteDe(ag, iso, hora) {
  var ini = minStr(hora), fim = ini + (ag.duracaoMin || 30);
  return atendDe(ag.id, iso).filter(function (a) { if (a.status === 'cancelado') return false; var s = minStr(a.hora), e = s + (+a.duracao || ag.duracaoMin || 30); return ini < e && s < fim; })[0] || null;
}
function passou(iso, hora) { return iso < hoje() || (iso === hoje() && minStr(hora) < agoraMin()); }
function livresDoDia(ag, iso) { return slotsDoDia(ag, iso).filter(function (h) { return !passou(iso, h) && !ocupanteDe(ag, iso, h); }); }
function proximosDias(n) { var out = [], d = parseData(hoje()); for (var i = 0; i < n; i++) { out.push(isoData(d)); d.setDate(d.getDate() + 1); } return out; }
/* INST-9: navegação por semana na agenda (semanas passadas e futuras). */
function somaDias(iso, n) { var d = parseData(iso); d.setDate(d.getDate() + n); return isoData(d); }
function inicioSemana(iso) { var d = parseData(iso); d.setDate(d.getDate() - d.getDay()); return isoData(d); }
function diasDesde(ini, n) { var out = []; for (var i = 0; i < n; i++) out.push(somaDias(ini, i)); return out; }
/** O servidor devolve, por padrão, de hoje-31 a hoje+120 dias. Fora disso, recarrega com o período da semana (sempre incluindo hoje). */
function instGarantirPeriodo(ini, fim) {
  var hj = hoje(), p = instD.periodo || { de: somaDias(hj, -31), ate: somaDias(hj, 120) };
  if (ini >= p.de && fim <= p.ate) return;
  var de = somaDias(hj, -31), ate = somaDias(hj, 120);
  instD.periodo = { de: ini < de ? somaDias(ini, -7) : de, ate: fim > ate ? somaDias(fim, 7) : ate };
  carregarInst(true);
}
function instIrSemana(v) {
  var n = +v || 0, ini = n === 0 ? inicioSemana(hoje()) : somaDias(instSel.ini || inicioSemana(hoje()), 7 * n);
  instSel.ini = ini;
  instSel.data = n === 0 ? hoje() : (instSel.data && instSel.data >= ini && instSel.data <= somaDias(ini, 6) ? instSel.data : ini);
  instGarantirPeriodo(ini, somaDias(ini, 6));
  render();
}
function proxLivre(ag) {
  var ds = proximosDias(60);
  for (var i = 0; i < ds.length; i++) { var l = livresDoDia(ag, ds[i]); if (l.length) return { data: ds[i], hora: l[0] }; }
  return null;
}
function rotDia(iso) { var d = parseData(iso); return DIAS[d.getDay()].slice(0, 3) + ' ' + pad(d.getDate()); }
function quandoRot(iso, hora) { var am = parseData(hoje()); am.setDate(am.getDate() + 1); return (iso === hoje() ? 'hoje' : iso === isoData(am) ? 'amanhã' : DIAS[parseData(iso).getDay()].toLowerCase() + ', ' + br(iso)) + (hora ? ' às ' + hora : ''); }
var ST_AT = { agendado: ['p-dour', 'agendado'], confirmado: ['p-verde', 'confirmado'], atendido: ['p-verde', 'atendido ✓'], faltou: ['p-vermelho', 'faltou'], cancelado: ['p-cinza', 'cancelado'] };
function pillAt(s) { var x = ST_AT[s] || ['p-cinza', s]; return '<span class="pill ' + x[0] + '">' + x[1] + '</span>'; }
function avatarInst(pc, nome, tam) {
  var est = tam ? 'width:' + tam + 'px;height:' + tam + 'px;font-size:' + Math.round(tam / 3) + 'px;margin:0 auto 8px;' : '';
  return pc && pc.foto ? '<img class="av" src="' + pc.foto + '" alt=""' + (est ? ' style="' + est + '"' : '') + '>' : '<div class="av" style="' + est + corAvatar(nome || '?') + '">' + ini(nome || '?') + '</div>';
}

/* ═════ especialidades e equipe ═════ */
var instFiltroEsp = '';
function espChave(a) { return a.tipo === 'pastoral' ? '__pastoral__' : (normalizar(a.especialidade || '') || 'geral'); }
function espNome(a) { return a.tipo === 'pastoral' ? 'Atendimento pastoral' : (String(a.especialidade || '').trim() || 'Atendimento geral'); }
/** Grupos: uma especialidade pode ter vários profissionais (cada um com a própria agenda). */
function gruposEsp(lista) {
  var g = {}, ordem = [];
  lista.forEach(function (a) {
    var k = espChave(a);
    if (!g[k]) { g[k] = { chave: k, nome: espNome(a), tipo: a.tipo, agendas: [] }; ordem.push(k); }
    g[k].agendas.push(a);
  });
  return ordem.map(function (k) { return g[k]; }).sort(function (x, y) { return (x.tipo === y.tipo ? 0 : x.tipo === 'saude' ? -1 : 1) || x.nome.localeCompare(y.nome, 'pt-BR'); });
}
function proxLivreGrupo(g) {
  var melhor = null;
  g.agendas.forEach(function (a) { if (!a.ativa) return; var p = proxLivre(a); if (p && (!melhor || (p.data + p.hora) < (melhor.data + melhor.hora))) melhor = p; });
  return melhor;
}
function profissionaisDe(lista) {
  var m = {}, ordem = [];
  lista.forEach(function (a) {
    var k = a.profissionalId || a.id;
    if (!m[k]) { m[k] = { id: a.profissionalId, nome: a.profissionalNome || '—', agendas: [] }; ordem.push(k); }
    m[k].agendas.push(a);
  });
  return ordem.map(function (k) { return m[k]; }).sort(function (x, y) { return x.nome.localeCompare(y.nome, 'pt-BR'); });
}
var ESPECIALIDADES_SUG = ['Clínica geral', 'Pediatria', 'Ginecologia', 'Cardiologia', 'Psicologia', 'Odontologia', 'Nutrição', 'Fisioterapia', 'Enfermagem', 'Oftalmologia', 'Dermatologia', 'Ortopedia', 'Fonoaudiologia', 'Serviço social'];

/* ═════ página inicial do Instituto ═════ */
function rInstituto() { if (!temInstSaude()) { var tb0 = instTabsLista()[0]; if (tb0 && tb0[0] !== 'instituto') { cfg.aba = tb0[0]; salvarCfg(); setTimeout(render, 0); return ''; } }
  if (!temInst()) return '<div class="g-empty">Sem acesso.</div>';
  carregarInst();
  if (!instD.t) return '<div class="g-card"><div class="g-empty">Carregando agendas…</div></div>';
  var h = '<div class="ini-ola" style="font-size:24px">Instituto</div><div class="ini-sub">Atendimentos de saúde, atendimento pastoral e ações sociais.</div>' + instTabs('instituto');
  var minhas = instD.agendas.filter(function (a) { return a.dono; }), hj = hoje();
  if (minhas.length) {
    var lista = instD.ags.filter(function (a) { return a.data === hj && a.status !== 'cancelado' && minhas.some(function (m) { return m.id === a.agendaId; }); }).sort(function (a, b) { return a.hora < b.hora ? -1 : 1; });
    var pend = lista.filter(function (a) { return a.status === 'agendado' || a.status === 'confirmado'; });
    h += heroCard('MINHA AGENDA · HOJE', lista.length ? lista.length + ' atendimento' + (lista.length > 1 ? 's' : '') : 'Nenhum atendimento hoje',
      pend.length ? 'Próximo: ' + esc(pend[0].hora) + (pend[0].pessoaNome ? ' · ' + esc(pend[0].pessoaNome) : '') : (lista.length ? 'Todos os atendimentos de hoje foram registrados.' : 'Aproveite para revisar sua agenda da semana.'),
      [['Abrir minha agenda', 'instAbrirAgenda', minhas[0].id, true]]);
    if (lista.length) h += '<div class="g-card lp">' + lista.map(function (a) { return linhaAtend(a, true); }).join('') + '</div>';
  }
  if ((instD.perm || {}).profissionalId && cfg.token === 'supabase-v39') {
    h += '<div class="big-cta" data-a="instPacAbrir"><div class="bi"><svg viewBox="0 0 24 24"><path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z"/><path d="M14 3v6h6M8 13h8M8 17h5"/></svg></div>' +
        '<div><b>Pacientes e prontuários</b><span>buscar paciente, imprimir e reimprimir receita (2ª via)</span></div></div>';
  }
  if (instD.agendas.some(podeAgendarNa)) {
    h += '<div class="big-cta" data-a="instNovoAg"><div class="bi"><svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="18" rx="3"/><path d="M16 2v4M8 2v4M3 10h18M12 14v4M10 16h4"/></svg></div>' +
      '<div><b>Agendar atendimento</b><span>escolha a especialidade, o profissional e o horário</span></div></div>';
  }
  var visiveis = instD.ags.filter(function (a) { return a.data === hj && a.status !== 'cancelado'; }).length;
  var livresHoje = instD.agendas.reduce(function (s2, a) { return s2 + (a.ativa ? livresDoDia(a, hj).length : 0); }, 0);
  var gr = gruposEsp(instD.agendas), nProf = profissionaisDe(instD.agendas).length;
  h += '<div class="stats">' + statCard('Atendimentos hoje', visiveis) + statCard('Horários livres hoje', livresHoje) +
    statCard('Especialidades', gr.length, nProf + (nProf === 1 ? ' profissional' : ' profissionais')) + statCard('Agendas ativas', instD.agendas.filter(function (a) { return a.ativa; }).length) + '</div>';
  h += blocoCursosHoje('inst'); // filtro por especialidade
  h += '<div class="sec sec-l"><span>Agendas</span>' + (instD.perm.admin ? '<a data-a="instAgendaForm" data-v="">+ Nova agenda</a>' : '') + '</div>';
  if (gr.length > 1) h += '<div class="chips"><button data-a="instFiltroEsp" data-v="" class="' + (!instFiltroEsp ? 'on' : '') + '">Todas <span>' + instD.agendas.length + '</span></button>' +
    gr.map(function (g) { return '<button data-a="instFiltroEsp" data-v="' + esc(g.chave) + '" class="' + (instFiltroEsp === g.chave ? 'on' : '') + '">' + esc(g.nome) + ' <span>' + g.agendas.length + '</span></button>'; }).join('') + '</div>';
  var mostrar = gr.filter(function (g) { return !instFiltroEsp || g.chave === instFiltroEsp; });
  h += mostrar.length ? mostrar.map(function (g) {
    var pg = proxLivreGrupo(g), n = g.agendas.length;
    return '<div class="espg"><div class="espt"><b>' + esc(g.nome) + '</b><span>' + n + (g.tipo === 'pastoral' ? ' pastor(a)' : (n > 1 ? ' profissionais' : ' profissional')) + (pg ? ' · próximo livre: ' + quandoRot(pg.data, pg.hora) : '') + '</span></div>' +
      g.agendas.slice().sort(function (a, b) { return (a.profissionalNome || '').localeCompare(b.profissionalNome || '', 'pt-BR'); }).map(function (a) {
        var l = livresDoDia(a, hj), nn = slotsDoDia(a, hj).length, pl = a.ativa ? proxLivre(a) : null;
        return '<div class="g-card agcard cl" data-a="instAbrirAgenda" data-v="' + esc(a.id) + '"><div class="agic ' + a.tipo + '"><svg viewBox="0 0 24 24">' + (a.tipo === 'pastoral' ? '<path d="M12 2v5M9.5 4.5h5"/><path d="M4 21V11l8-4 8 4v10"/><path d="M10 21v-5h4v5"/>' : IC_INST) + '</svg></div>' +
          '<div class="info"><div class="nm">' + esc(a.profissionalNome || a.nome) + (a.dono ? ' <span class="g-badge g-badge--success">você</span>' : '') + (a.ativa ? '' : ' <span class="g-badge g-badge--neutral">inativa</span>') + '</div>' +
          '<div class="sb">' + esc([String(a.nome).indexOf(a.profissionalNome || '\u0000') === 0 ? '' : a.nome, a.local, (a.duracaoMin || 30) + ' min'].filter(Boolean).join(' · ')) + '</div>' +
          '<div class="sb" style="margin-top:3px">' + (nn ? '<b style="color:' + (l.length ? 'var(--verde)' : 'var(--vermelho)') + '">' + l.length + ' livre(s) hoje</b> de ' + nn : 'sem atendimento hoje') + (pl ? ' · próximo: ' + quandoRot(pl.data, pl.hora) : '') + '</div></div><span style="color:var(--tx3);font-size:18px">›</span></div>';
      }).join('') + '</div>';
  }).join('') : '<div class="g-card"><div class="g-empty">Nenhuma agenda cadastrada' + (instD.perm.admin ? '. Toque em “+ Adicionar profissional”.' : '.') + '</div></div>';
  // equipe
  if (instD.perm.admin) {
    var eq = profissionaisDe(instD.agendas);
    (instD.profissionais || []).forEach(function (p0) { if (!eq.some(function (e) { return e.id === p0.id; })) eq.push({ id: p0.id, nome: p0.nome, agendas: [], esp: p0.especialidade }); });
    h += '<div class="sec sec-l"><span>Equipe — profissionais e pastores (' + eq.length + ')</span><a data-a="instProfForm">+ Adicionar profissional</a></div><div class="g-card lp">' +
      (eq.length ? eq.map(function (p) {
        return '<div class="row"><div class="av" style="' + corAvatar(p.nome) + '">' + ini(p.nome) + '</div><div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' +
          (p.agendas.length ? p.agendas.map(function (a) { return esc(espNome(a)); }).filter(function (v, i, arr) { return arr.indexOf(v) === i; }).join(' · ') : (p.esp ? esc(p.esp) + ' · ' : '') + '<b style="color:var(--vermelho)">sem agenda ainda</b>') + '</div></div>' +
          '<button class="g-btn g-btn--outline g-btn--sm" data-a="instAgendaProf" data-v="' + esc(p.id) + '" title="Outra especialidade ou local para este profissional">+ agenda</button></div>';
      }).join('') : '<div class="g-empty" style="padding:12px">Nenhum profissional ainda.</div>') + '</div>' +
      '<div style="font-size:11.5px;color:var(--tx3);margin:-4px 4px 6px;line-height:1.45">Cada profissional tem a <b>própria agenda</b> e é o único a ver os nomes dos pacientes. Várias especialidades? Cadastre quantos profissionais precisar — o agendamento já pergunta primeiro a especialidade.</div>';
  }
  // atalhos
  h += '<h2 class="g-section-title">Mais do Instituto</h2><div class="mods g-mods-auto">' +
    (instMostraNovoAtendido() ? '<button class="mod" data-a="instNovoAtendido"><span class="mi" style="background:var(--g-surface)!important;color:var(--g-danger)"><svg viewBox="0 0 24 24"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M19 8v6M22 11h-6"/></svg></span><span class="mn">Novo atendido</span></button>' : '') +
    (instD.perm && instD.perm.admin && cfg.token === 'supabase-v39' ? '<button class="mod" data-a="instIdentForm"><span class="mi" style="background:var(--g-surface)!important;color:var(--pri)"><svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 9h4M7 13h10M7 16h6"/></svg></span><span class="mn">Dados do Instituto</span></button>' : '') +
    (temEstMercado() ? '<button class="mod" data-a="aba" data-v="instmercado"><span class="mi" style="background:var(--g-surface)!important;color:var(--g-warning-ink)"><svg viewBox="0 0 24 24"><path d="M6 6h15l-1.5 9h-12z"/><path d="M6 6L5 3H2"/><circle cx="9" cy="20" r="1.5"/><circle cx="18" cy="20" r="1.5"/></svg></span><span class="mn">Mercado</span></button>' : '') +
    (temEstFarmacia() ? '<button class="mod" data-a="aba" data-v="instfarmacia"><span class="mi" style="background:var(--g-surface)!important;color:var(--g-success-ink)"><svg viewBox="0 0 24 24"><rect x="3" y="9" width="18" height="12" rx="2"/><path d="M8 9V6a4 4 0 0 1 8 0v3M12 12v6M9 15h6"/></svg></span><span class="mn">Farmácia</span></button>' : '') +
    (temInstCursos() ? '<button class="mod" data-a="aba" data-v="instcursos"><span class="mi" style="background:var(--g-surface)!important;color:var(--pri)"><svg viewBox="0 0 24 24">' + IC_CURSO + '</svg></span><span class="mn">Cursos</span></button>' : '') + '</div>';
  h += '<div class="g-card" style="font-size:11.5px;color:var(--tx2);line-height:1.55;background:var(--g-warning-soft)"><b>Privacidade:</b> o <b>nome</b> do paciente aparece para o profissional responsável pela agenda e para a <b>secretaria</b>. O <b>motivo</b> do atendimento, a ficha e o prontuário são só do profissional. ' +
    'Voluntários, pastor e master veem apenas “horário ocupado” e o protocolo. O <b>prontuário</b> (consultas, anamnese, receitas) é compartilhado só entre os profissionais de saúde que atendem o paciente; cada anotação pode ser marcada como <b>reservada</b>.</div>';
  return h;
}
/** Linha de atendimento. dono = true mostra o paciente (quando o servidor liberou o nome). */
function linhaAtend(a, destaque) {
  var ag = agendaPor(a.agendaId) || {}, pc = a.pessoaId ? instD.pac[a.pessoaId] : null, nome = a.pessoaNome;
  var pend = a.status === 'agendado' || a.status === 'confirmado';
  return '<div class="row' + (pc && ag.dono ? ' cl' : '') + '"' + (pc && ag.dono ? ' data-a="instAtender" data-v="' + esc(a.id) + '"' : '') + '>' +
    (nome ? avatarInst(pc, nome) : '<div class="av" style="background:var(--bg);color:var(--tx3)">' + esc(a.hora) + '</div>') +
    '<div class="info"><div class="nm">' + (nome ? esc(nome) : 'Horário ocupado') + '</div><div class="sb">' + esc(a.hora) + ' · ' + esc(a.codigo) + (destaque ? ' · ' + esc(ag.nome || '') : '') +
    (a.pessoaCodigo && nome ? ' · ' + esc(a.pessoaCodigo) : '') + (a.criadoPorNome ? ' · por ' + esc(pri(a.criadoPorNome)) : '') + '</div></div>' + pillAt(a.status) + '</div>';
}

/* ═════ detalhe de uma agenda (dias e horários) ═════ */
function rInstAgenda() {
  if (!temInst()) return '<div class="g-empty">Sem acesso.</div>';
  carregarInst();
  var ag = agendaPor(instSel.agenda);
  if (!instD.t) return '<div class="g-card"><div class="g-empty">Carregando…</div></div>';
  if (!ag) return '<div class="g-card"><div class="g-empty">Agenda não encontrada.</div></div>';
  // INST-9: semana de domingo a sábado, com navegação (antes: 21 dias a partir de hoje numa faixa com rolagem escondida)
  if (!instSel.ini) instSel.ini = inicioSemana(instSel.data || hoje());
  var dias = diasDesde(instSel.ini, 7), hjA = hoje();
  var sel = instSel.data && dias.indexOf(instSel.data) >= 0 ? instSel.data : (dias.indexOf(hjA) >= 0 ? hjA : dias[0]);
  instSel.data = sel;
  var h = '<div class="g-card" style="padding:14px 16px"><div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div style="min-width:0"><div style="font-size:11px;color:var(--tx3);font-weight:800;letter-spacing:.6px">' +
    (ag.tipo === 'pastoral' ? 'AGENDA PASTORAL' : 'AGENDA DE SAÚDE') + '</div><div style="font-size:18px;font-weight:800;margin-top:2px">' + esc(ag.nome) + '</div>' +
    '<div style="font-size:12.5px;color:var(--tx2);margin-top:2px">' + esc([ag.especialidade, ag.profissionalNome, ag.local, (ag.duracaoMin || 30) + ' min por atendimento'].filter(Boolean).join(' · ')) + '</div></div>' +
    (ag.dono ? '<span class="g-badge g-badge--success">minha agenda</span>' : '') + '</div>' +
    ((instD.perm.admin || ag.dono) ? '<div style="margin-top:10px"><button class="g-btn g-btn--outline g-btn--sm" data-a="instAgendaForm" data-v="' + esc(ag.id) + '">Editar agenda e horários</button></div>' : '') + '</div>';
  var ehSemanaAtual = dias.indexOf(hjA) >= 0;
  h += '<div class="semnav"><button class="g-btn g-btn--outline g-btn--sm" data-a="instSemana" data-v="-1" aria-label="Semana anterior">‹ Anterior</button>' +
    '<div class="semrot"><b>' + br(dias[0]) + ' a ' + brCompleto(dias[6]) + '</b>' + (ehSemanaAtual ? '<small>esta semana</small>' : '<a data-a="instSemana" data-v="0">voltar para hoje</a>') + '</div>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="instSemana" data-v="1" aria-label="Próxima semana">Próxima ›</button></div>';
  if (instD.carregando) h += '<div style="font-size:11.5px;color:var(--tx3);margin:2px 4px">Carregando atendimentos do período…</div>';
  h += '<div class="dstrip sem">' + dias.map(function (d) {
    var n = slotsDoDia(ag, d).length, l = livresDoDia(ag, d).length, nAt = atendDe(ag.id, d).filter(function (a) { return a.status !== 'cancelado'; }).length;
    var info = d < hjA ? (nAt ? nAt + ' atend.' : (n ? 'passou' : '—')) : (n ? (l ? l + ' livre' + (l > 1 ? 's' : '') : 'lotado') : '—');
    return '<button class="dch' + (d === sel ? ' on' : '') + (n || nAt ? '' : ' off') + (d === hjA ? ' hj' : '') + '" data-a="instDia" data-v="' + d + '"><small>' + DIAS[parseData(d).getDay()].slice(0, 3) + '</small><b>' + pad(parseData(d).getDate()) + '</b><i>' + info + '</i></button>';
  }).join('') + '</div>';
  var slots = slotsDoDia(ag, sel), ags = atendDe(ag.id, sel), fora = ags.filter(function (a) { return a.status !== 'cancelado' && slots.indexOf(a.hora) < 0; }), canc = ags.filter(function (a) { return a.status === 'cancelado'; });
  h += '<h2 class="g-section-title">' + DIAS[parseData(sel).getDay()] + ', ' + brCompleto(sel) + '</h2>';
  if (!slots.length && !fora.length) h += '<div class="g-card"><div class="g-empty">' + ((ag.bloqueios || []).indexOf(sel) >= 0 ? 'Dia sem atendimento (folga/feriado).' : 'Sem atendimento neste dia da semana.') + '</div></div>';
  else {
    h += '<div class="g-card lp">' + slots.map(function (hr) {
      var o = ocupanteDe(ag, sel, hr);
      if (!o) {
        var pas = passou(sel, hr), pode = podeAgendarNa(ag) && !pas && ag.ativa;
        return '<div class="row slot"><div class="av" style="background:var(--bg);color:var(--tx);font-size:12px">' + hr + '</div><div class="info"><div class="nm" style="color:' + (pas ? 'var(--tx3)' : 'var(--verde)') + '">' + (pas ? 'Encerrado' : 'Livre') + '</div></div>' +
          (pode ? '<button class="g-btn g-btn--secondary g-btn--sm" data-a="instAgendarSlot" data-v="' + esc(ag.id + '|' + sel + '|' + hr) + '">Agendar</button>' : '') + '</div>';
      }
      return linhaAtendSlot(o, ag, hr);
    }).join('') + fora.map(function (a) { return linhaAtendSlot(a, ag, a.hora); }).join('') + '</div>';
  }
  if (canc.length) h += '<div style="font-size:11.5px;color:var(--tx3);margin:6px 4px">' + canc.length + ' atendimento(s) cancelado(s) neste dia: ' + canc.map(function (a) { return esc(a.hora); }).join(', ') + '</div>';
  return h;
}
function linhaAtendSlot(a, ag, hr) {
  var pc = a.pessoaId ? instD.pac[a.pessoaId] : null, nome = a.pessoaNome, pend = a.status === 'agendado' || a.status === 'confirmado', hj = hoje();
  var bts = '';
  if (ag.dono && a.data <= hj && pend) bts += '<button class="g-btn g-btn--secondary g-btn--sm" data-a="instAtender" data-v="' + esc(a.id) + '">Atender</button><button class="g-btn g-btn--outline g-btn--sm" data-a="instStatusAt" data-v="' + esc(a.id + '|faltou') + '">Faltou</button>';
  else if (ag.dono && (a.status === 'atendido' || a.status === 'faltou')) bts += '<button class="g-btn g-btn--outline g-btn--sm" data-a="instAtender" data-v="' + esc(a.id) + '">Anotações</button>';
  if (podeAgendarNa(ag) && pend) {
    if (a.status === 'agendado') bts += '<button class="g-btn g-btn--outline g-btn--sm" data-a="instStatusAt" data-v="' + esc(a.id + '|confirmado') + '">Confirmar</button>';
    bts += '<button class="g-btn g-btn--outline g-btn--sm" data-a="instRemarcar" data-v="' + esc(a.id) + '">Remarcar</button><button class="g-btn g-btn--outline g-btn--sm" data-a="instStatusAt" data-v="' + esc(a.id + '|cancelado') + '" style="color:var(--vermelho)">Cancelar</button>';
  }
  return '<div class="slotb"><div class="row" style="border:none;padding-bottom:4px">' +
    (nome ? avatarInst(pc, nome) : '<div class="av" style="background:var(--g-warning-soft);color:var(--g-warning-ink);font-size:12px">' + esc(hr) + '</div>') +
    '<div class="info"><div class="nm">' + (nome ? esc(nome) : 'Horário ocupado') + ' <span style="color:var(--tx3);font-weight:600;font-size:12px">' + esc(a.hora) + '</span></div>' +
    '<div class="sb">' + esc(a.codigo) + (a.pessoaCodigo && nome ? ' · ' + esc(a.pessoaCodigo) : '') + (a.criadoPorNome ? ' · agendado por ' + esc(pri(a.criadoPorNome)) : '') + (a.motivo ? '<br><i>' + esc(String(a.motivo).slice(0, 90)) + '</i>' : '') + '</div></div>' + pillAt(a.status) + '</div>' +
    (bts ? '<div class="slotbt">' + bts + '</div>' : '') + '</div>';
}

/* ═════ fluxo de agendamento ═════ */
function instNovoAg(agId, data, hora) {
  var ag = agId ? agendaPor(agId) : null;
  instFl = { esp: ag ? espChave(ag) : '', agenda: agId || '', data: data || '', hora: hora || '', pessoa: null, motivo: '', autorizou: false, res: [], fim: null };
  instFluxo();
}
function instFluxo() {
  var f = instFl, ag = agendaPor(f.agenda), h = '<h2>Agendar atendimento</h2>';
  var disp = instD.agendas.filter(function (a) { return a.ativa && podeAgendarNa(a); }), gr = gruposEsp(disp);
  if (!f.esp && gr.length === 1) f.esp = gr[0].chave;                 // só uma especialidade: pula a escolha
  var grupo = gr.filter(function (g) { return g.chave === f.esp; })[0];
  if (grupo && !f.agenda && grupo.agendas.length === 1) { f.agenda = grupo.agendas[0].id; ag = agendaPor(f.agenda); }   // só um profissional: pula
  var chips = [];
  if (grupo && gr.length > 1) chips.push('<span class="g-badge g-badge--coral" data-a="instFlVoltar" data-v="esp" style="cursor:pointer">' + esc(grupo.nome) + ' ✎</span>');
  if (ag) chips.push('<span class="g-badge g-badge--coral" data-a="instFlVoltar" data-v="agenda" style="cursor:pointer">' + esc(ag.profissionalNome || ag.nome) + ' ✎</span>');
  if (f.data) chips.push('<span class="g-badge g-badge--coral" data-a="instFlVoltar" data-v="data" style="cursor:pointer">' + brCompleto(f.data) + ' ✎</span>');
  if (f.hora) chips.push('<span class="g-badge g-badge--coral" data-a="instFlVoltar" data-v="hora" style="cursor:pointer">' + esc(f.hora) + ' ✎</span>');
  if (f.pessoa) chips.push('<span class="g-badge g-badge--success" data-a="instFlVoltar" data-v="pessoa" style="cursor:pointer">' + esc(f.pessoa.nome) + ' ✎</span>');
  if (chips.length) h += '<div style="display:flex;flex-wrap:wrap;gap:5px;margin:6px 0 10px">' + chips.join('') + '</div>';
  if (f.fim) return instComprovante();
  if (!f.esp) {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">1. Qual especialidade?</div>' + (gr.length ? gr.map(function (g) {
      var pg = proxLivreGrupo(g), n = g.agendas.length;
      return '<div class="g-card cl" data-a="instFlEsp" data-v="' + esc(g.chave) + '" style="padding:12px 14px;box-shadow:none;background:var(--bg)"><b>' + esc(g.nome) + '</b><div class="sb" style="font-size:12px;color:var(--tx2)">' +
        n + (g.tipo === 'pastoral' ? ' pastor(a)' : (n > 1 ? ' profissionais' : ' profissional')) + (pg ? ' · próximo livre: ' + quandoRot(pg.data, pg.hora) : ' · sem horários livres') + '</div></div>';
    }).join('') : '<div class="g-empty">Nenhuma agenda disponível para você.</div>');
  } else if (!f.agenda) {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">2. ' + (grupo && grupo.tipo === 'pastoral' ? 'Com qual pastor(a)?' : 'Com qual profissional?') + '</div>' + grupo.agendas.map(function (a) {
      var pl = proxLivre(a);
      return '<div class="g-card cl" data-a="instFlAgenda" data-v="' + esc(a.id) + '" style="padding:12px 14px;box-shadow:none;background:var(--bg)"><b>' + esc(a.profissionalNome || a.nome) + '</b><div class="sb" style="font-size:12px;color:var(--tx2)">' +
        esc([a.local, (a.duracaoMin || 30) + ' min'].filter(Boolean).join(' · ')) + (pl ? ' · próximo livre: ' + quandoRot(pl.data, pl.hora) : ' · sem horários livres') + '</div></div>';
    }).join('');
  } else if (!f.data) {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">3. Qual dia?</div><div class="dstrip" style="flex-wrap:wrap">' + proximosDias(28).filter(function (d) { return slotsDoDia(ag, d).length; }).map(function (d) {
      var l = livresDoDia(ag, d).length;
      return '<button class="dch' + (l ? '' : ' off') + '" ' + (l ? 'data-a="instFlDia" data-v="' + d + '"' : 'disabled') + '><small>' + DIAS[parseData(d).getDay()].slice(0, 3) + '</small><b>' + pad(parseData(d).getDate()) + '</b><i>' + (l ? l + ' livre' + (l > 1 ? 's' : '') : 'lotado') + '</i></button>';
    }).join('') + '</div>';
  } else if (!f.hora) {
    var lv = livresDoDia(ag, f.data);
    h += '<div class="sb" style="font-size:13px;margin:6px 0">4. Qual horário? (' + DIAS[parseData(f.data).getDay()] + ')</div>' + (lv.length ? '<div class="hgrid">' + lv.map(function (x) { return '<button data-a="instFlHora" data-v="' + x + '">' + x + '</button>'; }).join('') + '</div>' : '<div class="g-empty">Sem horários livres neste dia.</div>');
  } else if (!f.pessoa) {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">5. Quem será atendido?</div><div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="fl-busca" placeholder="Nome ou telefone (mín. 3 letras)" autocomplete="off"></div>' +
      '<div id="fl-res">' + resultadosBusca(f.res) + '</div><button class="g-btn g-btn--outline" data-a="instNovoAtendido" data-v="fluxo" style="margin-top:8px">+ Cadastrar novo atendido</button>';
  } else {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">6. Confirmar</div>' +
      '<label>' + (ag.tipo === 'pastoral' ? 'Assunto (opcional — só o pastor vê)' : 'Motivo da consulta (opcional — só o profissional vê)') + '</label><textarea id="fl-motivo" rows="3" maxlength="1000" placeholder="Ex.: retorno, dor, primeira consulta…">' + esc(f.motivo) + '</textarea>' +
      (f.pessoa.autorizou === false ? '<label style="display:flex;gap:10px;align-items:flex-start;margin:10px 0 0;font-size:12.5px;color:var(--g-warning-ink)"><input type="checkbox" id="fl-aut" style="width:20px;height:20px;flex:0 0 20px"> <span>Confirmo que a pessoa <b>autorizou o uso dos dados</b> (LGPD) para este atendimento.</span></label>' : '') +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="instFlConfirmar">Agendar atendimento</button>';
  }
  h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
  if (ag && f.data && f.hora && !f.pessoa && $('fl-busca')) setTimeout(function () { try { $('fl-busca').focus(); } catch (e) {} }, 250);
}
function resultadosBusca(l) {
  if (!l || !l.length) return '<div style="font-size:12px;color:var(--tx3);padding:8px 2px">Digite para buscar. Se a pessoa ainda não tem cadastro, toque em “Cadastrar novo atendido”.</div>';
  return '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + l.map(function (x) {
    return '<div class="row cl" data-a="instFlPessoa" data-v="' + esc(x.id) + '"><div class="av" style="' + corAvatar(x.nome) + '">' + ini(x.nome) + '</div><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
      '<div class="sb">' + esc(x.codigo) + (x.bairro ? ' · ' + esc(x.bairro) : '') + (x.fone4 ? ' · tel. final ' + esc(x.fone4) : '') + '</div></div><span class="pill ' + (x.igreja ? 'p-dour' : 'p-cinza') + '">' + (x.igreja ? 'da igreja' : 'Instituto') + '</span></div>';
  }).join('') + '</div>';
}
function instBuscar(q, destino) {
  clearTimeout(instBuscaT);
  instBuscaT = setTimeout(function () {
    if (String(q).trim().length < 3) { destino([]); return; }
    chamar('instBuscarPessoa', { q: q }).then(function (r) { destino(r.itens || []); }).catch(function (e) { toast(e.message, 4000); });
  }, 350);
}
function instFlPessoa(id) {
  var x = (instFl.res || []).filter(function (r) { return r.id === id; })[0]; if (!x) return;
  instFl.pessoa = { id: x.id, nome: x.nome, codigo: x.codigo, autorizou: x.autorizou }; instFluxo();
}
function instFlConfirmar() {
  var f = instFl, motivo = $('fl-motivo') ? $('fl-motivo').value.trim() : f.motivo; f.motivo = motivo;
  var aut = $('fl-aut') ? $('fl-aut').checked : true;
  if (f.pessoa.autorizou === false && !aut) return toast('Confirme a autorização de uso dos dados.');
  carregando(true, 'Agendando...');
  chamar('instAgendar', { agendaId: f.agenda, data: f.data, hora: f.hora, pessoaId: f.pessoa.id, motivo: motivo, autorizou: f.pessoa.autorizou === false ? true : undefined }).then(function (r) {
    f.fim = r.comprovante; return carregarInst(true);
  }).then(function () { if (instFl && instFl.fim) instFluxo(); else instFluxo(); })
    .catch(function (e) { toast(e.message, 5000); carregarInst(true).then(function () { if (/ocupado|fora da agenda/i.test(e.message)) { f.hora = ''; instFluxo(); } }); })
    .then(function () { carregando(false); });
}
function textoComprovante(c) {
  var d = parseData(c.data);
  return '✅ *Atendimento agendado*\nProtocolo: ' + c.codigo + '\n' + c.agenda + (c.especialidade ? ' — ' + c.especialidade : '') + '\n📅 ' + DIAS[d.getDay()].toLowerCase() + ', ' + brCompleto(c.data) + ' às ' + c.hora +
    (c.local ? '\n📍 ' + c.local : '') + '\n👤 ' + c.pessoaNome + ' (' + c.pessoaCodigo + ')\n\nChegue 10 minutos antes e traga um documento. Se não puder vir, avise com antecedência. 🙏\n' + igrNome();
}
function instComprovante() {
  var c = instFl.fim;
  abrirModal('<div class="perfil" style="padding-top:2px"><div class="av" style="background:var(--verde);color:var(--g-on-ink);width:64px;height:64px;font-size:28px;margin:0 auto 8px">✓</div><h2>Agendado!</h2><p>Protocolo <b>' + esc(c.codigo) + '</b></p></div>' +
    '<div class="g-card kvs" style="background:var(--bg);box-shadow:none"><div class="kv"><span>Com</span><b>' + esc(c.agenda) + '</b></div><div class="kv"><span>Quando</span><b>' + DIAS[parseData(c.data).getDay()] + ', ' + brCompleto(c.data) + ' · ' + esc(c.hora) + '</b></div>' +
    (c.local ? '<div class="kv"><span>Local</span><b>' + esc(c.local) + '</b></div>' : '') + '<div class="kv"><span>Atendido</span><b>' + esc(c.pessoaNome) + '</b></div></div>' +
    etqAuto('inst_agendamento') + '<div class="gap"></div><button class="g-btn g-btn--primary" data-a="instCompartilhar">Enviar comprovante (WhatsApp)</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="instNovoAg">Novo agendamento</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Concluir</button>');
}
function instCompartilhar() {
  var t = textoComprovante(instFl.fim);
  if (navigator.share) navigator.share({ text: t }).catch(function () {});
  else window.open('https://wa.me/?text=' + encodeURIComponent(t), '_blank');
}
function instStatusAt(v) {
  var p = v.split('|'), id = p[0], st = p[1];
  var a = instD.ags.filter(function (x) { return x.id === id; })[0];
  if (st === 'cancelado') {
    if (cfg.token === 'supabase-v39') {
      return gPedirTexto({ texto: 'Cancelar o atendimento ' + (a ? a.codigo : '') + '? O horário volta a ficar livre.\nInforme o motivo (mín. 3 letras):', valor: '',   // PROMPT-1
        erro: function (v) { return v.trim().length < 3 ? 'Informe o motivo do cancelamento (mín. 3 letras).' : ''; } }).then(function (mc) {
        if (mc === null) return;
        instStatusEnviar(id, st, mc);
      });
    } else if (!confirm('Cancelar o atendimento ' + (a ? a.codigo : '') + '? O horário volta a ficar livre.')) return;
  }
  instStatusEnviar(id, st, '');
}
function instStatusEnviar(id, st, motivoCanc) {   // PROMPT-1: resto do instStatusAt(), depois do motivo
  if (st === 'faltou' && !confirm('Registrar falta?')) return;
  carregando(true, 'Salvando...');
  chamar('instStatus', { id: id, status: st, motivo: motivoCanc.trim() }).then(function () { toast(st === 'cancelado' ? 'Atendimento cancelado' : st === 'faltou' ? 'Falta registrada' : 'Atualizado ✓'); return carregarInst(true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}
function instRemarcarAbrir(id) {
  var a = instD.ags.filter(function (x) { return x.id === id; })[0], ag = a && agendaPor(a.agendaId); if (!a || !ag) return;
  instFl = { remarcar: id, agenda: ag.id, data: '', hora: '' }; instRemFluxo();
}
function instRemFluxo() {
  var f = instFl, ag = agendaPor(f.agenda), h = '<h2>Remarcar</h2><div class="sb" style="font-size:12.5px;color:var(--tx2)">' + esc(ag.nome) + '</div>';
  if (!f.data) h += '<div class="sb" style="font-size:13px;margin:10px 0 6px">Escolha o novo dia</div><div class="dstrip" style="flex-wrap:wrap">' + proximosDias(28).filter(function (d) { return livresDoDia(ag, d).length; }).map(function (d) {
    return '<button class="dch" data-a="instRemDia" data-v="' + d + '"><small>' + DIAS[parseData(d).getDay()].slice(0, 3) + '</small><b>' + pad(parseData(d).getDate()) + '</b><i>' + livresDoDia(ag, d).length + ' livres</i></button>'; }).join('') + '</div>';
  else h += '<div class="sb" style="font-size:13px;margin:10px 0 6px">' + DIAS[parseData(f.data).getDay()] + ', ' + brCompleto(f.data) + ' — escolha o horário</div><div class="hgrid">' + livresDoDia(ag, f.data).map(function (x) { return '<button data-a="instRemHora" data-v="' + x + '">' + x + '</button>'; }).join('') + '</div>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="instRemDia" data-v="" style="margin-top:8px">‹ outro dia</button>';
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function instRemConfirmar(hora) {
  carregando(true, 'Remarcando...');
  chamar('instRemarcar', { id: instFl.remarcar, data: instFl.data, hora: hora }).then(function () { fechar(); toast('Atendimento remarcado ✓'); return carregarInst(true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}

/* ═════ cadastro de atendido (base única) ═════ */
function instNovoAtendido(origem) {
  instCd = { igreja: null, res: [], origem: origem === 'fluxo' ? 'fluxo' : origem === 'curso' ? 'curso' : origem === 'estoque' ? 'estoque' : '' };
  fotoNovaP = null; fpAlvo = { pid: '', direto: false};
  instCdTela();
}
function instCdTela() {
  var c = instCd, h = '<h2>Cadastro de atendido</h2>';
  if (c.igreja === null) {
    h += '<div class="sb" style="font-size:13.5px;margin:8px 0 12px;line-height:1.5">A pessoa <b>já faz parte da igreja</b>? Se sim, vamos localizar o cadastro dela e vincular pelo código — sem duplicar.</div>' +
      '<div class="opt"><button class="g-btn g-btn--primary" data-a="instCdIgreja" data-v="1">Sim, é da igreja</button><button class="g-btn g-btn--outline" data-a="instCdIgreja" data-v="0">Não</button></div>';
  } else if (c.igreja === true) {
    h += '<div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="cd-busca" placeholder="Nome ou telefone" autocomplete="off"></div><div id="cd-res">' + resultadosBuscaCd(c.res) +
      '</div><button class="g-btn g-btn--outline g-btn--sm" data-a="instCdIgreja" data-v="0" style="margin-top:8px">Não encontrei — cadastrar como novo</button>';
  } else {
    h += '<div class="g-alert g-alert--warning" style="margin:6px 0 4px;font-size:12.5px">Pessoa <b>fora da igreja</b>: será criado um cadastro novo, com código próprio, visível só ao Instituto.</div>' + campoFotoPessoa('') +
      '<label>Nome completo *</label><input id="i-nome" autocomplete="off"><div class="g2"><div><label>WhatsApp</label><input id="i-fone" type="tel" inputmode="numeric" placeholder="(16) 99999-0000"></div>' +
      '<div><label>Nascimento</label><input id="i-nasc" type="date"></div></div><div class="g2"><div><label>Sexo</label><select id="i-sexo"><option value="">—</option><option>Feminino</option><option>Masculino</option></select></div><div>' + campoBairro('i', '', false, '') + '</div></div>' +
      '<label>Cidade</label><input id="i-cidade" value="' + esc(cidadeIgreja()) + '">' + camposConsent('i', null, '').replace('A pessoa autorizou o uso dos dados pela igreja?', 'A pessoa autorizou o uso dos dados e da imagem?') +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="instCdSalvar">Cadastrar atendido</button>';
  }
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function resultadosBuscaCd(l) {
  if (!l || !l.length) return '<div style="font-size:12px;color:var(--tx3);padding:8px 2px">Digite ao menos 3 letras do nome ou 4 dígitos do telefone.</div>';
  return '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + l.map(function (x) {
    return '<div class="row cl" data-a="instCdEscolher" data-v="' + esc(x.id) + '"><div class="av" style="' + corAvatar(x.nome) + '">' + ini(x.nome) + '</div><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
      '<div class="sb">' + esc(x.codigo) + (x.bairro ? ' · ' + esc(x.bairro) : '') + (x.fone4 ? ' · tel. final ' + esc(x.fone4) : '') + '</div></div><span class="pill ' + (x.igreja ? 'p-dour' : 'p-cinza') + '">' + (x.igreja ? 'da igreja' : 'Instituto') + '</span></div>';
  }).join('') + '</div>';
}
function instCdConcluir(p, msg) {
  toast(msg || 'Atendido vinculado ✓ ' + p.codigo, 4000);
  if (instCd && instCd.origem === 'fluxo' && instFl) { instFl.pessoa = { id: p.id, nome: p.nome, codigo: p.codigo, autorizou: p.autorizou !== false }; instCd = null; instFluxo(); }
  else if (instCd && instCd.origem === 'curso' && partInstCtx) { instCd = null; partInstNovo(p); } else if (instCd && instCd.origem === 'estoque' && estFl) { instCd = null; estFlPessoaNova(p); } else { instCd = null; fechar(); }
}
function instCdSalvar() {
  var v = function (id) { var e = $(id); return e ? e.value.trim() : ''; };
  if (v('i-nome').length < 3) return toast('Informe o nome completo.');
  var er = validarConsent('i', true); if (er) return toast(er, 4500);
  var d = { nome: v('i-nome'), fone: v('i-fone'), nasc: v('i-nasc'), sexo: v('i-sexo'), bairro: v('i-bairro'), cidade: v('i-cidade'), consentimento: 'Sim', responsavel: v('i-resp'), foto: fotoNovaP && fotoNovaP !== '__remover__' ? fotoNovaP : '' };
  carregando(true, 'Cadastrando...');
  chamar('instCriarPessoa', { pessoa: d }).then(function (r) {
    fotoNovaP = null; instCdConcluir(r.pessoa, r.existente ? 'Esta pessoa já estava cadastrada — vinculada pelo código ' + r.pessoa.codigo : 'Atendido cadastrado ✓ ' + r.pessoa.codigo);
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}

/* ═════ atendimento e prontuário (somente o profissional responsável) ═════ */
/* ═════ SYNC-V39-19 · atendimento: ficha do paciente + prontuário (consulta, anamnese, conduta, receita) + impressão/PDF ═════ */
var PRONT_ROT = {
  med: { q: 'Queixa principal', an: 'Anamnese — história atual, antecedentes, medicamentos em uso, alergias', ex: 'Exame físico e achados', av: 'Avaliação / hipótese diagnóstica', c: 'Conduta e recomendações', rc: 'Receita / prescrição', cm: 'Comentários e observações', rcTit: 'Receita / Prescrição' },
  psi: { q: 'Demanda / queixa', an: 'Anamnese e histórico', ex: 'Observações da sessão', av: 'Avaliação / formulação', c: 'Conduta e encaminhamentos', rc: 'Orientações ao paciente (opcional)', cm: 'Comentários e observações', rcTit: 'Orientações ao paciente' },
  past: { q: 'Assunto', an: null, ex: 'Anotações do atendimento', av: null, c: 'Encaminhamentos / próximos passos', rc: null, cm: null, rcTit: '' }
};
var PRONT_CAMPOS = [['q', 'queixa', 'pr-q', 2], ['an', 'anamnese', 'pr-an', 6], ['ex', 'exame', 'pr-ex', 4], ['av', 'avaliacao', 'pr-av', 2], ['c', 'conduta', 'pr-c', 3], ['rc', 'receita', 'pr-rc', 4], ['cm', 'comentarios', 'pr-cm', 2]];
var instPr = { id: '', modo: 'med', itens: [], atual: {}, clinico: true };
function instModoPr(ag) { return ag.tipo === 'pastoral' ? 'past' : /psic/i.test(ag.especialidade || '') ? 'psi' : 'med'; }
function instMostraNovoAtendido() { var p = instD.perm || {}; return !(cfg.token === 'supabase-v39' && p.profissionalId && !p.admin && !p.agenda); }
function instPrLer() {
  var o = { retorno: ($('pr-r') || {}).value || '', reservado: !!($('pr-res') && $('pr-res').checked) };
  PRONT_CAMPOS.forEach(function (c) { var e = $(c[2]); o[c[1]] = e ? e.value : ''; });
  return o;
}
function instAtender(id) {
  var a = instD.ags.filter(function (x) { return x.id === id; })[0], ag = a && agendaPor(a.agendaId), pc = a && instD.pac[a.pessoaId];
  if (!a || !ag || !ag.dono || !pc) return toast('Somente o profissional responsável abre este atendimento.');
  var modo = instModoPr(ag), v39 = cfg.token === 'supabase-v39';
  instPr = { id: a.id, modo: modo, itens: [], atual: {}, clinico: true, pc: pc, pessoaId: a.pessoaId };
  var quando = brCompleto(a.data) + (a.hora ? ' às ' + a.hora : '');
  abrirModal('<div class="perfil" style="padding-top:0"><div id="pr-foto" style="display:flex;justify-content:center">' + avatarInst(pc, pc.nome, 72) + '</div><h2 style="font-size:19px">' + esc(pc.nome) + '</h2>' +
    '<p>' + esc([pc.codigo, pc.idade !== null && pc.idade !== undefined ? pc.idade + ' anos' : '', pc.sexo, pc.bairro].filter(Boolean).join(' · ')) + '</p>' +
    '<div class="pills">' + pillAt(a.status) + '<span class="g-badge g-badge--neutral">consulta ' + esc(quando) + '</span>' + (pc.igreja ? '<span class="g-badge g-badge--coral">membro/visitante da igreja</span>' : '') + '</div></div>' +
    '<div id="pr-contato">' + instContatoHtml(pc.fone) + '</div>' +
    '<div class="g-alert g-alert--warning" style="margin:10px 0 4px;font-size:12px;line-height:1.45">\uD83D\uDD12 Prontuário <b>cifrado</b>. ' + (modo === 'past' ? 'As anotações pastorais ficam <b>somente com você</b>.' : 'Visível só para <b>profissionais de saúde</b> que atendem este paciente; secretaria, voluntários, pastor e master não têm acesso. Marque como <b>reservada</b> o que só você deve ver.') + '</div>' +
    (a.motivo ? '<div style="background:var(--bg);border-radius:12px;padding:9px 12px;font-size:12.5px;margin:8px 0"><b>Motivo informado no agendamento:</b><br>' + esc(a.motivo) + '</div>' : '') +
    '<div id="pr-corpo"><div class="g-empty" style="padding:14px">Abrindo o prontuário…</div></div>');
  var semPres = function (msg) {
    if (!$('pr-corpo')) return;
    $('pr-corpo').innerHTML = '<div class="g-alert g-alert--warning" style="font-size:12.5px;line-height:1.5">' + msg + '</div><div style="height:10px"></div>' +
      (a.data <= hoje() && a.status !== 'atendido' ? '<button class="g-btn g-btn--primary" data-a="instRegSalvar" data-v="' + esc(a.id + '|1') + '">Marcar como atendido</button><div class="gap"></div>' : '') +
      (a.data <= hoje() && (a.status === 'agendado' || a.status === 'confirmado') ? '<button class="g-btn g-btn--outline" data-a="instStatusAt" data-v="' + esc(a.id + '|faltou') + '" style="color:var(--vermelho)">Registrar falta</button><div class="gap"></div>' : '') +
      '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>';
  };
  if (v39 && !window.G2_PRONT) return semPres('<b>Módulo do prontuário não carregado.</b> Publique o arquivo <b>app_v39_inst_prontuario.js</b> (PRONT-2) e atualize a página. Por enquanto você registra só a presença do paciente.');
  instContatoCarregar(a.pessoaId); instFotoNaFicha(a.pessoaId, pc.nome);
  chamar('instProntuarioDe', { pessoaId: a.pessoaId }).then(function (r) {
    if (r.semProntuario) return semPres('<b>Prontuário ainda não liberado neste servidor.</b> As anotações só serão gravadas depois que a cifra for ativada (INST_S15). Por enquanto você registra a presença do paciente.');
    instPrDesenhar(a, ag, pc, r);
  }).catch(function (e) { if ($('pr-corpo')) $('pr-corpo').innerHTML = '<div class="g-alert g-alert--danger">' + esc(e.message) + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>'; });
}
/* foto do atendido: baixada pelo módulo do Instituto (só para quem pode ver: equipe do Instituto ou o profissional que atende) e guardada só na memória */
function instFotoNaFicha(pid, nome) {
  var I = window.G2_INST; if (!I || typeof I.fotoCarregar !== 'function' || !pid) return;
  I.fotoCarregar(pid).then(function (url) {
    var el = $('pr-foto'); if (!url || !el || instPr.pessoaId !== pid) return;
    el.innerHTML = avatarInst({ foto: url }, nome, 72);
  }).catch(function () {});
}
/* botões WhatsApp / Ligar com o telefone do cadastro (buscado no servidor, só para o profissional que atende o paciente) */
function instContatoHtml(f) {
  var d = fone(f); if (!d) return '';
  return '<div class="qas" style="grid-template-columns:1fr 1fr"><a class="qa" target="_blank" rel="noopener" href="https://wa.me/' + (d.length <= 11 ? '55' : '') + d + '"><span>WhatsApp</span></a><a class="qa" href="tel:' + d + '"><span>Ligar</span></a></div>';
}
function instContatoCarregar(pid) {
  if (cfg.token !== 'supabase-v39' || !pid) return;
  v39RpcApp('v39_inst_patient_contact', { p_church_id: cfg.usuario && cfg.usuario.igrejaId, p_person: pid }).then(function (r) {
    var el = $('pr-contato'); if (!el || instPr.pessoaId !== pid) return;
    var f = r && r.fone; if (!f) return;
    if (instPr.pc) instPr.pc.fone = f;
    el.innerHTML = instContatoHtml(f);
  }).catch(function (e) { console.warn('[2Gather][instituto] telefone do paciente (rode INST_S19):', e && (e.message || e)); });
}
function instModoItem(e) { if (e && e.modo) return e.modo; if (!instPr.clinico) return 'past'; return /psic/i.test((e && e.especialidade) || '') ? 'psi' : 'med'; }
function instPrCardHist(e, i) {
  var R = PRONT_ROT[instModoItem(e)];
  var linhas = PRONT_CAMPOS.map(function (c) { return e[c[1]] && R[c[0]] ? '<div style="font-size:12.5px;margin-top:4px;white-space:pre-line"><b>' + esc(R[c[0]].split(' — ')[0]) + ':</b> ' + esc(e[c[1]]) + '</div>' : ''; }).join('');
  var temRec = !!String(e.receita || '').trim() && R.rc;
  return '<div class="g-card" style="box-shadow:none;background:var(--bg);padding:10px 12px"><div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap"><span style="font-size:12px;color:var(--tx3);font-weight:800">' + brCompleto(e.data) + (e.hora ? ' · ' + esc(e.hora) : '') + '</span>' +
    '<span class="pill ' + (e.meu ? 'p-verde' : 'p-cinza') + '">' + (e.meu ? 'você' : esc(e.profissional || 'outro profissional')) + (e.especialidade && !e.meu ? ' · ' + esc(e.especialidade) : '') + '</span>' +
    (e.reservado ? '<span class="g-badge g-badge--coral">reservada</span>' : '') + '</div>' + linhas +
    (e.retorno ? '<div style="font-size:12px;color:var(--tx2);margin-top:4px">Retorno sugerido: ' + brCompleto(e.retorno) + '</div>' : '') +
    '<div style="margin-top:6px;display:flex;gap:6px;flex-wrap:wrap"><button class="g-btn g-btn--outline g-btn--sm" data-a="instPrImprimir" data-v="h|' + i + '">Imprimir / PDF</button>' +
    (e.meu && temRec ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="instPrImprimir" data-v="r|' + i + '">Reimprimir ' + (R.rcTit && /orienta/i.test(R.rcTit) ? 'orientações' : 'receita') + ' (2ª via)</button>' : '') + '</div></div>';
}
function instPrDesenhar(a, ag, pc, r) {
  var R = PRONT_ROT[instPr.modo], itens = r.itens || [], atual = itens.filter(function (e) { return e.agendamentoId === a.id; })[0] || {}, hist = itens.filter(function (e) { return e.agendamentoId !== a.id; });
  instPr.itens = hist; instPr.atual = atual; instPr.clinico = r.clinico !== false;
  if (r.invalidos) setTimeout(function () { toast(r.invalidos + ' registro(s) antigo(s) não puderam ser abertos (integridade). Avise o administrador.', 7000); }, 300);
  var podeMarcar = a.data <= hoje() && a.status !== 'atendido';
  var campo = function (c) {
    if (!R[c[0]]) return '';
    return '<label>' + esc(R[c[0]]) + '</label><textarea id="' + c[2] + '" rows="' + c[3] + '" maxlength="6000">' + esc(atual[c[1]] || '') + '</textarea>';
  };
  var f = '<div style="background:var(--bg);border-radius:12px;padding:8px 12px;font-size:12.5px;margin:4px 0 2px"><b>Data da consulta:</b> ' + esc(brCompleto(a.data) + (a.hora ? ' às ' + a.hora : '')) + ' · <b>Profissional:</b> ' + esc((ag.profissionalNome || '') + (ag.especialidade ? ' (' + ag.especialidade + ')' : '')) + '</div>' +
    PRONT_CAMPOS.map(campo).join('') +
    '<label>Retorno sugerido em</label><input id="pr-r" type="date" value="' + esc(atual.retorno || '') + '">' +
    (instPr.modo !== 'past' ? '<label style="display:flex;gap:8px;align-items:center;margin-top:10px;font-size:12.5px"><input type="checkbox" id="pr-res" style="width:auto"' + (atual.reservado ? ' checked' : '') + '><span><b>Reservada</b>: só eu vejo esta anotação' + (instPr.modo === 'psi' ? ' <span style="color:var(--tx3)">(recomendado para sessões de psicologia)</span>' : '') + '</span></label>' : '') +
    '<div style="height:12px"></div>' + (podeMarcar ? '<button class="g-btn g-btn--primary" data-a="instRegSalvar" data-v="' + esc(a.id + '|1') + '">Salvar e marcar como atendido</button><div class="gap"></div>' : '') +
    '<button class="g-btn ' + (a.status === 'atendido' ? 'g-btn--primary' : 'g-btn--outline') + '" data-a="instRegSalvar" data-v="' + esc(a.id + '|0') + '">Salvar anotações</button><div class="gap"></div>' +
    '<div style="display:grid;grid-template-columns:1fr' + (R.rc ? ' 1fr' : '') + ';gap:8px"><button class="g-btn g-btn--outline" data-a="instPrImprimir" data-v="atual">Imprimir / PDF da consulta</button>' + (R.rc ? '<button class="g-btn g-btn--outline" data-a="instPrImprimir" data-v="receita">Imprimir ' + esc(instPr.modo === 'psi' ? 'orientações' : 'receita') + '</button>' : '') + '</div>' +
    (a.data <= hoje() && (a.status === 'agendado' || a.status === 'confirmado') ? '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="instStatusAt" data-v="' + esc(a.id + '|faltou') + '" style="color:var(--vermelho)">Registrar falta</button>' : '') +
    '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>';
  var h = '<div class="chips" role="tablist" style="margin:6px 0"><button type="button" role="tab" data-a="instPrTab" data-v="nova" class="on">Consulta de hoje</button><button type="button" role="tab" data-a="instPrTab" data-v="hist">Prontuário · ' + hist.length + '</button></div>' +
    '<div id="pr-nova">' + f + '</div>' +
    '<div id="pr-hist" class="hide">' + (hist.length
      ? '<div class="sb" style="font-size:12px;color:var(--tx2);margin:2px 0 8px">Consultas anteriores deste paciente' + (instPr.clinico ? ' feitas por profissionais de saúde do Instituto' : ' feitas por você') + ', da mais recente para a mais antiga.</div>' +
        '<button class="g-btn g-btn--primary" data-a="instPrImprimir" data-v="tudo" style="margin-bottom:8px">Imprimir / salvar PDF do prontuário completo</button>' + hist.map(function (e, i) { return instPrCardHist(e, i, R); }).join('')
      : '<div class="g-empty" style="padding:14px">Nenhuma consulta anterior registrada.</div>') +
    '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button></div>';
  if ($('pr-corpo')) $('pr-corpo').innerHTML = h;
}
function instPrTab(v) {
  var n = $('pr-nova'), hh = $('pr-hist'); if (!n || !hh) return;
  n.classList.toggle('hide', v !== 'nova'); hh.classList.toggle('hide', v !== 'hist');
  [].forEach.call(document.querySelectorAll('[data-a="instPrTab"]'), function (b) { var on = b.getAttribute('data-v') === v; b.classList.toggle('on', on); b.setAttribute('aria-selected', on ? 'true' : 'false'); });
}
/* ═════ SYNC-V39-20 · documentos com a identidade do INSTITUTO, registro profissional, 2ª via e tela "Pacientes e prontuários" ═════ */
var instCtxCache = null, instDicaIdent = false, instDicaReg = false;
function instTemPront2() { return !!(window.G2_PRONT && window.G2_PRONT.v2); }
function instCtxImpressao(forcar) {
  if (instCtxCache && !forcar && Date.now() - instCtxCache.t < 120000) return Promise.resolve(instCtxCache.d);
  return chamar('instImpressaoCtx', {}).then(function (r) { instCtxCache = { t: Date.now(), d: r }; return r; })
    .catch(function () { return { identidade: null, meuProfissionalId: '', registros: {}, semModulo: true }; });
}
function instEnderecoDoc(i) {
  var rua = [i.rua, i.numero].filter(Boolean).join(', ') + (i.complemento ? ' - ' + i.complemento : '');
  return [rua, i.bairro, [i.cidade, i.cep ? 'CEP ' + i.cep : ''].filter(Boolean).join(' · ')].filter(Boolean).join(' · ');
}
function instViaTxt(n) { return n > 1 ? n + 'ª via' : ''; }
function instPrBlocos(R, e) {
  var out = [];
  PRONT_CAMPOS.forEach(function (c) { if (R[c[0]] && String(e[c[1]] || '').trim()) out.push([R[c[0]].split(' — ')[0], e[c[1]]]); });
  if (e.retorno) out.push(['Retorno sugerido em', brCompleto(e.retorno)]);
  return out;
}
/** tipo: receita | consulta | prontuario. ident = dados do INSTITUTO. assinante = {nome, especialidade, registro}. */
function instPrDoc(tipo, pc, consultas, ident, via, assinante) {
  var css = 'body{font:13px/1.5 Arial,Helvetica,sans-serif;color:#111;margin:0;padding:22px}h1{font-size:18px;margin:0}.top{display:flex;align-items:center;gap:14px;border-bottom:2px solid #111;padding-bottom:10px;margin-bottom:10px}' +   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
    '.top img{max-height:64px;max-width:170px;object-fit:contain}.top .id{flex:1}.top .id b{font-size:16px;display:block}.sm{font-size:11px;color:var(--g-muted)}.tit{display:flex;justify-content:space-between;align-items:center;gap:10px;margin:6px 0 10px}' +   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
    '.via{border:2px solid #111;border-radius:6px;padding:2px 10px;font-weight:800;font-size:12px;text-transform:uppercase;letter-spacing:.5px}' +   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
    '.pac{background:#f3f4f6;padding:8px 10px;border-radius:6px;margin-bottom:10px}.cons{margin-bottom:16px;page-break-inside:avoid}.cons h2{font-size:14px;margin:0 0 4px;border-bottom:1px solid #999;padding-bottom:3px}' +   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
    '.sec{margin:7px 0}.sec b{display:block;font-size:10.5px;text-transform:uppercase;letter-spacing:.3px;color:#444}.sec div{white-space:pre-wrap}' +   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
    '.ass{margin-top:48px;width:300px;border-top:1px solid #111;padding-top:4px;font-size:11.5px}.rod{margin-top:22px;font-size:10px;color:#666;border-top:1px solid #ccc;padding-top:6px;line-height:1.5}@page{margin:12mm}';   // ds-exception: documento impresso (receita/prontuário) em preto e branco, fora do app
  var nomeI = (ident && ident.nome) || 'Instituto', quem = ((typeof eu === 'function' && eu().nome) || '').trim();
  var linhas = [];
  if (ident && ident.razaoSocial && ident.razaoSocial !== nomeI) linhas.push(ident.razaoSocial);
  if (ident && ident.cnpj) linhas.push('CNPJ ' + ident.cnpj);
  var l2 = ident ? instEnderecoDoc(ident) : '', l3 = ident ? [ident.telefone, ident.email].filter(Boolean).join(' · ') : '';
  var R0 = PRONT_ROT[instModoItem(consultas[0] || {})];
  var titulo = tipo === 'receita' ? (R0.rcTit || 'Receita') : tipo === 'prontuario' ? 'Prontuário' : 'Consulta · Prontuário';
  var h = '<!doctype html><html><head><meta charset="utf-8"><title>' + esc(titulo + ' · ' + pc.nome) + '</title><style>' + css + '</style></head><body>' +
    '<div class="top">' + (ident && ident.logo ? '<img src="' + esc(ident.logo) + '" alt="">' : '') + '<div class="id"><b>' + esc(nomeI) + '</b>' +
      (linhas.length ? '<div class="sm">' + esc(linhas.join(' · ')) + '</div>' : '') + (l2 ? '<div class="sm">' + esc(l2) + '</div>' : '') + (l3 ? '<div class="sm">' + esc(l3) + '</div>' : '') + '</div></div>' +
    '<div class="tit"><h1>' + esc(titulo) + '</h1>' + (via > 1 ? '<span class="via">' + esc(instViaTxt(via)) + ' · reimpressa em ' + esc(brCompleto(hoje())) + '</span>' : '<span class="sm">Emitido em ' + esc(brCompleto(hoje())) + '</span>') + '</div>' +
    '<div class="pac"><b>' + esc(pc.nome) + '</b><div class="sm">' + esc([pc.codigo ? 'Cód. ' + pc.codigo : '', pc.idade !== null && pc.idade !== undefined ? pc.idade + ' anos' : '', pc.sexo].filter(Boolean).join(' · ')) + '</div></div>';
  consultas.forEach(function (c) {
    var R = PRONT_ROT[instModoItem(c)];
    h += '<div class="cons"><h2>Consulta de ' + esc(brCompleto(c.data) + (c.hora ? ' às ' + c.hora : '')) + '</h2><div class="sm">' + esc([c.profissional, c.especialidade].filter(Boolean).join(' · ')) + '</div>';
    (tipo === 'receita' ? [[R.rcTit || 'Receita', c.receita]] : instPrBlocos(R, c)).forEach(function (b) { if (String(b[1] || '').trim()) h += '<div class="sec"><b>' + esc(b[0]) + '</b><div>' + esc(b[1]) + '</div></div>'; });
    h += '</div>';
  });
  var a = assinante || {};
  h += '<div class="ass"><b>' + esc(a.nome || 'Profissional responsável') + '</b>' + (a.especialidade ? '<br>' + esc(a.especialidade) : '') + '<br>' +
    (a.registro ? 'Registro profissional: <b>' + esc(a.registro) + '</b>' : 'Registro profissional: ________________') + '<br><span class="sm">Assinatura e carimbo</span></div>' +
    '<div class="rod">' + esc(nomeI) + (ident && ident.cnpj ? ' · CNPJ ' + esc(ident.cnpj) : '') + (l3 ? ' · ' + esc(l3) : '') + '<br>Documento confidencial — dados de saúde protegidos pela LGPD. Impresso por ' + esc(quem || 'usuário') + ' em ' + esc(brCompleto(hoje())) + (via > 1 ? ' (' + esc(instViaTxt(via)) + ')' : '') + '. Não compartilhe.</div></body></html>';
  return h;
}
function instImprimirHtml(html) {
  try {
    var f = document.createElement('iframe'); f.setAttribute('aria-hidden', 'true'); f.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0';
    document.body.appendChild(f);
    var d = f.contentWindow.document; d.open(); d.write(html); d.close();
    setTimeout(function () { try { f.contentWindow.focus(); f.contentWindow.print(); } catch (e) { toast('Não foi possível abrir a impressão neste aparelho.', 5000); } setTimeout(function () { if (f.parentNode) f.parentNode.removeChild(f); }, 90000); }, 600);
  } catch (e) { toast('Não foi possível abrir a impressão neste aparelho.', 5000); }
}
/** Registra a impressão no servidor (e recebe o nº da via), monta o documento do Instituto e abre a impressão / Salvar como PDF. */
function instImprimirDoc(tipo, consultas, o) {
  o = o || {}; var pc = instPr.pc; if (!pc || !consultas.length) return;
  carregando(true, 'Preparando o documento...');
  instCtxImpressao().then(function (ctx) {
    var log = chamar('instImpressaoLog', { pessoaId: instPr.pessoaId, agendamentoId: o.agendamentoId || '', tipo: tipo })
      .catch(function (e) { if (e && e.code === 'V39_ACTION_NOT_MAPPED') return { via: 1, semLog: true }; throw e; });
    return log.then(function (lg) { return { ctx: ctx, via: Number(lg.via || 1) }; });
  }).then(function (x) {
    var ctx = x.ctx, ident = ctx.identidade, a;
    if (tipo === 'prontuario') {
      var meu = (instD.profissionais || []).filter(function (p) { return p.id === ctx.meuProfissionalId; })[0] || {};
      a = { nome: meu.nome, especialidade: meu.especialidade, registro: (ctx.registros || {})[ctx.meuProfissionalId] || '' };
    } else {
      var c0 = consultas[0]; a = { nome: c0.profissional, especialidade: c0.especialidade, registro: (ctx.registros || {})[c0.profissionalId] || '' };
    }
    carregando(false);
    instImprimirHtml(instPrDoc(tipo, pc, consultas, ident, x.via, a));
    if (x.via > 1) toast(instViaTxt(x.via) + ' — a reimpressão ficou registrada.', 4500);
    else if (!ident && !ctx.semModulo && !instDicaIdent) { instDicaIdent = true; setTimeout(function () { toast('Os dados do Instituto ainda não foram cadastrados: o documento sai só com o nome “Instituto”. A gerência cadastra em Instituto › Dados do Instituto.', 7000); }, 900); }
    else if (!a.registro && ctx.meuProfissionalId && !instDicaReg && (!consultas[0] || consultas[0].profissionalId === ctx.meuProfissionalId || tipo === 'prontuario')) { instDicaReg = true; setTimeout(function () { toast('Informe seu CRM/CRP em Pacientes e prontuários › Meu registro profissional para sair na assinatura.', 7000); }, 900); }
  }).catch(function (e) { carregando(false); toast((e && e.message) || 'Não foi possível preparar o documento.', 6000); });
}
function instPrImprimir(v) {
  var pc = instPr.pc; if (!pc) return;
  var a = instPr.id ? instD.ags.filter(function (x) { return x.id === instPr.id; })[0] : null, ag = a && agendaPor(a.agendaId);
  var base = a && ag ? { data: a.data, hora: a.hora, profissionalId: ag.profissionalId, profissional: ag.profissionalNome, especialidade: ag.especialidade, modo: instPr.modo, meu: true } : null;
  var form = function () { return Object.assign({}, base, instPrLer()); };
  if (v === 'receita') {
    if (!base) return; var c1 = form(); if (!String(c1.receita || '').trim()) return toast('Escreva a receita antes de imprimir.');
    return instImprimirDoc('receita', [c1], { agendamentoId: instPr.id });
  }
  if (v === 'atual') {
    if (!base) return; var c2 = form(); if (!instPrBlocos(PRONT_ROT[instPr.modo], c2).length) return toast('Preencha a consulta antes de imprimir.');
    return instImprimirDoc('consulta', [c2], { agendamentoId: instPr.id });
  }
  if (v === 'tudo') {
    var l = [], c3 = base ? form() : null; if (c3 && instPrBlocos(PRONT_ROT[instPr.modo], c3).length) l.push(c3);
    instPr.itens.forEach(function (e) { l.push(e); });
    if (!l.length) return toast('Não há consultas para imprimir.');
    return instImprimirDoc('prontuario', l, {});
  }
  var m = String(v).match(/^([hr])\|(\d+)$/), e = m && instPr.itens[+m[2]]; if (!e) return;
  if (m[1] === 'r') { if (!String(e.receita || '').trim()) return toast('Esta consulta não tem receita.'); return instImprimirDoc('receita', [e], { agendamentoId: e.agendamentoId }); }
  instImprimirDoc('consulta', [e], { agendamentoId: e.agendamentoId });
}
/* ── tela "Pacientes e prontuários" (profissionais de saúde): buscar, abrir o prontuário, imprimir e reimprimir (2ª via) ── */
var instPac = { q: '', itens: null, carregando: false, erro: '', semSql: false }, instPacT = null;
function carregarInstPac(q) {
  instPac.carregando = true;
  return chamar('instPacientes', { q: q || '' }).then(function (r) { instPac.itens = r.itens || []; instPac.semSql = !!r.semSql; instPac.erro = ''; })
    .catch(function (e) { instPac.erro = e.message; instPac.itens = []; })
    .then(function () { instPac.carregando = false; if (cfg.aba === 'instpac') pintarInstPac(); });
}
function instPacLinhas() {
  if (instPac.carregando && !instPac.itens) return '<div class="g-empty" style="padding:14px">Carregando…</div>';
  if (instPac.erro) return '<div class="g-alert g-alert--danger">' + esc(instPac.erro) + '</div>';
  if (instPac.semSql) return '<div class="g-alert g-alert--warning" style="font-size:12.5px;line-height:1.5"><b>Falta rodar o INST_S18 no Supabase</b> para listar os pacientes aqui.</div>';
  var l = instPac.itens || [];
  if (!l.length) return '<div class="g-empty" style="padding:14px">' + (instPac.q ? 'Nenhum paciente com esta busca.' : 'Você ainda não tem pacientes atendidos.') + '</div>';
  return '<div class="g-card lp">' + l.map(function (x) {
    var id = idadeDe({ nasc: x.nasc });
    return '<div class="row cl" data-a="instPacVer" data-v="' + esc(x.pessoaId) + '"><div class="av" style="' + corAvatar(x.nome) + '">' + ini(x.nome) + '</div><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
      '<div class="sb">' + esc([x.codigo, id !== null ? id + ' anos' : '', x.atendimentos + (x.atendimentos === 1 ? ' atendimento' : ' atendimentos'), x.ultimo ? 'último ' + br(String(x.ultimo).slice(0, 10)) : ''].filter(Boolean).join(' · ')) + '</div></div><span style="color:var(--tx3);font-size:18px">›</span></div>';
  }).join('') + '</div>';
}
function pintarInstPac() { var el = $('ip-lista'); if (el) el.innerHTML = instPacLinhas(); }
function instPintarReg() {
  var p = instD.perm || {};
  instCtxImpressao().then(function (ctx) {
    var el = $('ip-reg'); if (!el) return;
    var reg = (ctx.registros || {})[p.profissionalId];
    el.innerHTML = '<div class="g-card" style="display:flex;gap:10px;align-items:center;padding:12px 14px"><div style="flex:1;min-width:0"><b style="font-size:13.5px">Meu registro profissional (CRM, CRP…)</b><div class="sb" style="font-size:12.5px">' +
      (reg ? esc(reg) + ' · sai na assinatura da receita' : '<span style="color:var(--vermelho)">não informado — a assinatura sai com linha em branco</span>') + '</div></div><button class="g-btn g-btn--outline g-btn--sm" data-a="instRegProfForm">' + (reg ? 'Alterar' : 'Informar') + '</button></div>' +
      (!ctx.identidade && !ctx.semModulo ? '<div class="g-alert g-alert--warning" style="font-size:12px;line-height:1.5;margin-bottom:8px">Os <b>dados do Instituto</b> (logo, CNPJ, endereço) ainda não foram cadastrados: os documentos saem só com o nome “Instituto”. A gerência cadastra em <b>Instituto › Dados do Instituto</b>.</div>' : '') +
      (ctx.semSql ? '<div class="g-alert g-alert--warning" style="font-size:12px;line-height:1.5;margin-bottom:8px">Falta rodar o <b>INST_S18</b> no Supabase para os documentos do Instituto, o registro profissional e a 2ª via.</div>' : '');
  });
}
function rInstPac() {
  if (!temInst()) return '<div class="g-empty">Sem acesso.</div>';
  carregarInst();
  var h = '<div class="ini-ola" style="font-size:22px">Pacientes e prontuários</div><div class="ini-sub">Pacientes que você atende ou já atendeu. Abra o prontuário, imprima e reimprima a receita (2ª via).</div>';
  if (!instD.t) return h + '<div class="g-card"><div class="g-empty">Carregando…</div></div>';
  if (!(instD.perm || {}).profissionalId) return h + '<div class="g-card"><div class="g-empty">Esta tela é só para profissionais de saúde cadastrados no Instituto.</div></div>';
  if (!instTemPront2()) return h + '<div class="g-alert g-alert--warning" style="font-size:12.5px;line-height:1.5"><b>Módulo do prontuário desatualizado.</b> Publique o <b>app_v39_inst_prontuario.js (PRONT-2)</b> e atualize a página.</div>';
  if (!instPac.itens && !instPac.carregando) carregarInstPac(instPac.q);
  setTimeout(instPintarReg, 0);
  return h + '<div id="ip-reg"></div><div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="ip-busca" placeholder="Buscar pelo nome ou código do paciente" value="' + esc(instPac.q) + '" autocomplete="off"></div>' +
    '<div id="ip-lista">' + instPacLinhas() + '</div>' +
    '<div class="g-card" style="font-size:11.5px;color:var(--tx2);line-height:1.55;background:var(--g-warning-soft)"><b>Privacidade:</b> a lista é só dos <b>seus</b> pacientes. A <b>receita</b> só é reimpressa por quem fez o atendimento; a 2ª via sai marcada e cada impressão fica registrada.</div>';
}
function instPacVer(pid) {
  var x = (instPac.itens || []).filter(function (i) { return i.pessoaId === pid; })[0]; if (!x) return;
  var pc = { nome: x.nome, codigo: x.codigo, idade: idadeDe({ nasc: x.nasc }), sexo: v39Sexo(x.sexo), bairro: '', foto: '' };
  instPr = { id: '', modo: 'med', itens: [], atual: {}, clinico: true, pc: pc, pessoaId: pid };
  abrirModal('<div class="perfil" style="padding-top:0"><div id="pr-foto" style="display:flex;justify-content:center">' + avatarInst(null, pc.nome, 72) + '</div><h2 style="font-size:19px">' + esc(pc.nome) + '</h2><p>' + esc([pc.codigo, pc.idade !== null && pc.idade !== undefined ? pc.idade + ' anos' : '', pc.sexo].filter(Boolean).join(' · ')) + '</p></div><div id="pr-contato"></div>' +
    '<div class="g-alert g-alert--warning" style="margin:10px 0 4px;font-size:12px;line-height:1.45">\uD83D\uDD12 Prontuário <b>cifrado</b>: visível só para profissionais de saúde que atendem este paciente.</div><div id="pr-corpo"><div class="g-empty" style="padding:14px">Abrindo o prontuário…</div></div>');
  instContatoCarregar(pid); instFotoNaFicha(pid, pc.nome);
  chamar('instProntuarioDe', { pessoaId: pid }).then(function (r) {
    if (!$('pr-corpo')) return;
    if (r.semProntuario) { $('pr-corpo').innerHTML = '<div class="g-alert g-alert--warning" style="font-size:12.5px">Prontuário ainda não liberado neste servidor (INST_S15).</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>'; return; }
    instPr.itens = r.itens || []; instPr.clinico = r.clinico !== false;
    if (r.invalidos) setTimeout(function () { toast(r.invalidos + ' registro(s) antigo(s) não puderam ser abertos (integridade). Avise o administrador.', 7000); }, 300);
    $('pr-corpo').innerHTML = (instPr.itens.length
      ? '<div class="sb" style="font-size:12px;color:var(--tx2);margin:2px 0 8px">' + instPr.itens.length + ' consulta(s), da mais recente para a mais antiga. Para a <b>2ª via da receita</b>, toque em “Reimprimir receita” na consulta desejada.</div>' +
        '<button class="g-btn g-btn--primary" data-a="instPrImprimir" data-v="tudo" style="margin-bottom:8px">Imprimir / salvar PDF do prontuário completo</button>' + instPr.itens.map(function (e, i) { return instPrCardHist(e, i); }).join('')
      : '<div class="g-empty" style="padding:14px">Nenhuma consulta registrada para este paciente.</div>') + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>';
  }).catch(function (e) { if ($('pr-corpo')) $('pr-corpo').innerHTML = '<div class="g-alert g-alert--danger">' + esc(e.message) + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>'; });
}
function instRegProfForm() {
  instCtxImpressao().then(function (ctx) {
    var reg = (ctx.registros || {})[(instD.perm || {}).profissionalId] || '';
    abrirModal('<h2 class="g-h2">Registro profissional</h2><div class="sb" style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:4px 0">Número do seu conselho (CRM, CRP, CRN, CREFITO…). Sai na assinatura da receita, das orientações e do prontuário.</div>' +
      '<label>Registro</label><input id="rp-reg" maxlength="40" value="' + esc(reg) + '" placeholder="Ex.: CRM-SP 123456" autocomplete="off">' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="instRegProfSalvar">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  });
}
function instRegProfSalvar() {
  var v = ($('rp-reg') ? $('rp-reg').value : '').trim();
  carregando(true, 'Salvando...');
  chamar('instRegistroProf', { profissionalId: (instD.perm || {}).profissionalId, registro: v }).then(function () { instCtxCache = null; fechar(); toast(v ? 'Registro salvo ✓' : 'Registro removido'); instPintarReg(); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}
/* ── dados do Instituto para os documentos (logo, CNPJ, endereço) — semelhante às configurações da igreja ── */
var instIdent = { logo: '' };
function instIdentHtml(i) {
  var logo = instIdent.logo, igrLogo = (igr && (igr.logo || igr.icone)) || '';
  return '<h2>Dados do Instituto</h2><div class="sb" style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:4px 0">Aparecem no cabeçalho e no rodapé da <b>receita</b>, das <b>orientações</b> e do <b>prontuário</b>. Os documentos mostram só o Instituto.</div>' +
    '<div style="display:flex;gap:6px;flex-wrap:wrap;margin:6px 0"><button class="g-btn g-btn--outline g-btn--sm" data-a="instIdentIgreja">Preencher endereço e CNPJ com os dados da igreja</button></div>' +
    '<label>Logo do Instituto</label><div class="fotoprev" id="ii-logoprev" style="height:110px;background-size:contain;background-color:var(--g-cloud);' + (logo ? "background-image:url('" + logo + "');border:none;color:transparent" : '') + '">Sem logo</div>' +
    '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:6px"><button class="g-btn g-btn--outline g-btn--sm" data-a="instIdentLogo">Escolher imagem</button>' + (/^data:image/.test(igrLogo) ? '<button class="g-btn g-btn--outline g-btn--sm" data-a="instIdentLogoIgreja">Usar o logo da igreja</button>' : '') + '<button class="g-btn g-btn--outline g-btn--sm" data-a="instIdentLogoRem" style="color:var(--vermelho)">Remover</button></div>' +
    '<div style="font-size:10.5px;color:var(--tx3);margin-top:4px">PNG ou JPG, de preferência com fundo transparente ou branco.</div>' +
    '<label>Nome do Instituto *</label><input id="ii-nome" maxlength="200" value="' + esc(i.nome) + '" placeholder="Ex.: Instituto Viver">' +
    '<label>Razão social</label><input id="ii-razao" maxlength="200" value="' + esc(i.razaoSocial) + '">' +
    '<div class="g2"><div><label>CNPJ</label><input id="ii-cnpj" inputmode="numeric" maxlength="18" value="' + esc(i.cnpj) + '" placeholder="00.000.000/0000-00"></div><div><label>Responsável / presidente</label><input id="ii-resp" maxlength="200" value="' + esc(i.responsavel) + '"></div></div>' +
    '<div class="g2"><div><label>Telefone</label><input id="ii-fone" type="tel" maxlength="40" value="' + esc(i.telefone) + '"></div><div><label>E-mail</label><input id="ii-email" type="email" maxlength="200" autocapitalize="none" value="' + esc(i.email) + '"></div></div>' +
    '<label>CEP</label><input id="ii-cep" inputmode="numeric" maxlength="9" placeholder="00000-000" value="' + esc(mascaraCep(i.cep)) + '"><div id="ii-cepinfo" style="font-size:11.5px;margin-top:5px;line-height:1.4"></div>' +
    '<label>Rua</label><input id="ii-endereco" maxlength="200" value="' + esc(i.rua) + '">' +
    '<div class="g2"><div><label>Número</label><input id="ii-numero" maxlength="40" value="' + esc(i.numero) + '"></div><div><label>Complemento</label><input id="ii-complemento" maxlength="200" value="' + esc(i.complemento) + '"></div></div>' +
    '<div class="g2"><div><label>Bairro</label><input id="ii-bairro" maxlength="200" value="' + esc(i.bairro) + '"></div><div><label>Cidade</label><input id="ii-cidade" maxlength="200" value="' + esc(i.cidade) + '"></div></div>' +
    '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="instIdentSalvar">Salvar dados do Instituto</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
}
function instIdentForm() {
  if (!instTemPront2()) return toast('Publique o app_v39_inst_prontuario.js (PRONT-2) e atualize a página.', 5000);
  carregando(true, 'Carregando...');
  chamar('instIdentidade', {}).then(function (r) {
    carregando(false);
    if (r.semSql) return toast('Falta rodar o INST_S18 no Supabase.', 6000);
    if (!r.edita) return toast('Somente quem gerencia o Instituto altera estes dados.', 5000);
    var i = r.identidade || {}; if (/^\d{14}$/.test(String(i.cnpj || ''))) i.cnpj = mascaraCnpj(i.cnpj);   // CAD-1: base única guarda só números
    ['nome', 'razaoSocial', 'cnpj', 'responsavel', 'telefone', 'email', 'cep', 'rua', 'numero', 'complemento', 'bairro', 'cidade', 'logo'].forEach(function (k) { if (i[k] == null) i[k] = ''; });
    instIdent = { logo: i.logo || '' }; abrirModal(instIdentHtml(i));
  }).catch(function (e) { carregando(false); toast(e.message, 5000); });
}
function instIdentPintarLogo() { var p = $('ii-logoprev'); if (!p) return; var l = instIdent.logo; p.style.backgroundImage = l ? "url('" + l + "')" : ''; p.style.border = l ? 'none' : ''; p.style.color = l ? 'transparent' : ''; p.textContent = l ? '' : 'Sem logo'; }
function instProcessarLogo(file) {
  if (!file) return;
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var max = 480, url = '';
      for (var t = 0; t < 7; t++) {
        var k = Math.min(1, max / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.max(1, Math.round(img.width * k)); cv.height = Math.max(1, Math.round(img.height * k));
        cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
        url = cv.toDataURL('image/png'); if (url.length > 150000) url = cv.toDataURL('image/jpeg', 0.85);
        if (url.length < 150000) break; max = Math.round(max * 0.8);
      }
      if (url.length >= 150000) return toast('Não foi possível reduzir esta logo. Tente outra imagem.');
      instIdent.logo = url; instIdentPintarLogo();
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}
function instIdentLogo() {
  var inp = document.createElement('input'); inp.type = 'file'; inp.accept = 'image/*'; inp.style.display = 'none'; document.body.appendChild(inp);
  inp.addEventListener('change', function () { var f = inp.files && inp.files[0]; if (inp.parentNode) inp.parentNode.removeChild(inp); if (f) instProcessarLogo(f); });
  inp.click();
}
function instIdentIgreja() {
  var c = igr.config || {}, e = c.endereco || {}, set = function (id, v) { var el = $(id); if (el && !String(el.value || '').trim() && v) el.value = v; };
  set('ii-cnpj', c.cnpj); set('ii-resp', c.pastorPresidente); set('ii-cep', mascaraCep(e.cep)); set('ii-endereco', e.rua); set('ii-numero', e.numero); set('ii-complemento', e.complemento); set('ii-bairro', e.bairro); set('ii-cidade', e.cidade);
  toast('Campos vazios preenchidos com os dados da igreja. Confira e ajuste o que for do Instituto.', 5000);
}
function instIdentSalvar() {
  var v = function (id) { var e = $(id); return e ? e.value.trim() : ''; };
  if (v('ii-nome').length < 3) return toast('Informe o nome do Instituto.');
  var d = { nome: v('ii-nome'), razaoSocial: v('ii-razao'), cnpj: v('ii-cnpj'), responsavel: v('ii-resp'), telefone: v('ii-fone'), email: v('ii-email'), cep: v('ii-cep'), rua: v('ii-endereco'), numero: v('ii-numero'), complemento: v('ii-complemento'), bairro: v('ii-bairro'), cidade: v('ii-cidade'), logo: instIdent.logo || '' };
  carregando(true, 'Salvando...');
  chamar('instIdentidadeSalvar', { identidade: d }).then(function () { instCtxCache = null; fechar(); toast('Dados do Instituto salvos ✓ Os próximos documentos já saem com eles.', 5000); })
    .catch(function (e) { toast(e.message, 6000); }).then(function () { carregando(false); });
}
function instRegSalvar(v) {
  var p = v.split('|'), id = p[0], marcar = p[1] === '1';
  carregando(true, 'Salvando...');
  var d = instPrLer(); d.agendamentoId = id; d.marcarAtendido = marcar;
  chamar('instRegistro', d).then(function () {
    fechar(); toast(marcar ? 'Atendimento registrado ✓' : 'Anotações salvas ✓'); return carregarInst(true);
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}

/* ═════ novo profissional (login + agenda) ═════ */
function sugerirLogin(nome) {
  var tit = { dr: 1, dra: 1, doutor: 1, doutora: 1, pr: 1, pra: 1, pastor: 1, pastora: 1, prof: 1, profa: 1 };
  var p = normalizar(nome).replace(/[^a-z ]/g, ' ').split(' ').filter(function (w) { return w && !tit[w]; });
  return p.length > 1 ? p[0] + '.' + p[p.length - 1] : (p[0] || '');
}
function instProfFormV39() {
  var el = (instD.elegiveis || []).filter(function (x) { return !x.profissionalId; });   // INST-PERM-1: a lista do banco traz também quem já é profissional
  var h = '<h2>Novo profissional</h2><div class="sb" style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:2px 0 6px">Escolha uma pessoa que <b>já tem acesso ao app</b> como <b>Profissional de saúde</b> (ou Pastor). Ela passa a ver só a própria agenda e os próprios pacientes.</div>' +
    (el.length
      ? '<label>Pessoa com acesso *</label><select id="pf-pessoa">' + opts([['', '— escolher —']].concat(el.map(function (x) { return [x.pessoaId, x.nome + ' (' + (x.perfil === 'pastor' ? 'pastor(a)' : 'profissional de saúde') + (x.usuario ? ' · @' + x.usuario : '') + ')']; })), '') + '</select>' +
        '<label>Especialidade *</label><input id="pf-esp" list="esp-lista2" placeholder="Ex.: Psicologia, Clínica geral" autocomplete="off"><datalist id="esp-lista2">' +
        ESPECIALIDADES_SUG.concat(instD.agendas.map(function (x) { return x.especialidade; })).filter(function (v, i, arr) { return v && arr.indexOf(v) === i; }).map(function (v) { return '<option value="' + esc(v) + '">'; }).join('') + '</datalist>' +
        '<div style="font-size:11.5px;color:var(--tx3);margin-top:4px;line-height:1.45">Para pastor(a), escreva <b>Pastoral</b> como especialidade e crie uma agenda do tipo Pastoral.</div>' +
        '<div style="height:10px"></div><button class="g-btn g-btn--primary" data-a="instProfSalvar">Cadastrar e configurar a agenda</button><div class="gap"></div>'
      : '<div class="g-alert g-alert--warning" style="font-size:12.5px;line-height:1.5"><b>Nenhuma pessoa disponível.</b> Primeiro libere o acesso em <b>Usuários</b> (menu de configurações → Cadastros aguardando liberação) com o nível <b>Profissional de saúde</b> e volte aqui. Quem já é profissional não aparece nesta lista.</div><div class="gap"></div>') +
    '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
}
function instProfSalvarV39() {
  var v = function (id) { var e = $(id); return e ? e.value.trim() : ''; };
  if (!v('pf-pessoa')) return toast('Escolha a pessoa.');
  if (!v('pf-esp')) return toast('Informe a especialidade.');
  var x = (instD.elegiveis || []).filter(function (e) { return e.pessoaId === v('pf-pessoa'); })[0] || {}, esp = v('pf-esp');
  carregando(true, 'Cadastrando...');
  chamar('instCriarProfissional', { profissional: { pessoaId: v('pf-pessoa'), nome: x.nome || '', especialidade: esp } }).then(function (r) {
    carregando(false);
    abrirModal('<div class="perfil" style="padding-top:2px"><div class="av" style="background:var(--verde);color:var(--g-on-ink);width:64px;height:64px;font-size:28px;margin:0 auto 8px">✓</div><h2>Profissional cadastrado</h2><p>' + esc(r.profissional.nome) + ' · ' + esc(esp) + '</p></div>' +
      '<div style="font-size:12px;color:var(--tx3);margin:6px 2px 10px;line-height:1.45">Agora monte a agenda dele: dias, horários e duração de cada atendimento.</div>' +
      '<button class="g-btn g-btn--primary" data-a="instProfAgenda" data-v="' + esc(r.profissional.id + '|' + esp + '|' + r.profissional.nome) + '">Configurar a agenda agora</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Depois</button>');
    carregarInst(true);
  }).catch(function (e) { carregando(false); toast(e.message, 5500); });
}
function instProfForm() {
  if (cfg.token === 'supabase-v39') return instProfFormV39();
  var h = '<h2>Novo profissional</h2><div class="sb" style="font-size:12.5px;color:var(--tx2);line-height:1.5;margin:2px 0 4px">Cria o acesso do profissional (ele vê só a própria agenda e os próprios pacientes) e, em seguida, a agenda dele. ' +
    'Para pastor(a), use <b>Perfil → Usuários</b> (nível Pastor) e depois crie a agenda pastoral.</div>' +
    '<label>Nome completo *</label><input id="pf-nome" placeholder="Ex.: Dra. Maria Souza" autocomplete="off">' +
    '<div class="g2"><div><label>Usuário de acesso *</label><input id="pf-user" autocapitalize="none" autocorrect="off" spellcheck="false" placeholder="maria.souza"></div>' +
    '<div><label>Especialidade *</label><input id="pf-esp" list="esp-lista2" placeholder="Ex.: Pediatria" autocomplete="off"><datalist id="esp-lista2">' +
      ESPECIALIDADES_SUG.concat(instD.agendas.map(function (x) { return x.especialidade; })).filter(function (v, i, arr) { return v && arr.indexOf(v) === i; }).map(function (v) { return '<option value="' + esc(v) + '">'; }).join('') + '</datalist></div></div>' +
    '<div class="g2"><div><label>E-mail (recebe a senha)</label><input id="pf-email" type="email" autocapitalize="none" placeholder="nome@email.com"></div>' +
    '<div><label>WhatsApp</label><input id="pf-fone" type="tel" inputmode="numeric" placeholder="(16) 99999-0000"></div></div>' +
    '<div class="g-alert g-alert--warning" style="margin:12px 0 4px;font-size:12px">A senha é <b>temporária</b> (vale 7 dias): se informar o e-mail, ela é enviada; o profissional cria a definitiva no primeiro acesso.</div>' +
    '<div style="height:10px"></div><button class="g-btn g-btn--primary" data-a="instProfSalvar">Cadastrar e configurar a agenda</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
}
function instProfSalvar() {
  if (cfg.token === 'supabase-v39') return instProfSalvarV39();
  var v = function (id) { var e = $(id); return e ? e.value.trim() : ''; };
  if (v('pf-nome').length < 3) return toast('Informe o nome completo.');
  if (!v('pf-user')) return toast('Informe o usuário de acesso.');
  if (!v('pf-esp')) return toast('Informe a especialidade.');
  var d = { nome: v('pf-nome'), usuario: v('pf-user'), email: v('pf-email'), fone: v('pf-fone') }, esp = v('pf-esp');
  carregando(true, 'Cadastrando...');
  chamar('instCriarProfissional', { profissional: d }).then(function (r) {
    carregando(false);
    var wa = fone(d.fone) ? 'https://wa.me/' + (fone(d.fone).length <= 11 ? '55' : '') + fone(d.fone) + '?text=' + encodeURIComponent('Olá, ' + pri(d.nome) + '! Seu acesso ao app ' + igrNome() + ': usuário ' + r.profissional.usuario + ' · senha temporária ' + r.senhaTemp + ' (vale 7 dias; ao entrar você cria a sua).') : '';
    abrirModal('<div class="perfil" style="padding-top:2px"><div class="av" style="background:var(--verde);color:var(--g-on-ink);width:64px;height:64px;font-size:28px;margin:0 auto 8px">✓</div><h2>Profissional cadastrado</h2><p>' + esc(r.profissional.nome) + '</p></div>' +
      '<div class="g-card kvs" style="background:var(--bg);box-shadow:none"><div class="kv"><span>Usuário</span><b>' + esc(r.profissional.usuario) + '</b></div><div class="kv"><span>Senha temporária</span><b style="font-size:16px;letter-spacing:.5px">' + esc(r.senhaTemp) + '</b></div>' +
      '<div class="kv"><span>E-mail</span><b>' + (r.emailEnviado ? 'enviado ✓' : 'não enviado') + '</b></div></div>' +
      '<div style="font-size:11.5px;color:var(--tx3);margin:6px 2px 10px;line-height:1.45">Anote ou envie agora: <b>esta senha não aparece de novo</b>. Se perder, use “Redefinir senha” em Usuários.</div>' +
      (wa ? '<a class="g-btn g-btn--outline" style="text-decoration:none;text-align:center" target="_blank" rel="noopener" href="' + wa + '">Enviar acesso pelo WhatsApp</a><div class="gap"></div>' : '') +
      '<button class="g-btn g-btn--primary" data-a="instProfAgenda" data-v="' + esc(r.profissional.id + '|' + esp + '|' + r.profissional.nome) + '">Configurar a agenda agora</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Depois</button>');
    carregarInst(true);
  }).catch(function (e) { carregando(false); toast(e.message, 5500); });
}
/** Abre o formulário de agenda já com o profissional (e a especialidade) escolhidos. */
function instAgendaDe(profId, esp, nome) {
  carregarInst(true).then(function () {
    instAgendaForm('', { profissionalId: profId, especialidade: esp || '', nome: esp ? (nome ? nome + ' — ' : '') + esp : '' });
  });
}

/* ═════ cadastro de agendas e horários ═════ */
var DIAS_ORD = [1, 2, 3, 4, 5, 6, 0];
function instAgendaForm(id, pre) {
  pre = pre || {};
  var a = id ? agendaPor(id) : null, admin = instD.perm.admin;
  instAgForm = { id: id || '', tipo: a ? a.tipo : (pre.tipo || 'saude'), bloq: a ? (a.bloqueios || []).slice() : [] };
  var hs = a ? a.horarios || [] : [];
  var porDia = function (d) { return hs.filter(function (h) { return +h.dow === d; }).sort(function (x, y) { return x.ini < y.ini ? -1 : 1; }); };
  var h = '<h2>' + (a ? 'Editar agenda' : 'Nova agenda') + '</h2>';
  if (admin) {
    h += '<div class="g2"><div><label>Tipo</label><select id="ag-tipo"' + (a ? ' disabled' : '') + '>' + opts([['saude', 'Saúde (médico, psicólogo…)'], ['pastoral', 'Pastoral (pastor/pastora)']], instAgForm.tipo) + '</select></div>' +
      '<div><label>Situação</label><select id="ag-ativa">' + opts([['1', 'Ativa'], ['0', 'Inativa']], !a || a.ativa ? '1' : '0') + '</select></div></div>' +
      '<label>Nome da agenda *</label><input id="ag-nome" value="' + esc(a ? a.nome : (pre.nome || '')) + '" placeholder="Ex.: Dra. Maria — Clínica geral">' +
      '<div class="g2"><div><label>Especialidade</label><input id="ag-esp" list="esp-lista" value="' + esc(a ? a.especialidade : (pre.especialidade || '')) + '" placeholder="Ex.: Pediatria" autocomplete="off"><datalist id="esp-lista">' + ESPECIALIDADES_SUG.concat(instD.agendas.map(function (x) { return x.especialidade; })).filter(function (v, i, arr) { return v && arr.indexOf(v) === i; }).map(function (v) { return '<option value="' + esc(v) + '">'; }).join('') + '</datalist></div><div><label>Local</label><input id="ag-local" value="' + esc(a ? a.local : '') + '" placeholder="Sala 2"></div></div>' +
      '<label>Profissional responsável *</label><select id="ag-prof">' + opcoesProfissionais(instAgForm.tipo, a ? a.profissionalId : (pre.profissionalId || '')) + '</select>' +
      (cfg.token === 'supabase-v39'
        ? '<div id="ag-profdica" style="font-size:11px;color:var(--tx3);margin-top:3px;line-height:1.45">' + dicaProfissionalV39(instAgForm.tipo) + '</div>'   // INST-PERM-1: sem cadastro à parte
        : '<div style="margin-top:4px"><span class="g-badge g-badge--coral" data-a="instProfForm" style="cursor:pointer">+ cadastrar novo profissional</span></div>' +
          '<div style="font-size:11px;color:var(--tx3);margin-top:3px">Só esta pessoa vê os nomes dos pacientes e as anotações. Para criar o profissional, cadastre o usuário com o nível “Profissional de saúde”.</div>');
  }
  h += '<label>Duração de cada atendimento (minutos)</label><input id="ag-dur" type="number" min="10" max="240" step="5" value="' + esc(a ? a.duracaoMin : 30) + '">' +
    '<h2 class="g-section-title" style="margin-left:0">Dias e horários de atendimento</h2><div style="font-size:11.5px;color:var(--tx3);margin:-4px 0 6px">Deixe em branco os dias sem atendimento. Dois períodos por dia (ex.: manhã e tarde).</div>' +
    DIAS_ORD.map(function (d) {
      var p = porDia(d), g = function (i, k) { return p[i] ? p[i][k] : ''; };
      return '<div class="hdia"><b>' + DIAS[d].slice(0, 3) + '</b>' + [0, 1].map(function (i) {
        return '<span class="hper"><input data-hd="' + d + '-' + i + '-ini" value="' + g(i, 'ini') + '" inputmode="numeric" maxlength="5" placeholder="--:--"><u>–</u><input data-hd="' + d + '-' + i + '-fim" value="' + g(i, 'fim') + '" inputmode="numeric" maxlength="5" placeholder="--:--"></span>';
      }).join('') + '</div>';
    }).join('') +
    '<h2 class="g-section-title" style="margin-left:0">Dias sem atendimento (folgas, feriados)</h2><div id="ag-bloq" class="bloqs"></div><div style="display:flex;gap:8px"><input id="ag-bloqd" type="date"><button class="g-btn g-btn--outline g-btn--sm" data-a="instBloqAdd" style="white-space:nowrap">+ Adicionar</button></div>' +
    '<div style="height:14px"></div><button class="g-btn g-btn--primary" data-a="instAgendaSalvar">Salvar agenda</button>' + (a && admin ? '<div class="gap"></div><button class="g-btn g-btn--danger" data-a="instAgendaExcluir">Excluir agenda</button>' : '') + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h); pintarBloq();
}
/* INST-PERM-1 (INST_PERM_1): na v39 a lista vem de quem tem a função de atender nesta agenda (Módulos e níveis: "Atender na agenda de saúde"
   no Profissional de saúde; "Atender na agenda pastoral" no nível Pastor), sem cadastro à parte: quem ainda não é profissional vai como "p:<pessoa>"
   e o banco cria o vínculo ao salvar. O responsável atual continua na lista mesmo sem a função (o banco só confere quando troca). */
function opcoesProfissionais(tipo, sel) {
  var el = instD.elegiveis || [], v39 = cfg.token === 'supabase-v39' && el.some(function (e) { return Array.isArray(e.tipos); });
  if (!v39) {
    var l = instD.profissionais.filter(function (p) { return tipo === 'pastoral' ? (p.papel === 'pastor' || p.papel === 'master') : p.papel === 'profissional'; });
    return '<option value="">— escolher —</option>' + l.map(function (p) { return '<option value="' + esc(p.id) + '"' + (p.id === sel ? ' selected' : '') + '>' + esc(p.nome) + '</option>'; }).join('');
  }
  var tp = tipo === 'pastoral' ? 'pastoral' : 'saude', vis = {}, ops = [];
  el.filter(function (e) { return (e.tipos || []).indexOf(tp) >= 0; }).forEach(function (e) {
    var val = e.profissionalId || ('p:' + e.pessoaId); vis[val] = 1;
    ops.push([val, e.nome + (e.usuario ? ' · @' + e.usuario : '')]);
  });
  if (sel && !vis[sel]) {
    var at = instD.profissionais.filter(function (p) { return p.id === sel; })[0];
    if (at) ops.unshift([sel, at.nome + ' (sem a função de atender)']);
  }
  return '<option value="">' + (ops.length ? '— escolher —' : '— ninguém com a função —') + '</option>' +
    ops.map(function (o) { return '<option value="' + esc(o[0]) + '"' + (o[0] === sel ? ' selected' : '') + '>' + esc(o[1]) + '</option>'; }).join('');
}
function dicaProfissionalV39(tipo) {
  return tipo === 'pastoral'
    ? 'Aparece quem tem a função <b>Atender na agenda pastoral</b> (nível Pastor, em Módulos e níveis). Só essa pessoa vê os nomes e as anotações dos atendimentos.'
    : 'Aparece quem tem a função <b>Atender na agenda de saúde</b> (módulo adicional Profissional de saúde, dado na ficha do usuário). Só essa pessoa vê os nomes e o prontuário.';
}
function pintarBloq() {
  var el = $('ag-bloq'); if (!el) return;
  el.innerHTML = instAgForm.bloq.length ? instAgForm.bloq.slice().sort().map(function (d) { return '<span class="g-badge g-badge--neutral">' + brCompleto(d) + ' <b data-a="instBloqRem" data-v="' + d + '" style="cursor:pointer;margin-left:4px">×</b></span>'; }).join(' ') : '<span style="font-size:12px;color:var(--tx3)">Nenhum.</span>';
}
var instHoraErr = '';
/** "830" → "08:30"; "8" → "08:00"; inválido → "" */
function normHora(v) {
  var d = String(v || '').replace(/\D/g, ''); if (!d) return '';
  if (d.length <= 2) d = ('0' + d).slice(-2) + '00'; else if (d.length === 3) d = '0' + d; else d = d.slice(0, 4);
  var h = +d.slice(0, 2), m = +d.slice(2); return h > 23 || m > 59 ? '' : d.slice(0, 2) + ':' + d.slice(2);
}
function lerAgendaForm() {
  instHoraErr = '';
  var hs = [], els = document.querySelectorAll('[data-hd]'), m = {};
  for (var i = 0; i < els.length; i++) { var k = els[i].getAttribute('data-hd').split('-'), key = k[0] + '-' + k[1], raw = els[i].value.trim(), nh = normHora(raw); if (raw && !nh) instHoraErr = raw; (m[key] = m[key] || { dow: +k[0] })[k[2]] = nh; }
  Object.keys(m).forEach(function (k) { if (m[k].ini || m[k].fim) hs.push(m[k]); });
  var d = { id: instAgForm.id, horarios: hs, bloqueios: instAgForm.bloq, duracaoMin: +($('ag-dur').value || 30) };
  if ($('ag-nome')) { d.tipo = $('ag-tipo').value; d.nome = $('ag-nome').value.trim(); d.especialidade = $('ag-esp').value.trim(); d.local = $('ag-local').value.trim(); d.profissionalId = $('ag-prof').value; d.ativa = $('ag-ativa').value === '1'; }
  return d;
}
function instAgendaSalvar(excluir) {
  var d = lerAgendaForm(); if (excluir === true) d.deleted = true;
  if (instHoraErr) return toast('Horário inválido: “' + instHoraErr + '”. Use o formato 08:30.', 4500);
  if (d.nome !== undefined && excluir !== true && !d.profissionalId) return toast('Escolha o profissional responsável pela agenda.', 4500);
  if (d.nome !== undefined && excluir !== true && String(d.nome).length < 2) return toast('Informe o nome da agenda.', 4000);
  for (var i = 0; i < d.horarios.length; i++) if (!d.horarios[i].ini || !d.horarios[i].fim) return toast('Preencha o início e o fim de cada período.');
  carregando(true, 'Salvando...');
  chamar('instSalvarAgenda', { agenda: d }).then(function () { fechar(); toast(excluir === true ? 'Agenda excluída' : 'Agenda salva ✓'); if (excluir === true && cfg.aba === 'instagenda') irAba('instituto'); return carregarInst(true); })
    .catch(function (e) { toast(e.message, 5500); }).then(function () { carregando(false); render(); });
}

/* ── encontros agendados (futuros) ── */
function agendados(gcId) {
  var hj = hoje();
  return ENC(gcId).filter(function (e) { return e.data > hj; }).sort(function (a, b) { return a.data < b.data ? -1 : 1; });
}
function blocoAgendados(gcId, naChamada) {
  var l = agendados(gcId), gere = podeGC(gcId, 'abrir');
  if (!l.length && !(naChamada && gere)) return '';
  var h = '<div class="sec"' + (naChamada ? ' style="margin-top:0"' : '') + '>Próximos encontros agendados</div><div class="g-card">';
  h += l.length ? l.slice(0, naChamada ? 10 : 3).map(function (e) {
    var d = parseData(e.data);
    return '<div class="row' + (gere ? ' cl" data-a="encEditar" data-v="' + esc(e.data) : '') + '" style="align-items:flex-start">' +
      '<div class="av" style="flex-direction:column;font-size:11px;line-height:1.1"><b style="font-size:14px">' + e.data.slice(8, 10) + '</b>' + MESES[d.getMonth()] + '</div>' +
      '<div class="info"><div class="nm" style="white-space:normal">' + DIAS[d.getDay()] + (e.horario ? ' · ' + esc(e.horario) : '') + (e.tema ? ' — ' + esc(e.tema) : '') + '</div>' +
      '<div class="sb">' + (e.anfitriao ? 'Pregador: ' + esc(e.anfitriao) : 'pregador a definir') + '</div>' +
      (e.recados ? '<div class="sb" style="white-space:pre-line;color:var(--g-muted)">' + esc(e.recados) + '</div>' : '') + '</div>' +
      (gere ? '<span class="g-badge g-badge--neutral">editar</span>' : '') + '</div>';
  }).join('') : '<div class="g-empty" style="padding:12px">Nenhum encontro agendado.</div>';
  if (naChamada && gere) h += '<button class="g-btn g-btn--outline" data-a="encAgendar" style="margin-top:8px">+ Agendar encontro</button>';
  else if (!naChamada && l.length > 3) h += '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">+ ' + (l.length - 3) + ' na aba Encontros</div>';
  return h + '</div>';
}
function encAgendar() {
  if (!podeGC(gcA(), 'abrir')) return toast('Só o líder abre encontro novo.');   // GC_PERM_1
  var g = gcPor(gcA()), prox = proximoEncontro(g), d = prox && prox >= hoje() && !achaEnc(gcA(), prox) ? prox : '';
  if (!d) { var x = parseData(hoje()); x.setDate(x.getDate() + 7); d = isoData(x); }
  while (achaEnc(gcA(), d)) { var y = parseData(d); y.setDate(y.getDate() + 7); d = isoData(y); }
  abrirModal('<h2 class="g-h2">Novo encontro</h2><div class="g-sm g-muted">' + esc(gcNome(gcA())) + '</div>' +
    '<div class="g2"><div><label>Data *</label><input id="ag-data" type="date" min="' + hoje() + '" value="' + d + '"></div>' +
    '<div><label>Horário</label><input id="ag-hora" type="time" value="' + esc((g && g.horario) || '') + '"></div></div>' +
    '<label>Pregador</label><input id="ag-preg" placeholder="Quem vai ministrar">' +
    '<label>Tema / estudo</label><input id="ag-tema" placeholder="Ex.: Mateus 5">' +
    '<label>Recados</label><textarea id="ag-rec" rows="3" placeholder="Ex.: trazer lanche, encontro na casa da família Souza"></textarea>' + escalaCampos({}, gcA()) +
    '<div style="font-size:11px;color:var(--g-muted);margin-top:6px">A chamada deste encontro abre no dia, 1h antes do horário até 4h depois.</div>' +
    '<div style="height:16px"></div><button class="g-btn g-btn--primary" data-a="encSalvarAgenda">Agendar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function encSalvarAgenda() {
  var d = $('ag-data').value;
  if (!d) return toast('Informe a data.');
  if (d < hoje()) return toast('Para datas passadas, escolha a data em “Encontros” e toque em Criar encontro.');
  if (achaEnc(gcA(), d)) return toast('Já existe encontro nesta data. Toque nele na lista para editar.');
  var escA = lerEscala(), pregA = $('ag-preg').value.trim() || (escA.pregador ? nomeEquipe(gcA(), escA.pregador) : '');
  db.encontros.push({ data: d, gcId: gcA(), horario: $('ag-hora').value, anfitriao: pregA, tema: $('ag-tema').value.trim(), escala: escA,
    recados: $('ag-rec').value.trim(), presencas: {}, lista: { add: [], rem: [] }, dizimo: '', oferta: '', deleted: false, updatedAt: agora(), _pend: true });
  cfg.dataChamada = d; cfg.dataChamadaGC = gcA(); salvarCfg();
  salvarDB(); fechar(); render(); sincronizar(false); toast('Encontro de ' + br(d) + ' criado ✓');
  var novA = novosNaEscala({}, escA);
  if (novA.length) setTimeout(function () { avisarEscalaModal(d, novA); }, 350);
}
function encCancelar(data) {
  var e = achaEnc(gcA(), data); if (!e) return;
  if (!podeGC(gcA(), 'abrir')) return toast('Só o líder cancela encontro.');   // GC_PERM_1
  if (marcados(e)) return toast('Este encontro já tem chamada lançada e não pode ser cancelado.');
  if (!confirm('Cancelar o encontro de ' + brCompleto(data) + '?')) return;
  e.deleted = true; e.updatedAt = agora(); e._pend = true;
  salvarDB(); fechar(); render(); sincronizar(false); toast('Encontro cancelado');
}

/* ── acessos do usuário (tela de usuários) ── */
function blocoAcessos(u, travado) {
  var ef = u.perms || {}, base = PERM_PADRAO_C[u.papel] || [];
  return '<h2 class="g-section-title" style="margin-left:0">Acessos</h2><div style="font-size:11.5px;color:var(--g-muted);margin:-2px 0 6px">Marcado = pode usar. O nível define o padrão; ajuste o que precisar para esta pessoa.</div>' +
    '<div id="eu-perms" style="border:1.5px solid var(--g-line);border-radius:11px;padding:2px 10px">' + PERM_ORDEM.map(function (p) {
      var on = !!ef[p], padrao = base.indexOf(p) >= 0;
      return '<label style="display:flex;align-items:center;gap:10px;margin:0;padding:9px 2px;border-bottom:1px solid var(--g-line);font-size:13px;color:var(--g-ink);font-weight:600">' +
        '<input type="checkbox" class="eu-perm" value="' + p + '" style="width:20px;height:20px;flex:0 0 20px"' + (on ? ' checked' : '') + (travado ? ' disabled' : '') + '>' +
        '<span style="flex:1">' + PERM_NOME_C[p] + '</span><span class="perm-tag" data-p="' + p + '" style="font-size:10px;color:' + (on === padrao ? 'var(--g-muted)' : 'var(--g-warning-ink)') + ';font-weight:700">' +
        (on === padrao ? 'padrão' : 'ajustado') + '</span></label>';
    }).join('') + '</div>' + (travado ? '' : '<div style="text-align:right;margin-top:6px"><span class="g-badge g-badge--neutral" data-a="permPadrao" style="cursor:pointer">restaurar padrão do nível</span></div>');
}
function marcarPadraoPerms() {
  var p = $('eu-papel') ? $('eu-papel').value : '', base = PERM_PADRAO_C[p] || [], cks = document.querySelectorAll('.eu-perm');
  for (var i = 0; i < cks.length; i++) cks[i].checked = base.indexOf(cks[i].value) >= 0;
  pintarTagsPerms();
}
function pintarTagsPerms() {
  var p = $('eu-papel') ? $('eu-papel').value : '', base = PERM_PADRAO_C[p] || [], cks = document.querySelectorAll('.eu-perm');
  for (var i = 0; i < cks.length; i++) {
    var t = document.querySelector('.perm-tag[data-p="' + cks[i].value + '"]'), pad0 = base.indexOf(cks[i].value) >= 0;
    if (t) { t.textContent = cks[i].checked === pad0 ? 'padrão' : 'ajustado'; t.style.color = cks[i].checked === pad0 ? 'var(--g-muted)' : 'var(--g-warning-ink)'; }
  }
}
function lerAcessos() {
  var cks = document.querySelectorAll('.eu-perm'), o = {};
  if (!cks.length || cks[0].disabled) return null;
  for (var i = 0; i < cks.length; i++) o[cks[i].value] = cks[i].checked;
  return o;
}

/* ═══════════════════ SEGURANÇA E LGPD ═══════════════════ */
var consentAberto = false, politicaLida = '';
/* LGPD-1: texto da política. v39: logado -> v39_privacy_policy_current; deslogado -> Edge auth {acao:'politica'}
   (app_v39_lgpd.js). Sem a fonte nova (RPC/Edge ainda não publicadas ou nenhuma versão publicada): Apps Script, como antes. */
function politicaTexto() {
  var L = window.G2_LGPD;
  var nova = (L && typeof L.politica === 'function') ? L.politica().catch(function (e) { console.warn('[2Gather][lgpd] política', e); return null; }) : Promise.resolve(null);
  return nova.then(function (r) { return r || chamarBruto({ acao: 'politica' }); });
}
/* LGPD-1: situação do aceite do usuário logado (v39_privacy_my_status). null = manter o valor atual. */
function lgpdAtualizarConsent() {
  var L = window.G2_LGPD;
  if (cfg.token !== 'supabase-v39' || !cfg.usuario || !L || typeof L.status !== 'function') return Promise.resolve();
  return L.status().then(function (s) {
    if (!s || !cfg.usuario) return;
    cfg.usuario.consent = s.consent === null || s.consent === undefined ? null : !!s.consent;
    if (s.consentEm) cfg.usuario.consentEm = s.consentEm;
    if (s.politicaV) cfg.usuario.politicaV = s.politicaV;
    salvarCfg();
  }).catch(function (e) { console.warn('[2Gather][lgpd] situação do aceite', e); });
}
function verPolitica(paraAceite) {
  carregando(true, 'Carregando...');
  politicaTexto().then(function (r) {
    carregando(false);
    politicaLida = (r && r.versao) || '';
    if (!r || !r.ok) throw new Error((r && r.erro) || 'Não foi possível carregar a política.');
    abrirModal('<h2 class="g-h2">Política de privacidade</h2>' +
      (paraAceite ? '<div class="g-alert g-alert--warning" style="margin-top:8px"><b>' + esc(eu().nome || '') + '</b>, para continuar usando o app, leia e aceite a política de privacidade' + (eu().consentEm ? ' (o texto foi atualizado)' : '') + '. O aceite vale só para o seu usuário.</div>' : '') +
      '<div style="white-space:pre-line;font-size:13px;line-height:1.6;color:var(--g-ink);background:var(--cc);border-radius:12px;padding:12px;max-height:52vh;overflow-y:auto;margin-top:8px">' + esc(r.texto) + '</div>' +
      '<div style="height:14px"></div>' +
      (paraAceite ? '<button class="g-btn g-btn--primary" data-a="aceitarPolitica">Li e aceito</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="recusarPolitica">Não aceito — sair do app</button>'
                  : '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>'));
  }).catch(function (e) { carregando(false); consentAberto = false; toast(e.message, 4500); });
}
function verificarConsentimento() {
  if (!cfg.token || !cfg.usuario || cfg.usuario.consent !== false || consentAberto) return;
  // não interrompe o que a pessoa está fazendo (aprovar usuário, cadastro...): espera a janela atual fechar
  if ($('modal').classList.contains('on') || $('carregando').classList.contains('on')) { setTimeout(verificarConsentimento, 4000); return; }
  consentAberto = true; verPolitica(true);
}
function aceitarPolitica() {
  carregando(true, 'Registrando...');
  chamar('aceitarPolitica', { versao: politicaLida }).then(function (r) {
    consentAberto = false; cfg.usuario.consent = true; cfg.usuario.consentEm = r.consentEm || agora(); cfg.usuario.politicaV = r.politicaV;
    salvarCfg(); fechar(); toast('Obrigado! Seu aceite foi registrado ✓');
  }).catch(function (e) {
    toast(e.message, 4500);
    if (e && e.code === 'PRIVACY_VERSION_NOT_CURRENT') { fechar(); consentAberto = true; setTimeout(function () { verPolitica(true); }, 300); }   // LGPD-1: texto mudou: recarrega
    else if (e && e.code === 'V39_LGPD_SEM_VERSAO') { fechar(); consentAberto = false; }   // QA63-04: sem versão no cliente: não reabre em laço
  }).then(function () { carregando(false); });
}
function sairTodos() {
  if (!confirm('Sair de TODOS os aparelhos onde você entrou (inclusive este)?')) return;
  carregando(true, 'Encerrando sessões...');
  (cfg.token === 'supabase-v39' ? g2LogEvento('logout', 'saiu de todos os aparelhos').then(function () { return v39SignOut('global'); }) : chamar('sairTodos', {})).catch(function (e) { console.warn('[2Gather] sair de todos', e); }).then(function () {
    carregando(false); limparSessao(); mostrarTela('s-login'); erroEm('l-erro', 'Você saiu de todos os aparelhos. Entre novamente.');
    if (V39_SEM_APPS_SCRIPT) v39ConfigPublica();   // MULTI-1
  });
}
function encerrarSessoes(id) {
  var u = (usuariosCache || []).filter(function (x) { return x.id === id; })[0]; if (!u) return;
  if (!confirm('Desconectar ' + u.nome + ' de todos os aparelhos? A pessoa precisará entrar de novo.')) return;
  carregando(true, 'Encerrando...');
  chamar('encerrarSessoes', { id: id }).then(function () { toast('Sessões encerradas ✓'); fechar(); })
    .catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
function anonimizar(id) {
  var p = pessoaPor(id); if (!p) return;
  var v39a = cfg.token === 'supabase-v39';
  if (!confirm('Anonimizar os dados de ' + p.nome + '?\n\nNome, telefone, endereço, nascimento e observações serão apagados de forma definitiva. ' +
    (v39a ? 'Também saem apelido, CPF, sexo e foto; do endereço ficam só cidade e UF. O acesso dela ao app é desligado. ' : '') +
    'Ficam só os números (presenças e totais' + (v39a ? ', lançamentos financeiros' : '') + '). ' +
    (v39a ? 'Prontuário e receitas não são apagados: se existirem, o app oferece restringir o cadastro. ' : '') +
    'Use apenas quando a pessoa pedir a exclusão dos dados.')) return;
  gPedirTexto({ texto: 'Para confirmar, digite ANONIMIZAR', ok: 'Anonimizar' }).then(function (cf) {   // PROMPT-1
    if (cf !== 'ANONIMIZAR') return toast('Anonimização cancelada.');
    anonimizarEnviar(id, p);
  });
}
function anonimizarEnviar(id, p) {   // PROMPT-1: resto da anonimização, depois de digitar ANONIMIZAR
  carregando(true, 'Anonimizando...');
  var fim = function (r) {
    if (r && r.resultado === 'restringido') { p.restritoLgpd = true; restrLgpd.estado = ''; salvarDB(); fechar(); render(); toast('Cadastro restringido ✓ — prontuário/receita ficam sob guarda legal; o acesso ao app foi desligado.', 6000); }
    else { db.pessoas = db.pessoas.filter(function (x) { return x.id !== id; }).concat([r.pessoa]); salvarDB(); fechar(); render(); toast('Dados anonimizados ✓'); }
    if (r && r.avisoConta) lgpdRepetirConta(r.pedidoId, r.avisoConta);
  };
  chamar('anonimizarPessoa', { id: id, confirmacao: 'ANONIMIZAR' }).then(fim).catch(function (e) {
    if (!(e && e.code === 'ANONYMIZATION_BLOCKED_HEALTH_RETENTION')) throw e;
    carregando(false);
    if (!confirm(p.nome + ' tem prontuário ou receita: a guarda legal (20 anos) impede anonimizar.\n\nRestringir em vez de anonimizar? ' +
      'O cadastro some das listas, o acesso ao app é desligado e o pedido fica concluído como "restringido". Nenhum dado é apagado. ' +
      'Depois é possível retirar a restrição em Configurações > Privacidade e LGPD > Pessoas restringidas.')) { toast('Nada foi alterado.'); return; }
    carregando(true, 'Restringindo...');
    return chamar('anonimizarPessoa', { id: id, confirmacao: 'ANONIMIZAR', modoSaude: 'restrict', pedidoId: e.pedidoId }).then(fim);
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}
/* LGPD-1: a parte da conta (Edge auth anonimizarConta) é idempotente; se falhou, oferece repetir só ela. */
function lgpdRepetirConta(pedidoId, aviso) {
  setTimeout(function () {
    if (!pedidoId || !window.G2_LGPD || !confirm(aviso + '\n\nTentar desligar o acesso e a foto de novo agora?')) { toast(aviso, 8000); return; }
    carregando(true, 'Desligando acesso...');
    G2_LGPD.desligarConta(pedidoId).then(function (z) {
      carregando(false);
      if (z.ok) toast('Acesso ao app e foto desligados ✓'); else lgpdRepetirConta(pedidoId, z.aviso);
    });
  }, 400);
}
function abrirAuditoria(filtro) {
  carregando(true, 'Carregando auditoria...');
  chamar('auditoria', { filtro: filtro || '' }).then(function (r) {
    abrirModal('<h2 class="g-h2">Registro de auditoria</h2><div class="sb" style="font-size:12px;color:var(--g-muted)">' + r.total + ' registro(s)' + (r.total > 500 ? ' · mostrando os 500 mais recentes' : '') + '</div>' +
      '<div style="display:flex;gap:8px;margin:10px 0"><input id="aud-q" value="' + esc(filtro || '') + '" placeholder="Filtrar: usuário, login, excluiu, senha..."><button class="g-btn g-btn--secondary g-btn--sm" data-a="audBuscar">Filtrar</button></div>' +
      '<div style="max-height:55vh;overflow-y:auto">' + (r.itens.length ? r.itens.map(function (l) {
        var alerta = /falha|bloque|excluiu|anonimiz|encerrou|redefiniu|corrigiu/i.test(l.acao);
        return '<div class="row" style="padding:7px 0;align-items:flex-start"><div class="info"><div class="sb" style="margin:0;color:var(--g-ink)"><b>@' + esc(l.usuario) + '</b> · ' +
          '<span style="color:' + (alerta ? 'var(--vermelho)' : 'var(--g-ink)') + ';font-weight:' + (alerta ? 700 : 500) + '">' + esc(l.acao) + '</span>' + (l.detalhe ? ' · ' + esc(l.detalhe) : '') + '</div></div>' +
          '<span style="font-size:10.5px;color:var(--g-muted);white-space:nowrap">' + dataHoraLocal(l.data) + '</span></div>';
      }).join('') : '<div class="g-empty">Nada encontrado.</div>') + '</div><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }).catch(function (e) { toast(e.message, 4500); }).then(function () { carregando(false); });
}
/* autorização de uso dos dados da pessoa (LGPD) */
function textoConsent(p) {
  if (p.consentimento === 'Sim') return 'autorizado' + (p.responsavel ? ' pelo responsável ' + esc(p.responsavel) : '') + (p.consentEm ? ' em ' + brCompleto(String(p.consentEm).slice(0, 10)) : '');
  if (p.consentimento === 'Revogado') return 'autorização revogada';
  return '<span style="color:var(--g-warning-ink)">autorização não registrada</span>';
}
function camposConsent(px, p, dis) {
  var c = p ? (p.consentimento || '') : '', menor = idadeDe(p || {}) !== null && idadeDe(p) < 18;
  return '<h4 class="g-eyebrow" style="margin:var(--g-s5) 0 0">Privacidade (LGPD)</h4>' +
    '<label>A pessoa autorizou o uso dos dados pela igreja? *</label><select id="' + px + '-consent"' + dis + '>' +
    opts([['', '— selecionar —'], ['Sim', 'Sim — autorizou'], ['Não', 'Não autorizou']], c === 'Revogado' ? 'Não' : c) + '</select>' +
    '<div id="' + px + '-respwrap" class="' + (menor ? '' : 'hide') + '"><div class="g-alert g-alert--warning">Menor de 18 anos: a autorização precisa ser dada por um dos pais ou responsável legal.</div>' +
    '<label>Nome do responsável que autorizou *</label><input id="' + px + '-resp" value="' + esc(p ? p.responsavel : '') + '"' + dis + '></div>' +
    (p && !p.consentimento ? '<div class="g-hint" style="color:var(--g-warning-ink)">Cadastro anterior sem autorização registrada — confirme com a pessoa.</div>' : '');
}
function pintarConsent(px) {
  var nasc = $(px + '-nasc'), w = $(px + '-respwrap'); if (!w) return;
  var i = nasc && nasc.value ? idadeDe({ nasc: nasc.value }) : null;
  w.classList.toggle('hide', !(i !== null && i < 18));
}
/** Novo cadastro exige autorização; menores exigem o nome do responsável. */
function validarConsent(px, obrigatorio) {
  var c = $(px + '-consent'); if (!c) return '';
  var nasc = $(px + '-nasc'), i = nasc && nasc.value ? idadeDe({ nasc: nasc.value }) : null;
  if (obrigatorio && !c.value) return 'Informe se a pessoa autorizou o uso dos dados (LGPD).';
  if (obrigatorio && c.value === 'Não') return 'Sem a autorização da pessoa não é possível fazer o cadastro (LGPD).';
  if (c.value === 'Sim' && i !== null && i < 18 && !($(px + '-resp').value || '').trim()) return 'Menor de 18 anos: informe o nome do responsável que autorizou.';
  return '';
}
function aplicarConsent(o, valor, resp) {
  if (!valor) return;
  var antes = o.consentimento === 'Revogado' ? 'Não' : (o.consentimento || ''), respAntes = o.responsavel || '';
  if (valor !== o.consentimento) o.consentEm = agora();
  o.consentimento = valor;
  var i = idadeDe(o);
  o.responsavel = i !== null && i < 18 ? resp : '';
  // LGPD-CADASTRO-1: na v39 a autorização vai ao banco (v39_person_consent_set) junto com o envio do cadastro
  if (valor !== antes || (valor === 'Sim' && (o.responsavel || '') !== respAntes)) o._consentPend = true;
}

/* ═══════════════════ PWA: instalação, atualização, novo endereço ═══════════════════ */
var pwaPrompt = null, pwaNovoSW = null;
function pwaOrigemOk() {
  var ok = (APP && APP.origens) || [];
  var hosted = location.protocol === 'https:' || location.hostname === 'localhost' || location.hostname === '127.0.0.1';
  if (!hosted) return false;
  if (ok.indexOf(location.origin) >= 0) return true;
  if (/\.pages\.dev$/i.test(location.hostname)) return true;
  try { return !!(APP.appUrl && new URL(APP.appUrl, location.href).origin === location.origin); }
  catch (_) { return false; }
}
function pwaPodeInstalar() { return !!pwaPrompt; }
function pwaInstalar() {
  if (!pwaPrompt) return pwaComoInstalar(false);   // INSTALAR-1: sem o aviso do navegador, mostra o passo a passo do aparelho
  try { fechar(); } catch (e) { /* sem janela aberta */ }
  pwaPrompt.prompt();
  pwaPrompt.userChoice.then(function () { pwaPrompt = null; pwaBotaoLogin(); render(); });
}
/* INSTALAR-1: "Instalar o app" na tela de entrada e pelo link da página inicial (?instalar=1).
   Android e computador (Chrome/Edge): janela de instalação do navegador. iPhone/iPad: passo a passo do Safari
   (a Apple não deixa o site abrir a instalação). Já instalado: o botão some. */
function pwaInstalado() {
  try { return !!((window.matchMedia && matchMedia('(display-mode: standalone)').matches) || window.navigator.standalone === true); } catch (e) { return false; }
}
function pwaPlataforma() {
  var ua = navigator.userAgent || '', ios = /iPad|iPhone|iPod/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  if (ios) return /CriOS|FxiOS|EdgiOS|OPiOS|GSA\//.test(ua) ? 'ios-outro' : 'ios';
  if (/Android/i.test(ua)) return 'android';
  if (/Edg\//.test(ua)) return 'edge';
  if (/Firefox\//.test(ua)) return 'firefox';
  if (/Chrome\//.test(ua)) return 'chrome';
  if (/Safari\//.test(ua) && /Macintosh/.test(ua)) return 'safari-mac';
  return 'outro';
}
var PWA_PASSOS = {
  ios: ['Toque em <b>Compartilhar</b> (o quadrado com a seta para cima) na barra do Safari.', 'Role a lista e toque em <b>Adicionar à Tela de Início</b>.', 'Toque em <b>Adicionar</b>. O ícone do 2Gather aparece na tela inicial.'],
  'ios-outro': ['No iPhone e no iPad, a instalação só funciona pelo <b>Safari</b>.', 'Abra <b>2gather.app.br/app</b> no Safari.', 'Toque em <b>Compartilhar</b> → <b>Adicionar à Tela de Início</b> → <b>Adicionar</b>.'],
  android: ['Toque no menu <b>⋮</b> do navegador (canto de cima).', 'Toque em <b>Instalar app</b> (ou <b>Adicionar à tela inicial</b>).', 'Confirme em <b>Instalar</b>. O ícone do 2Gather aparece na tela inicial.'],
  chrome: ['Clique no ícone de <b>instalar</b> no fim da barra de endereço (um monitor com uma seta).', 'Ou abra o menu <b>⋮</b> → <b>Transmitir, salvar e compartilhar</b> → <b>Instalar página como app</b>.', 'Confirme em <b>Instalar</b>. O 2Gather abre em janela própria.'],
  edge: ['Clique no ícone de <b>instalar</b> na barra de endereço.', 'Ou abra o menu <b>…</b> → <b>Aplicativos</b> → <b>Instalar este site como aplicativo</b>.', 'Confirme em <b>Instalar</b>.'],
  'safari-mac': ['No Safari, abra o menu <b>Arquivo</b>.', 'Clique em <b>Adicionar ao Dock</b>.', 'Confirme em <b>Adicionar</b>.'],
  firefox: ['O Firefox no computador não instala apps.', 'Abra <b>2gather.app.br/app</b> no <b>Chrome</b> ou no <b>Edge</b> e use o botão de instalar.'],
  outro: ['Abra o menu do navegador.', 'Procure <b>Instalar app</b> ou <b>Adicionar à tela inicial</b>.', 'Se não aparecer, abra <b>2gather.app.br/app</b> no Chrome (Android/computador) ou no Safari (iPhone).']
};
function pwaComoInstalar(auto) {
  if (pwaInstalado()) return toast('O 2Gather já está instalado neste aparelho.', 4000);
  if (pwaPrompt && !auto) return pwaInstalar();
  if (pwaPrompt) {   // pelo link: a janela do navegador precisa de um toque da pessoa
    return abrirModal('<h2 class="g-h2">Instalar o 2Gather</h2><div class="ini-sub" style="margin:6px 0 14px">Instale o app neste aparelho para abrir direto pela tela inicial, mais rápido e com avisos.</div>' +
      '<button class="g-btn g-btn--primary" data-a="pwaInstalar">Instalar agora</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Agora não</button>');
  }
  var p = pwaPlataforma(), l = PWA_PASSOS[p] || PWA_PASSOS.outro;
  abrirModal('<h2 class="g-h2">Instalar o 2Gather</h2><div class="ini-sub" style="margin:6px 0 12px">' +
    (p === 'ios' || p === 'ios-outro' ? 'No iPhone e no iPad:' : p === 'android' ? 'No Android:' : 'Neste computador:') + '</div>' +
    '<ol style="margin:0 0 14px;padding-left:20px;line-height:1.6;font-size:14.5px">' + l.map(function (x) { return '<li style="margin-bottom:6px">' + x + '</li>'; }).join('') + '</ol>' +
    '<button class="g-btn g-btn--outline" data-a="fechar">Entendi</button>');
}
function pwaBotaoLogin() {
  var sec = $('s-login'); if (!sec) return;
  var b = $('b-instalar');
  if (pwaInstalado()) { if (b) b.remove(); return; }
  if (!b) {
    b = document.createElement('a'); b.id = 'b-instalar';   // DS-1: link no rodapé da tela de entrada (.g-auth__links)
    b.setAttribute('role', 'button'); b.tabIndex = 0;
    b.textContent = 'Instalar o app neste aparelho';
    b.addEventListener('click', function () { pwaComoInstalar(false); });
    b.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); pwaComoInstalar(false); } });
    var ref = $('b-politica'); if (ref && ref.parentNode) ref.parentNode.insertBefore(b, ref); else sec.appendChild(b);
  }
}
function pwaLinkInstalar() {
  var q; try { q = new URLSearchParams(location.search); } catch (e) { return; }
  if (!q.has('instalar')) return;
  window.G2_INSTALANDO = true;   // a troca do service worker (1º acesso) não recarrega esta página
  q.delete('instalar');
  try { history.replaceState(null, document.title, location.pathname + (q.toString() ? '?' + q.toString() : '') + location.hash); } catch (e) { /* ok */ }
  // o aviso do navegador costuma chegar logo depois de abrir: espera um pouco antes de decidir
  setTimeout(function () { pwaComoInstalar(true); }, pwaPrompt ? 0 : 1500);
}
function pwaAtualizar() {
  /* PWA-ATUALIZAR-1: o sw.js espera SKIP_WAITING (antes ia ATUALIZAR e o botão não fazia nada); se a troca não recarregar a página, recarrega aqui */
  if (pwaNovoSW) { pwaNovoSW.postMessage({ tipo: 'SKIP_WAITING' }); setTimeout(function () { location.reload(); }, 1500); } else location.reload();
}
function pwaAvisoNovaVersao(sw) {
  pwaNovoSW = sw;
  var el = $('pwa-update'); if (el) { el.classList.remove('hide'); return; }
  el = document.createElement('div'); el.id = 'pwa-update';
  el.style.cssText = 'position:fixed;left:12px;right:12px;bottom:calc(env(safe-area-inset-bottom) + 76px);z-index:130;background:var(--g-ink);color:var(--g-on-ink);border-radius:14px;padding:12px 14px;display:flex;gap:10px;align-items:center;box-shadow:var(--g-shadow-lg);border-left:5px solid var(--dourado)';
  el.innerHTML = '<div style="flex:1;font-size:13px;font-weight:600">Nova versão do 2Gather disponível.</div><button class="g-btn g-btn--secondary g-btn--sm" data-a="pwaAtualizar">Atualizar</button>';
  document.body.appendChild(el);
}
function pwaIniciar() {
  window.addEventListener('beforeinstallprompt', function (e) { e.preventDefault(); pwaPrompt = e; pwaBotaoLogin(); if (cfg.aba === 'conta' || cfg.aba === 'mais') render(); });
  window.addEventListener('appinstalled', function () { pwaPrompt = null; var b = $('b-instalar'); if (b) b.remove(); toast('2Gather instalado ✓', 3000); });   // INSTALAR-1
  if (!MODO_PWA || !('serviceWorker' in navigator)) return;
  var recarregando = false, tinhaControle = !!navigator.serviceWorker.controller;
  navigator.serviceWorker.addEventListener('controllerchange', function () {
    /* CONFIG-2: 1º acesso (página ainda sem service worker): o novo assume esta página sem trocar nada, não recarrega
       (antes a tela abria, recarregava e desenhava tudo de novo) */
    if (!tinhaControle) { tinhaControle = true; return; }
    if (window.G2_LINK_EMAIL_ATIVO) return;   // EMAIL-1: tela de nova senha / confirmação de e-mail aberta: não recarrega (o token é de uso único)
    if (window.G2_INSTALANDO) return;   // INSTALAR-1: chegou pelo link "Instalar o app": não perde a janela de instalação
    if (recarregando) return;
    /* PWA-ATUALIZAR-1: com janela aberta ou campo em digitação, não recarrega sozinho (não perde o que está sendo preenchido): mostra o aviso "Atualizar" */
    var ae = document.activeElement, md = $('modal');
    if ((md && md.classList.contains('on')) || (ae && /^(INPUT|TEXTAREA|SELECT)$/.test(ae.tagName))) { pwaAvisoNovaVersao(null); return; }
    recarregando = true; location.reload();
  });
  navigator.serviceWorker.register('./sw.js').then(function (reg) {
    if (reg.waiting && navigator.serviceWorker.controller) pwaAvisoNovaVersao(reg.waiting);
    reg.addEventListener('updatefound', function () {
      var nw = reg.installing; if (!nw) return;
      nw.addEventListener('statechange', function () { if (nw.state === 'installed' && navigator.serviceWorker.controller) pwaAvisoNovaVersao(nw); });
    });
    setInterval(function () { reg.update().catch(function () {}); }, 30 * 60000);
    /* PWA-ATUALIZAR-1: o app instalado (principalmente no iPhone) volta do segundo plano sem recarregar a página;
       ao voltar, procura versão nova (no máximo uma vez por minuto). */
    var ultimaBusca = Date.now();
    var buscarVersao = function () {
      if (document.visibilityState === 'hidden' || Date.now() - ultimaBusca < 60000) return;
      ultimaBusca = Date.now(); reg.update().catch(function () {});
    };
    document.addEventListener('visibilitychange', buscarVersao);
    window.addEventListener('pageshow', function (e) { if (e.persisted) buscarVersao(); });
    window.addEventListener('focus', buscarVersao);
  }).catch(function () {});
}
/** Página antiga (Apps Script): avisa o novo endereço do app, se o master já o definiu. */
function avisoNovoEndereco() {
  var u = MODO_SCRIPT && igr.config && igr.config.urlPwa;
  if (!u || $('aviso-pwa')) return;
  var el = document.createElement('div'); el.id = 'aviso-pwa';
  el.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:140;background:var(--pri);color:var(--g-on-ink);padding:10px 14px;font-size:13px;line-height:1.45;display:flex;gap:10px;align-items:center';
  el.innerHTML = '<div style="flex:1"><b>O app mudou de endereço.</b> Agora ele se chama 2Gather e pode ser instalado no celular.</div>' +
    '<a href="' + esc(u) + '" target="_top" style="background:var(--g-surface);color:var(--pri);border-radius:10px;padding:8px 12px;font-weight:800;text-decoration:none;white-space:nowrap">Abrir o novo app</a>';
  document.body.appendChild(el);
}

/* ═══════════════════ v39: MENU DO USUÁRIO (canto superior direito) ═══════════════════
   Um único botão com as iniciais. Ao tocar: dados do usuário, sincronizar, trocar senha,
   política de privacidade, sair deste aparelho e sair de todos os aparelhos. */
var IC_CONFIG = '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>';
function umEstilo() { /* DS-1: o visual do botão e do menu do usuário está em design/tokens.css (.g-apphead__user, .g-menu) */ }
function umPendentes() { var p = pendentesLocais(); return p.pessoas.length + p.encontros.length; }
function garantirBotaoUsuario() {
  umEstilo();
  var b = $('g2-ubtn'), u = eu();
  if (!cfg.token) { if (b) b.style.display = 'none'; fecharMenuUsuario(); return; }
  if (!b) {
    var ancora = $('h-papel') || $('h-tit');
    if (!ancora || !ancora.parentNode) return;
    b = document.createElement('button'); b.id = 'g2-ubtn'; b.type = 'button'; b.className = 'g-avatar g-apphead__user';
    b.setAttribute('aria-haspopup', 'true'); b.setAttribute('aria-expanded', 'false');
    ancora.parentNode.insertBefore(b, ancora.nextSibling);
    b.addEventListener('click', function (ev) { ev.preventDefault(); ev.stopPropagation(); if ($('g2-umenu')) fecharMenuUsuario(); else abrirMenuUsuario(); });
  }
  b.style.display = '';
  var foto = u.pessoaId && fotoP(u.pessoaId);
  b.style.backgroundImage = foto ? "url('" + foto + "')" : '';
  b.innerHTML = (foto ? '' : esc(ini(u.nome || u.usuario || '?'))) + (umPendentes() ? '<i></i>' : '');
  b.setAttribute('aria-label', 'Menu do usuário' + (u.nome ? ': ' + u.nome : ''));
  b.title = u.nome || 'Minha conta';
}
function itemMenu(acao, ic, rot, cls) {
  return '<button type="button" data-a="' + acao + '"' + (cls ? ' class="' + cls + '"' : '') + '><svg viewBox="0 0 24 24">' + ic + '</svg>' + rot + '</button>';
}
function abrirMenuUsuario() {
  fecharMenuUsuario();
  var u = eu(), b = $('g2-ubtn'); if (!b) return;
  var np = umPendentes();
  var m = document.createElement('div'); m.id = 'g2-umenu'; m.className = 'g-menu'; m.setAttribute('role', 'menu');
  m.innerHTML = '<div class="uh">' + avatarU(u) + '<div style="min-width:0"><b>' + esc(u.nome || u.usuario || '') + '</b>' +
      '<small>' + esc([PAPEL_NOME[papel()], igrNome()].filter(Boolean).join(' · ')) + (u.usuario ? ' · @' + esc(u.usuario) : '') + '</small></div></div>' +
    '<div class="us">' + (np ? '<b style="color:var(--g-danger)">' + np + (np === 1 ? ' alteração aguardando envio' : ' alterações aguardando envio') + '</b>'
      : (cfg.ultima ? 'Sincronizado às ' + horaLocal(cfg.ultima) : 'Ainda não sincronizado')) + '</div>' +
    itemMenu('sincronizar', '<path d="M21 12a9 9 0 0 1-15.5 6.2L3 16"/><path d="M3 12a9 9 0 0 1 15.5-6.2L21 8"/><path d="M21 3v5h-5M3 21v-5h5"/>', 'Sincronizar agora') +
    (cfg.token === 'supabase-v39' && u.papel === 'master' ? itemMenu('trocarIgreja', '<path d="M3 21h18M5 21V9l7-5 7 5v12"/><path d="M9 21v-6h6v6"/>', 'Trocar de igreja / filial') : '') +   // FIL-2: só master
    itemMenu('trocarSenha', '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>', 'Trocar minha senha') +
    (cfg.token === 'supabase-v39' && window.G2_GOOGLE ? itemMenu('contaGoogle', '<circle cx="12" cy="12" r="9"/><path d="M12 8v8M8 12h8"/>', 'Conta Google') : '') +   // LOGIN-GOOGLE-1: vincular / desvincular
    itemMenu('nav', IC_CONFIG, 'Configurações').replace('data-a="nav"', 'data-a="nav" data-v="' + (cfg.modo === 'gc' ? 'mais' : 'conta') + '"') +
    itemMenu('verPolitica', '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/>', 'Política de privacidade') +
    '<hr>' +
    itemMenu('sair', '<path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4"/><path d="M10 17l-5-5 5-5M5 12h12"/>', 'Sair deste aparelho', 'dg') +
    itemMenu('sairTodos', '<rect x="2" y="4" width="13" height="10" rx="2"/><path d="M6 18h5M17 8h3a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-6"/>', 'Sair de todos os aparelhos', 'dg');
  document.body.appendChild(m);
  var r = b.getBoundingClientRect();
  m.style.top = Math.round(r.bottom + 8) + 'px';
  m.style.right = Math.max(10, Math.round(window.innerWidth - r.right)) + 'px';
  b.setAttribute('aria-expanded', 'true');
  m.addEventListener('click', function () { setTimeout(fecharMenuUsuario, 0); });     // a ação roda pelo ACOES; o menu fecha
  setTimeout(function () { var p = m.querySelector('button'); if (p) p.focus(); }, 30);
}
function fecharMenuUsuario() {
  var m = $('g2-umenu'); if (m) m.remove();
  var b = $('g2-ubtn'); if (b) b.setAttribute('aria-expanded', 'false');
}
document.addEventListener('click', function (ev) { var m = $('g2-umenu'); if (m && !m.contains(ev.target) && ev.target.id !== 'g2-ubtn') fecharMenuUsuario(); }, true);
document.addEventListener('keydown', function (ev) { if (ev.key === 'Escape' && $('g2-umenu')) { fecharMenuUsuario(); var b = $('g2-ubtn'); if (b) b.focus(); } });
window.addEventListener('resize', fecharMenuUsuario);
window.addEventListener('scroll', fecharMenuUsuario, { passive: true });
/** Supabase: encerra a sessão neste aparelho (local) ou em todos (global). */
function v39SignOut(escopo) {
  var V = window.G2_V39 || {};
  if (!V.client || !V.client.auth) return Promise.resolve();
  return Promise.resolve(V.client.auth.signOut({ scope: escopo })).then(function (r) { if (r && r.error) throw r.error; });
}

/* ───────── modal ───────── */
function abrirModal(html) {
  if (senhaObrig && String(html).indexOf('id="ns-n"') < 0) return;   // SENHA-OBRIG-1: nada abre por cima da troca obrigatória de senha
  var jaAberto = $('modal').classList.contains('on');
  $('modal-sheet').innerHTML = '<div class="grab"></div>' + html; $('modal').classList.add('on');
  if (!jaAberto && HIST_OK && cfg.token) { empilhar('modal'); modalHist = true; }
}
/* DS-5 (acessibilidade dos formulários): liga cada <label> sem "for" ao campo que vem logo depois dele
   (input/select/textarea com id), em qualquer tela ou modal, inclusive dos módulos app_v39_*. Só marcação. */
function gRotular(raiz) {
  if (!raiz || !raiz.querySelectorAll) return;
  var ls = raiz.querySelectorAll('label:not([for])');
  for (var i = 0; i < ls.length; i++) {
    var l = ls[i];
    if (l.querySelector('input,select,textarea')) continue;
    var c = l.nextElementSibling;
    if (c && !/^(INPUT|SELECT|TEXTAREA)$/.test(c.tagName)) c = c.querySelector && c.matches('div,span') && c.children.length === 1 ? c.querySelector('input[id],select[id],textarea[id]') : null;
    if (c && c.id && /^(INPUT|SELECT|TEXTAREA)$/.test(c.tagName)) l.htmlFor = c.id;
  }
}
(function () {
  function ligar() {
    gRotular(document.body);
    if (!window.MutationObserver) return;
    var pend = false;
    new MutationObserver(function () {
      if (pend) return; pend = true;
      (window.requestAnimationFrame || setTimeout)(function () { pend = false; gRotular(document.body); });
    }).observe(document.body, { childList: true, subtree: true });
  }
  if (document.body) ligar(); else document.addEventListener('DOMContentLoaded', ligar);
})();
function fecharModalSo() { if (senhaObrig) return;   // SENHA-OBRIG-1: a troca obrigatória só sai por "Salvar e continuar" ou "Sair"
  $('modal').classList.remove('on'); gcForm = cfg.aba === 'novo' ? gcForm : null; }
function fechar() {
  fecharModalSo();
  if (modalHist) { modalHist = false; ignorarPop++; try { history.back(); } catch (e) { ignorarPop--; } }
}

/* ───────── eventos ───────── */
var ACOES = {
  abrirPedidosAcesso: function () { if (window.G2_USUARIOS) G2_USUARIOS.abrir(); else toast('Atualize a página para abrir os pedidos de acesso.'); },
  cfCadIgreja: function (v) {   // CAD-IGREJA-1
    var novo = v === 'sim', ig = cfg.usuario && cfg.usuario.igrejaId;
    if (!confirm(novo ? 'Liberar esta igreja no campo "Igreja" da tela Solicitar acesso?' : 'Tirar esta igreja da tela Solicitar acesso? Pedidos já enviados continuam na lista para liberar.')) return;
    v39RpcApp('v39_signup_church_set', { p_church_id: ig, p_aceita: novo })
      .then(function () { toast(novo ? 'Igreja liberada no cadastro ✓' : 'Igreja retirada do cadastro.'); })
      .catch(function (e) { toast(/SIGNUP_POLICY_REQUIRED/.test(String(e && (e.message || e.details))) ? 'Publique a Política de Privacidade antes de liberar o cadastro.' : 'Não foi possível salvar. Tente de novo.', 5000); })
      .then(function () { cadIgr.dados = null; render(); });
  },
  meusDados: function () { if (window.G2_USUARIOS && G2_USUARIOS.meusDados) G2_USUARIOS.meusDados(); else toast('Atualize a página para abrir Meus dados.'); },   // CONFIG-3
  cfPerfisMin: function () { if (window.G2_USUARIOS && G2_USUARIOS.perfis) G2_USUARIOS.perfis(); else toast('Atualize a página para abrir os perfis.'); },   // PERFIS-1
  mapaTipo: function (v) { if (!v) mapaFiltro = {}; else mapaFiltro[v] = !mapaFiltro[v]; redesenharBlocoMapa(); },   // MAPA-TIPOS-1
  aba: function (v) { irAba(v); }, nav: function (v) { irRaiz(v); }, voltar: voltar, abrirGC: function (v) { abrirGC(v); }, editarGC: function (v) { editarGC(v); },
  excluirGC: function (v) { excluirGC(v); }, reativarGC: function (v) { reativarGC(v); }, salvarGC: function () { salvarGC(false); }, salvarGCmodal: function () { salvarGC(true); },
  escolherFoto: function () { $('foto-input').click(); },
  removerFoto: function () { fotoNova = '__remover__'; var p = $('g-fotoprev'); if (p) { p.style.backgroundImage = ''; p.style.border = ''; p.style.color = ''; } },
  filtroGC: function (v) { filtroGC = v; render(); }, filtroSetorGC: function (v) { filtroSetorGC = v || ''; render(); }, filtroLvFila: function (v) { filtroLvFila = v === 'meus' ? 'meus' : 'todos'; render(); },   // GCS-2
  filtroP: function (v) { filtroP = v; render(); },
  aprovar: aprovar, recusar: recusar, corrigirUsuario: corrigirUsuario, excluirUsuario: excluirUsuario, salvarCorrecao: salvarCorrecao, editarUsuario: editarUsuario, salvarUsuario: salvarUsuario, redefinirSenha: redefinirSenha,
  recarregarUsuarios: function () { usuariosCache = null; render(); carregarUsuarios(true); },
  trocarSenha: trocarSenha, confirmarSenha: confirmarSenha, sair: function () { sair(true); },
  contaGoogle: function () { if (window.G2_GOOGLE && G2_GOOGLE.abrirConta) G2_GOOGLE.abrirConta(); else toast('Atualize a página para vincular a conta Google.'); },   // LOGIN-GOOGLE-1
  sincronizar: function () { sincronizar(true); }, logCarregar: logCarregar, servidor: servidor, salvarServidor: function () { salvarServidor(); },
  padraoServidor: function () { salvarServidor(URL_PADRAO); },
  novaPessoa: function () { abrirPessoa(null); }, abrirPessoa: function (v) { abrirPessoa(v); }, salvarPessoa: function () { salvarPessoa(); }, modulo: abrirModulo,
    instProfForm: instProfForm, instProfSalvar: instProfSalvar,
    instTab: function (v) { if (v !== cfg.aba) { cursoAberto = ''; irAba(v); } },
    partInstAdd: partInstAdd, partInstRem: partInstRem, partInstSalvar: partInstSalvar,
    estTab: function (v) { estUI.tab = v; render(); }, estFiltro: function (v) { estUI.filtro = v; render(); },
    estHist: function (v) { estUI.hist = v; render(); }, estHistTipo: function (v) { estUI.histTipo = v; render(); },
    estNovaEntrega: estNovaEntrega, estFlPessoa: estFlPessoa,
    estFlTrocar: function () { estFlLer(); estFl.pessoa = null; estFl.resumo = null; estFl.itens = []; estFl.res = []; estFlTela(); },
    estFlAdd: estFlAdd, estFlRem: function (v) { estFlLer(); estFl.itens.splice(Number(v), 1); estFlTela(); },
    estFlFoto: estFlFoto, estFlRecRem: function () { estFlLer(); estFl.receita = ''; estFlTela(); }, estFlConfirmar: estFlConfirmar,
    estComprovante: function () { estComprovante2(); }, estComprovanteDe: estComprovanteDe,
    estEntregaAbrir: estEntregaAbrir, estVerReceita: estVerReceita, estMovAbrir: estMovAbrir,
    estEstornarAbrir: estEstornarAbrir, estEstornarOk: estEstornarOk,
    estProdutoAbrir: estProdutoAbrir, estProdutoForm: function (v) { estProdutoForm(v || ''); }, estProdutoSalvar: function (v) { estProdutoSalvar(v || ''); },
    estEntradaForm: function (v) { estEntradaForm(v || ''); }, estEntradaSalvar: estEntradaSalvar,
    estBaixaForm: estBaixaForm, estBaixaSalvar: estBaixaSalvar, estExportar: estExportar,
    instProfAgenda: function (v) { var p = v.split('|'); instAgendaDe(p[0], p[1], p[2]); },
    instAgendaProf: function (v) { var pr = profissionaisDe(instD.agendas).filter(function (x) { return x.id === v; })[0] || (instD.profissionais || []).filter(function (x) { return x.id === v; })[0]; instAgendaForm('', { profissionalId: v, especialidade: (pr && pr.especialidade) || '', nome: pr ? pr.nome + ' — ' + ((pr && pr.especialidade) || '') : '' }); },
    instFiltroEsp: function (v) { instFiltroEsp = v || ''; render(); },
    instFlEsp: function (v) { instFl.esp = v; instFl.agenda = ''; instFluxo(); },
    instSemana: function (v) { instIrSemana(v); },
    instAbrirAgenda: function (v) { instSel.agenda = v; instSel.data = hoje(); instSel.ini = inicioSemana(hoje()); if (cfg.aba === 'instagenda') render(); else irAba('instagenda'); },
    instNovoAg: function (v) { instNovoAg(); }, instAgendarSlot: function (v) { var p = v.split('|'); instNovoAg(p[0], p[1], p[2]); },
    instDia: function (v) { instSel.data = v; render(); },
    instFlAgenda: function (v) { instFl.agenda = v; var a0 = agendaPor(v); if (a0) instFl.esp = espChave(a0); instFluxo(); }, instFlDia: function (v) { instFl.data = v; instFluxo(); }, instFlHora: function (v) { instFl.hora = v; instFluxo(); },
    instFlPessoa: instFlPessoa, instFlConfirmar: instFlConfirmar, instCompartilhar: instCompartilhar,
    instFlVoltar: function (v) { var f = instFl; if (v === 'esp') { f.esp = ''; f.agenda = ''; f.data = ''; f.hora = ''; f.pessoa = null; } else if (v === 'agenda') { f.agenda = ''; var gx = gruposEsp(instD.agendas.filter(function (a) { return a.ativa && podeAgendarNa(a); })).filter(function (g) { return g.chave === f.esp; })[0]; if (gx && gx.agendas.length === 1) f.esp = ''; f.data = ''; f.hora = ''; f.pessoa = null; } else if (v === 'data') { f.data = ''; f.hora = ''; f.pessoa = null; } else if (v === 'hora') { f.hora = ''; f.pessoa = null; } else f.pessoa = null; instFluxo(); },
    instStatusAt: instStatusAt, instRemarcar: instRemarcarAbrir, instRemDia: function (v) { instFl.data = v; instRemFluxo(); }, instRemHora: instRemConfirmar,
    instAtender: instAtender, instRegSalvar: instRegSalvar, instPrTab: instPrTab, instPrImprimir: instPrImprimir,
    instPacAbrir: function () { irAba('instpac'); }, instPacVer: instPacVer, instIdentForm: instIdentForm, instIdentSalvar: instIdentSalvar, instIdentLogo: instIdentLogo,
    instIdentLogoIgreja: function () { var l = (igr && (igr.logo || igr.icone)) || ''; if (/^data:image/.test(l)) { instIdent.logo = l; instIdentPintarLogo(); } else toast('A igreja não tem logo cadastrada.'); },
    instIdentLogoRem: function () { instIdent.logo = ''; instIdentPintarLogo(); }, instIdentIgreja: instIdentIgreja, instRegProfForm: instRegProfForm, instRegProfSalvar: instRegProfSalvar,
    instNovoAtendido: function (v) { instNovoAtendido(v); },
    instCdIgreja: function (v) { instCd.igreja = v === '1'; instCdTela(); if (instCd.igreja) setTimeout(function () { try { $('cd-busca').focus(); } catch (e) {} }, 250); },
    instCdEscolher: function (v) { var x = (instCd.res || []).filter(function (r) { return r.id === v; })[0]; if (x) instCdConcluir({ id: x.id, nome: x.nome, codigo: x.codigo, autorizou: x.autorizou }); },
    instCdSalvar: instCdSalvar,
    instAgendaForm: function (v) { instAgendaForm(v); }, instAgendaSalvar: function () { instAgendaSalvar(); }, instAgendaExcluir: function () { if (confirm('Excluir esta agenda? Os atendimentos já realizados continuam guardados.')) instAgendaSalvar(true); },
    instBloqAdd: function () { var d = $('ag-bloqd').value; if (d && instAgForm.bloq.indexOf(d) < 0) { instAgForm.bloq.push(d); pintarBloq(); } $('ag-bloqd').value = ''; },
    instBloqRem: function (v) { instAgForm.bloq = instAgForm.bloq.filter(function (x) { return x !== v; }); pintarBloq(); },
    instEmBreve: function (v) { abrirModal('<h2>' + esc(v) + '</h2><div class="g-alert g-alert--warning" style="margin-top:8px"><b>Em construção.</b> Entrada e saída de produtos, saldo em estoque, limite de entrega por pessoa' + (/Farm/.test(v) ? ' e receita registrada com imagem para medicamentos' : '') + ' — usando a mesma base de pessoas do Instituto.</div><div class="gap"></div><button class="g-btn g-btn--primary" data-a="fechar">Entendi</button>'); },
    fpCam: function () { $('fp-cam').click(); }, fpGal: function () { $('fp-gal').click(); }, fpRem: function () { fotoEscolhida('__remover__'); },
    fotoDireta: function (v) { trocarFotoDireta(v); },
    verFotoPessoa: function (v) { verFotoPessoa(v); }, fpVer: function () { verFotoCampo(); },   // MEMBROS-FOTO-1
    muralTipo: function (v) { var t = $('mural-txt') ? $('mural-txt').value : ''; muralTipo = v; render(); if ($('mural-txt')) $('mural-txt').value = t; },
    muralFiltro: function (v) { muralFiltro = v; render(); },
    muralPostar: function () { var t = ($('mural-txt').value || '').trim(); if (t.length < 3) return toast('Escreva a mensagem.'); muralAcao('muralPostar', { tipo: muralTipo, texto: t }, 'Publicado no mural ✓'); },
    muralApagar: function (v) { if (confirm('Apagar esta mensagem do mural?')) muralAcao('muralApagar', { id: v }, 'Mensagem apagada'); },
    muralOrar: function (v) { muralAcao('muralOrar', { id: v }); }, muralReagir: muralReagir, notifAtivar: notifAtivar,
    filtroCh: function (v) { filtroCh = v; render(); }, chTodosP: chTodosP,
    lvIrForm: function () { var t = $('lv-tabs'); if (!t) { lvModoCad = 'visitante'; irAba('lvnovo'); t = $('lv-tabs'); }   // INICIO-1: do Início, abre o cadastro
      if (t) t.scrollIntoView({ behavior: 'smooth', block: 'start' }); setTimeout(function () { if ($('v-nome')) $('v-nome').focus(); }, 350); },
    encSel: function (v) { chDraft = null; cfg.dataChamada = v; cfg.dataChamadaGC = gcA(); salvarCfg(); render(); },
    avisarEscala: function (v) { avisarEscalaModal(v); }, recEnviar: recEnviar, salvarSenhaNova: salvarSenhaNova,
    sairSenhaTemp: function () { senhaObrig = false; fechar(); sair(false); },
    evEscolherImg: function () { $('msg-input').click(); }, evRemImg: function () { msgImgNova = '__remover__'; pintarImgMsg(''); },
    evMensagem: evMensagem, msgApi: msgApi, msgCompartilhar: msgCompartilhar, msgIndividual: msgIndividual, msgFeito: msgFeito, excluirPessoa: excluirPessoa,
  salvarChamada: salvarChamada, remChamada: remChamada, addChamada: abrirAddChamada,
  trvEncerrar: trvEncerrar, trvReabrir: trvReabrir, trvReabrirOk: trvReabrirOk,
  incluirChamada: function (v) { incluirNaChamada(v, false); fechar(); render(); var p = db.pessoas.filter(function (x) { return x.id === v; })[0]; toast((p ? nomeChamado(p) : 'Pessoa') + ' incluído(a) na chamada'); },
  novoVisitanteChamada: function () { fechar(); abrirPessoa(null, { addChamada: true, tipo: 'Visitante', prim: ($('ch-data') && $('ch-data').value) || dataChamada() }); }, trocarGC: function (v) { cfg.gcAtual = v; cfg.aba = 'painel'; salvarCfg(); window.scrollTo(0, 0); render(); }, csv: exportarCSV, fechar: fechar,
    faltaJust: function (v) { faltaResponder(v, 'justificativa'); }, faltaVoltou: function (v) { faltaResponder(v, 'retorno'); },   // GC-FALTAS-1
    lvSalvarNovo: function () { lvSalvarForm(null); }, lvEditar: function (v) { lvAbrirForm(v); }, lvForaJanela: lvForaJanela, lvForaJanelaReenviar: lvForaJanelaReenviar, lvForaJanelaDescartar: lvForaJanelaDescartar, lvSalvarEd: function (v) { lvSalvarForm(v); },
    lvNovoModal: function () { lvAbrirForm(null); }, lvDirecionar: lvDirecionar,
    lerAlerta: lerAlerta, lvVincular: function (v) { lvVincular(v, ''); }, lvForcarNovo: function () { fechar(); lvSalvarForm(null, true); },
    lvMesmaPessoa: function () {   // LV-RASC-1: Membro sem GC já cadastrado — nada é gravado e o próximo cadastro começa vazio
      var m = lvPendente ? (lvPendente._modo || 'membro') : 'membro'; lvPendente = null; fechar();
      if (cfg.aba === 'lvnovo') { lvRascDescartar = m; render(); }
      toast('Ok — a pessoa já está na base. Nada foi cadastrado.', 3500);
    },
    lvVincularFila: function (v) { var p = pessoaPor(v); if (p && p.matchId) lvVincular(p.matchId, p.id); }, lvNaoEMesma: lvNaoEMesma, gcAssociar: gcAssociar, gcForcarNovo: function () { fechar(); var pd = gcPendente; gcPendente = null; if (pd) pd.seguir(); },
    gcAbrirExistente: function (v) { gcPendente = null; fechar(); abrirPessoa(v); },
    orgTog: function (v) { if (orgAbertos[v]) delete orgAbertos[v]; else orgAbertos[v] = 1; render(); }, lvDevolver: lvDevolver, lvReencaminhar: lvReencaminhar, lvLiberar: lvLiberar, lvRegistrar: lvRegistrar,
    lvSalvarVisita: lvSalvarVisita, lvEncerrar: lvEncerrar, lvConfirmarEncerrar: lvConfirmarEncerrar, lvTrocar: lvTrocar,
    lvConfirmarTroca: lvConfirmarTroca, lvHistorico: lvHistorico, lvAbrirGC: function (v) { navegar(function () { cfg.modo = 'gc'; cfg.gcAtual = v; cfg.aba = 'lar'; }); },
    lvFiltro: function (v) { lvFiltroSel = v; render(); },
    filtroCulto: function (v) { filtroCulto = v; render(); },
    evSec: function (v, el) { var b = el && el.nextElementSibling; if (!b) return; var ab = b.classList.toggle('hide') === false;   // CAL-1A2: abre/fecha seção do formulário
      el.setAttribute('aria-expanded', ab ? 'true' : 'false'); var s = el.querySelector('[data-seta]'); if (s) s.textContent = ab ? '▴' : '▾'; },
    calEv: calEv, calMinEv: calMinEv, calAbrirMin: function (v) { fechar(); if (window.G2_MIN && G2_MIN.abrir) G2_MIN.abrir(v, 'agenda'); },   // CAL-1A
    evNovo: evNovo, evEditar: evEditar, evSalvar: evSalvar, evLiberar: evLiberar,
    evExcluir: evExcluir, evValores: evValores, evSalvarValores: evSalvarValores, evRecados: evRecados, evSalvarRecados: evSalvarRecados,
    evFicha: evFicha, evSemana: evSemana, escolherLogo: function () { $('logo-input').click(); },
    removerLogo: function () { cfgDraft = lerCfgForm(); logoNovo = '__remover__'; render(); },
    escolherIcone: function () { $('icone-input').click(); },
    removerIcone: function () { cfgDraft = lerCfgForm(); iconeNovo = '__remover__'; render(); },
    escolherIconeGC: function () { $('iconegc-input').click(); },
    removerIconeGC: function () { iconeGCNovo = '__remover__'; pintarIconeGC(''); },
    cfAddCulto: function () { cfgDraft = lerCfgForm(); cfgDraft.cultos.push({ dia: '0', horario: '19:00', nome: '' }); render(); },
    cfBairrosCorreios: function () { cfBairrosCorreios(); },   // BAI-1
    cfRemBairro: function (v) { cfgDraft = lerCfgForm(); cfgDraft.bairros.splice(+v, 1); render(); },
    cfAddBairros: cfAddBairros,
    cfCor: function (v) { $('cf-cor').value = v; aplicarCor(v); var sp = document.querySelectorAll('.cores span'); for (var i = 0; i < sp.length; i++) sp[i].classList.toggle('on', sp[i].getAttribute('data-v') === v); }, cfImportBairros: cfImportBairros,
    cfCorrigirBairros: function () {
      var mud = JSON.stringify((lerCfgForm() || {}).bairros || []) !== JSON.stringify((igr.config && igr.config.bairros) || []);
      if (mud) return toast('Salve as configurações antes de corrigir os cadastros.');
      if (confirm('Ajustar a grafia do bairro nos cadastros para os nomes da lista?')) corrigirGrafiaBairros();
    },
    filtroM: function (v) { filtroM = v; render(); }, fichaPessoa: fichaPessoa,
    perfilEditar: function (v) { var p = pessoaPor(v); if (!p) return; if (p.gcId && cfg.modo === 'gc' && p.gcId === gcA()) abrirPessoa(v); else if (p.gcId) abrirPessoa(v); else lvEditar(v); }, csvConsulta: csvConsulta,
    cfRemCulto: function (v) { cfgDraft = lerCfgForm(); cfgDraft.cultos.splice(+v, 1); render(); }, cfSalvar: cfSalvar,
    cfJorAdd: function () { jorLer(); cfgDraft = lerCfgForm(); jorDraft.etapas.push({ nome: '', orig: '' }); render(); },
    cfJorRem: function (v) {
      jorLer(); cfgDraft = lerCfgForm(); var i = +v, d = jorDraft;
      if (d.etapas.length <= 1) return toast('Mantenha ao menos uma etapa.');
      d.etapas.splice(i, 1);
      ['visitante', 'promovido', 'membro'].forEach(function (k) { if (d[k] === i) d[k] = 0; else if (d[k] > i) d[k]--; });
      render();
    },
    cfJorMover: function (v) {
      jorLer(); cfgDraft = lerCfgForm(); var q = String(v).split('|'), i = +q[0], j = i + (+q[1]), d = jorDraft;
      if (j < 0 || j >= d.etapas.length) return;
      var t = d.etapas[i]; d.etapas[i] = d.etapas[j]; d.etapas[j] = t;
      ['visitante', 'promovido', 'membro'].forEach(function (k) { if (d[k] === i) d[k] = j; else if (d[k] === j) d[k] = i; });
      render();
    },
    cfJorSalvar: cfJorSalvar,
    encEditar: encEditar, encSalvar: encSalvar, encChamada: function (v) { cfg.dataChamada = v; cfg.dataChamadaGC = gcA(); if (cfg.aba === 'chamada') render(); else irAba('chamada'); },
    permPadrao: marcarPadraoPerms,
    sairTodos: sairTodos, encerrarSessoes: encerrarSessoes, auditoria: function () { abrirAuditoria(''); }, audBuscar: function () { abrirAuditoria($('aud-q').value); },
    anonimizar: anonimizar, verPolitica: function () { verPolitica(false); }, aceitarPolitica: aceitarPolitica, recusarPolitica: function () { consentAberto = false; sair(false); },
    cfModeloPolitica: function () { cfgDraft = lerCfgForm(); cfgDraft.politica = cfgDraft.politicaModelo || ''; render(); },
    cfInstEditar: function (v) { cfgInstAbrir(v); },   // CAD-1
    filNova: function () { filNova(); },   // FIL-1
    filSalvar: function () { filSalvar(); },
    filStatus: function (v) { filStatus(v); },
    filStatusOk: function (v) { filStatusOk(v); },
    filEntrar: function (v) { v39TrocarIgreja(v); },
    trocarIgreja: function () { abrirTrocaIgreja(); },   // FIL-2
    cfInstNovo: function () { cfgInstAbrir(''); },
    cfPoliticaAnterior: function () { cfgDraft = lerCfgForm(); cfgDraft.politica = cfgDraft.politicaAnterior || ''; render(); },   // CONFIG-1b
    lgpdPublicar: lgpdPublicar, lgpdRetirarRestricao: lgpdRetirarRestricao,
    perModo: function (v) { perBI.modo = v; if (v === 'per' && !perBI.de) { var P0 = periodoBI(); perBI.de = hoje().slice(0, 7) + '-01'; perBI.ate = hoje(); } render(); }, lvModo: function (v) { lvModoCad = v; lvGCManual = false; if (!$('lv-tabs')) irAba('lvnovo'); else render(); }   /* INICIO-MEMBRO-1: o atalho do Início abre o cadastro (antes só redesenhava o Início) */, encAgendar: encAgendar, encSalvarAgenda: encSalvarAgenda, encCancelar: encCancelar,
    togFiltrosM: function () { fMAberto = !fMAberto; render(); },
    limparFiltrosM: function () { for (var k in fM) fM[k] = k === 'ordem' ? 'nome' : ''; render(); },
    filtroTipoCulto: function (v) { filtroTipoCulto = v || ''; render(); },
    filtroCurso: function (v) { filtroCurso = v; render(); }, rnNovo: rnNovo, rnEditar: rnEditar, rnSalvar: rnSalvar, rnExcluir: rnExcluir,
    rnAbrir: function (v) { navegar(function () { cursoAberto = v; }); }, rnVoltar: function () { if (navStack.length) voltar(); else { cursoAberto = ''; render(); } },
    rnPart: rnPart, rnSalvarPart: rnSalvarPart, rnRemPart: rnRemPart, rnConvites: function (v) { rnConvites(v); },
    rnChamada: rnChamada, auTodos: auTodos, auSalvar: auSalvar,
    rnAddLideres: function () { candidatosPart().forEach(function (c) { if (c.origem === 'usuario' && /Líder/.test(c.sub)) partSel[c.chave] = c; }); pintarPart(); }
};
document.addEventListener('click', function (ev) {
  var t = ev.target.closest('[data-a]'); if (!t) return;
  var a = t.getAttribute('data-a');
  if (a === 'marcar') { marcar(t.getAttribute('data-v'), t.getAttribute('data-m'), t); return; }
  if (a === 'auMarcar') { auMarcar(t.getAttribute('data-v'), t); return; }
  if (a === 'rnEnviar') { rnEnviar(t.getAttribute('data-v')); return; }      // deixa o link do WhatsApp abrir
  if (a === 'faltaEnviar') { faltaEnviar(t.getAttribute('data-v')); return; }   // GC-FALTAS-1: registra o envio e deixa o WhatsApp abrir
  if (a === 'anivEnviar') { anivMarcar(t.getAttribute('data-v')); t.textContent = 'Enviado ✓'; t.style.background = 'var(--g-success)'; return; }   // ANIV-1: deixa o WhatsApp abrir
  if (a === 'waFeito') { t.textContent = 'Enviado ✓'; t.style.background = 'var(--g-success)'; return; }
  if (a === 'pwaInstalar') { ev.preventDefault(); pwaInstalar(); return; }
  if (a === 'pwaAtualizar') { ev.preventDefault(); pwaAtualizar(); return; }
  if (ACOES[a]) { ev.preventDefault(); ACOES[a](t.getAttribute('data-v'), t); }
});
document.addEventListener('input', function (ev) {
  if (ev.target.id === 'busca-m' && false) {}
  if (ev.target.id === 'busca-p') { buscaP = ev.target.value; var pos = ev.target.selectionStart; render(); var el = $('busca-p'); el.focus(); el.setSelectionRange(pos, pos); }
  if (ev.target.id === 'cf-cnpj' || ev.target.id === 'ii-cnpj' || ev.target.id === 'fl-cnpj') ev.target.value = mascaraCnpj(ev.target.value);
    if (ev.target.id === 'ip-busca') { instPac.q = ev.target.value; clearTimeout(instPacT); instPacT = setTimeout(function () { carregarInstPac(instPac.q); }, 350); }
  if (['f-cep', 'g-cep', 'v-cep', 'cf-cep', 'ii-cep', 'fl-cep'].indexOf(ev.target.id) >= 0) {
    var pxc = ev.target.id.replace('-cep', '');
    ev.target.value = mascaraCep(ev.target.value);
    if (soDigitos(ev.target.value).length === 8) aplicarCep(pxc);
    else { var inf = $(pxc + '-cepinfo'); if (inf) inf.textContent = ''; bairroTravar(pxc, false); }
  }
  if (ev.target.id === 'busca-m') { buscaM = ev.target.value; var pm = ev.target.selectionStart; render(); var em = $('busca-m'); em.focus(); em.setSelectionRange(pm, pm); }
  if (ev.target.id === 'busca-part') { buscaPart = ev.target.value; pintarPart(); }
  if (ev.target.id === 'pf-nome' && $('pf-user') && !$('pf-user').dataset.manual) $('pf-user').value = sugerirLogin(ev.target.value);
  if (ev.target.id === 'pf-user') ev.target.dataset.manual = '1';
  if (ev.target.id === 'fl-busca' && instFl) instBuscar(ev.target.value, function (l) { instFl.res = l; if ($('fl-res')) $('fl-res').innerHTML = resultadosBusca(l); });
  if (ev.target.id === 'cd-busca' && instCd) instBuscar(ev.target.value, function (l) { instCd.res = l; if ($('cd-res')) $('cd-res').innerHTML = resultadosBuscaCd(l); });
  if (ev.target.id === 'est-busca') { estUI.busca = ev.target.value; var edd = estD[modEst()].d; if ($('est-lista') && edd) $('est-lista').innerHTML = estListaProdutos(modEst(), edd); }
  if (ev.target.id === 'est-fl-busca' && estFl) instBuscar(ev.target.value, function (l) { if (estFl) { estFl.res = l; if ($('est-fl-res')) $('est-fl-res').innerHTML = resultadosBuscaEst(l); } });
  if (ev.target.id === 'busca-partinst' && partInstCtx) instBuscar(ev.target.value, function (l) { if (partInstCtx) { partInstCtx.res = l; if ($('pi-res')) $('pi-res').innerHTML = partInstResultados(); } });
  if (ev.target.id === 'busca-add') { buscaAdd = ev.target.value.toLowerCase(); pintarAdd(); }
  if (ev.target.id === 'busca-gc') {
    var modalAberto = $('modal') && $('modal').classList.contains('on');
    if (modalAberto) return;
    buscaGC = ev.target.value.toLowerCase();
    var pos2 = ev.target.selectionStart;
    render();
    var el2 = $('busca-gc');
    if (el2) { el2.focus(); el2.setSelectionRange(pos2, pos2); }
  }
});
document.addEventListener('change', function (ev) {
  var id = ev.target.id;
  if (id === 'gcx-ordem') { ordemGC = ev.target.value; render(); return; }   // GCS-2
  if (id === 'ch-outra' && ev.target.value) { chDraft = null; cfg.dataChamada = ev.target.value; cfg.dataChamadaGC = gcA(); salvarCfg(); render(); }
  if (id === 'ch-data') { chDraft = null; cfg.dataChamada = ev.target.value; cfg.dataChamadaGC = gcA(); salvarCfg(); render(); }
  if (id === 'g-lider') { var u = (db.equipe || []).filter(function (x) { return x.id === ev.target.value; })[0]; $('g-lidernome').value = u ? u.nome : ''; }
  if (id === 'f-freqig' || id === 'v-freqig') { var qi = $(id.charAt(0) + '-igrejawrap'); if (qi) qi.classList.toggle('hide', ev.target.value !== 'Sim'); }
  if (id === 'v-real') { var ew = $('lv-estavawrap'); if (ew) ew.classList.toggle('hide', ev.target.value !== 'Sim'); }
  if (id === 'f-tipo' && $('f-status') && !$('f-status').disabled) {   // GC_PERM_1: situação travada não muda pelo tipo
    var tv = ev.target.value, fj = $('f-jornada');
    if (tv === 'Instituto') { $('f-status').value = 'Instituto'; if (fj) fj.value = 'Instituto'; }
    else {
      if (!editP || $('f-status').value === 'Instituto') $('f-status').value = tv === 'Visitante' ? 'Em visita' : 'Ativo';
      if (fj && fj.value === 'Instituto') fj.value = tv === 'Visitante' ? JV() : JM();
    }
  }
  if (id === 'f-status' && ev.target.value === 'Instituto' && $('f-tipo')) { $('f-tipo').value = 'Instituto'; if ($('f-jornada')) $('f-jornada').value = 'Instituto'; }
  if (id === 'en-origem' && ev.target.value === 'Compra' && window.G2_INST && typeof G2_INST.abrirCompra === 'function') {
    var prodC = $('en-prod') ? $('en-prod').value : ''; fechar(); G2_INST.abrirCompra(modEst(), prodC);
  }
  if (id === 'fp-cam' || id === 'fp-gal') { processarFotoPessoa(ev.target.files[0], fotoEscolhida); ev.target.value = ''; }
  if (id === 'foto-input') { processarFoto(ev.target.files[0]); ev.target.value = ''; }
  if (id === 'icone-input') { processarIcone(ev.target.files[0], 256, function (u) { cfgDraft = lerCfgForm(); iconeNovo = u; render(); }); ev.target.value = ''; }
  if (id === 'iconegc-input') { processarIcone(ev.target.files[0], 192, function (u) { iconeGCNovo = u; pintarIconeGC(u); }); ev.target.value = ''; }
  if (lvModoCad === 'membro' && ['v-sexo', 'v-nasc', 'v-bairro', 'v-cidade'].indexOf(id) >= 0) lvAtualizarGC();
  if (id === 'v-gc') lvGCManual = true;
  if (id === 'f-canal' || id === 'v-canal') { var cwr = $(id.charAt(0) + '-canalwrap'); if (cwr) cwr.classList.toggle('hide', ev.target.value !== 'Outros'); }
  if (id === 'g-tipo') { var pw = $('g-pubwrap'); if (pw) pw.classList.toggle('hide', ev.target.value !== 'Jovens e adolescentes'); }
  if (['g-tipo', 'g-sexogc', 'g-idmin', 'g-idmax', 'g-lider'].indexOf(id) >= 0) filtrarDiscGC(gcForm);   // GC-DISC-2
  if (id === 'f-nasc' || id === 'v-nasc' || id === 'f-consent' || id === 'v-consent' || id === 'i-nasc' || id === 'i-consent') pintarConsent(id.charAt(0));
  if (id === 'ag-tipo' && instAgForm) { instAgForm.tipo = ev.target.value; $('ag-prof').innerHTML = opcoesProfissionais(ev.target.value, ''); if ($('ag-profdica')) $('ag-profdica').innerHTML = dicaProfissionalV39(ev.target.value); }
  if (id === 'cu-usuario') { var cw = $('cu-senhawrap'), bo = document.querySelector('[data-a=salvarCorrecao]'); if (cw && bo) cw.classList.toggle('hide', ev.target.value.trim().toLowerCase() === bo.getAttribute('data-orig')); }
  if (id === 'per-mes') { perBI.mes = ev.target.value; render(); }
  if (id === 'per-de' || id === 'per-ate') { perBI[id === 'per-de' ? 'de' : 'ate'] = ev.target.value; if (perBI.de && perBI.ate) render(); }
  if (ev.target.classList && ev.target.classList.contains('rn-part')) partToggle(ev.target.value, ev.target.checked);
  if (id === 'rn-gcadd' && ev.target.value) {
    var gsel = ev.target.value, nAdd = 0;
    candidatosPart().forEach(function (c) { if (c.origem === 'pessoa' && c.gcId === gsel && !partSel[c.chave]) { partSel[c.chave] = c; nAdd++; } });
    ev.target.value = ''; pintarPart(); toast(nAdd + ' pessoa(s) do ' + gcNome(gsel) + ' adicionada(s)');
  }
  if (id === 'rn-rec') { var rw = $('rn-recwrap'); if (rw) rw.classList.toggle('hide', ev.target.value === 'unica'); }
  if (ev.target.classList && ev.target.classList.contains('fm')) {
    var kf = ev.target.getAttribute('data-k'); fM[kf] = ev.target.type === 'checkbox' ? (ev.target.checked ? '1' : '') : ev.target.value; render();
  }
  if (/-bairrosel$/.test(id)) bairroEscolhido(ev.target);
  if (id === 'logo-input') { processarLogo(ev.target.files[0]); ev.target.value = ''; }
  if (id === 'msg-input') { processarImgMsg(ev.target.files[0]); ev.target.value = ''; }
  if (id === 'ev-msgpub') { var gw = $('ev-msggcwrap'); if (gw) gw.classList.toggle('hide', ev.target.value !== 'gc'); }
  if (id === 'ev-msgprog') {
    var qw = $('ev-msgquandowrap'); if (qw) qw.classList.toggle('hide', ev.target.value !== 'sim');
    var qd = $('ev-msgquando');
    if (ev.target.value === 'sim' && qd && !qd.value) { var dEv = ($('ev-data') && $('ev-data').value) || hoje(); qd.value = (dEv > hoje() ? dEv : hoje()) + 'T' + (dEv > hoje() ? '09:00' : hhmm(Math.min(new Date().getHours() * 60 + new Date().getMinutes() + 30, 1439))); }
  }
  if (ev.target.classList && ev.target.classList.contains('eu-perm')) pintarTagsPerms();
  if (id === 'eu-papel') marcarPadraoPerms();
  if (id === 'cf-cor') { aplicarCor(ev.target.value); var spc = document.querySelectorAll('.cores span'); for (var ic = 0; ic < spc.length; ic++) spc[ic].classList.remove('on'); }
  if (id === 'ev-fixo' && ev.target.value !== '') {
    var cf = ((igr.config || {}).cultos || [])[+ev.target.value];
    if (cf) {
      var dd = parseData(hoje()); while (dd.getDay() !== +cf.dia) dd.setDate(dd.getDate() + 1);
      $('ev-data').value = isoData(dd); $('ev-titulo').value = cf.nome || 'Culto'; $('ev-ini').value = cf.horario || '';
      var mi = minStr(cf.horario); if (mi !== null) $('ev-fim').value = hhmm(mi + 120); $('ev-tipo').value = 'Culto';
    }
  }
});
$('modal').addEventListener('click', function (ev) { if (ev.target === this && !consentAberto && !senhaObrig) fechar(); });
if ($('b-esqueci')) $('b-esqueci').addEventListener('click', abrirRecuperar);
$('b-entrar').addEventListener('click', entrar);
$('l-senha').addEventListener('keydown', function (e) { if (e.key === 'Enter') entrar(); });
$('b-ir-cadastro').addEventListener('click', abrirCadastro);
$('b-ir-login').addEventListener('click', function () { mostrarTela('s-login'); });
$('b-cad-voltar').addEventListener('click', function () { mostrarTela('s-login'); });
$('b-cadastrar').addEventListener('click', cadastrar);
$('b-politica').addEventListener('click', function () { verPolitica(false); });
$('b-politica2').addEventListener('click', function () { verPolitica(false); });
$('c-vpol').addEventListener('click', function (e) { e.preventDefault(); verPolitica(false); });
$('b-voltar-ger').addEventListener('click', voltarRede);
$('b-voltar').addEventListener('click', voltar);
window.addEventListener('online', function () { if (cfg.token) sincronizar(false); });
setInterval(function () { if (cfg.token && (document.visibilityState === 'visible' || notifStatus() === 'granted')) sincronizar(false); }, 120000);
document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible' && cfg.token) sincronizar(false); });
if ('serviceWorker' in navigator) navigator.serviceWorker.addEventListener('message', function (e) { if (e.data && e.data.tipo === 'ABRIR' && cfg.token) irRaiz(cfg.modo === 'gc' ? 'alertas' : 'avisos'); });



/* ═══════════════════ v37: TREINAMENTOS/REUNIÕES × CURSOS DO INSTITUTO ═══════════════════
   Treinamentos/Reuniões = membros e lideranças (antigo módulo "Cursos").
   Cursos do Instituto   = inglês, informática etc.: membros da igreja e pessoas da comunidade
                           (base única de pessoas, com código e autorização LGPD). */
function modCursos() { return cfg.aba === 'instcursos' ? 'inst' : ''; }
function modDe(r) { return r && r.id ? (r.modulo || '') : modCursos(); }
function temInstCursos() { return pode('institutoCursos') || REUS('inst').length > 0; }
function temInstSaude() { return pode('instituto') || pode('agendaPastoral') || pode('prontuario'); }
function tiposReuniao(cur, mod) {
  if ((mod === undefined ? modCursos() : mod) === 'inst') return ['Curso'];
  var l = ['Reunião', 'Treinamento'];
  if (cur && l.indexOf(cur) < 0) l.push(cur);      // cadastros antigos do tipo "Curso" continuam visíveis
  return l;
}
function instTabs_v37(cur) {
  if (!(temInstCursos() && temInstSaude())) return '';     // abas só quando a pessoa tem os dois lados
  return '<div class="tabs">' + [['instituto', 'Atendimentos'], ['instcursos', 'Cursos']].map(function (x) {
    return '<button data-a="instTab" data-v="' + x[0] + '" class="' + (cur === x[0] ? 'on' : '') + '">' + x[1] + '</button>';
  }).join('') + '</div>';
}
function rInstCursos() {
  if (!temInstCursos()) return '<div class="g-empty">Sem acesso.</div>';
  var r0 = cursoAberto ? reuniaoPor(cursoAberto) : null;
  return (r0 && r0.modulo === 'inst' ? '' : instTabs('instcursos')) + rCursos();
}
/** Lista de treinamentos/reuniões (aba Treinamentos) ou de cursos (aba Cursos do Instituto): mesma lógica. */
function rCursos() {
  var mod = modCursos(), inst = mod === 'inst', r0 = cursoAberto ? reuniaoPor(cursoAberto) : null;
  if (r0 && (r0.modulo || '') === mod) return rCursoDetalhe(r0);
  cursoAberto = '';
  var gere = pode(inst ? 'institutoCursos' : 'cursos'), hj = hoje(), h = '';
  var hojeL = aulasHojeMinhas(mod);
  if (hojeL.length) h += '<div class="g-card" style="border-left:5px solid var(--dourado)"><h3>Chamadas de hoje</h3>' + hojeL.map(function (a) {
    var r = reuniaoPor(a.reuniaoId), n = Object.keys(a.presencas || {}).length;
    return '<div class="row cl" data-a="rnChamada" data-v="' + esc(a.id) + '"><div class="info"><div class="nm">' + esc(r.titulo) + (a.inicio ? ' · ' + esc(a.inicio) : '') + '</div>' +
      '<div class="sb">' + esc(r.local || '') + ' · ' + (r.participantes || []).length + ' participante(s)</div></div>' +
      '<span class="pill ' + (n ? 'p-verde' : 'p-amarelo') + '">' + (n ? 'chamada feita' : 'fazer chamada') + '</span></div>';
  }).join('') + '</div>';
  if (gere) h += '<button class="g-btn g-btn--secondary" data-a="rnNovo">' + (inst ? '+ Novo curso' : '+ Nova reunião ou treinamento') + '</button><div class="gap"></div>';
  var l = REUS(mod).filter(function (r) {
    var ult = aulasDe(r.id).slice(-1)[0], fim = ult ? ult.data : r.data;
    return filtroCurso === 'ativos' ? fim >= hj : fim < hj;
  }).sort(function (a, b) { var pa = proximaAula(a.id), pb = proximaAula(b.id); return String(pa ? pa.data : a.data).localeCompare(String(pb ? pb.data : b.data)); });
  h += '<div class="tabs">' + [['ativos', 'Em andamento'], ['encerrados', 'Encerrados']].map(function (x) {
    return '<button data-a="filtroCurso" data-v="' + x[0] + '" class="' + (filtroCurso === x[0] ? 'on' : '') + '">' + x[1] + '</button>'; }).join('') + '</div>';
  if (!l.length) return h + '<div class="g-card"><div class="g-empty">' + (filtroCurso === 'ativos' ? (gere ? 'Nenhum ' + (inst ? 'curso' : 'treinamento ou reunião') + ' em andamento.' : 'Você não é responsável por nenhuma chamada em andamento.') : 'Nenhum encerrado.') + '</div></div>';
  l.forEach(function (r) {
    var as = aulasDe(r.id), feitas = as.filter(function (a) { return Object.keys(a.presencas || {}).length; }), prox = proximaAula(r.id);
    var tp = 0, tm = 0; feitas.forEach(function (a) { for (var k in a.presencas) { tm++; if (a.presencas[k] === 'P') tp++; } });
    var pend = gere ? (r.participantes || []).filter(function (p) { return !p.enviadoEm; }).length : 0;
    h += '<div class="g-card cl" data-a="rnAbrir" data-v="' + esc(r.id) + '" style="cursor:pointer">' +
      '<div style="display:flex;justify-content:space-between;gap:8px"><div style="min-width:0"><div style="font-size:11px;color:var(--g-muted);font-weight:800;letter-spacing:.6px">' + esc((r.tipo || 'Reunião').toUpperCase()) + '</div>' +
      '<div style="font-size:16px;font-weight:800;margin-top:2px">' + esc(r.titulo) + '</div></div>' +
      (prox ? '<span class="g-badge g-badge--coral">' + (prox.data === hj ? 'hoje' : 'próx. ' + br(prox.data)) + '</span>' : '<span class="g-badge g-badge--neutral">encerrado</span>') + '</div>' +
      '<div style="font-size:12.5px;color:var(--g-muted);margin-top:6px;line-height:1.55">' + (r.tema ? '<b>Tema:</b> ' + esc(r.tema) + '<br>' : '') +
      '<b>Local:</b> ' + esc(r.local || '—') + '<br>' + quandoTexto(r) + '</div>' +
      '<div class="mini"><div><b>' + (r.participantes || []).length + '</b><span>participantes</span></div><div><b>' + feitas.length + '/' + as.length + '</b><span>chamadas</span></div>' +
      '<div><b>' + (tm ? pct(tp / tm) : '—') + '</b><span>presença</span></div><div><b style="color:' + (pend ? 'var(--vermelho)' : '') + '">' + (gere ? pend : '—') + '</b><span>convites a enviar</span></div></div></div>';
  });
  return h;
}
/* ── participantes dos cursos do Instituto: busca na base única (membros e comunidade) ── */
var partInstCtx = null;
function rnPartInst(id) {
  var r = reuniaoPor(id); if (!r) return;
  partSel = {}; (r.participantes || []).forEach(function (p) { partSel[p.chave] = p; });
  partInstCtx = { id: id, res: [] };
  partInstTela();
}
function partInstTela() {
  var r = partInstCtx && reuniaoPor(partInstCtx.id); if (!r) return;
  abrirModal('<h2 class="g-h2">Participantes do curso</h2><div class="g-sm g-muted">' + esc(r.titulo) + '</div>' +
    '<div class="g-alert g-alert--warning" style="margin:10px 0 6px;font-size:12px;line-height:1.45">Podem participar <b>membros da igreja</b> e <b>pessoas da comunidade</b>. Todos ficam na base única de pessoas (com código) e precisam ter autorização de uso dos dados (LGPD).</div>' +
    '<div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="busca-partinst" placeholder="Nome ou telefone (mín. 3 letras)" autocomplete="off"></div>' +
    '<div id="pi-res">' + partInstResultados() + '</div>' +
    '<button class="g-btn g-btn--outline g-btn--sm" data-a="instNovoAtendido" data-v="curso" style="margin-top:6px">+ Cadastrar nova pessoa</button>' +
    '<h2 class="g-section-title" style="margin-left:0">Selecionados (<span id="pi-cont">' + Object.keys(partSel).length + '</span>)</h2>' +
    '<div id="pi-sel" class="g-card lp" style="box-shadow:none;border:1px solid var(--g-line);max-height:30vh;overflow-y:auto">' + partInstSelecionados() + '</div>' +
    '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="partInstSalvar">Salvar participantes</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function partInstResultados() {
  var res = (partInstCtx && partInstCtx.res) || [];
  if (!res.length) return '<div style="font-size:12px;color:var(--tx3);padding:8px 2px">Digite ao menos 3 letras do nome ou 4 dígitos do telefone. Quem ainda não tem cadastro: toque em “Cadastrar nova pessoa”.</div>';
  return '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + res.map(function (x) {
    var ja = !!partSel['p:' + x.id];
    return '<div class="row' + (ja ? '' : ' cl') + '"' + (ja ? '' : ' data-a="partInstAdd" data-v="' + esc(x.id) + '"') + '><div class="av" style="' + corAvatar(x.nome) + '">' + ini(x.nome) + '</div>' +
      '<div class="info"><div class="nm">' + esc(x.nome) + '</div><div class="sb">' + esc(x.codigo) + (x.bairro ? ' · ' + esc(x.bairro) : '') + (x.fone4 ? ' · tel. final ' + esc(x.fone4) : '') + '</div></div>' +
      (ja ? '<span class="g-badge g-badge--success">adicionado ✓</span>' : '<span class="pill ' + (x.igreja ? 'p-dour' : 'p-cinza') + '">' + (x.igreja ? 'da igreja' : 'comunidade') + '</span>') + '</div>';
  }).join('') + '</div>';
}
function partInstSelecionados() {
  var l = Object.keys(partSel).map(function (k) { return partSel[k]; }).sort(function (a, b) { return String(a.nome).localeCompare(String(b.nome), 'pt-BR'); });
  if (!l.length) return '<div class="g-empty" style="padding:12px">Ninguém selecionado ainda.</div>';
  return l.map(function (p) {
    return '<div class="row"><div class="av" style="' + corAvatar(p.nome) + '">' + ini(p.nome) + '</div><div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
      '<div class="sb">' + (p.convidadoEm ? 'já no curso' : '<b style="color:var(--verde)">novo</b>') + (p.origem === 'instituto' ? ' · comunidade' : '') + '</div></div>' +
      '<button class="g-btn g-btn--danger g-btn--sm" data-a="partInstRem" data-v="' + esc(p.chave) + '" style="padding:6px 9px">×</button></div>';
  }).join('');
}
function partInstAtualizar() {
  if ($('pi-res')) $('pi-res').innerHTML = partInstResultados();
  if ($('pi-sel')) $('pi-sel').innerHTML = partInstSelecionados();
  if ($('pi-cont')) $('pi-cont').textContent = Object.keys(partSel).length;
}
function partInstAdd(id) {
  var x = ((partInstCtx && partInstCtx.res) || []).filter(function (r) { return r.id === id; })[0]; if (!x) return;
  var novo = { chave: 'p:' + x.id, nome: x.nome, apelido: '', fone: '', origem: x.igreja ? 'pessoa' : 'instituto', codigo: x.codigo };
  if (x.autorizou === false) {
    if (!confirm(x.nome + ' ainda não tem a autorização de uso dos dados (LGPD) registrada.\n\nConfirme que a pessoa autorizou o uso dos dados para este curso. Incluir?')) return;
    novo.autorizadoAgora = true;
  }
  partSel[novo.chave] = novo; partInstAtualizar();
}
function partInstNovo(p) {
  if (!partInstCtx) return fechar();
  var novo = { chave: 'p:' + p.id, nome: p.nome, apelido: '', fone: '', origem: 'pessoa', codigo: p.codigo };
  if (p.autorizou === false) {
    if (!confirm(p.nome + ' ainda não tem a autorização de uso dos dados (LGPD) registrada.\n\nConfirme que a pessoa autorizou o uso dos dados para este curso. Incluir?')) { partInstTela(); return; }
    novo.autorizadoAgora = true;
  }
  partSel[novo.chave] = novo; partInstTela();
}
function partInstRem(chave) { delete partSel[chave]; partInstAtualizar(); }
function partInstSalvar() {
  if (!partInstCtx) return;
  var id = partInstCtx.id, r = reuniaoPor(id), antes = {}, lista = [], aut = [];
  (r ? r.participantes || [] : []).forEach(function (p) { antes[p.chave] = 1; });
  Object.keys(partSel).forEach(function (k) { var p = partSel[k]; lista.push({ chave: p.chave }); if (p.autorizadoAgora) aut.push(p.chave.slice(2)); });
  var novos = lista.filter(function (p) { return !antes[p.chave]; }).map(function (p) { return p.chave; });
  salvarReuniaoSrv({ id: id, participantes: lista, autorizados: aut }, null).then(function (rr) {
    partInstCtx = null; fechar(); render();
    if (novos.length) rnConvites(rr.id, novos); else toast('Participantes salvos ✓');
  }).catch(function () {});
}

/* ═══════════════════ v38: INSTITUTO — MERCADO SOLIDÁRIO E FARMÁCIA SOLIDÁRIA ═══════════════════
   Entrada e saída de produtos, saldo por lote (validade mais próxima sai primeiro), limite de entrega por pessoa e período,
   receita registrada com foto (Farmácia) e histórico — tudo ligado à base única de pessoas do Instituto.
   Os dados ficam só na memória (nunca no armazenamento do aparelho). */
var IC_MERC = '<path d="M6 6h15l-1.5 9h-12z"/><path d="M6 6L5 3H2"/><circle cx="9" cy="20" r="1.5"/><circle cx="18" cy="20" r="1.5"/>';
var IC_FARM = '<rect x="3" y="9" width="18" height="12" rx="2"/><path d="M8 9V6a4 4 0 0 1 8 0v3M12 12v6M9 15h6"/>';
var EST_NOME = { mercado: 'Mercado solidário', farmacia: 'Farmácia solidária' };
function estNovo() { return { t: 0, carregando: false, erro: '', d: null }; }
var estD = { mercado: estNovo(), farmacia: estNovo() };
var estUI = { tab: 'entregar', busca: '', filtro: 'todos', hist: '7', histTipo: 'todos' };
var estFl = null, estForm = null;
function estLimpar() { estD = { mercado: estNovo(), farmacia: estNovo() }; estUI = { tab: 'entregar', busca: '', filtro: 'todos', hist: '7', histTipo: 'todos' }; estFl = null; estForm = null; }
function temEstMercado() { return pode('instMercado') || pode('institutoAdmin'); }
function temEstFarmacia() { return pode('instFarmacia') || pode('institutoAdmin'); }
function modEst() { return cfg.aba === 'instfarmacia' ? 'farmacia' : 'mercado'; }
function estQ(x) { return String(Math.round(Number(x || 0) * 1000) / 1000).replace('.', ','); }
function estNum(v) { var n = Number(String(v == null ? '' : v).replace(',', '.')); return isFinite(n) ? n : 0; }
function estProd(tipo, id) { var d = estD[tipo].d; return d ? (d.produtos.filter(function (p) { return p.id === id; })[0] || null) : null; }
function estNomeProd(tipo, id) { var p = estProd(tipo, id); return p ? p.nome + (p.apresentacao ? ' ' + p.apresentacao : '') : 'Produto'; }
function estUn(tipo, id) { var p = estProd(tipo, id); return p ? p.unidade : 'un'; }

function carregarEst(tipo, forcar) {
  var s = estD[tipo];
  if (s.carregando || (!forcar && s.t && Date.now() - s.t < 30000)) return Promise.resolve();
  // SYNC-V39-16: no v39, o Mercado/Farmácia são atendidos pelo app_v39_instituto.js; se ele ainda não carregou, espera em vez de dar erro
  if (cfg.token === 'supabase-v39' && window.G2_V39 && G2_V39.p1 && typeof G2_V39.p1.isRead === 'function' && !G2_V39.p1.isRead('estDados')) {
    s.erro = 'Carregando o módulo do Instituto… Se esta mensagem continuar, atualize a página.'; s.t = Date.now(); return Promise.resolve();
  }
  s.carregando = true;
  return chamar('estDados', { tipo: tipo }).then(function (r) { s.d = r; s.t = Date.now(); s.erro = ''; })
    .catch(function (e) { s.erro = e.message; s.t = Date.now(); toast(e.message, 5000); })
    .then(function () { s.carregando = false; if (cfg.aba === 'inst' + tipo) render(); });
}

/* ── abas do Instituto (Atendimentos · Cursos · Mercado · Farmácia) ── */
function instTabsLista() {
  var l = [];
  if (temInstSaude()) l.push(['instituto', 'Atendimentos']);
  if (temInstCursos()) l.push(['instcursos', 'Cursos']);
  if (temEstMercado()) l.push(['instmercado', 'Mercado']);
  if (temEstFarmacia()) l.push(['instfarmacia', 'Farmácia']);
  return l;
}
function instTabs(cur) {
  var l = instTabsLista(); if (l.length < 2) return '';
  return '<div class="g-tabs g-tabs--page" role="tablist">' + l.map(function (x) {
    return '<button type="button" role="tab" aria-selected="' + (cur === x[0]) + '" data-a="instTab" data-v="' + x[0] + '" class="g-tab' + (cur === x[0] ? ' is-active on' : '') + '">' + x[1] + '</button>';
  }).join('') + '</div>';
}

/* ── status do produto ── */
function estStatus(p) {
  if (!p.ativa) return ['p-cinza', 'inativo'];
  if (p.vencido > 0) return ['p-vermelho', 'vencido'];
  if (p.disponivel <= 0) return ['p-vermelho', 'zerado'];
  if (p.minimo > 0 && p.disponivel < p.minimo) return ['p-amarelo', 'baixo'];
  if (p.vence30 > 0) return ['p-amarelo', 'vence em breve'];
  return ['p-verde', 'ok'];
}
function estPill(p) { var s = estStatus(p); return '<span class="pill ' + s[0] + '">' + s[1] + '</span>'; }

/* ── entregas (agrupa as linhas de saída pelo protocolo) ── */
function estEntregas(d) {
  var g = {}, ordem = [];
  d.movimentos.forEach(function (m) {
    if (m.mov !== 'saida') return;
    var e = g[m.entregaId];
    if (!e) { e = g[m.entregaId] = { id: m.entregaId, data: m.data, hora: m.hora, pessoaId: m.pessoaId || '', pessoaNome: m.pessoaNome || '', pessoaCodigo: m.pessoaCodigo || '', itens: {}, estornado: m.estornado, estornoMotivo: m.estornoMotivo, usuarioId: m.usuarioId, usuarioNome: m.usuarioNome, temReceita: !!m.temReceita, prescritor: m.prescritor || '', obs: m.obs || '' }; ordem.push(m.entregaId); }
    e.itens[m.produtoId] = Math.round(((e.itens[m.produtoId] || 0) + m.qtd) * 1000) / 1000;
  });
  return ordem.map(function (id) { return g[id]; });
}
function estItensTexto(tipo, e) { return Object.keys(e.itens).map(function (k) { return estQ(e.itens[k]) + ' ' + estUn(tipo, k) + ' · ' + estNomeProd(tipo, k); }).join(' | '); }
function estPodeEstornar(d, m) { return d.perm.operador && !m.estornado && (d.perm.admin || (m.usuarioId === eu().id && m.data === d.hoje)); }

/* ═════ tela do módulo ═════ */
function rEstoque() {
  var tipo = modEst();
  if (!(tipo === 'mercado' ? temEstMercado() : temEstFarmacia())) return '<div class="g-empty">Sem acesso.</div>';
  carregarEst(tipo);
  var s = estD[tipo], d = s.d;
  var h = '<div class="ini-ola" style="font-size:24px">' + EST_NOME[tipo] + '</div><div class="ini-sub">' +
    (tipo === 'mercado' ? 'Entrada e saída de produtos, saldo em estoque e limite de entrega por pessoa.' : 'Medicamentos e materiais de saúde: receita registrada, validade e limite por pessoa.') + '</div>' + instTabs('inst' + tipo);
  if (!d) return h + '<div class="g-card"><div class="g-empty">' + (s.erro ? esc(s.erro) : 'Carregando estoque…') + '</div></div>';
  var op = d.perm.operador, r = d.resumo, tab = op ? estUI.tab : (estUI.tab === 'entregar' ? 'estoque' : estUI.tab);
  h += '<div class="kpis" style="margin-bottom:6px">' + kpi(r.entregasHoje, 'Entregas hoje', 'dk') + kpi(r.pessoasMes, 'Pessoas no mês') +
    kpi(r.abaixoMinimo + r.zerados, 'Baixo ou zerado', r.abaixoMinimo + r.zerados ? 'al' : '') + kpi(r.vencidos + r.vencendo, 'Vencido ou vencendo', r.vencidos + r.vencendo ? 'al' : '') + '</div>';
  if (!op) h += '<div class="g-alert g-alert--warning" style="margin:8px 0;font-size:12.5px;line-height:1.5"><b>Somente consulta.</b> ' + (tipo === 'farmacia' ? 'Você vê saldos e movimentações, sem nomes de pessoas nem receitas (dados de saúde).' : 'Para lançar entradas e entregas, peça o acesso “Mercado solidário”.') + '</div>';
  var abas = (op ? [['entregar', 'Entregar']] : []).concat([['estoque', 'Estoque'], ['historico', 'Histórico']]);
  h += '<div class="tabs">' + abas.map(function (x) { return '<button data-a="estTab" data-v="' + x[0] + '" class="' + (tab === x[0] ? 'on' : '') + '">' + x[1] + '</button>'; }).join('') + '</div>';
  h += tab === 'entregar' ? estTabEntregar(tipo, d) : tab === 'historico' ? estTabHistorico(tipo, d) : estTabEstoque(tipo, d);
  if (tipo === 'farmacia') h += '<div class="g-card" style="font-size:11.5px;color:var(--tx2);line-height:1.55;background:var(--g-warning-soft)"><b>Privacidade:</b> receitas e nomes dos atendidos aparecem <b>somente para quem opera a farmácia</b>. A foto da receita fica numa pasta privada do Drive e cada consulta é registrada na auditoria.</div>';
  return h;
}

/* ── aba Entregar ── */
function estTabEntregar(tipo, d) {
  var h = '<button class="g-btn g-btn--primary" data-a="estNovaEntrega">+ Nova entrega</button><div class="gap"></div>';
  var hj = estEntregas(d).filter(function (e) { return e.data === d.hoje; });
  h += '<h2 class="g-section-title" style="margin-left:0">Entregas de hoje</h2>';
  if (!hj.length) return h + '<div class="g-card"><div class="g-empty">Nenhuma entrega hoje.</div></div>';
  return h + '<div class="g-card lp">' + hj.map(function (e) {
    return '<div class="row cl" data-a="estEntregaAbrir" data-v="' + esc(e.id) + '"><div class="av" style="' + corAvatar(e.pessoaNome || '?') + '">' + ini(e.pessoaNome || '?') + '</div>' +
      '<div class="info"><div class="nm">' + esc(e.pessoaNome || '—') + '</div><div class="sb">' + esc(e.hora) + ' · ' + esc(estItensTexto(tipo, e)) + '</div></div>' +
      (e.estornado ? '<span class="g-badge g-badge--neutral">estornada</span>' : '<span class="g-badge g-badge--success">' + esc(e.id) + '</span>') + '</div>';
  }).join('') + '</div>';
}

/* ── aba Estoque ── */
function estFiltrar(tipo, d) {
  var q = normalizar(estUI.busca || '');
  return d.produtos.filter(function (p) {
    if (q && normalizar(p.nome + ' ' + p.apresentacao + ' ' + p.categoria + ' ' + p.codigo).indexOf(q) < 0) return false;
    if (estUI.filtro === 'baixo') return p.ativa && p.minimo > 0 && p.disponivel < p.minimo && p.disponivel > 0;
    if (estUI.filtro === 'zerado') return p.ativa && p.disponivel <= 0;
    if (estUI.filtro === 'vencendo') return p.vencido > 0 || p.vence30 > 0;
    if (estUI.filtro === 'inativo') return !p.ativa;
    return p.ativa;
  });
}
function estListaProdutos(tipo, d) {
  var l = estFiltrar(tipo, d);
  if (!l.length) return '<div class="g-empty" style="padding:14px">' + (d.produtos.length ? 'Nenhum produto neste filtro.' : 'Nenhum produto cadastrado ainda.') + '</div>';
  return l.map(function (p) {
    return '<div class="row cl" data-a="estProdutoAbrir" data-v="' + esc(p.id) + '"><div class="info"><div class="nm">' + esc(p.nome) + (p.apresentacao ? ' <span style="font-weight:500;color:var(--tx2)">' + esc(p.apresentacao) + '</span>' : '') + '</div>' +
      '<div class="sb">' + esc([p.categoria, p.minimo > 0 ? 'mín. ' + estQ(p.minimo) : '', p.exigeReceita ? 'exige receita' : ''].filter(Boolean).join(' · ') || p.codigo) + '</div></div>' +
      '<div style="text-align:right;margin-right:8px"><b style="font-size:17px">' + estQ(p.disponivel) + '</b><div class="sb">' + esc(p.unidade) + '</div></div>' + estPill(p) + '</div>';
  }).join('');
}
function estTabEstoque(tipo, d) {
  var h = '';
  if (d.perm.operador) h += '<div class="g2"><button class="g-btn g-btn--primary g-btn--sm" data-a="estEntradaForm">+ Entrada</button><button class="g-btn g-btn--outline g-btn--sm" data-a="estProdutoForm">+ Novo produto</button></div><div class="gap"></div>';
  h += '<div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="est-busca" placeholder="Buscar produto" value="' + esc(estUI.busca) + '" autocomplete="off"></div>';
  h += '<div class="tabs" style="overflow-x:auto">' + [['todos', 'Ativos'], ['baixo', 'Baixo'], ['zerado', 'Zerados'], ['vencendo', 'Validade'], ['inativo', 'Inativos']].map(function (x) {
    return '<button data-a="estFiltro" data-v="' + x[0] + '" class="' + (estUI.filtro === x[0] ? 'on' : '') + '" style="white-space:nowrap;flex:1 0 auto">' + x[1] + '</button>'; }).join('') + '</div>';
  h += '<div class="g-card lp" id="est-lista">' + estListaProdutos(tipo, d) + '</div>';
  h += '<button class="g-btn g-btn--outline g-btn--sm" data-a="estExportar" data-v="estoque">Exportar estoque (CSV)</button><div class="gap"></div>';
  return h;
}

/* ── aba Histórico ── */
function estMovsPeriodo(d) {
  var dias = estUI.hist === 'hoje' ? 0 : Number(estUI.hist) || 7, de = addDiasISO(d.hoje, -dias);
  return d.movimentos.filter(function (m) {
    if (m.data < de) return false;
    var t = estUI.histTipo; return t === 'todos' || (t === 'entradas' && m.mov === 'entrada') || (t === 'entregas' && m.mov === 'saida') || (t === 'baixas' && m.mov === 'baixa');
  });
}
function addDiasISO(iso, n) { var d = parseData(iso); d.setDate(d.getDate() + n); return isoData(d); }
function estTabHistorico(tipo, d) {
  var h = '<div class="tabs" style="overflow-x:auto">' + [['hoje', 'Hoje'], ['7', '7 dias'], ['30', '30 dias'], ['90', '90 dias']].map(function (x) {
    return '<button data-a="estHist" data-v="' + x[0] + '" class="' + (estUI.hist === x[0] ? 'on' : '') + '" style="white-space:nowrap;flex:1 0 auto">' + x[1] + '</button>'; }).join('') + '</div>';
  h += '<div class="tabs" style="overflow-x:auto">' + [['todos', 'Tudo'], ['entregas', 'Entregas'], ['entradas', 'Entradas'], ['baixas', 'Baixas']].map(function (x) {
    return '<button data-a="estHistTipo" data-v="' + x[0] + '" class="' + (estUI.histTipo === x[0] ? 'on' : '') + '" style="white-space:nowrap;flex:1 0 auto">' + x[1] + '</button>'; }).join('') + '</div>';
  var l = estMovsPeriodo(d), vistos = {}, linhas = [];
  l.forEach(function (m) {
    if (m.mov === 'saida') { if (vistos[m.entregaId]) return; vistos[m.entregaId] = 1; }
    linhas.push(m);
  });
  if (!linhas.length) return h + '<div class="g-card"><div class="g-empty">Nada neste período.</div></div>';
  var ent = {}; estEntregas(d).forEach(function (e) { ent[e.id] = e; });
  var dia = '';
  h += '<div class="g-card lp">';
  linhas.forEach(function (m) {
    if (m.data !== dia) { dia = m.data; h += '<h2 class="g-section-title" style="margin:10px 12px 2px;font-size:11px">' + (m.data === d.hoje ? 'Hoje' : DIAS[parseData(m.data).getDay()] + ', ' + brCompleto(m.data)) + '</h2>'; }
    if (m.mov === 'saida') {
      var e = ent[m.entregaId];
      h += '<div class="row cl" data-a="estEntregaAbrir" data-v="' + esc(m.entregaId) + '"><div class="info"><div class="nm">Entrega' + (e && e.pessoaNome ? ' · ' + esc(e.pessoaNome) : '') + '</div><div class="sb">' + esc(m.hora) + ' · ' + esc(e ? estItensTexto(tipo, e) : '') + '</div></div>' +
        (m.estornado ? '<span class="g-badge g-badge--neutral">estornada</span>' : '<span class="g-badge g-badge--coral">saída</span>') + '</div>';
    } else {
      var ent1 = m.mov === 'entrada';
      h += '<div class="row cl" data-a="estMovAbrir" data-v="' + esc(m.id) + '"><div class="info"><div class="nm">' + (ent1 ? 'Entrada' : 'Baixa') + ' · ' + esc(estNomeProd(tipo, m.produtoId)) + '</div><div class="sb">' + esc(m.hora) + ' · ' + (ent1 ? '+' : '−') + estQ(m.qtd) + ' ' + esc(estUn(tipo, m.produtoId)) + ' · ' + esc(m.origem || '') + (m.parte ? ' · ' + esc(m.parte) : '') + '</div></div>' +
        (m.estornado ? '<span class="g-badge g-badge--neutral">estornada</span>' : '<span class="pill ' + (ent1 ? 'p-verde' : 'p-vermelho') + '">' + (ent1 ? 'entrada' : 'baixa') + '</span>') + '</div>';
    }
  });
  h += '</div>';
  if (d.truncado) h += '<div class="sb" style="font-size:11.5px;color:var(--tx3);margin:4px 6px">Mostrando as 600 movimentações mais recentes dos últimos 90 dias.</div>';
  return h + '<button class="g-btn g-btn--outline g-btn--sm" data-a="estExportar" data-v="mov">Exportar movimentações (CSV)</button><div class="gap"></div>';
}

/* ═════ produto: detalhe, cadastro/edição ═════ */
function estProdutoAbrir(id) {
  var tipo = modEst(), d = estD[tipo].d, p = estProd(tipo, id); if (!p) return;
  var op = d.perm.operador, ms = d.movimentos.filter(function (m) { return m.produtoId === id; }).slice(0, 6);
  var h = '<h2>' + esc(p.nome) + '</h2><div class="g-sm g-muted" style="margin-bottom:8px">' + esc([p.codigo, p.categoria, p.apresentacao].filter(Boolean).join(' · ')) + ' ' + estPill(p) + '</div>' +
    '<div class="g-card kvs" style="background:var(--bg);box-shadow:none"><div class="kv"><span>Disponível</span><b>' + estQ(p.disponivel) + ' ' + esc(p.unidade) + '</b></div>' +
    (p.vencido > 0 ? '<div class="kv"><span>Vencido (dar baixa)</span><b style="color:var(--vermelho)">' + estQ(p.vencido) + ' ' + esc(p.unidade) + '</b></div>' : '') +
    '<div class="kv"><span>Estoque mínimo</span><b>' + (p.minimo > 0 ? estQ(p.minimo) : '—') + '</b></div>' +
    '<div class="kv"><span>Limite por pessoa</span><b>' + (p.limiteQtd > 0 ? estQ(p.limiteQtd) + ' ' + esc(p.unidade) + ' a cada ' + p.limiteDias + ' dias' : 'sem limite') + '</b></div>' +
    (tipo === 'farmacia' ? '<div class="kv"><span>Receita</span><b>' + (p.exigeReceita ? 'obrigatória' : 'não exigida') + '</b></div>' : '') + '</div>';
  h += '<h2 class="g-section-title" style="margin-left:0">Lotes em estoque</h2>';
  h += p.lotes.length ? '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + p.lotes.map(function (l) {
    var venc = l.validade && l.validade < d.hoje, soon = l.validade && !venc && l.validade <= addDiasISO(d.hoje, 30);
    return '<div class="row"><div class="info"><div class="nm">' + estQ(l.saldo) + ' ' + esc(p.unidade) + (l.lote ? ' · lote ' + esc(l.lote) : '') + '</div><div class="sb">' + (l.validade ? 'validade ' + brCompleto(l.validade) : 'sem validade') + ' · entrou em ' + br(l.data) + (l.origem ? ' · ' + esc(l.origem) : '') + (l.parte ? ' · ' + esc(l.parte) : '') + '</div></div>' +
      (venc ? '<span class="g-badge g-badge--danger">vencido</span>' : soon ? '<span class="g-badge g-badge--warning">vence logo</span>' : '') + '</div>';
  }).join('') + '</div>' : '<div class="g-empty" style="padding:10px">Sem saldo em lotes.</div>';
  if (ms.length) h += '<h2 class="g-section-title" style="margin-left:0">Últimas movimentações</h2><div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + ms.map(function (m) {
    return '<div class="row"><div class="info"><div class="nm">' + (m.mov === 'entrada' ? '+' : '−') + estQ(m.qtd) + ' ' + esc(p.unidade) + ' · ' + (m.mov === 'entrada' ? 'entrada' : m.mov === 'saida' ? 'entrega' : 'baixa') + '</div><div class="sb">' + brCompleto(m.data) + ' ' + esc(m.hora) + ' · ' + esc(m.usuarioNome) + '</div></div>' + (m.estornado ? '<span class="g-badge g-badge--neutral">estornada</span>' : '') + '</div>';
  }).join('') + '</div>';
  if (op) h += '<div class="gap"></div><div class="g2"><button class="g-btn g-btn--primary g-btn--sm" data-a="estEntradaForm" data-v="' + esc(id) + '">+ Entrada</button><button class="g-btn g-btn--outline g-btn--sm" data-a="estBaixaForm" data-v="' + esc(id) + '"' + (p.lotes.length ? '' : ' disabled') + '>Dar baixa</button></div><div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-a="estProdutoForm" data-v="' + esc(id) + '">Editar produto</button>';
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
var EST_CATEG = { mercado: ['Alimentos', 'Higiene pessoal', 'Limpeza', 'Vestuário', 'Outros'], farmacia: ['Medicamento', 'Material de saúde', 'Higiene / curativo', 'Outros'] };
var EST_UNIDADES = ['un', 'kg', 'g', 'L', 'pacote', 'caixa', 'cartela', 'comprimido', 'frasco', 'bisnaga', 'ampola'];
function estProdutoForm(id) {
  var tipo = modEst(), p = id ? estProd(tipo, id) : null; p = p || { nome: '', categoria: '', unidade: 'un', apresentacao: '', minimo: 0, limiteQtd: 0, limiteDias: 30, exigeReceita: false, ativa: true };
  var h = '<h2>' + (id ? 'Editar produto' : 'Novo produto') + '</h2><div class="g-sm g-muted">' + EST_NOME[tipo] + '</div>' +
    '<label>Nome *</label><input id="pf-nome" value="' + esc(p.nome) + '" placeholder="' + (tipo === 'mercado' ? 'Ex.: Arroz' : 'Ex.: Dipirona') + '" autocomplete="off">' +
    (tipo === 'farmacia' ? '<label>Apresentação (dose / forma)</label><input id="pf-apr" value="' + esc(p.apresentacao) + '" placeholder="Ex.: 500 mg · comprimido">' : '<label>Apresentação (opcional)</label><input id="pf-apr" value="' + esc(p.apresentacao) + '" placeholder="Ex.: pacote 5 kg">') +
    '<div class="g2"><div><label>Categoria</label><select id="pf-cat"><option value="">—</option>' + opts(EST_CATEG[tipo].map(function (c) { return [c, c]; }), p.categoria) + '</select></div>' +
    '<div><label>Unidade</label><input id="pf-un" list="pf-un-l" value="' + esc(p.unidade) + '"><datalist id="pf-un-l">' + EST_UNIDADES.map(function (u) { return '<option value="' + u + '">'; }).join('') + '</datalist></div></div>' +
    '<div class="g2"><div><label>Estoque mínimo</label><input id="pf-min" type="text" inputmode="decimal" value="' + (p.minimo > 0 ? estQ(p.minimo) : '') + '" placeholder="avisar abaixo de…"></div>' +
    '<div><label>Limite por pessoa</label><input id="pf-lq" type="text" inputmode="decimal" value="' + (p.limiteQtd > 0 ? estQ(p.limiteQtd) : '') + '" placeholder="vazio = sem limite"></div></div>' +
    '<label>Período do limite (dias)</label><input id="pf-ld" type="number" min="1" max="365" value="' + (p.limiteDias || 30) + '">' +
    '<div class="sb" style="font-size:11.5px;color:var(--tx3);margin:2px 2px 6px">Ex.: limite 2 e período 30 = no máximo 2 unidades por pessoa a cada 30 dias.</div>' +
    (tipo === 'farmacia' ? '<label style="display:flex;gap:10px;align-items:center;margin:8px 0"><input type="checkbox" id="pf-rec" style="width:20px;height:20px"' + (p.exigeReceita ? ' checked' : '') + '> <span>Exige receita para entregar</span></label>' : '') +
    (id ? '<label style="display:flex;gap:10px;align-items:center;margin:8px 0"><input type="checkbox" id="pf-ativa" style="width:20px;height:20px"' + (p.ativa ? ' checked' : '') + '> <span>Produto ativo (aparece nas entregas)</span></label>' : '') +
    '<div style="height:10px"></div><button class="g-btn g-btn--primary" data-a="estProdutoSalvar" data-v="' + esc(id || '') + '">Salvar produto</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
}
function estProdutoSalvar(id) {
  var tipo = modEst(), v = function (x) { var e = $(x); return e ? e.value.trim() : ''; };
  if (v('pf-nome').length < 2) return toast('Informe o nome do produto.');
  var d = { tipo: tipo, id: id || undefined, nome: v('pf-nome'), apresentacao: v('pf-apr'), categoria: v('pf-cat'), unidade: v('pf-un') || 'un', minimo: estNum(v('pf-min')), limiteQtd: estNum(v('pf-lq')), limiteDias: Number(v('pf-ld')) || 30,
    exigeReceita: $('pf-rec') ? $('pf-rec').checked : false, ativa: $('pf-ativa') ? $('pf-ativa').checked : true };
  carregando(true, 'Salvando...');
  chamar('estSalvarProduto', d).then(function () { toast('Produto salvo ✓'); fechar(); return carregarEst(tipo, true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}

/* ═════ entrada de estoque e baixa ═════ */
function estEntradaForm(pid) {
  var tipo = modEst(), d = estD[tipo].d, ativos = d.produtos.filter(function (p) { return p.ativa; });
  if (!ativos.length) { toast('Cadastre um produto primeiro.'); return estProdutoForm(''); }
  var pr = pid ? estProd(tipo, pid) : null, far = tipo === 'farmacia';
  var h = '<h2>Entrada de estoque</h2><div class="g-sm g-muted">' + EST_NOME[tipo] + '</div>' +
    '<label>Produto *</label>' + (pr ? '<input id="en-prodtxt" value="' + esc(pr.nome + (pr.apresentacao ? ' ' + pr.apresentacao : '')) + '" disabled><input type="hidden" id="en-prod" value="' + esc(pr.id) + '">' :
      '<select id="en-prod"><option value="">Escolha…</option>' + opts(ativos.map(function (p) { return [p.id, p.nome + (p.apresentacao ? ' · ' + p.apresentacao : '') + ' (' + estQ(p.disponivel) + ' ' + p.unidade + ')']; }), '') + '</select>') +
    '<div class="g2"><div><label>Quantidade *</label><input id="en-qtd" type="text" inputmode="decimal" placeholder="0"></div><div><label>Origem</label><select id="en-origem">' + opts(d.origens.map(function (o) { return [o, o]; }), 'Doação') + '</select></div></div>' +
    '<label>Doador / fornecedor</label><input id="en-parte" placeholder="Ex.: Supermercado X, campanha de Natal" autocomplete="off">' +
    '<div class="g2"><div><label>Lote' + (far ? '' : ' (opcional)') + '</label><input id="en-lote"></div><div><label>Validade' + (far ? ' *' : ' (opcional)') + '</label><input id="en-val" type="date"></div></div>' +
    '<label>Observação</label><input id="en-obs" maxlength="200">' +
    '<div style="height:10px"></div><button class="g-btn g-btn--primary" data-a="estEntradaSalvar">Registrar entrada</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
}
function estEntradaSalvar() {
  var tipo = modEst(), v = function (x) { var e = $(x); return e ? e.value.trim() : ''; };
  if (!v('en-prod')) return toast('Escolha o produto.');
  if (!(estNum(v('en-qtd')) > 0)) return toast('Informe a quantidade.');
  if (tipo === 'farmacia' && !v('en-val')) return toast('Informe a validade do medicamento.');
  carregando(true, 'Registrando...');
  chamar('estEntrada', { tipo: tipo, produtoId: v('en-prod'), qtd: estNum(v('en-qtd')), origem: v('en-origem'), parte: v('en-parte'), lote: v('en-lote'), validade: v('en-val'), obs: v('en-obs') })
    .then(function () { toast('Entrada registrada ✓'); fechar(); return carregarEst(tipo, true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}
function estBaixaForm(pid) {
  var tipo = modEst(), d = estD[tipo].d, p = estProd(tipo, pid); if (!p || !p.lotes.length) return toast('Sem saldo para dar baixa.');
  var venc = p.lotes.filter(function (l) { return l.validade && l.validade < d.hoje; })[0];
  var h = '<h2>Dar baixa</h2><div class="g-sm g-muted">' + esc(p.nome) + '</div>' +
    '<label>Lote *</label><select id="ba-lote">' + p.lotes.map(function (l) { return '<option value="' + esc(l.id) + '"' + (venc && venc.id === l.id ? ' selected' : '') + '>' + estQ(l.saldo) + ' ' + esc(p.unidade) + (l.lote ? ' · lote ' + esc(l.lote) : '') + (l.validade ? ' · val. ' + brCompleto(l.validade) : '') + '</option>'; }).join('') + '</select>' +
    '<div class="g2"><div><label>Quantidade *</label><input id="ba-qtd" type="text" inputmode="decimal" value="' + (venc ? estQ(venc.saldo) : '') + '"></div><div><label>Motivo *</label><select id="ba-motivo"><option value="">Escolha…</option>' + opts(d.motivos.map(function (o) { return [o, o]; }), venc ? 'Vencido' : '') + '</select></div></div>' +
    '<label>Observação</label><input id="ba-obs" maxlength="200">' +
    '<div class="g-alert g-alert--warning" style="margin:8px 0;font-size:12px">A baixa tira o item do estoque. Se lançou por engano, use “Estornar” no histórico.</div>' +
    '<button class="g-btn g-btn--primary" data-a="estBaixaSalvar" data-v="' + esc(pid) + '">Confirmar baixa</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>';
  abrirModal(h);
}
function estBaixaSalvar(pid) {
  var tipo = modEst(), v = function (x) { var e = $(x); return e ? e.value.trim() : ''; };
  if (!(estNum(v('ba-qtd')) > 0)) return toast('Informe a quantidade.');
  if (!v('ba-motivo')) return toast('Escolha o motivo.');
  carregando(true, 'Registrando...');
  chamar('estBaixa', { tipo: tipo, produtoId: pid, loteId: v('ba-lote'), qtd: estNum(v('ba-qtd')), motivo: v('ba-motivo'), obs: v('ba-obs') })
    .then(function () { toast('Baixa registrada ✓'); fechar(); return carregarEst(tipo, true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}

/* ═════ nova entrega ═════ */
function estNovaEntrega() {
  var tipo = modEst(), d = estD[tipo].d;
  if (!d || !d.perm.operador) return;
  if (!d.produtos.some(function (p) { return p.ativa && p.disponivel > 0; })) return toast('Não há produtos com saldo disponível.', 4000);
  estFl = { tipo: tipo, pessoa: null, res: [], resumo: null, itens: [], receita: '', prescritor: '', obs: '', excecao: '', aut: false, fim: null, prodSel: '', qtdSel: '' };
  estFlTela();
}
function estFlLer() {
  if (!estFl || estFl.fim) return;
  var g = function (id) { var e = $(id); return e ? e.value : null; };
  var x;
  if ((x = g('est-fl-presc')) !== null) estFl.prescritor = x;
  if ((x = g('est-fl-obs')) !== null) estFl.obs = x;
  if ((x = g('est-fl-exc')) !== null) estFl.excecao = x;
  if ($('est-fl-aut')) estFl.aut = $('est-fl-aut').checked;
  if ((x = g('est-fl-prod')) !== null) estFl.prodSel = x;
  if ((x = g('est-fl-qtd')) !== null) estFl.qtdSel = x;
}
function resultadosBuscaEst(l) {
  if (!l || !l.length) return '<div style="font-size:12px;color:var(--tx3);padding:8px 2px">Digite ao menos 3 letras do nome ou 4 dígitos do telefone. Quem ainda não tem cadastro: toque em “Cadastrar nova pessoa”.</div>';
  return '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + l.map(function (x) {
    return '<div class="row cl" data-a="estFlPessoa" data-v="' + esc(x.id) + '"><div class="av" style="' + corAvatar(x.nome) + '">' + ini(x.nome) + '</div><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
      '<div class="sb">' + esc(x.codigo) + (x.bairro ? ' · ' + esc(x.bairro) : '') + (x.fone4 ? ' · tel. final ' + esc(x.fone4) : '') + '</div></div><span class="pill ' + (x.igreja ? 'p-dour' : 'p-cinza') + '">' + (x.igreja ? 'da igreja' : 'Instituto') + '</span></div>';
  }).join('') + '</div>';
}
/** Avisos de uma linha: saldo e limite por pessoa. */
function estFlAviso(it) {
  var f = estFl, p = estProd(f.tipo, it.produtoId); if (!p) return { bloqueia: true, txt: 'Produto não encontrado.' };
  if (it.qtd > p.disponivel) return { bloqueia: true, txt: 'Saldo insuficiente (disponível ' + estQ(p.disponivel) + ').' };
  if (p.limiteQtd > 0) {
    var ja = (f.resumo && f.resumo.retirado && f.resumo.retirado[p.id]) || 0;
    if (Math.round((ja + it.qtd) * 1000) / 1000 > p.limiteQtd) return { excede: true, txt: 'Passa do limite: já retirou ' + estQ(ja) + ' de ' + estQ(p.limiteQtd) + ' ' + p.unidade + ' nos últimos ' + p.limiteDias + ' dias.' };
  }
  return null;
}
function estFlTela() {
  var f = estFl, tipo = f.tipo, d = estD[tipo].d, h = '<h2>Nova entrega</h2><div class="g-sm g-muted" style="margin-bottom:6px">' + EST_NOME[tipo] + '</div>';
  if (f.fim) return estComprovante();
  if (!f.pessoa) {
    h += '<div class="sb" style="font-size:13px;margin:6px 0">1. Quem vai receber?</div><div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input id="est-fl-busca" placeholder="Nome ou telefone (mín. 3 letras)" autocomplete="off"></div>' +
      '<div id="est-fl-res">' + resultadosBuscaEst(f.res) + '</div><button class="g-btn g-btn--outline" data-a="instNovoAtendido" data-v="estoque" style="margin-top:8px">+ Cadastrar nova pessoa</button>';
  } else {
    h += '<div style="display:flex;flex-wrap:wrap;gap:5px;margin:4px 0 8px"><span class="g-badge g-badge--success" data-a="estFlTrocar" style="cursor:pointer">' + esc(f.pessoa.nome) + ' · ' + esc(f.pessoa.codigo) + ' ✎</span></div>';
    var ult = (f.resumo && f.resumo.ultimas) || [];
    if (ult.length) h += '<div class="sb" style="font-size:11.5px;color:var(--tx2);margin:0 2px 8px;line-height:1.5"><b>Últimas retiradas:</b> ' + ult.map(function (u) {
      return br(u.data) + ' (' + u.itens.map(function (i) { return estQ(i.qtd) + ' ' + estNomeProd(tipo, i.produtoId); }).join(', ') + ')'; }).join(' · ') + '</div>';
    else h += '<div class="sb" style="font-size:11.5px;color:var(--tx2);margin:0 2px 8px">Primeira retirada registrada para esta pessoa.</div>';
    h += '<div class="sb" style="font-size:13px;margin:6px 0">2. O que será entregue?</div>';
    var temExc = false, bloq = false, exigeRec = false;
    if (f.itens.length) {
      h += '<div class="g-card lp" style="box-shadow:none;background:var(--bg)">' + f.itens.map(function (it, i) {
        var av = estFlAviso(it), p = estProd(tipo, it.produtoId); if (av && av.excede) { temExc = true; if (!pode('institutoAdmin')) bloq = true; } if (av && av.bloqueia) bloq = true; if (p && p.exigeReceita) exigeRec = true;
        return '<div class="row"><div class="info"><div class="nm">' + estQ(it.qtd) + ' ' + esc(p ? p.unidade : '') + ' · ' + esc(estNomeProd(tipo, it.produtoId)) + '</div>' +
          (av ? '<div class="sb" style="color:' + (av.bloqueia ? 'var(--vermelho)' : 'var(--g-warning-ink)') + '">' + esc(av.txt) + '</div>' : (p && p.exigeReceita ? '<div class="sb">exige receita</div>' : '')) + '</div>' +
          '<button class="g-btn g-btn--danger g-btn--sm" data-a="estFlRem" data-v="' + i + '" style="padding:6px 9px">×</button></div>';
      }).join('') + '</div>';
    }
    var disp = d.produtos.filter(function (p) { return p.ativa && p.disponivel > 0; });
    h += '<div style="display:flex;gap:6px;align-items:flex-end;margin-top:6px"><div style="flex:1;min-width:0"><label style="margin-top:0">Produto</label><select id="est-fl-prod"><option value="">Escolha…</option>' +
      opts(disp.map(function (p) { return [p.id, p.nome + (p.apresentacao ? ' · ' + p.apresentacao : '') + ' — ' + estQ(p.disponivel) + ' ' + p.unidade]; }), f.prodSel) + '</select></div>' +
      '<div style="width:86px"><label style="margin-top:0">Qtd</label><input id="est-fl-qtd" type="text" inputmode="decimal" value="' + esc(f.qtdSel) + '" placeholder="1"></div>' +
      '<button class="g-btn g-btn--primary g-btn--sm" data-a="estFlAdd" style="height:44px">Incluir</button></div>';
    if (tipo === 'farmacia') {
      h += '<div class="sb" style="font-size:13px;margin:12px 0 4px">3. Receita ' + (exigeRec ? '<b style="color:var(--vermelho)">(obrigatória)</b>' : '(opcional)') + '</div>';
      if (f.receita) h += '<div style="display:flex;gap:10px;align-items:center"><img src="' + f.receita + '" alt="Receita" style="width:84px;height:84px;object-fit:cover;border-radius:10px;border:1px solid var(--g-line)"><div style="flex:1"><div class="sb" style="font-size:12.5px">Receita anexada ✓</div><button class="g-btn g-btn--outline g-btn--sm" data-a="estFlRecRem" style="margin-top:4px">Remover / trocar</button></div></div>';
      else h += '<div class="g2"><button class="g-btn g-btn--outline g-btn--sm" data-a="estFlFoto" data-v="cam">📷 Tirar foto</button><button class="g-btn g-btn--outline g-btn--sm" data-a="estFlFoto" data-v="gal">🖼 Galeria</button></div>';
      h += '<label>Prescritor / CRM (opcional)</label><input id="est-fl-presc" value="' + esc(f.prescritor) + '" maxlength="80" placeholder="Ex.: Dra. Ana · CRM 12345">';
    }
    if (temExc) {
      h += pode('institutoAdmin') ? '<div class="g-alert g-alert--warning" style="margin:10px 0 4px;font-size:12.5px;line-height:1.5"><b>Exceção ao limite.</b> Como coordenação, você pode autorizar com justificativa (fica registrada).</div><label>Justificativa da exceção *</label><input id="est-fl-exc" value="' + esc(f.excecao) + '" maxlength="200" placeholder="Ex.: família numerosa, receita contínua">'
        : '<div class="g-alert g-alert--warning" style="margin:10px 0 4px;font-size:12.5px;line-height:1.5"><b>Limite excedido.</b> Reduza a quantidade ou peça a autorização da coordenação.</div>';
    }
    h += '<label>Observação (opcional)</label><input id="est-fl-obs" value="' + esc(f.obs) + '" maxlength="200">';
    if (!f.pessoa.autorizou) h += '<label style="display:flex;gap:10px;align-items:flex-start;margin:10px 0 0;font-size:12.5px;color:var(--g-warning-ink)"><input type="checkbox" id="est-fl-aut" style="width:20px;height:20px;flex:0 0 20px"' + (f.aut ? ' checked' : '') + '> <span>Confirmo que a pessoa <b>autorizou o uso dos dados</b> (LGPD) para esta entrega.</span></label>';
    h += '<div style="height:12px"></div><button class="g-btn g-btn--primary" data-a="estFlConfirmar"' + (f.itens.length && !bloq ? '' : ' disabled') + '>Registrar entrega</button>';
  }
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  if (!f.pessoa && $('est-fl-busca')) setTimeout(function () { try { $('est-fl-busca').focus(); } catch (e) {} }, 250);
}
function estFlPessoa(id) {
  var x = (estFl.res || []).filter(function (r) { return r.id === id; })[0]; if (!x) return;
  estFlEscolher({ id: x.id, nome: x.nome, codigo: x.codigo, autorizou: x.autorizou });
}
function estFlPessoaNova(p) { estFlEscolher({ id: p.id, nome: p.nome, codigo: p.codigo, autorizou: p.autorizou !== false }); }
function estFlEscolher(p) {
  var f = estFl; carregando(true, 'Consultando retiradas...');
  chamar('estPessoaResumo', { tipo: f.tipo, pessoaId: p.id }).then(function (r) { f.pessoa = p; f.resumo = r; f.aut = false; estFlTela(); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}
function estFlAdd() {
  estFlLer(); var f = estFl, pid = f.prodSel, q = estNum(f.qtdSel);
  if (!pid) return toast('Escolha o produto.');
  if (!(q > 0)) return toast('Informe a quantidade.');
  var ex = f.itens.filter(function (i) { return i.produtoId === pid; })[0];
  if (ex) ex.qtd = Math.round((ex.qtd + q) * 1000) / 1000; else f.itens.push({ produtoId: pid, qtd: q });
  f.prodSel = ''; f.qtdSel = ''; estFlTela();
}
function estFlConfirmar() {
  estFlLer(); var f = estFl, tipo = f.tipo;
  if (!f.itens.length) return toast('Inclua ao menos um item.');
  var exc = f.itens.some(function (it) { var a = estFlAviso(it); return a && a.excede; }), rec = f.itens.some(function (it) { var p = estProd(tipo, it.produtoId); return p && p.exigeReceita; });
  if (exc && (!pode('institutoAdmin') || String(f.excecao).trim().length < 5)) return toast(pode('institutoAdmin') ? 'Informe a justificativa da exceção (mín. 5 letras).' : 'Limite excedido: peça a autorização da coordenação.', 4500);
  if (tipo === 'farmacia' && rec && !f.receita) return toast('Algum item exige receita: anexe a foto.', 4500);
  if (!f.pessoa.autorizou && !f.aut) return toast('Confirme a autorização de uso dos dados.');
  carregando(true, f.receita ? 'Enviando receita...' : 'Registrando...');
  chamar('estSaida', { tipo: tipo, pessoaId: f.pessoa.id, itens: f.itens, autorizou: f.pessoa.autorizou ? undefined : true, excecao: exc ? f.excecao : '', obs: f.obs,
    receita: f.receita ? { imagem: f.receita, prescritor: f.prescritor } : undefined }).then(function (r) {
    f.fim = r.entrega; return carregarEst(tipo, true);
  }).then(function () { if (estFl && estFl.fim) estFlTela(); })
    .catch(function (e) { toast(e.message, 6000); carregarEst(tipo, true).then(function () { if (estFl && !estFl.fim) estFlTela(); }); })
    .then(function () { carregando(false); });
}
function estTextoComprovante(c, tipo) {
  var d = parseData(c.data);
  return '✅ *' + (tipo === 'farmacia' ? 'Retirada registrada' : 'Entrega registrada') + '* — ' + EST_NOME[tipo] + '\nProtocolo: ' + c.id + '\n\uD83D\uDCC5 ' + brCompleto(c.data) + ' às ' + c.hora + '\n\uD83D\uDC64 ' + c.pessoaNome + ' (' + c.pessoaCodigo + ')\n\n' +
    c.itens.map(function (i) { return '• ' + estQ(i.qtd) + ' ' + i.unidade + ' · ' + i.nome; }).join('\n') + '\n\n\uD83D\uDE4F ' + igrNome();
}
function estComprovante() {
  var c = estFl.fim, tipo = estFl.tipo;
  abrirModal('<div class="perfil" style="padding-top:2px"><div class="av" style="background:var(--verde);color:var(--g-on-ink);width:64px;height:64px;font-size:28px;margin:0 auto 8px">✓</div><h2>Entrega registrada!</h2><p>Protocolo <b>' + esc(c.id) + '</b></p></div>' +
    '<div class="g-card kvs" style="background:var(--bg);box-shadow:none"><div class="kv"><span>Atendido</span><b>' + esc(c.pessoaNome) + '</b></div>' +
    c.itens.map(function (i) { return '<div class="kv"><span>' + esc(i.nome) + '</span><b>' + estQ(i.qtd) + ' ' + esc(i.unidade) + '</b></div>'; }).join('') +
    (c.receita ? '<div class="kv"><span>Receita</span><b>anexada ✓</b></div>' : '') + (c.excecao ? '<div class="kv"><span>Exceção ao limite</span><b>autorizada</b></div>' : '') + '</div>' +
    etqAuto('est_comprovante') + '<div class="gap"></div><button class="g-btn g-btn--primary" data-a="estComprovante">Enviar comprovante (WhatsApp)</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="estNovaEntrega">Nova entrega</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Concluir</button>');
}
function estComprovante2() {
  var f = estFl; if (!f || !f.fim) return;
  var t = estTextoComprovante(f.fim, f.tipo);
  if (navigator.share) navigator.share({ text: t }).catch(function () {}); else window.open('https://wa.me/?text=' + encodeURIComponent(t), '_blank');
}

/* receita: foto da câmera ou da galeria, reduzida antes de enviar */
function estFlFoto(modo) {
  var inp = document.createElement('input'); inp.type = 'file'; inp.accept = 'image/*'; if (modo === 'cam') inp.setAttribute('capture', 'environment');
  inp.style.display = 'none'; document.body.appendChild(inp);
  inp.addEventListener('change', function () {
    var arq = inp.files && inp.files[0]; if (inp.parentNode) inp.parentNode.removeChild(inp);
    if (arq) processarReceita(arq, function (url) { estFlLer(); if (estFl) { estFl.receita = url; estFlTela(); } });
  });
  inp.click();
}
function processarReceita(file, pronto) {
  var fr = new FileReader();
  fr.onload = function () {
    var img = new Image();
    img.onload = function () {
      var maxL = 1500, q = 0.72, url = '';
      for (var t = 0; t < 9; t++) {
        var k = Math.min(1, maxL / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.max(1, Math.round(img.width * k)); cv.height = Math.max(1, Math.round(img.height * k));
        var cx = cv.getContext('2d'); cx.fillStyle = '#fff'; cx.fillRect(0, 0, cv.width, cv.height); cx.drawImage(img, 0, 0, cv.width, cv.height);
        url = cv.toDataURL('image/jpeg', q);
        if (url.length < 380000) break;
        maxL = Math.round(maxL * 0.85); q = Math.max(0.5, q - 0.04);
      }
      if (url.length >= 380000) return toast('Não foi possível reduzir esta imagem. Tente outra foto.');
      pronto(url);
    };
    img.onerror = function () { toast('Arquivo de imagem inválido.'); };
    img.src = fr.result;
  };
  fr.readAsDataURL(file);
}

/* ═════ detalhe de uma entrega, receita e estorno ═════ */
function estEntregaAbrir(id) {
  var tipo = modEst(), d = estD[tipo].d, e = estEntregas(d).filter(function (x) { return x.id === id; })[0]; if (!e) return;
  var h = '<h2>Entrega ' + esc(e.id) + '</h2><div class="g-sm g-muted" style="margin-bottom:6px">' + brCompleto(e.data) + ' às ' + esc(e.hora) + ' · ' + EST_NOME[tipo] + '</div>';
  if (e.estornado) h += '<div class="g-alert g-alert--warning" style="margin:6px 0;font-size:12.5px"><b>Entrega estornada</b> — os itens voltaram ao estoque.' + (e.estornoMotivo ? '<br>Motivo: ' + esc(e.estornoMotivo) : '') + '</div>';
  h += '<div class="g-card kvs" style="background:var(--bg);box-shadow:none">' + (e.pessoaNome ? '<div class="kv"><span>Atendido</span><b>' + esc(e.pessoaNome) + ' · ' + esc(e.pessoaCodigo) + '</b></div>' : '') +
    Object.keys(e.itens).map(function (k) { return '<div class="kv"><span>' + esc(estNomeProd(tipo, k)) + '</span><b>' + estQ(e.itens[k]) + ' ' + esc(estUn(tipo, k)) + '</b></div>'; }).join('') +
    '<div class="kv"><span>Lançado por</span><b>' + esc(e.usuarioNome) + '</b></div>' + (e.prescritor ? '<div class="kv"><span>Prescritor</span><b>' + esc(e.prescritor) + '</b></div>' : '') +
    (e.obs ? '<div class="kv"><span>Observação</span><b>' + esc(e.obs) + '</b></div>' : '') + '</div>';
  if (e.temReceita && d.perm.receita) h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="estVerReceita" data-v="' + esc(e.id) + '">Ver receita</button>';
  if (d.perm.operador && !e.estornado) h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="estComprovanteDe" data-v="' + esc(e.id) + '">Reenviar comprovante (WhatsApp)</button>';
  if (estPodeEstornar(d, { usuarioId: e.usuarioId, data: e.data, estornado: e.estornado })) h += '<div class="gap"></div><button class="g-btn g-btn--danger" data-a="estEstornarAbrir" data-v="e|' + esc(e.id) + '">Estornar entrega</button>';
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function estComprovanteDe(id) {
  var tipo = modEst(), d = estD[tipo].d, e = estEntregas(d).filter(function (x) { return x.id === id; })[0]; if (!e) return;
  var c = { id: e.id, data: e.data, hora: e.hora, pessoaNome: e.pessoaNome, pessoaCodigo: e.pessoaCodigo, itens: Object.keys(e.itens).map(function (k) { var p = estProd(tipo, k); return { nome: estNomeProd(tipo, k), unidade: p ? p.unidade : 'un', qtd: e.itens[k] }; }) };
  var t = estTextoComprovante(c, tipo);
  if (navigator.share) navigator.share({ text: t }).catch(function () {}); else window.open('https://wa.me/?text=' + encodeURIComponent(t), '_blank');
}
function estVerReceita(id) {
  var tipo = modEst(); carregando(true, 'Abrindo receita...');
  chamar('estReceita', { tipo: tipo, entregaId: id }).then(function (r) {
    abrirModal('<h2 class="g-h2">Receita · ' + esc(id) + '</h2>' + (r.prescritor ? '<div class="g-sm g-muted">' + esc(r.prescritor) + '</div>' : '') +
      '<img src="' + r.img + '" alt="Receita" style="width:100%;border-radius:10px;margin-top:8px;border:1px solid var(--g-line)"><div class="gap"></div><button class="g-btn g-btn--outline" data-a="estEntregaAbrir" data-v="' + esc(id) + '">‹ Voltar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }).catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); });
}
function estMovAbrir(id) {
  var tipo = modEst(), d = estD[tipo].d, m = d.movimentos.filter(function (x) { return x.id === id; })[0]; if (!m) return;
  var ent = m.mov === 'entrada', p = estProd(tipo, m.produtoId);
  var h = '<h2>' + (ent ? 'Entrada' : 'Baixa') + '</h2><div class="g-sm g-muted" style="margin-bottom:6px">' + brCompleto(m.data) + ' às ' + esc(m.hora) + '</div>';
  if (m.estornado) h += '<div class="g-alert g-alert--warning" style="margin:6px 0;font-size:12.5px"><b>Lançamento estornado.</b>' + (m.estornoMotivo ? '<br>Motivo: ' + esc(m.estornoMotivo) : '') + '</div>';
  h += '<div class="g-card kvs" style="background:var(--bg);box-shadow:none"><div class="kv"><span>Produto</span><b>' + esc(estNomeProd(tipo, m.produtoId)) + '</b></div><div class="kv"><span>Quantidade</span><b>' + (ent ? '+' : '−') + estQ(m.qtd) + ' ' + esc(p ? p.unidade : '') + '</b></div>' +
    '<div class="kv"><span>' + (ent ? 'Origem' : 'Motivo') + '</span><b>' + esc(m.origem || '—') + '</b></div>' + (m.parte ? '<div class="kv"><span>Doador / fornecedor</span><b>' + esc(m.parte) + '</b></div>' : '') +
    (m.lote ? '<div class="kv"><span>Lote</span><b>' + esc(m.lote) + '</b></div>' : '') + (m.validade ? '<div class="kv"><span>Validade</span><b>' + brCompleto(m.validade) + '</b></div>' : '') +
    '<div class="kv"><span>Lançado por</span><b>' + esc(m.usuarioNome) + '</b></div>' + (m.obs ? '<div class="kv"><span>Observação</span><b>' + esc(m.obs) + '</b></div>' : '') + '</div>';
  if (estPodeEstornar(d, m)) h += '<div class="gap"></div><button class="g-btn g-btn--danger" data-a="estEstornarAbrir" data-v="m|' + esc(m.id) + '">Estornar lançamento</button>';
  abrirModal(h + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
}
function estEstornarAbrir(v) {
  var p = String(v).split('|'); estForm = { tipo: modEst(), por: p[0], id: p.slice(1).join('|') };
  abrirModal('<h2 class="g-h2">Estornar</h2><div class="g-alert g-alert--warning" style="margin:8px 0;font-size:12.5px;line-height:1.5">Os itens ' + (p[0] === 'e' ? 'da entrega voltam ao estoque' : 'voltam ao estado anterior') + '. O registro continua no histórico, marcado como estornado.</div>' +
    '<label>Motivo do estorno *</label><textarea id="es-motivo" rows="3" maxlength="200" placeholder="Ex.: lançado em duplicidade"></textarea>' +
    '<div style="height:10px"></div><button class="g-btn g-btn--danger" data-a="estEstornarOk">Confirmar estorno</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
}
function estEstornarOk() {
  var f = estForm, mt = $('es-motivo') ? $('es-motivo').value.trim() : ''; if (!f) return;
  if (mt.length < 3) return toast('Informe o motivo.');
  carregando(true, 'Estornando...');
  var req = { tipo: f.tipo, motivo: mt }; if (f.por === 'e') req.entregaId = f.id; else req.movId = f.id;
  chamar('estEstornar', req).then(function () { toast('Estornado ✓'); fechar(); return carregarEst(f.tipo, true); })
    .catch(function (e) { toast(e.message, 5000); }).then(function () { carregando(false); render(); });
}

/* ═════ exportar CSV (abre no Excel) ═════ */
function csvCel(v) { v = String(v == null ? '' : v); return /[;"\n\r]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v; }
function estExportar(modo) {
  var tipo = modEst(), d = estD[tipo].d, linhas = [];
  if (modo === 'estoque') {
    linhas.push(['Código', 'Produto', 'Apresentação', 'Categoria', 'Unidade', 'Disponível', 'Vencido', 'Mínimo', 'Limite por pessoa', 'Período (dias)', 'Exige receita', 'Situação']);
    d.produtos.forEach(function (p) { linhas.push([p.codigo, p.nome, p.apresentacao, p.categoria, p.unidade, estQ(p.disponivel), estQ(p.vencido), estQ(p.minimo), estQ(p.limiteQtd), p.limiteDias, p.exigeReceita ? 'sim' : 'não', estStatus(p)[1]]); });
  } else {
    var op = d.perm.operador;
    linhas.push(['Data', 'Hora', 'Movimento', 'Protocolo', 'Produto', 'Quantidade', 'Unidade', 'Lote', 'Validade', 'Origem / motivo', 'Doador / fornecedor'].concat(op ? ['Pessoa', 'Código'] : []).concat(['Lançado por', 'Observação', 'Estornado']));
    estMovsPeriodo(d).slice().reverse().forEach(function (m) {
      linhas.push([brCompleto(m.data), m.hora, m.mov === 'entrada' ? 'Entrada' : m.mov === 'saida' ? 'Entrega' : 'Baixa', m.entregaId || '', estNomeProd(tipo, m.produtoId), estQ(m.qtd), estUn(tipo, m.produtoId), m.lote, m.validade ? brCompleto(m.validade) : '', m.origem, m.parte]
        .concat(op ? [m.pessoaNome || '', m.pessoaCodigo || ''] : []).concat([m.usuarioNome, m.obs, m.estornado ? 'sim' : '']));
    });
  }
  var csv = '\uFEFF' + linhas.map(function (l) { return l.map(csvCel).join(';'); }).join('\r\n');
  var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
  a.download = (tipo === 'mercado' ? 'mercado' : 'farmacia') + '_' + (modo === 'estoque' ? 'estoque' : 'movimentacoes') + '_' + d.hoje + '.csv';
  document.body.appendChild(a); a.click(); document.body.removeChild(a);
  toast('Arquivo gerado ✓');
}

/* SYNC-V39-16: o início do app roda aqui, no fim, depois de TODAS as variáveis do arquivo existirem.
   Antes, ele rodava antes de estD/estUI/EST_NOME (Mercado e Farmácia): quem reabria o app na tela do Mercado
   via "Cannot read properties of undefined (reading 'mercado')" e o app parava. */
/* ───────── início ───────── */
pwaIniciar();
pwaBotaoLogin(); pwaLinkInstalar();   // INSTALAR-1
if (EXIGE_HOSPEDADO && !MODO_SCRIPT && !pwaOrigemOk()) {
  // aberto como arquivo ou por outro endereço: não acessa dados
  limparSessao(); mostrarTela('s-login');
  var box = document.querySelector('#s-login .g-auth__card');
  if (box) box.innerHTML = '<h2>Abra pelo endereço oficial</h2><p class="sub" style="line-height:1.55">Por segurança, este app só funciona pelo link oficial da igreja. ' +
    'Peça o link à liderança ou toque abaixo.</p><div style="height:12px"></div><a class="g-btn g-btn--primary" style="width:100%" href="' + esc(APP.appUrl || URL_PADRAO) + '" target="_top">Abrir o app oficial</a>';
  ['b-ir-cadastro', 'b-politica'].forEach(function (x) { if ($(x)) $(x).classList.add('hide'); });
  return;
}
aplicarLogo();
if (!(window.APP_CONFIG && APP_CONFIG.build === 'P1.2')) {
  chamarBruto({ acao: 'ping' }).then(function (r) { if (r && r.ok) { servidorV = +r.versao || 0; if (cfg.token && servidorV < SERVIDOR_ESPERADO) render(); } }).catch(function () {});
  v39ConfigPublica().then(function (aplicou) {   // CONFIG-1: Edge auth 'configPublica'; sem ela (ou sem configuração salva no Supabase), Apps Script como antes
    if (aplicou) { avisoNovoEndereco(); if (cfg.token) render(); return; }
    return chamarBruto({ acao: 'configPublica' }).then(function (r) { if (r && r.ok) return atualizarConfig(r.config); }).then(function (m) { avisoNovoEndereco(); if (m && cfg.token) render(); });
  }).catch(function () {});
} else {
  // AUD-1: na v39 o Apps Script não é chamado.
  // MULTI-1: sem login, tela neutra do 2Gather ou a da igreja do link (?igreja=<slug>). Logado, a marca é a da igreja
  // do usuário, carregada na sincronização (v39CarregarConfig); aqui não se mexe.
  if (!(cfg.token && cfg.usuario)) v39ConfigPublica().then(function (aplicou) { if (aplicou) avisoNovoEndereco(); }).catch(function () {});
}
if (cfg.token && cfg.usuario) {
  if (cfg.token === 'supabase-v39') v39AplicarContextoIgreja(cfg.usuario, window.G2_V39 && G2_V39.runtime && G2_V39.runtime.state ? G2_V39.runtime.state.context : null);
  iniciarApp(); sincronizar(false); setTimeout(verificarSenhaTemp, 400);
  if (cfg.token === 'supabase-v39') setTimeout(function () { lgpdAtualizarConsent().then(verificarConsentimento); }, 900);
}
else mostrarTela('s-login');

window.__gc = { db: function () { return db; }, cfg: function () { return cfg; }, render: function () { render(); }, sincronizar: sincronizar, metricas: metricas, pendentes: pendentesLocais, abrirModal: abrirModal, fechar: fechar, irAba: irAba, pode: pode, pessoas: function () { return PES(); },   // MIN-1: modal e navegação para módulos
  estRecarregar: function () { estD = { mercado: estNovo(), farmacia: estNovo() }; if (cfg.token && /^inst(mercado|farmacia)$/.test(cfg.aba || '')) render(); },
  instRecarregar: function () { instD.t = 0; instD.carregando = false; if (cfg.token && /^(instituto|instagenda)$/.test(cfg.aba || '')) render(); },
    instFoto: function (pid, url) { if (instD.pac && instD.pac[pid]) instD.pac[pid].foto = url; },
    instFotoRender: function () { if (cfg.token && /^(instituto|instagenda)$/.test(cfg.aba || '') && !$('modal').classList.contains('on')) render(); } };
/* LV-VISITA-1: ponte do Lar de Vida para o app_v39_lv_visita.js. O app.js roda dentro desta função, então o módulo não
   enxerga lvPrazo, lvCard, rLar... pelo window: recebe aqui o que usa e troca as funções do Lar de Vida por trocar(). */
window.__gcLV = {
  ACOES: ACOES, LV_CAMPOS: LV_CAMPOS, LV_SEMANAS: LV_SEMANAS, cfg: function () { return cfg; },
  $: $, abrirModal: abrirModal, br: br, diasEntre: diasEntre, esc: esc, fechar: fechar, gcA: gcA, hoje: hoje, isoData: isoData, kpi: kpi,
  lvEncerrar: lvEncerrar, lvVis: lvVis, opts: opts, parseData: parseData, periodoBI: periodoBI, pessoaPor: pessoaPor, pode: pode,
  render: function () { render(); }, salvarDB: salvarDB, separarBairroCidade: separarBairroCidade, toast: toast, v39RpcApp: v39RpcApp,
  avatarP: avatarP, enderecoTexto: enderecoTexto, idadeDe: idadeDe, gcNome: gcNome, fone: fone, brCompleto: brCompleto,   // LV-VISITA-2B: dados da pessoa na casa
  etapas: function () { return ETAPAS; },   // LV-DECISAO-1: etapas da jornada para a decisão do líder
  orig: { lvPrazo: lvPrazo, lvPrazoPill: lvPrazoPill, lvCard: lvCard, rLar: rLar, rLVGer: rLVGer, rRelatorios: rRelatorios },
  trocar: function (o) {
    if (typeof o.lvPrazo === 'function') lvPrazo = o.lvPrazo;
    if (typeof o.lvPrazoPill === 'function') lvPrazoPill = o.lvPrazoPill;
    if (typeof o.lvCard === 'function') lvCard = o.lvCard;
    if (typeof o.rLar === 'function') rLar = o.rLar;
    if (typeof o.rLVGer === 'function') rLVGer = o.rLVGer;
    if (typeof o.rRelatorios === 'function') rRelatorios = o.rRelatorios;
  }
};
} catch (err) { mostrarErro((err && err.message) || String(err), 'inicialização'); }
})();

/* ═══════════════════════════════════════════════════════════════
   2Gather v39 · SYNC-V39-15 · integrado ao app.js
   1) Ficha do culto/evento (valores, presentes, tema, recados, pregador…) → Supabase
   2) Receitas e anfitrião do encontro de GC → Supabase
   3) Mensagens do sistema em linguagem clara
   4) Versão visível no canto da tela e no Perfil
   Requer no Supabase: v39_ficha_recados_receitas.sql
   ═══════════════════════════════════════════════════════════════ */
(function () {
  'use strict';
  if (window.G2_BUILD) return;                       // evita carregar duas vezes
  var BUILD = 'DS-9.CAL-1C.EVENTO-MSG-1.CULTO-FIN-1.LV-RASC-1.GC-VIS-1.INICIO-MEMBRO-1.GC-VIS-3';   // GC-VIS-3: visitante novo do GC sem horário para quem faz a chamada (evangelismo do GC; GC_VIS_3 no banco). Antes: GC-VIS-1: cadastro feito no GC guarda a origem e o GC e não vai para o supervisor; etapa e informações da jornada no cadastro (Membro sem GC e GC) e caixa "Vai só no GC"; 1ª visita ao culto de quem ia só no GC avisa o líder (GC_VIS_1). Antes: LV-RASC-1: o cadastro de visitante (aba Visitantes) guarda o que foi digitado enquanto a sincronização redesenha a tela e o formulário volta vazio só depois de salvar; Meus cadastros com a situação embaixo do nome. Antes: CULTO-FIN-1: dízimos e ofertas do culto/evento só com Tesouraria e Secretaria (lançam) e Pastor (vê); Ficha só para quem vê; botão Valores (Tesouraria/Secretaria) separado da Presença (quem cuida do culto); aba Financeiro de Cultos sai e o resumo vai para Relatórios (CULTO_FIN_1). Antes: ATEND-ETQ-1: etiqueta "Envio automático ligado" perto dos botões manuais de WhatsApp (GC, aniversários, escala, Lar de Vida, ficha do visitante, eventos, convites, Instituto, Mercado). Antes: CAL-1C (+ merge da main até EVENTO-MSG-1 e CAD-LIDER-1): arrastar culto/evento no calendário para reagendar (salva pelo mesmo caminho do Editar; travado e encerrado não se movem; pergunta antes). Antes: DS-9.EVENTO-MSG-1 · EVENTO-MSG-1 (+ merge da main até CAL-1B.CONFIG-3): mensagem do culto/evento gravada no banco (texto, imagem, público), envio programado como Comunicado do módulo Mensagens, enviar agora pelo número da igreja, envio manual registrado (ATEND_WA_4). Antes: GEO-GC-1: GC sugerido pela menor distância casa x GC (coordenada pelo endereço no OpenStreetMap, consultado pelo navegador, ou pelo GPS das visitas do Lar de Vida), respeitando sexo e idade; a fila mostra a ordem e os km do banco e de onde veio a posição da casa (GEO_GC_1). Antes: GC-CHAMADA-3: chamada salva com presença antiga de quem saiu da igreja (GC_CHAMADA_VINC_1) e com motivo automático quando o encontro já está encerrado. Antes: TRAVA-3: encontro do GC / culto reaberto pelo pastor e encerrado de novo trava na hora (TRAVA24_3). Antes: ANIV-1: lembrete de aniversários no painel de Avisos (hoje e 7 dias) com botão do WhatsApp. Antes: MAPA-GEO-3: posição dos bairros consultada pelo navegador no OpenStreetMap (pela Edge o OSM recusava e nenhum bairro ganhava ponto); CSP libera nominatim.openstreetmap.org. Antes: DS-9.MAPA-GEO-2   // MAPA-GEO-2: bairro sem posição (null, também o cache antigo da v38) é buscado de novo uma vez por sessão; antes o mapa ficava sem pontos e nem chamava a Edge. Antes: DS-9.MAPA-REL-1   // MAPA-REL-1: mapa de Relatórios desenhado (a tela limpava a lista de GCs do mapa fora de painel/bi e ficava em "Carregando mapa..."). Antes: DS-9.MAPA-TIPOS-1   // MAPA-TIPOS-1 + MAPA-GEO-1: mapa de distribuição com Visitas igreja, Visitas GC e Membros (filtro e cores); posição dos bairros pela Edge auth (geoBairros) — na v39 a ação 'bairros' caía no Apps Script e o mapa ficava sem pontos. Antes: DS-9.VISITA-IGREJA-1   // VISITA-IGREJA-1 + VISITA-JANELA-1: visitante do culto só dentro da janela do culto/evento liberado (quem fica fora da trava vem do banco: master, pastor, supervisor); Abre/Fecha do evento gravados; "É esta pessoa — registrar Nª visita ao culto" grava a visita no banco e conta as visitas. Antes: DS-9.MURAL-REACAO-1   // MURAL-REACAO-1: Curti e Amei em todas as mensagens do mural (MURAL_REACAO_1) + LGPD-CADASTRO-1: autorização LGPD lida do banco e gravada pela ficha da pessoa (LGPD_CADASTRO_1). Antes: DS-9.PWA-ATUALIZAR-1 // (merge da main: LOG-1 e SOBRE-1 já incluídos) PWA-ATUALIZAR-1: o app procura versão nova ao voltar do segundo plano; com janela aberta ou campo em digitação mostra o aviso em vez de recarregar; botão Atualizar manda SKIP_WAITING. Antes: DS-9.DS-HOTFIX-1 (gBadgeCls e gTok no window) · DS-9.LV-DECISAO-1 · merge da main (até o #94) no branch do Design Kit Ink + Coral; no branch: DS-1 a DS-9 (ver design/RELATORIO_INK_CORAL.md). Na main: LV-DECISAO-1: ponte do Lar de Vida passa também as etapas da jornada (decisão do líder no fim do Lar de Vida). Antes: MEMBROS-SESSAO-2   // MEMBROS-SESSAO-2: a leitura do Supabase voltou (P13 declarado na v39SincronizarDados; desde o MEMBROS-FOTO-1 a lista de pessoas ficava vazia). Antes: MEMBROS-FOTO-1   // MEMBROS-FOTO-1: foto da pessoa enquadrada no rosto pelo usuário (arrastar/aproximar) e tocar na foto abre a foto inteira; MEMBROS-SESSAO-1: sessão do Supabase conferida antes de ler (antes a lista sumia até sair e entrar), fotos saem do armazenamento cheio antes dos dados. Antes: LV-VISITA-2B   // LV-VISITA-2B: ponte do Lar de Vida passa também avatarP, enderecoTexto, idadeDe, gcNome, fone e brCompleto (casa mostra foto e cadastro). Antes: LV-VISITA-1C   // LV-VISITA-1C: ponte do Lar de Vida passa também opts (Registrar visita dava 'Can't find variable: opts'). Antes: LV-VISITA-1B   // LV-VISITA-1B: ponte window.__gcLV para o módulo do Lar de Vida (app_v39_lv_visita.js); visita conferida pelo banco. Antes: INST-PERM-1   // INST-PERM-1: agenda do Instituto liga quem tem a função de atender (pastor e profissional de saúde), sem cadastro à parte; abas do Instituto pelo banco (INST_PERM_1). Antes: LV-PERM-1   // LV-PERM-1 + PESSOAS-USU-1 (usuário de acesso ao app na lista e na ficha de Pessoas, para quem vê Usuários). LV-PERM-1: Lar de Vida do GC mostra a quem não libera casas só as suas (Minhas casas); o banco envia a cada um só as casas que lhe cabem (LV_PERM_1). Antes: ACESSO-MOD-2   // ACESSO-MOD-2: menu dos módulos do nível pelo banco (v39_my_menu; Cultos, Pessoas, Agenda pastoral, Treinamentos, Usuários, Configurações em Módulos e níveis). Antes: GC-VOL-1   // GC-VOL-1: Voluntário com Ver o GC liberado pelo master passa a ver a aba do GC (v39_my_gc_liberados; lista de pessoas só do GC, GC_VOL_1). Antes: GC-ACESSOS-2   // GC-ACESSOS-2: botão Acessos dos participantes saiu do GC (acessos só em Configurações; USUARIOS-14). Antes: GC-FALTAS-1: GC-FALTAS-1: Enviar (Quem precisa de contato) registra a mensagem no banco; Acompanhamento das faltas com Justificou/Voltou ao GC; Lar de Vida aberto pelas faltas aparece no Lar de Vida do GC e nas casas do discípulo; chamada aberta até 2h após o início (GC_FALTAS_LV_1). Antes: GC-CHAMADA-2   // GC-CHAMADA-2: dados do encontro (tema, pregador, dízimos, ofertas, recados) só em "Editar encontro e escala"; a chamada mostra só leitura para quem não edita o encontro. Antes: GC-PERM-1B   // GC-PERM-1B: falta justificada (J) pede o motivo (o banco recusava a chamada sem ele); o pregador de quem edita o encontro no horário é gravado (GC_PERM_1B). Antes: GC-PERM-1   // GC-PERM-1: permissões do GC por vínculo (app.v39_gc_my_access): participante vê o painel do GC, faz a chamada e edita o encontro no horário; abrir encontro, dízimos, situação das pessoas e dados do GC seguem o banco; Acessos dos participantes (líder) e Padrão do módulo GC (Perfis). Antes: INSTALAR-1   // INSTALAR-1: botão Instalar o app (tela de entrada, Conta e link ?instalar=1 da página inicial) com o passo a passo de cada aparelho. Antes: CAD-MIN-2   // CAD-MIN-2: no cadastro o nível define se é líder ou participante dos ministérios (sem 'Sou líder' em cada um). Antes: CAD-MIN-1   // CAD-MIN-1: cadastro por ministério (a pessoa marca onde serve e se é líder; perfis padrão do ministério na liberação; configuração na aba Equipe). Antes: EMAIL-1   // EMAIL-1: confirmação de e-mail no cadastro antes da aprovação (login avisa e reenvia), usuário disponível com sugestões, link de nova senha que abre a tela certa (SENHA-2), e-mail de acesso liberado (fila + Edge). Antes: MULTI-1   // MULTI-1: tela de login neutra (2Gather) para todas as igrejas; link da igreja (?igreja=<slug>) traz a marca dela e marca a igreja no Solicitar acesso; ao sair volta à neutra; logo embutido da Viver Church removido do index.html. Antes: LANDING-1   // LANDING-1: app movido para /app/ (pasta app/ do repositório); a raiz do domínio passa a ser a página de apresentação do 2Gather. Antes: RAIZ-2   // RAIZ-2: arquivos da v39 movidos para a raiz do repositório; v38 arquivada na tag v38-final; mapa volta a achar lib/leaflet (em /v39/ dava 404). Antes: RAIZ-1   // RAIZ-1: v39 servida na raiz de 2gather.app.br (manifest com start_url/scope relativos, _headers próprio da v39). Antes: DOMINIO-1   // DOMINIO-1: domínio oficial 2gather.app.br (config.js: appUrl e origens; o pages.dev continua aceito) + APPS-SCRIPT-0 (v39 sem Apps Script: ações públicas pela Edge auth; Esqueci a senha por e-mail manda link do Supabase Auth). Antes: INICIO-1   // INICIO-1: tela Início com os módulos também no modo voluntário; a grade de módulos mostra cada módulo pela permissão em todos os modos (antes Cultos, Instituto, Financeiro e Treinamentos só no modo gestor); card Visitantes. Antes: ENCAMINHA-GC-1   // ENCAMINHA-GC-1: cadastro de visitante e de membro sem escolha de GC; o banco sugere o GC compatível mais próximo e envia ao supervisor do setor (ou ao pastor), que analisa e libera (v39_gc_route_pending, v39_gc_routing_list, devolver e reencaminhar no banco). Antes: PERFIS-3B   // PERFIS-3B: o menu pelos perfis e exceções passa a ser calculado também para quem não pode listar pessoas (a sincronização pulava esse passo e o nível Voluntário ficava sem menu). Antes: PERFIS-3   // PERFIS-3: perfil novo (Recepção, Músico, perfil da igreja) abre no menu os módulos em que o master marcou permissão (modulosPorPerfil, PERFIS_2C). Antes: MENU-MIN-1   // MENU-MIN-1: no modo voluntário a aba Ministérios entra na barra quando sobra lugar (quem tem só o nível Voluntário abre o Kids). Antes: PERFIS-2   // PERFIS-2: nível Voluntário (volunteer_level → voluntarioNivel, menu vazio; os perfis somados abrem os módulos); ficha, Perfis, liberação e cadastro com nível + perfis com ministério (USUARIOS-9, ACESSO-6). Antes: GCS-3   // GCS-3 (USUARIOS-8): perfil e acesso num lugar só, em Configurações (cartão "Perfis e acessos"); Configurações da igreja aponta para lá. Antes: GCS-2   // GCS-2: lista de GCs redesenhada (mobile primeiro; resumo, contagem nas abas, filtro por setor com "Meu setor", ordenação, botão +); Lar de Vida: supervisor filtra "Só os encaminhados a mim". Antes: JORNADA-1   // JORNADA-1: jornada (perfil principal) separada das funções somadas; líder/supervisor sem "GC e Lar de Vida" fica no nível de discípulo no GC (v39_my_functions); função somada soma o mesmo que daria como principal. Antes: CAD-IGREJA-1   // CAD-IGREJA-1: quadro "Cadastro de novos usuários" em Configurações (igreja aparece no campo Igreja do Solicitar acesso). Antes: PERFIS-1   // PERFIS-1: visão da equipe do ministério abre o módulo no menu (doMinisterio); atalho "Perfis por ministério e função" em Configurações (master). Antes: AUD-1   // AUD-1: logout limpa o cache de fotos de pessoas; tela de login pela Edge auth na v39. Antes: KIDS-5   // KIDS-5: família (vínculos) na ficha da pessoa; tela de visitante volta ao Kids; __gc.pode/pessoas. KIDS-3: culto mostra "Kids: N" (soma no total exibido; visitantes do Kids nos visitantes) e avisa ao encerrar quem falta retirar. KIDS-2: crianças do Kids (canal kids) fora da fila de visita e do direcionamento a GC; aba Crianças no Kids (app_v39_kids.js). MIN-1: módulo Ministérios (aba ministerios desenhada pelo app_v39_ministerios.js; eventos de ministério fora da lista de cultos). BAI-1: bairros pela base dos Correios (CEP trava o bairro; lista da cidade montada pelos CEPs). FIL-2: trocar de igreja/filial pelo menu do usuário (só master). FIL-1: filiais (derivações do CNPJ) como igrejas no app; troca de igreja. CAD-1: cadastro legal único (Igreja e Instituto em Configurações); CEP sem bairro busca na cidade da igreja. CONFIG-1b: editor da política já vem com o modelo v1 quando não há versão publicada. CONFIG-1: Configurações da igreja gravadas no Supabase (logo/ícone no Storage; encarregado em 3 campos). Antes: SYNC-V39-27   // SYNC-V39-27: checagem de duplicado no cadastro na v39; perfil sem lista de pessoas/cultos não repete chamadas; foto nova avisa o Instituto; sem Encerrar antes do dia (TRAVA24_2). SYNC-V39-26: TRAVA-1 (encerrar encontro do GC/culto; edição travada 24h depois; pastor reabre). SYNC-V39-25: INST-9 (agenda do Instituto navega por semana, passadas e futuras). SYNC-V39-24: QA-63R (pessoa restringida/anonimizada fora das listas e travada na edição). SYNC-V39-23: LGPD-1 (Build 63: aceite, política, anonimização e auditoria pelo Supabase)   // CAD-MIN-1: cadastro por ministério (a pessoa marca onde serve e se é líder; perfis padrão do ministério na liberação; configuração na aba Equipe). Antes: EMAIL-1   // EMAIL-1: confirmação de e-mail no cadastro antes da aprovação (login avisa e reenvia), usuário disponível com sugestões, link de nova senha que abre a tela certa (SENHA-2), e-mail de acesso liberado (fila + Edge). Antes: MULTI-1   // MULTI-1: tela de login neutra (2Gather) para todas as igrejas; link da igreja (?igreja=<slug>) traz a marca dela e marca a igreja no Solicitar acesso; ao sair volta à neutra; logo embutido da Viver Church removido do index.html. Antes: LANDING-1   // LANDING-1: app movido para /app/ (pasta app/ do repositório); a raiz do domínio passa a ser a página de apresentação do 2Gather. Antes: RAIZ-2   // RAIZ-2: arquivos da v39 movidos para a raiz do repositório; v38 arquivada na tag v38-final; mapa volta a achar lib/leaflet (em /v39/ dava 404). Antes: RAIZ-1   // RAIZ-1: v39 servida na raiz de 2gather.app.br (manifest com start_url/scope relativos, _headers próprio da v39). Antes: DOMINIO-1   // DOMINIO-1: domínio oficial 2gather.app.br (config.js: appUrl e origens; o pages.dev continua aceito) + APPS-SCRIPT-0 (v39 sem Apps Script: ações públicas pela Edge auth; Esqueci a senha por e-mail manda link do Supabase Auth). Antes: INICIO-1   // INICIO-1: tela Início com os módulos também no modo voluntário; a grade de módulos mostra cada módulo pela permissão em todos os modos (antes Cultos, Instituto, Financeiro e Treinamentos só no modo gestor); card Visitantes. Antes: ENCAMINHA-GC-1   // ENCAMINHA-GC-1: cadastro de visitante e de membro sem escolha de GC; o banco sugere o GC compatível mais próximo e envia ao supervisor do setor (ou ao pastor), que analisa e libera (v39_gc_route_pending, v39_gc_routing_list, devolver e reencaminhar no banco). Antes: PERFIS-3B   // PERFIS-3B: o menu pelos perfis e exceções passa a ser calculado também para quem não pode listar pessoas (a sincronização pulava esse passo e o nível Voluntário ficava sem menu). Antes: PERFIS-3   // PERFIS-3: perfil novo (Recepção, Músico, perfil da igreja) abre no menu os módulos em que o master marcou permissão (modulosPorPerfil, PERFIS_2C). Antes: MENU-MIN-1   // MENU-MIN-1: no modo voluntário a aba Ministérios entra na barra quando sobra lugar (quem tem só o nível Voluntário abre o Kids). Antes: PERFIS-2   // PERFIS-2: nível Voluntário (volunteer_level → voluntarioNivel, menu vazio; os perfis somados abrem os módulos); ficha, Perfis, liberação e cadastro com nível + perfis com ministério (USUARIOS-9, ACESSO-6). Antes: GCS-3   // GCS-3 (USUARIOS-8): perfil e acesso num lugar só, em Configurações (cartão "Perfis e acessos"); Configurações da igreja aponta para lá. Antes: GCS-2   // GCS-2: lista de GCs redesenhada (mobile primeiro; resumo, contagem nas abas, filtro por setor com "Meu setor", ordenação, botão +); Lar de Vida: supervisor filtra "Só os encaminhados a mim". Antes: JORNADA-1   // JORNADA-1: jornada (perfil principal) separada das funções somadas; líder/supervisor sem "GC e Lar de Vida" fica no nível de discípulo no GC (v39_my_functions); função somada soma o mesmo que daria como principal. Antes: CAD-IGREJA-1   // CAD-IGREJA-1: quadro "Cadastro de novos usuários" em Configurações (igreja aparece no campo Igreja do Solicitar acesso). Antes: PERFIS-1   // PERFIS-1: visão da equipe do ministério abre o módulo no menu (doMinisterio); atalho "Perfis por ministério e função" em Configurações (master). Antes: AUD-1   // AUD-1: logout limpa o cache de fotos de pessoas; tela de login pela Edge auth na v39. Antes: KIDS-5   // KIDS-5: família (vínculos) na ficha da pessoa; tela de visitante volta ao Kids; __gc.pode/pessoas. KIDS-3: culto mostra "Kids: N" (soma no total exibido; visitantes do Kids nos visitantes) e avisa ao encerrar quem falta retirar. KIDS-2: crianças do Kids (canal kids) fora da fila de visita e do direcionamento a GC; aba Crianças no Kids (app_v39_kids.js). MIN-1: módulo Ministérios (aba ministerios desenhada pelo app_v39_ministerios.js; eventos de ministério fora da lista de cultos). BAI-1: bairros pela base dos Correios (CEP trava o bairro; lista da cidade montada pelos CEPs). FIL-2: trocar de igreja/filial pelo menu do usuário (só master). FIL-1: filiais (derivações do CNPJ) como igrejas no app; troca de igreja. CAD-1: cadastro legal único (Igreja e Instituto em Configurações); CEP sem bairro busca na cidade da igreja. CONFIG-1b: editor da política já vem com o modelo v1 quando não há versão publicada. CONFIG-1: Configurações da igreja gravadas no Supabase (logo/ícone no Storage; encarregado em 3 campos). Antes: SYNC-V39-27   // SYNC-V39-27: checagem de duplicado no cadastro na v39; perfil sem lista de pessoas/cultos não repete chamadas; foto nova avisa o Instituto; sem Encerrar antes do dia (TRAVA24_2). SYNC-V39-26: TRAVA-1 (encerrar encontro do GC/culto; edição travada 24h depois; pastor reabre). SYNC-V39-25: INST-9 (agenda do Instituto navega por semana, passadas e futuras). SYNC-V39-24: QA-63R (pessoa restringida/anonimizada fora das listas e travada na edição). SYNC-V39-23: LGPD-1 (Build 63: aceite, política, anonimização e auditoria pelo Supabase)
  window.G2_BUILD = BUILD;
  console.info('[2Gather] versão ' + BUILD);

  var CAMPOS_EV = ['dizimo', 'oferta', 'outras', 'presentes', 'tema', 'recados', 'pregador', 'tituloPalavra', 'antes', 'depois'];
  var cacheEv = {}, cacheGc = {};

  function G() { return window.__gc || null; }
  function db() { var g = G(); return g ? g.db() : null; }
  function cfg() { var g = G(); return (g && g.cfg()) || {}; }
  function igrejaId() { var c = cfg(); return c.usuario && c.usuario.igrejaId; }
  function v39() { return cfg().token === 'supabase-v39'; }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function lista(x) { return Array.isArray(x) ? x : (x && Array.isArray(x.items) ? x.items : []); }

  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pronto.then(function () {
      if (!V.client) throw new Error('Cliente Supabase indisponível.');
      var b = V.client.schema('app');
      return (b.__rpcOriginal || b.rpc).call(b, nome, args || {});
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }

  function redesenhar() {
    var a = document.activeElement, m = document.getElementById('main');
    if (a && /INPUT|TEXTAREA|SELECT/.test(a.tagName) && m && m.contains(a)) { setTimeout(redesenhar, 1500); return; }
    var g = G(); if (g && typeof g.render === 'function') g.render();
  }

  /* ── 1. cultos e eventos ── */
  function chaveEv(src, id) { return (src || 'church_events') + '|' + id; }
  function resumo(ev) { var o = {}; CAMPOS_EV.forEach(function (k) { if (ev && ev[k] !== undefined && ev[k] !== null) o[k] = String(ev[k]); }); return o; }

  function salvarResumoEvento(ev) {
    if (!v39() || !ev || ev.deleted || !uuid(ev.id) || !uuid(igrejaId())) return Promise.resolve(null);
    var d = db(), local = (d && (d.eventos || []).filter(function (x) { return x.id === ev.id; })[0]) || {};
    var junto = Object.assign({}, local, ev);
    var src = junto._source === 'worship_services' ? 'worship_services' : 'church_events';
    var p = resumo(junto);
    return rpc('v39_save_event_summary', { p_church_id: igrejaId(), p_source: src, p_record_id: ev.id, p_payload: p })
      .then(function () { cacheEv[chaveEv(src, ev.id)] = p; return p; })
      .catch(function (e) { console.warn('[2Gather][ficha] não salvou no servidor', e); throw traduzErro(e); });
  }
  function carregarResumosEventos() {
    return rpc('v39_list_event_summaries', { p_church_id: igrejaId() }).then(function (l) {
      var n = {}; lista(l).forEach(function (s) { var o = {}; CAMPOS_EV.forEach(function (k) { if (s[k] != null) o[k] = s[k]; }); n[chaveEv(s.source, s.id)] = o; });
      cacheEv = n;
    }).catch(function (e) { console.warn('[2Gather][ficha] leitura falhou', e); });
  }
  function mesclarEventos(lst) {
    var mudou = false;
    (lst || []).forEach(function (e) {
      if (!e || e._pend) return;
      var s = cacheEv[chaveEv(e._source, e.id)] || cacheEv[chaveEv('church_events', e.id)] || cacheEv[chaveEv('worship_services', e.id)];
      if (!s) return;
      CAMPOS_EV.forEach(function (k) { if (s[k] != null && s[k] !== '' && (e[k] == null || e[k] === '')) { e[k] = s[k]; mudou = true; } });
    });
    return mudou;
  }

  /* ── 2. encontros de GC ── */
  function salvarResumoGC(meetingId, gcId, data) {
    var d = db(); if (!d || !uuid(meetingId)) return Promise.resolve();
    var e = (d.encontros || []).filter(function (x) { return x.gcId === gcId && x.data === data && !x.deleted; })[0];
    if (!e) return Promise.resolve();
    // GC-PERM-1B: o resumo leva o pregador; quem edita o encontro grava o pregador e o banco só grava valores de quem tem "Dízimos e ofertas"
    if (typeof podeGC === 'function' && !podeGC(gcId, 'valores') && !podeEditarEnc(e)) return Promise.resolve();
    var p = { dizimo: e.dizimo || '', oferta: e.oferta || '', anfitriao: e.anfitriao || '' };
    return rpc('v39_save_gc_meeting_summary', { p_meeting_id: meetingId, p_payload: p })
      .then(function () { cacheGc[meetingId] = p; })
      .catch(function (err) { console.warn('[2Gather][GC] receitas não salvas', err); });
  }
  function carregarResumosGC() {
    return rpc('v39_list_gc_meeting_summaries', { p_church_id: igrejaId() }).then(function (l) {
      var n = {}; lista(l).forEach(function (s) { n[s.meetingId] = { dizimo: s.dizimo || '', oferta: s.oferta || '', anfitriao: s.anfitriao || '' }; });
      cacheGc = n;
    }).catch(function (e) { console.warn('[2Gather][GC] leitura das receitas falhou', e); });
  }
  function mesclarEncontros(lst) {
    var mudou = false;
    (lst || []).forEach(function (e) {
      if (!e || e._pend) return;
      var s = cacheGc[e.meetingId] || cacheGc[e.id]; if (!s) return;
      ['dizimo', 'oferta', 'anfitriao'].forEach(function (k) { if (s[k] && (e[k] == null || e[k] === '')) { e[k] = s[k]; mudou = true; } });
    });
    return mudou;
  }

  /* carga ao abrir/atualizar a página, ao trocar de login e a cada 2 min */
  var igrejaCarregada = null, carregando = false;
  function carregarTudo() {
    if (carregando || !v39() || !uuid(igrejaId())) return;
    carregando = true;
    var ig = igrejaId();
    Promise.all([carregarResumosEventos(), carregarResumosGC()]).then(function () {
      igrejaCarregada = ig;
      var d = db(); if (d && (mesclarEventos(d.eventos) | mesclarEncontros(d.encontros))) redesenhar();
    }).catch(function () {}).then(function () { carregando = false; });
  }
  setInterval(function () { if (window.G2_V39 && igrejaCarregada !== igrejaId()) carregarTudo(); }, 700);
  setInterval(carregarTudo, 120000);
  setInterval(function () {                                  // reaplica depois de cada sincronização do app
    var d = db(); if (!d || !v39()) return;
    if (mesclarEventos(d.eventos) | mesclarEncontros(d.encontros)) redesenhar();
  }, 1500);

  /* ganchos nas gravações */
  function instalar() {
    var V = window.G2_V39; if (!V) return false;
    var ok = true;
    if (V.p13 && typeof V.p13.hydrate === 'function') {
      if (!V.p13.__g2wrap) {
        var h = V.p13.hydrate;
        V.p13.hydrate = function () {
          var a = arguments;
          return Promise.all([carregarResumosEventos(), carregarResumosGC()]).catch(function () {})
            .then(function () { return h.apply(V.p13, a); })
            .then(function (r) { if (r && r.eventos) mesclarEventos(r.eventos); return r; });
        };
        V.p13.__g2wrap = true;
      }
    } else ok = false;
    if (V.p1 && typeof V.p1.execute === 'function') {
      if (!V.p1.__g2wrap) {
        var x = V.p1.execute;
        V.p1.execute = function (acao, dados, prog) {
          return Promise.resolve(x.call(V.p1, acao, dados, prog)).then(function (r) {
            if (acao !== 'salvarEvento') return r;
            var ev = (dados && dados.evento) || {}, id = ev.id || (r && r.evento && r.evento.id);
            if (!id || ev.deleted) return r;
            return salvarResumoEvento(Object.assign({}, ev, { id: id, _source: ev._source || (r && r.evento && r.evento._source) }))
              .then(function (s) { if (r && r.evento && s) Object.keys(s).forEach(function (k) { r.evento[k] = s[k]; }); return r; });
          });
        };
        V.p1.__g2wrap = true;
      }
      var H = V.p1.handlers;
      if (H && typeof H.salvarCulto === 'function' && !H.__g2wrap) {
        var c = H.salvarCulto;
        H.salvarCulto = function (input) {
          return Promise.resolve(c.call(H, input)).then(function (r) {
            var ev = (input && (input.culto || input.evento)) || {}, ret = r && (r.evento || r.culto), id = ev.id || (ret && ret.id);
            if (!id || ev.deleted) return r;
            return salvarResumoEvento(Object.assign({}, ev, { id: id, _source: 'worship_services' })).then(function () { return r; });
          });
        };
        H.__g2wrap = true;
      }
    } else ok = false;
    if (V.client && typeof V.client.schema === 'function') {
      if (!V.client.__g2wrap) {
        var sch = V.client.schema.bind(V.client);
        V.client.schema = function (nome) {
          var b = sch(nome);
          if (nome !== 'app' || !b || typeof b.rpc !== 'function' || b.__rpcOriginal) return b;
          var ro = b.rpc; b.__rpcOriginal = ro;
          b.rpc = function (fn, args, opts) {
            var q = ro.call(b, fn, args, opts);
            if (fn !== 'v39_save_gc_meeting' && fn !== 'save_gc_meeting') return q;
            return Promise.resolve(q).then(function (res) {
              if (res && !res.error && res.data && res.data.id && args && args.p_payload)
                return salvarResumoGC(res.data.id, args.p_growth_group_id, args.p_payload.meeting_date).then(function () { return res; });
              return res;
            });
          };
          return b;
        };
        V.client.__g2wrap = true;
      }
    } else ok = false;
    return ok;
  }
  var tent = 0, tm = setInterval(function () { if (instalar() || ++tent > 240) clearInterval(tm); }, 250);

  /* ── 3. mensagens claras ── */
  var COD = {
    GC_MEETING_CONFLICT: 'Já existe um encontro deste GC nesta data. Abra o encontro da lista para editar.',
    GC_MEETING_DATE_REQUIRED: 'Informe a data do encontro.',
    GC_MEETING_TIME_INVALID: 'O horário de término precisa ser depois do início.',
    GC_MEETING_NOT_FOUND: 'Encontro não encontrado. Atualize a página e tente de novo.',
    GC_MEETING_CLOSED: 'Este encontro foi cancelado e não pode ser reaberto.',
    REGISTRO_TRAVADO: 'Encerrado há mais de 24 horas: a edição está travada. Peça ao pastor para reabrir.',
    CONFIG_NOME_INVALIDO: 'Informe o nome da igreja (até 120 caracteres).',   // CONFIG-1
    CONFIG_COR_INVALIDA: 'Cor inválida: use o formato #RRGGBB.',
    CONFIG_EMAIL_INVALIDO: 'E-mail do encarregado inválido.',
    CONFIG_DATA_INVALIDA: 'Data de fundação inválida.',
    CONFIG_ARQUIVO_INVALIDO: 'Arquivo de imagem inválido. Escolha a imagem de novo.',
    CONFIG_INVALIDA: 'Configuração inválida: revise os campos.',
    CONFIG_CNPJ_INVALIDO: 'CNPJ da igreja deve ter 14 números.',   // CAD-1
    REGISTRO_CANCELADO: 'Registro cancelado não pode ser encerrado nem reaberto.',
    REGISTRO_FUTURO: 'Ainda não aconteceu: só dá para encerrar a partir do dia (culto: depois do início).',
    GC_MEETING_INVALID: 'Algum dado do encontro está em formato inválido. Confira data e horários.',
    GC_MEETING_STATUS_INVALID: 'Situação do encontro inválida.',
    GC_NOT_FOUND: 'GC não encontrado. Atualize a página.',
    GC_FIELD_NOT_ALLOWED: 'Esse dado do GC não pode ser alterado por esta tela.',
    GC_NAME_REQUIRED: 'Informe o nome do GC.',
    GC_VALUES_INVALID: 'Valores inválidos. Use números, por exemplo 150,00.',
    EVENT_NOT_FOUND: 'Culto ou evento não encontrado. Atualize a agenda.',
    EVENT_VALUES_INVALID: 'Valores inválidos. Use números, por exemplo 150,00.',
    PERSON_NAME_REQUIRED: 'Informe o nome da pessoa.',
    PERSON_NOT_FOUND: 'Pessoa não encontrada nesta igreja. Atualize a página.',
    PERSON_DUPLICATE: 'Esta pessoa já está cadastrada na igreja. Use o cadastro existente.',
    MEMBER_CPF_REQUIRED: 'Para cadastrar como membro é preciso informar um CPF válido.',
    PERSON_CPF_INVALID: 'CPF inválido. Confira os números.',
    PERSON_CREATE_CONFLICT: 'Não foi possível concluir o cadastro. Confira se a pessoa já existe.',
    PERSON_REQUIRED_FIELD: 'Preencha os campos obrigatórios do cadastro.',
    PERSON_INVALID_FIELD: 'Algum campo do cadastro está com valor inválido. Confira data de nascimento e telefone.',
    PERSON_NOT_IN_CHURCH: 'Esta pessoa não está vinculada à igreja.',
    RECORD_VERSION_CONFLICT: 'Este cadastro foi alterado por outra pessoa. Atualize a página e tente de novo.',
    CHURCH_PERSON_STATUS_INVALID: 'Situação da pessoa inválida.',
    GC_MEMBERSHIP_INVALID: 'Vínculo com o GC inválido.',
    GC_MEMBERSHIP_CONFLICT: 'Não foi possível alterar o GC desta pessoa. Atualize a página e tente de novo.',
    GC_MEMBERSHIP_NOT_FOUND: 'Esta pessoa não está mais neste GC. Atualize a página.',
    GC_STATUS_INVALID: 'Situação do GC inválida.',
    PERSON_STATUS_DENIED: 'Somente a liderança do GC (ou quem ela liberou), secretaria, pastor ou master mudam a situação desta pessoa.',   // GC_PERM_1
    EVENT_WINDOW_INVALID: 'Abre e Fecha do cadastro de visitantes: de 0 a 1440 minutos.',   // VISITA_JANELA_1
    VISITOR_REGISTRATION_CLOSED: 'Novos cadastros de visitantes só no dia e dentro do horário do culto ou evento liberado.',   // VISITA_JANELA_1
    PERSON_EDIT_DENIED: 'Somente secretaria, pastor ou master alteram este cadastro. Quem cadastrou pode corrigir nas primeiras 48 horas.',
    PERSON_NOT_LINKED: 'O usuário escolhido não tem cadastro de pessoa ligado. Procure o master.',
    LIFE_HOME_CONFLICT: 'Não foi possível salvar o Lar de Vida: o discípulo pode já estar no limite de casas.',
    LIFE_HOME_INVALID: 'Algum dado do Lar de Vida está inválido. Confira a data da visita.',
    LIFE_HOME_NOT_FOUND: 'Acompanhamento do Lar de Vida não encontrado. Atualize a página.',
    PERSON_NOT_IN_CHURCH: 'Esta pessoa não está vinculada à igreja. Salve o cadastro e tente de novo.',
    PERMISSION_DENIED: 'Você não tem permissão para esta ação. Fale com a liderança.',
    REASON_REQUIRED: 'Informe o motivo para continuar.',
    CHURCH_REQUIRED: 'Não foi possível identificar a igreja. Saia e entre novamente.',
    V39_ACTION_NOT_MAPPED: 'Esta função ainda está sendo migrada e não está disponível no momento.',
    V39_CLIENT_UNAVAILABLE: 'Não foi possível conectar ao servidor. Atualize a página.'
  };
  function traduzTexto(t) {
    t = String(t || '');
    for (var c in COD) if (t.indexOf(c) >= 0) return COD[c];
    if (/a[cç][aã]o v39 n[aã]o mapeada/i.test(t)) return COD.V39_ACTION_NOT_MAPPED;
    if (/failed to fetch|networkerror|load failed|sem conex[aã]o|network request failed/i.test(t)) return 'Sem conexão com a internet. O que você fez fica guardado e será enviado quando a conexão voltar.';
    if (/jwt|token.*expir|sess[aã]o expir|not authenticated|invalid refresh/i.test(t)) return 'Sua sessão expirou. Saia e entre novamente.';
    if (/sem permiss|permission denied|row-level security|42501/i.test(t)) return COD.PERMISSION_DENIED;
    if (/duplicate key|unique constraint|23505/i.test(t)) return 'Este registro já existe.';
    /* CAMPOS-1: mensagem pelo tipo do campo que o banco recusou */
    if (/invalid input syntax for type (date|timestamp)|date\/time field value out of range|22008|22007/i.test(t)) return 'Data inválida. Confira dia, mês e ano (dd/mm/aaaa).';
    if (/invalid input syntax for type time/i.test(t)) return 'Horário inválido. Use de 00:00 a 23:59.';
    if (/invalid input syntax for type (numeric|integer|bigint|smallint|double)|numeric field overflow|out of range for type (integer|bigint|smallint)|22003/i.test(t)) return 'Número inválido ou grande demais. Use só números, ex.: 150,00.';
    if (/value too long for type|22001/i.test(t)) return 'Texto longo demais em algum campo. Encurte e tente de novo.';
    if (/people_birth_date_range/i.test(t)) return 'Data de nascimento inválida.';
    if (/(person_contacts_phone_digits|_phone_digits)/i.test(t)) return 'Telefone inválido: DDD + número, ex.: (16) 99999-0000.';
    if (/invalid input syntax|violates check|22P02|23514/i.test(t)) return 'Algum dado está em formato inválido. Confira os campos.';
    if (/could not find the function|PGRST202/i.test(t)) return 'O servidor ainda não tem esta função. Avise o administrador do sistema.';
    if (/cliente supabase indispon/i.test(t)) return COD.V39_CLIENT_UNAVAILABLE;
    return '';
  }
  function traduzErro(e) { var m = traduzTexto((e && (e.message || e.details || e.code)) || e); return new Error(m || (e && e.message) || 'Não foi possível concluir. Tente novamente.'); }
  function amigavel(t) {
    var o = String(t || ''), m;
    if ((m = o.match(/^Chamada guardada no aparelho, mas N[ÃA]O enviada: (.*)$/i))) return 'A chamada foi guardada neste aparelho, mas ainda não chegou ao servidor. ' + (traduzTexto(m[1]) || 'Tente salvar novamente.');
    if ((m = o.match(/^N[ãa]o foi poss[íi]vel salvar a chamada: (.*)$/i))) return 'Não foi possível salvar a chamada. ' + (traduzTexto(m[1]) || 'Tente novamente.');
    if (/Atualizado com avisos/.test(o)) return 'Dados atualizados, mas parte das informações não carregou. Tente sincronizar de novo.';
    if (/salva no Supabase/.test(o)) return o.replace(' no Supabase', '');
    if (/[A-Z]{3,}_[A-Z_]{3,}/.test(o) || /supabase|v39|rpc|PGRST|Apps Script/i.test(o)) {
      var tr = traduzTexto(o); if (tr) return tr;
      if (/supabase|v39|rpc|PGRST/i.test(o)) return 'Não foi possível concluir agora. Tente novamente em instantes.';
    }
    return o;
  }
  function statusAmigavel(t) {
    var o = String(t || ''), m;
    if ((m = o.match(/^(.*?)(\d+) altera[cç][aã]o\(?[õo]?e?s?\)? N[ÃA]O enviada\(s\) ao Supabase$/i))) return m[1] + m[2] + (m[2] === '1' ? ' alteração aguardando envio' : ' alterações aguardando envio');
    if (/leitura parcial/i.test(o)) return 'Alguns dados não carregaram · toque em Sincronizar';
    if (/falha de leitura/i.test(o)) return 'Não foi possível atualizar · verifique a internet';
    if (/Enviando altera[cç][oõ]es ao Supabase/i.test(o)) return 'Enviando alterações…';
    if (/Atualizando do Supabase/i.test(o)) return 'Atualizando…';
    if (/Supabase conectado$/i.test(o)) return o.replace(/Supabase conectado$/i, 'Conectado');
    return o;
  }
  function vigiar(id, fn) {
    var el = document.getElementById(id); if (!el) return false;
    var trocando = false;
    function ap() { if (trocando) return; var a = el.textContent, b = fn(a); if (b !== a) { trocando = true; el.textContent = b; trocando = false; } }
    new MutationObserver(ap).observe(el, { childList: true, characterData: true, subtree: true });
    ap(); return true;
  }
  ['toast', 'h-sub', 'l-erro', 'c-erro'].forEach(function (id) {
    var n = 0, t = setInterval(function () { if (vigiar(id, id === 'h-sub' ? statusAmigavel : amigavel) || ++n > 100) clearInterval(t); }, 300);
  });

  /* ── 4. versão: em Configurações › Sobre e no Console (SOBRE-1: sem etiqueta no rodapé) ── */
  /* SOBRE-1: a etiqueta de versão no rodapé saiu; a versão fica em Configurações › Sobre e no Console */
  var velhaTag = document.getElementById('g2-build'); if (velhaTag) velhaTag.remove();
})();

/* DS-1 (Design Kit Ink + Coral · DESIGN.md §6): o menu do perfil (#nav) é desenhado uma vez, na barra lateral do desktop.
   No celular (≤768px) a mesma lista aparece na barra inferior (#g-bnav). Espelho só visual: mesmos botões, mesmas permissões,
   os cliques seguem pelo data-a="nav" de sempre. Mudanças feitas por outros módulos no #nav (contadores) são copiadas também. */
(function () {
  var nav = document.getElementById('nav'), bn = document.getElementById('g-bnav');
  if (!nav || !bn || typeof MutationObserver === 'undefined') return;
  function espelhar() {
    var h = [].map.call(nav.querySelectorAll('button[data-a="nav"]'), function (b) { return b.outerHTML.replace(/g-nav-item ?/, ''); }).join('');
    if (bn.innerHTML !== h) bn.innerHTML = h;
  }
  new MutationObserver(espelhar).observe(nav, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['class'] });
  espelhar();
})();
