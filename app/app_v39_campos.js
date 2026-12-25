/* CAMPOS-1 — proteção central dos campos digitados (datas, horas, celular, números, e-mail).
   Vale para todas as telas e módulos, inclusive os que forem criados depois, sem mexer em cada formulário.

   Camada 1 (na tela): máscara do celular "(16) 99999-0000"; limites de data (1900 a 2100; nascimento até hoje);
     data/hora incompleta é avisada (antes ia vazia sem aviso, ver KIDS-7); número sem "e", "+" e "-" quando não cabe.
     Campo errado fica vermelho com a explicação embaixo.
   Camada 2 (no botão): Salvar/Cadastrar/Enviar/Registrar… não segue se houver campo inválido no mesmo formulário;
     o campo recebe o foco e a mensagem aparece.
   Camada 3 (no envio ao banco): toda RPC é conferida antes de sair do aparelho.
     - "05/12/2026" vira "2026-12-05". O banco está em DateStyle ISO, MDY: sem isso ele gravaria 12 de maio.
     - data com ano fora de 1900–2100, dia que não existe (31/02) ou hora 25:70 → não envia e avisa.
   Não remove nenhum campo nem muda regra de negócio. Campo vazio continua permitido onde já era. */
(function () {
  'use strict';
  if (window.__g2Campos) return;
  window.__g2Campos = 'CAMPOS-1';

  var ANO_MIN = 1900, ANO_MAX = 2100;
  var D_MIN = ANO_MIN + '-01-01', D_MAX = ANO_MAX + '-12-31';

  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function hojeISO() { var d = new Date(); return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function dataExiste(a, m, d) { var x = new Date(a, m - 1, d); return x.getFullYear() === a && x.getMonth() === m - 1 && x.getDate() === d; }
  function br(iso) { var p = String(iso).slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] + '/' + p[0] : iso; }

  /* ───────────── celular / telefone ───────────── */
  function digitos(t) { return String(t || '').replace(/\D/g, ''); }
  /* tira +55 e o zero da operadora quando vierem colados */
  function limparFone(t) {
    var d = digitos(t);
    if (/^0[38]00/.test(d)) return d.slice(0, 11);
    if (d.length >= 12 && d.slice(0, 2) === '55') d = d.slice(2);
    if (d.length >= 11 && d.charAt(0) === '0') d = d.slice(1);
    return d.slice(0, 11);
  }
  function mascaraFone(t) {
    var d = limparFone(t);
    if (/^0[38]00/.test(d)) return d.length > 7 ? d.slice(0, 4) + ' ' + d.slice(4, 7) + ' ' + d.slice(7) : d.length > 4 ? d.slice(0, 4) + ' ' + d.slice(4) : d;
    if (!d) return '';
    if (d.length <= 2) return '(' + d;
    if (d.length <= 6) return '(' + d.slice(0, 2) + ') ' + d.slice(2);
    if (d.length <= 10) return '(' + d.slice(0, 2) + ') ' + d.slice(2, 6) + '-' + d.slice(6);
    return '(' + d.slice(0, 2) + ') ' + d.slice(2, 7) + '-' + d.slice(7);
  }
  function erroFone(t) {
    if (!String(t || '').trim()) return '';
    var d = limparFone(t);
    if (/^0[38]00\d{7}$/.test(d)) return '';
    if (d.length < 10) return 'Telefone incompleto: DDD + número, ex.: (16) 99999-0000.';
    if (!/^[1-9][1-9]/.test(d)) return 'DDD inválido.';
    if (d.length === 11 && d.charAt(2) !== '9') return 'Celular com 11 números começa com 9 depois do DDD.';
    return '';
  }

  /* ───────────── que campo é este ───────────── */
  var RX_FONE_ID = /(^|[-_])(fone|tel|telefone|whats|whatsapp|wpp|cel|celular)([-_]|$)/i;
  var RX_NASC = /(nasc|birth)/i;
  function ehFone(el) {
    if (!el || el.tagName !== 'INPUT' || el.hasAttribute('data-g2-livre')) return false;
    /* campo com maxlength acima de 20 aceita texto livre (ex.: telefone do Instituto, até 40): não mascara */
    if (parseInt(el.getAttribute('maxlength') || '0', 10) > 20) return false;
    var t = (el.getAttribute('type') || 'text').toLowerCase();
    if (t === 'tel') return true;
    if (t !== 'text' && t !== '') return false;
    if ((el.getAttribute('inputmode') || '').toLowerCase() === 'tel') return true;
    return RX_FONE_ID.test(el.id || '') || RX_FONE_ID.test(el.name || '') || el.getAttribute('data-k') === 'fone';
  }
  function tipo(el) {
    if (!el || el.tagName !== 'INPUT') return '';
    if (ehFone(el)) return 'fone';
    var t = (el.getAttribute('type') || '').toLowerCase();
    return /^(date|time|datetime-local|month|number|email)$/.test(t) ? t : '';
  }

  /* ───────────── regra de cada campo ───────────── */
  function anoFora(v) { var a = parseInt(String(v).slice(0, 4), 10); return !/^\d{4}-/.test(String(v)) || a < ANO_MIN || a > ANO_MAX; }
  function erroCampo(el) {
    if (!el || el.disabled || el.readOnly) return '';
    var tp = tipo(el), v = el.value, vd = el.validity || {};
    if (!tp) return '';
    if (tp === 'fone') return erroFone(v);
    if (vd.badInput) {
      if (tp === 'date') return 'Data incompleta ou inválida. Use dia/mês/ano completos.';
      if (tp === 'time') return 'Horário incompleto ou inválido.';
      if (tp === 'datetime-local') return 'Data e hora incompletas ou inválidas.';
      if (tp === 'number') return 'Digite só números.';
      return 'Valor inválido.';
    }
    if (!v) return '';
    if (tp === 'date' || tp === 'datetime-local' || tp === 'month') {
      if (anoFora(v)) return 'Ano inválido: use um ano entre ' + ANO_MIN + ' e ' + ANO_MAX + '.';
      if (tp === 'date' && RX_NASC.test((el.id || '') + ' ' + (el.name || '')) && v > hojeISO()) return 'Data de nascimento não pode ser no futuro.';
    }
    if (tp === 'number') {
      var n = Number(v), mn = el.getAttribute('min'), mx = el.getAttribute('max');
      if (!isFinite(n)) return 'Digite só números.';
      if (mn !== null && mn !== '' && n < Number(mn)) return 'O menor valor aceito é ' + mn + '.';
      if (mx !== null && mx !== '' && n > Number(mx)) return 'O maior valor aceito é ' + mx + '.';
      if (Math.abs(n) > 1e12) return 'Número grande demais.';
    }
    if (tp === 'email' && vd.typeMismatch) return 'E-mail inválido. Ex.: nome@exemplo.com';
    return '';
  }

  /* ───────────── aviso visual ───────────── */
  var CSS = '.g2-inv{border-color:var(--danger,#d93025)!important;box-shadow:0 0 0 2px rgba(217,48,37,.15)!important}' +
    '.g2-inv-msg{color:var(--danger,#d93025);font-size:11.5px;line-height:1.35;margin:4px 0 2px}';
  function estilo() {
    if (document.getElementById('g2-campos-css')) return;
    var s = document.createElement('style'); s.id = 'g2-campos-css'; s.textContent = CSS;
    (document.head || document.documentElement).appendChild(s);
  }
  function marcar(el, msg) {
    var prox = el.nextElementSibling, tem = prox && prox.classList && prox.classList.contains('g2-inv-msg');
    if (msg) {
      el.classList.add('g2-inv'); el.setAttribute('aria-invalid', 'true');
      if (!tem) { prox = document.createElement('div'); prox.className = 'g2-inv-msg'; prox.setAttribute('role', 'alert'); el.insertAdjacentElement('afterend', prox); }
      prox.textContent = msg;
    } else {
      el.classList.remove('g2-inv'); el.removeAttribute('aria-invalid');
      if (tem) prox.remove();
    }
    return msg;
  }
  function conferir(el) { return marcar(el, erroCampo(el)); }

  /* limites padrão nas datas (só onde a tela não definiu os seus) */
  function preparar(el) {
    var tp = tipo(el); if (!tp || el.__g2c) return;
    el.__g2c = 1;
    if (tp === 'date') {
      if (!el.hasAttribute('min')) el.setAttribute('min', D_MIN);
      if (!el.hasAttribute('max')) el.setAttribute('max', RX_NASC.test(el.id || '') ? hojeISO() : D_MAX);
    } else if (tp === 'datetime-local') {
      if (!el.hasAttribute('min')) el.setAttribute('min', D_MIN + 'T00:00');
      if (!el.hasAttribute('max')) el.setAttribute('max', D_MAX + 'T23:59');
    } else if (tp === 'fone') {
      var ml = parseInt(el.getAttribute('maxlength') || '0', 10);
      if (!ml || ml < 16) el.setAttribute('maxlength', '16');
      if (!el.getAttribute('inputmode')) el.setAttribute('inputmode', 'tel');
      if (!el.getAttribute('autocomplete')) el.setAttribute('autocomplete', 'tel-national');
    }
  }

  document.addEventListener('focusin', function (ev) { preparar(ev.target); }, true);

  /* máscara do celular enquanto digita (só quando o cursor está no fim, para não pular no meio da edição) */
  document.addEventListener('input', function (ev) {
    var el = ev.target;
    if (ehFone(el)) {
      preparar(el);
      var noFim = el.selectionStart === el.value.length;
      if (noFim) { var m = mascaraFone(el.value); if (m !== el.value) el.value = m; }
      if (el.classList.contains('g2-inv') && !erroCampo(el)) marcar(el, '');
      return;
    }
    if (el.classList && el.classList.contains('g2-inv') && !erroCampo(el)) marcar(el, '');
  }, true);

  document.addEventListener('focusout', function (ev) {
    var el = ev.target; if (!tipo(el)) return;
    if (ehFone(el) && el.value && !erroFone(el.value)) el.value = mascaraFone(el.value);
    conferir(el);
  }, true);
  document.addEventListener('change', function (ev) { if (tipo(ev.target)) conferir(ev.target); }, true);

  /* número: "e", "+" (e "-" quando o mínimo é 0 ou mais) não entram */
  document.addEventListener('keydown', function (ev) {
    var el = ev.target;
    if (!el || el.tagName !== 'INPUT' || (el.getAttribute('type') || '').toLowerCase() !== 'number') return;
    var k = ev.key, mn = el.getAttribute('min');
    if (k === 'e' || k === 'E' || k === '+' || (k === '-' && mn !== null && mn !== '' && Number(mn) >= 0)) ev.preventDefault();
  }, true);

  /* ───────────── trava no botão de salvar ───────────── */
  var RX_SALVA = /salvar|gravar|cadastrar|enviar|registrar|confirmar|criar|concluir|adicionar|agendar|aprovar|liberar|finalizar|encerrar|incluir|lan[cç]ar|pagar|receber|solicitar|aplicar|combinar|save|submit/i;
  var RX_NAO = /cancelar|fechar|voltar|excluir|remover|apagar|buscar|filtrar|limpar|sair|anterior|pr[oó]xim|ver |detalhe/i;
  function botaoSalva(b) {
    if (!b) return false;
    if (b.tagName === 'INPUT' && (b.type || '').toLowerCase() === 'submit') return true;
    var txt = ((b.textContent || '') + ' ' + (b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '')).trim();
    var acao = b.getAttribute('data-a') || '';
    if (RX_NAO.test(txt)) return false;
    return RX_SALVA.test(txt) || /^(salvar|save|gravar|cad|reg|enviar|criar|confirmar)/i.test(acao);
  }
  function caixaDe(b) {
    return b.closest('[role="dialog"], .sheet, form, .modal') || b.closest('.g-card, .card, section') || document.getElementById('main') || document.body;
  }
  function visivel(el) { return !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); }
  function toastMsg(m) {
    if (window.__gc && window.__gc.toast) { try { window.__gc.toast(m, 4500); return; } catch (e) { /* segue */ } }
    var t = document.getElementById('toast');
    if (t) { t.textContent = m; t.style.display = 'block'; setTimeout(function () { t.style.display = 'none'; }, 4500); }
  }
  window.addEventListener('click', function (ev) {
    var b = ev.target && ev.target.closest && ev.target.closest('button, input[type="submit"], [data-a]');
    if (!b || !botaoSalva(b)) return;
    var caixa = caixaDe(b), campos = caixa.querySelectorAll('input'), primeiro = null, msg = '';
    for (var i = 0; i < campos.length; i++) {
      var el = campos[i];
      if (!tipo(el) || !visivel(el)) continue;
      if (ehFone(el) && el.value && !erroFone(el.value)) el.value = mascaraFone(el.value);
      var e = conferir(el);
      if (e && !primeiro) { primeiro = el; msg = e; }
    }
    if (!primeiro) return;
    ev.preventDefault(); ev.stopPropagation(); ev.stopImmediatePropagation();
    try { primeiro.focus({ preventScroll: false }); primeiro.scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (e2) { /* ok */ }
    var rot = primeiro.labels && primeiro.labels[0] ? primeiro.labels[0].textContent.replace(/\*/g, '').trim() : '';
    toastMsg((rot ? rot + ': ' : '') + msg);
  }, true);
  window.addEventListener('submit', function (ev) {
    var f = ev.target, campos = f.querySelectorAll ? f.querySelectorAll('input') : [], primeiro = null;
    for (var i = 0; i < campos.length; i++) if (tipo(campos[i]) && visivel(campos[i]) && conferir(campos[i]) && !primeiro) primeiro = campos[i];
    if (primeiro) { ev.preventDefault(); ev.stopImmediatePropagation(); primeiro.focus(); toastMsg(erroCampo(primeiro)); }
  }, true);

  /* ───────────── conferência antes de enviar ao banco ───────────── */
  var RX_BR = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/;
  var RX_ISO = /^(\d{4,})-(\d{1,2})-(\d{1,2})(?:([T ])(\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(Z|[+-]\d{2}(?::?\d{2})?)?)?$/;
  var RX_HORA = /^(\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?$/;
  var CHAVE_DATA = /^(nasc|nascimento|birth_date|meeting_date|service_date|data|venc|vencimento|validade|valid_from|valid_until|issued_on|starts_on|ends_on|lvInicio|fundacao)$/;

  function CampoInvalido(msg) { var e = new Error(msg); e.code = 'CAMPO_INVALIDO'; return e; }

  /* texto livre (observação, nome, motivo…) não é conferido nem convertido */
  var CHAVE_TEXTO = /(obs|nome|name|descr|motivo|reason|texto|text|mensagem|message|nota|note|titulo|title|endereco|street|complement|referenc|resposta|comentario|conteudo|body|pergunta|senha|password|usuario|login|email)/i;
  function conferirValor(v, chave) {
    if (typeof v !== 'string') return v;
    if (chave && CHAVE_TEXTO.test(chave)) return v;
    var s = v.trim(), m;
    if (!s) return v;
    if ((m = s.match(RX_BR))) {
      var d = +m[1], mm = +m[2], a = +m[3];
      if (a < ANO_MIN || a > ANO_MAX || !dataExiste(a, mm, d)) throw CampoInvalido('Data inválida: ' + s + '. Confira dia, mês e ano.');
      return a + '-' + pad(mm) + '-' + pad(d);
    }
    if ((m = s.match(RX_ISO))) {
      var ano = m[1], aa = +ano;
      if (ano.length !== 4 || aa < ANO_MIN || aa > ANO_MAX) throw CampoInvalido('Ano inválido (' + ano + '). Use um ano entre ' + ANO_MIN + ' e ' + ANO_MAX + '.');
      if (!dataExiste(aa, +m[2], +m[3])) throw CampoInvalido('Data inválida: ' + br(s) + '. Esse dia não existe.');
      if (m[4] && (+m[5] > 23 || +m[6] > 59 || (m[7] && +m[7] > 59))) throw CampoInvalido('Horário inválido em ' + br(s) + '.');
      if (/^(nasc|nascimento|birth_date)$/.test(chave || '') && s.slice(0, 10) > hojeISO()) throw CampoInvalido('Data de nascimento não pode ser no futuro.');
      return v;
    }
    if ((m = s.match(RX_HORA))) {
      var h = +m[1], mi = +m[2], se = m[3] ? +m[3] : 0;
      if (h === 24 && mi === 0 && se === 0) return v;
      if (h > 23 || mi > 59 || se > 59) throw CampoInvalido('Horário inválido: ' + s + '. Use de 00:00 a 23:59.');
      return v;
    }
    if (chave && CHAVE_DATA.test(chave) && /\d/.test(s) && /[\/.\-]/.test(s)) throw CampoInvalido('Data em formato inválido: ' + s + '. Use dd/mm/aaaa.');
    return v;
  }
  function conferirTudo(x, chave, prof) {
    if (prof > 8 || x === null || x === undefined) return x;
    if (typeof x === 'string') return conferirValor(x, chave);
    if (Array.isArray(x)) { var a = null; for (var i = 0; i < x.length; i++) { var n = conferirTudo(x[i], chave, prof + 1); if (n !== x[i]) { a = a || x.slice(); a[i] = n; } } return a || x; }
    if (typeof x === 'object' && Object.getPrototypeOf(x) === Object.prototype) {
      var o = null;
      for (var k in x) if (Object.prototype.hasOwnProperty.call(x, k)) {
        var nv = conferirTudo(x[k], k, prof + 1);
        if (nv !== x[k]) { o = o || Object.assign({}, x); o[k] = nv; }
      }
      return o || x;
    }
    return x;
  }

  function protegerProto(P) {
    if (!P || typeof P.rpc !== 'function' || P.rpc.__g2c) return false;
    var orig = P.rpc;
    var novo = function (fn, args, opts) {
      var limpo;
      try { limpo = conferirTudo(args, '', 0); }
      catch (e) {
        if (e && e.code === 'CAMPO_INVALIDO') {
          try { console.warn('[2Gather] CAMPOS-1 barrou ' + fn + ': ' + e.message); } catch (e3) { /* ok */ }
          return Promise.resolve({ data: null, error: { message: e.message, code: '22007', details: 'CAMPOS-1', hint: '' }, status: 400, statusText: 'CAMPO_INVALIDO' });
        }
        limpo = args;
      }
      return orig.call(this, fn, limpo, opts);
    };
    novo.__g2c = 1;
    P.rpc = novo;
    return true;
  }
  function instalarRpc() {
    var V = window.G2_V39 || {}, c = V.client;
    if (!c || typeof c.schema !== 'function') return false;
    var ok = false;
    try {
      /* o app.js troca o rpc de cada instância, mas lê o rpc do protótipo (PostgrestClient) a cada chamada:
         protegendo o protótipo, passam pela conferência todas as RPC, inclusive as do app.js */
      var P = Object.getPrototypeOf(c.schema('app'));
      ok = protegerProto(P) || !!(P && P.rpc && P.rpc.__g2c);
      if (c.rest) protegerProto(Object.getPrototypeOf(c.rest));
    } catch (e) { /* tenta de novo */ }
    return !!ok;
  }
  var tent = 0, tm = setInterval(function () { if (instalarRpc() || ++tent > 480) clearInterval(tm); }, 250);
  instalarRpc();

  estilo();
  /* para outros módulos e para o QA */
  window.G2Campos = { mascaraFone: mascaraFone, erroFone: erroFone, erroCampo: erroCampo, conferirPayload: function (x) { return conferirTudo(x, '', 0); }, versao: 'CAMPOS-1' };
  try { console.info('[2Gather] campos CAMPOS-1'); } catch (e) { /* ok */ }
})();
