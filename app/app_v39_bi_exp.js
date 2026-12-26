/* BI-3: Relatórios > Baixar Excel (.xlsx) e Imprimir/PDF, em todas as abas. O arquivo sai do que a tela mostra (mesmos
   números, mesmas regras, mesmo acesso); nada é consultado a mais nem gravado. Carregar DEPOIS do app_v39_bi.js. */
(function () {
  'use strict';
  if (window.G2_BIEXP) return;
  var X = window.G2_BIEXP = { versao: 'BI-3' };

  function G() { return window.__gc || null; }
  function txt(el) { return el ? String(el.textContent || '').replace(/\s+/g, ' ').trim() : ''; }
  function dois(n) { return ('0' + n).slice(-2); }
  function agora() { var d = new Date(); return { iso: d.getFullYear() + '-' + dois(d.getMonth() + 1) + '-' + dois(d.getDate()), br: dois(d.getDate()) + '/' + dois(d.getMonth() + 1) + '/' + d.getFullYear() + ' ' + dois(d.getHours()) + ':' + dois(d.getMinutes()) }; }
  function abaAtual() {
    var b = document.querySelector('.rel-abas button[aria-selected="true"]');
    return b ? { id: b.getAttribute('data-v'), nome: txt(b) } : { id: 'fin', nome: 'Financeiro dos cultos' };
  }
  function periodo(id) { if (id === 'analises') return ''; var P = G() && G().periodo ? G().periodo() : null; return P ? P.rot : ''; }

  /* o conteúdo completo da aba: nas abas novas, sem os cortes de tela (todos os bairros) */
  function conteudo(id) {
    var el = document.createElement('div');
    if (window.G2_BI && (id === 'painel' || id === 'analises' || id === 'modulos')) el.innerHTML = window.G2_BI.completo(id);
    else { var c = document.getElementById('rel-corpo'); el.innerHTML = c ? c.innerHTML : ''; }
    return el;
  }

  /* ── tela -> planilhas ── */
  var SEL = 'h2,h3,table,.bi-kpi,.kpi,.st,.bi-barra,.fun,.bi-pir,.bi-col,.rel-gc,.row,.g-alert,.org-chips';
  function planilhas(raiz) {
    var out = [], atual = null;
    function nova(nome) { atual = { nome: nome, linhas: [] }; out.push(atual); }
    function linha(l) { if (!atual) nova('Resumo'); atual.linhas.push(l); }
    Array.prototype.forEach.call(raiz.querySelectorAll(SEL), function (e) {
      if (e.parentElement && e.parentElement.closest('table,.bi-kpi,.rel-gc,.row,.g-alert')) return;
      var q = function (s) { return txt(e.querySelector(s)); }, m = e.classList;
      if (e.tagName === 'H2' || e.tagName === 'H3') return nova(txt(e));
      if (e.tagName === 'TABLE') {
        if (atual && atual.linhas.length) atual.linhas.push([]);
        return Array.prototype.forEach.call(e.rows, function (r) { linha(Array.prototype.map.call(r.cells, function (c) { var t = txt(c); return t === '·' ? '0' : t; })); });
      }
      if (m.contains('bi-kpi')) return linha([q('.bi-l'), q('.bi-v'), q('.bi-d')]);
      if (m.contains('kpi')) return linha([q('.l'), q('.v')]);
      if (m.contains('st')) return linha([q('small'), q('b'), q('.d')]);
      if (m.contains('bi-barra')) { var bn = e.querySelector('.bi-bn'), s = bn ? txt(bn.querySelector('small')) : ''; return linha([q('.bi-br'), txt(bn).replace(s, '').trim(), s]); }
      if (m.contains('fun')) { var sp = e.querySelectorAll('.t span'); return linha([txt(sp[0]), txt(sp[1])]); }
      if (m.contains('bi-pir')) { var n = e.querySelectorAll('.bi-pn'); return linha([q('.bi-pf') + ' anos', 'Homens', txt(n[0]), 'Mulheres', txt(n[1])]); }
      if (m.contains('bi-col')) { var c = /^(.+?): (\d+) chegaram, (\d+)/.exec(e.getAttribute('title') || ''); if (c) { if (atual && !atual.col) { atual.col = 1; atual.linhas.push(['Mês', 'Chegaram', 'São membros hoje']); } linha([c[1], c[2], c[3]]); } return; }
      if (m.contains('rel-gc')) {
        var l = [q('.rel-gc-nome'), q('.rel-gc-sub')];
        Array.prototype.forEach.call(e.querySelectorAll('.rel-cels > div'), function (d) { l.push(txt(d.querySelector('span')), txt(d.querySelector('b'))); });
        return linha(l.concat(Array.prototype.map.call(e.querySelectorAll('.rel-gc-pe span'), txt)));
      }
      if (m.contains('row')) return linha([q('.nm'), q('.sb'), q('.pill')]);
      if (m.contains('org-chips')) return linha(Array.prototype.map.call(e.children, txt));
      linha([txt(e)]);
    });
    return out.filter(function (p) { return p.linhas.length; });
  }

  /* ── .xlsx sem biblioteca: XML + ZIP sem compressão ── */
  function xml(s) { return String(s).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '').replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  /* "1.234" "12,5" "65%" "R$ 1.234,50" viram número no Excel; o resto (telefone, data, nome) fica texto */
  function numero(v) {
    var t = String(v).replace(/\u00a0/g, ' ').trim(), m = /^(-)?(R\$ ?)?(-)?(\d{1,3}(?:\.\d{3})+|\d{1,9})(,\d+)?(%)?$/.exec(t);
    if (!m || /^0\d/.test(m[4])) return null;
    var n = parseFloat(m[4].replace(/\./g, '') + (m[5] || '').replace(',', '.')) * (m[1] || m[3] ? -1 : 1);
    return m[6] ? { n: n / 100, s: 2 } : m[2] ? { n: n, s: 3 } : { n: n, s: 0 };
  }
  function coluna(i) { var s = ''; for (i++; i; i = Math.floor((i - 1) / 26)) s = String.fromCharCode(65 + (i - 1) % 26) + s; return s; }
  function folha(linhas) {
    var larg = [];
    linhas.forEach(function (l) { l.forEach(function (c, i) { larg[i] = Math.min(50, Math.max(larg[i] || 10, String(c == null ? '' : c).length + 2)); }); });
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
      (larg.length ? '<cols>' + larg.map(function (w, i) { return '<col min="' + (i + 1) + '" max="' + (i + 1) + '" width="' + w + '" customWidth="1"/>'; }).join('') + '</cols>' : '') +
      '<sheetData>' + linhas.map(function (l, r) {
        return '<row r="' + (r + 1) + '">' + l.map(function (c, i) {
          if (c == null || c === '') return '';
          var ref = coluna(i) + (r + 1), n = numero(c);
          return n ? '<c r="' + ref + '" s="' + n.s + '"><v>' + n.n + '</v></c>' : '<c r="' + ref + '" t="inlineStr"' + (r === 0 ? ' s="1"' : '') + '><is><t xml:space="preserve">' + xml(c) + '</t></is></c>';
        }).join('') + '</row>';
      }).join('') + '</sheetData></worksheet>';
  }
  var TAB = null;
  function crc(b) {
    if (!TAB) { TAB = []; for (var n = 0; n < 256; n++) { var c = n; for (var k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; TAB[n] = c >>> 0; } }
    var x = 0xFFFFFFFF; for (var i = 0; i < b.length; i++) x = TAB[(x ^ b[i]) & 255] ^ (x >>> 8);
    return (x ^ 0xFFFFFFFF) >>> 0;
  }
  function zip(arquivos) {
    var enc = new TextEncoder(), partes = [], central = [], pos = 0;
    var le = function (l) { var o = []; l.forEach(function (x) { for (var i = 0; i < x[1]; i++) o.push((x[0] >>> (8 * i)) & 255); }); return new Uint8Array(o); };
    arquivos.forEach(function (a) {
      var nome = enc.encode(a[0]), dado = enc.encode(a[1]), c = crc(dado);
      var comum = [[20, 2], [0x0800, 2], [0, 2], [0, 2], [33, 2], [c, 4], [dado.length, 4], [dado.length, 4], [nome.length, 2], [0, 2]];
      var cab = le([[0x04034b50, 4]].concat(comum));
      central.push(le([[0x02014b50, 4], [20, 2]].concat(comum, [[0, 2], [0, 2], [0, 2], [0, 4], [pos, 4]])), nome);
      partes.push(cab, nome, dado); pos += cab.length + nome.length + dado.length;
    });
    var tam = central.reduce(function (s, x) { return s + x.length; }, 0);
    return new Blob(partes.concat(central, [le([[0x06054b50, 4], [0, 2], [0, 2], [arquivos.length, 2], [arquivos.length, 2], [tam, 4], [pos, 4], [0, 2]])]),
      { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  }
  function xlsx(ps) {
    var usados = {}, nomes = ps.map(function (p, i) {
      var b = String(p.nome || 'Planilha').replace(/[\[\]:*?\/\\']/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 29).trim() || 'Planilha ' + (i + 1), n = b, k = 2;
      while (usados[n.toLowerCase()]) n = b + ' ' + k++;
      usados[n.toLowerCase()] = 1; return n;
    });
    var H = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>', R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships', CT = 'application/vnd.openxmlformats-officedocument.spreadsheetml.';
    var arq = [
      ['[Content_Types].xml', H + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="' + CT + 'sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="' + CT + 'styles+xml"/>' +
        ps.map(function (p, i) { return '<Override PartName="/xl/worksheets/sheet' + (i + 1) + '.xml" ContentType="' + CT + 'worksheet+xml"/>'; }).join('') + '</Types>'],
      ['_rels/.rels', H + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="' + R + '/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
      ['xl/workbook.xml', H + '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="' + R + '"><sheets>' + nomes.map(function (n, i) { return '<sheet name="' + xml(n) + '" sheetId="' + (i + 1) + '" r:id="rId' + (i + 1) + '"/>'; }).join('') + '</sheets></workbook>'],
      ['xl/_rels/workbook.xml.rels', H + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + ps.map(function (p, i) { return '<Relationship Id="rId' + (i + 1) + '" Type="' + R + '/worksheet" Target="worksheets/sheet' + (i + 1) + '.xml"/>'; }).join('') +
        '<Relationship Id="rId' + (ps.length + 1) + '" Type="' + R + '/styles" Target="styles.xml"/></Relationships>'],
      ['xl/styles.xml', H + '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;R$&quot; #,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>' +
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="4"><xf xfId="0"/><xf xfId="0" fontId="1" applyFont="1"/><xf xfId="0" numFmtId="9" applyNumberFormat="1"/><xf xfId="0" numFmtId="164" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>']
    ];
    return zip(arq.concat(ps.map(function (p, i) { return ['xl/worksheets/sheet' + (i + 1) + '.xml', folha(p.linhas)]; })));
  }
  X.montar = function () {
    var a = abaAtual(), el = conteudo(a.id), ps = planilhas(el);
    if (window.G2_BI && window.G2_BI.extras) ps = ps.concat(window.G2_BI.extras(a.id));
    if (!ps.length) return null;
    var capa = { nome: 'Capa', linhas: [['Relatório', a.nome], ['Igreja', G().igreja ? G().igreja() : ''], ['Período', periodo(a.id)], ['Gerado em', agora().br]] };
    return { nome: 'relatorio-' + a.id + '-' + agora().iso + '.xlsx', blob: xlsx([capa].concat(ps)) };
  };
  function excel() {
    var r = X.montar();
    if (!r) { if (G().toast) G().toast('Esta aba não tem tabela para exportar. Use Imprimir.'); return; }
    var a = document.createElement('a'); a.href = URL.createObjectURL(r.blob); a.download = r.nome;
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(function () { URL.revokeObjectURL(a.href); }, 4000);
  }

  /* ── imprimir / PDF ── */
  X.preparar = function () {
    var a = abaAtual(), el = conteudo(a.id), velho = document.getElementById('bi-print');
    if (velho) velho.remove();
    Array.prototype.forEach.call(el.querySelectorAll('.g-btn,select,input,.bi-chips,.bi-filtros,#mapa-calor,.org-dica,.bi-pessoas'), function (x) { x.remove(); });
    var p = document.createElement('div'); p.id = 'bi-print';
    var cab = document.createElement('div'); cab.className = 'bi-cab';
    var h = document.createElement('h1'); h.textContent = (G().igreja ? G().igreja() : '2Gather') + ' · ' + a.nome; cab.appendChild(h);
    var s = document.createElement('p'); s.textContent = [periodo(a.id), 'Gerado em ' + agora().br].filter(Boolean).join(' · '); cab.appendChild(s);
    p.appendChild(cab); while (el.firstChild) p.appendChild(el.firstChild);
    document.body.appendChild(p);
  };
  function imprimir() {
    X.preparar();
    var raiz = document.documentElement, tema = raiz.getAttribute('data-theme');
    raiz.removeAttribute('data-theme'); document.body.classList.add('bi-imprimindo');
    var fim = function () {
      window.removeEventListener('afterprint', fim);
      document.body.classList.remove('bi-imprimindo'); if (tema) raiz.setAttribute('data-theme', tema);
      var p = document.getElementById('bi-print'); if (p) p.remove();
    };
    window.addEventListener('afterprint', fim);
    setTimeout(function () { window.print(); }, 150);
  }

  X.barra = function () {
    estilo();
    return '<div class="bi-exp"><button type="button" class="g-btn g-btn--sm g-btn--outline" data-bix="excel">Baixar Excel</button>' +
      '<button type="button" class="g-btn g-btn--sm g-btn--outline" data-bix="imprimir">Imprimir ou salvar PDF</button></div>';
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest && ev.target.closest('[data-bix]'); if (!t) return;
    if (t.getAttribute('data-bix') === 'excel') excel(); else imprimir();
  });
  function estilo() {
    if (document.getElementById('bi-exp-css')) return;
    var s = document.createElement('style'); s.id = 'bi-exp-css';
    s.textContent = [
      '.bi-exp{display:flex;gap:8px;flex-wrap:wrap;justify-content:flex-end;margin:8px 0 12px}',
      '#bi-print{display:none}',
      /* visibility com id: o Financeiro deixa uma regra de impressão que esconde o resto da página */
      '@media print{@page{margin:12mm}body.bi-imprimindo{background:var(--g-surface)!important}body.bi-imprimindo>*:not(#bi-print){display:none!important}',
      'body.bi-imprimindo #bi-print{display:block!important;position:static;width:100%}body.bi-imprimindo #bi-print,body.bi-imprimindo #bi-print *{visibility:visible!important;-webkit-print-color-adjust:exact;print-color-adjust:exact}',
      '#bi-print .bi-cab{border-bottom:var(--g-border);margin-bottom:12px}#bi-print .bi-cab h1{font-size:20px;margin:0}#bi-print .bi-cab p{font-size:11px;color:var(--g-muted);margin:4px 0 8px}',
      '#bi-print .g-card,#bi-print .bi-kpi,#bi-print tr,#bi-print .bi-barra{break-inside:avoid}#bi-print h2{break-after:avoid}#bi-print .g-card{box-shadow:none}',
      '#bi-print .bi-rolar{overflow:visible}#bi-print .bi-tab{font-size:10px}#bi-print .bi-tab tr>:first-child{position:static}#bi-print .bi-tab th{white-space:normal}#bi-print .bi-calor td button{min-width:0;min-height:22px}}'
    ].join('\n');
    document.head.appendChild(s);
  }
})();
