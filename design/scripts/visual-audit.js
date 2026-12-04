/* =========================================================
   2Gather — visual-audit.js (v1.2)
   Auditoria automática da tela aberta contra o Design System.
   Como usar:
     a) Cole no Console do navegador (F12) com a tela aberta (após carregar tudo); ou
     b) Playwright: await page.evaluate(() => document.fonts.ready);
                    await page.addScriptTag({ path: 'design/scripts/visual-audit.js' });
                    const r = await page.evaluate(() => window.__g_audit);
   Resultado: tabela no console + window.__g_audit = { pass, fail, warn, items }

   v1.2 — verificação de fontes reescrita. document.fonts.check() devolve "true"
   quando a fonte nem foi declarada (falso positivo). Agora são 3 provas:
     1) existe @font-face da família (link do Google Fonts presente);
     2) existe face com status "loaded" no peso exigido (Manrope 800 / Inter 400);
     3) teste de renderização: a largura do texto muda em relação ao fallback.
   ========================================================= */
(function () {
  const ALLOWED = ['#1b1f3b','#2a2f55','#ff6b4a','#e8492a','#ff5a35','#b9381e','#ffe7e1','#c9c3f2','#ece9fb',
    '#f0eee9','#f7f6f2','#2b2a33','#6b6a75','#e8e5de','#ffffff','#1f8a5b','#e3f4ec','#c98a12','#fbf0da','#8a5d07',
    '#c62f3a','#fbe4e6','#3b5bdb','#e6ebfd','#ffa48f','#dcd7f7','#b3aaee','#ece9e3','#eceae4','#3d3780','#9a98a3',
    '#d6d2c9','#cfcbc2','#fbfaf8','#eae7e0','#4cc38a','#ff5a66','#000000','#d9d3c8','#12142a','#171a33','#2e3358',
    '#a9a7b8','#ff8a6e','#3a2530','#2a2d52','#f5f3ef',
    '#17704a','#b02a34','#2a2f55'];   // v1.3: --g-success-ink, --g-danger-ink (texto AA sobre fundos -soft)
  const items = [];
  const add = (status, rule, detail, el) => items.push({ status, rule, detail, el });
  const hex = (rgb) => {
    const m = rgb && rgb.match(/rgba?\(([^)]+)\)/); if (!m) return null;
    const p = m[1].split(',').map(s => parseFloat(s)); if (p.length === 4 && p[3] === 0) return 'transparent';
    return '#' + p.slice(0, 3).map(v => Math.round(v).toString(16).padStart(2, '0')).join('');
  };
  const lum = (h) => { const c = [1, 3, 5].map(i => parseInt(h.substr(i, 2), 16) / 255).map(x => x <= .03928 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4)); return .2126 * c[0] + .7152 * c[1] + .0722 * c[2]; };
  const ratio = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
  const bgOf = (el) => { while (el && el !== document.documentElement) { const h = hex(getComputedStyle(el).backgroundColor); if (h && h !== 'transparent') return h; el = el.parentElement; } return '#f7f6f2'; };
  const visible = (el) => { const r = el.getBoundingClientRect(); const s = getComputedStyle(el); return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none'; };
  const label = (el) => (el.className && typeof el.className === 'string' ? '.' + el.className.trim().split(/\s+/).join('.') : el.tagName.toLowerCase()) + ' «' + (el.textContent || '').trim().slice(0, 30) + '»';
  const mobile = window.innerWidth <= 768;

  // 1. Fontes realmente carregadas e renderizando (v1.2)
  const faces = document.fonts ? [...document.fonts] : [];
  const norm = (f) => String(f || '').replace(/["']/g, '').trim().toLowerCase();
  const covers = (wDecl, w) => {                       // "800" | "200 800" | "normal" | "bold"
    const map = { normal: 400, bold: 700 };
    const parts = String(wDecl).trim().split(/\s+/).map(v => map[v] || parseInt(v, 10));
    return parts.length === 2 ? (w >= parts[0] && w <= parts[1]) : parts[0] === w;
  };
  const renders = (family, weight) => {                // largura muda vs. fallback genérico?
    try {
      const c = document.createElement('canvas').getContext('2d'); const txt = 'Gather 2 – Juntos, tudo se conecta. ÁÇÕ 0123456789';
      return ['monospace', 'serif'].some(fb => {
        c.font = `${weight} 40px ${fb}`; const base = c.measureText(txt).width;
        c.font = `${weight} 40px "${family}", ${fb}`; return Math.abs(c.measureText(txt).width - base) > 0.5;
      });
    } catch (e) { return false; }
  };
  [['Manrope', 800, 'títulos, KPIs e logotipo'], ['Inter', 400, 'textos e interface']].forEach(([fam, w, uso]) => {
    const declared = faces.filter(f => norm(f.family) === fam.toLowerCase());
    const loaded = declared.filter(f => f.status === 'loaded' && covers(f.weight, w));
    const ok = renders(fam, w);
    if (!declared.length) add('FAIL', 'Fonte carregada', `${fam} não declarada — falta o <link> do Google Fonts (uso: ${uso})`);
    else if (!loaded.length) add('FAIL', 'Fonte carregada', `${fam} ${w} declarada mas não carregou (rede bloqueada ou peso ausente no <link>)`);
    else if (!ok) add('FAIL', 'Fonte carregada', `${fam} ${w} carregou mas não está renderizando (verifique font-family)`);
    else add('PASS', 'Fonte carregada', `${fam} ${w} carregada e renderizando`);
  });

  // 2. tokens.css presente
  const tokens = getComputedStyle(document.documentElement).getPropertyValue('--g-ink').trim();
  tokens ? add('PASS', 'tokens.css carregado', '--g-ink=' + tokens) : add('FAIL', 'tokens.css carregado', 'variáveis --g-* não encontradas');

  // 3. Fundo
  const bodyBg = hex(getComputedStyle(document.body).backgroundColor);
  const expBg = mobile ? ['#ffffff'] : ['#f7f6f2', '#f0eee9'];
  expBg.includes(bodyBg) ? add('PASS', 'Fundo da página', bodyBg) : add('FAIL', 'Fundo da página', `${bodyBg} (esperado ${expBg.join(' ou ')})`);

  const all = [...document.querySelectorAll('body *')].filter(visible);
  const hasText = (el) => [...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());

  // 4. Famílias de fonte declaradas (1ª fonte da pilha)
  all.forEach(el => {
    if (!hasText(el)) return;
    const first = norm(getComputedStyle(el).fontFamily.split(',')[0]);
    if (first !== 'manrope' && first !== 'inter') add('FAIL', 'Fonte fora do padrão', first, label(el));
    const isHeading = el.tagName === 'H1' || el.matches('.g-h1,.g-h2,.g-kpi__value,.g-logo__word,.g-display,.g-trend-lg');
    if (isHeading && first !== 'manrope') add('FAIL', 'Título deve usar Manrope', first, label(el));
  });

  // 5. Cores fora da paleta
  const off = new Map();
  all.forEach(el => {
    if (el.closest('[data-ds-exception]')) return;   // v1.3: exceção explícita (ex.: cores que a igreja escolhe)
    const s = getComputedStyle(el);
    [['color', s.color], ['background', s.backgroundColor], ['border', s.borderTopWidth !== '0px' ? s.borderTopColor : null]].forEach(([k, v]) => {
      const h = hex(v); if (!h || h === 'transparent') return;
      if (!ALLOWED.includes(h) && !off.has(h)) off.set(h, label(el) + ' [' + k + ']');
    });
  });
  off.size ? off.forEach((where, h) => add('FAIL', 'Cor fora da paleta', h, where)) : add('PASS', 'Cores', 'todas dentro da paleta');

  // 6. Botão primário: coral + texto ink, máx. 1 por área
  const prim = all.filter(el => el.matches('.g-btn--primary'));
  prim.forEach(el => {
    const s = getComputedStyle(el);
    if (!['#ff6b4a', '#ff5a35'].includes(hex(s.backgroundColor))) add('FAIL', 'Primário coral', hex(s.backgroundColor), label(el));
    if (hex(s.color) !== '#1b1f3b') add('FAIL', 'Texto do primário deve ser Ink', hex(s.color), label(el));
  });
  const areas = new Map();
  prim.forEach(el => { const a = el.closest('.g-modal,.g-topbar,.g-page-head,.g-card,section,header,main') || document.body; areas.set(a, (areas.get(a) || 0) + 1); });
  areas.forEach((n, a) => n > 1 && add('FAIL', '1 botão primário por área', n + ' primários', label(a)));
  all.filter(el => el.tagName === 'BUTTON' || el.matches('a.g-btn')).forEach(el => {
    if (hex(getComputedStyle(el).backgroundColor) === '#ff6b4a' && !el.matches('.g-btn--primary')) add('WARN', 'Botão coral sem .g-btn--primary', '', label(el));
    if (!el.matches('.g-btn,.g-tab,.g-nav-item') && !el.closest('.g-bottomnav')) add('WARN', 'Botão sem classe do DS', '', label(el));
  });

  // 7. Contraste de texto (AA)
  let lowC = 0;
  all.forEach(el => {
    if (!hasText(el)) return;
    const s = getComputedStyle(el); const fg = hex(s.color); if (!fg || fg === 'transparent') return;
    const bg = bgOf(el); const r = ratio(fg, bg); const size = parseFloat(s.fontSize); const bold = parseInt(s.fontWeight, 10) >= 700;
    const need = (size >= 24 || (size >= 18.66 && bold)) ? 3 : 4.5;
    if (r < need && !el.closest('.ref-photo') && !el.matches('[disabled],[disabled] *')) { lowC++; add('FAIL', 'Contraste WCAG AA', `${r.toFixed(2)}:1 < ${need}:1 (${fg} sobre ${bg})`, label(el)); }
  });
  if (!lowC) add('PASS', 'Contraste WCAG AA', 'todos os textos OK');

  // 8. Medidas dos componentes
  const expect = (sel, prop, vals, rule) => document.querySelectorAll(sel).forEach(el => { if (!visible(el)) return; const v = getComputedStyle(el)[prop]; if (!vals.includes(v)) add('FAIL', rule, `${prop}=${v} (esperado ${vals.join('/')})`, label(el)); });
  expect('.g-btn:not(.g-btn--sm):not(.g-btn--lg)', 'height', ['44px'], 'Altura do botão');
  expect('.g-btn', 'borderTopLeftRadius', ['10px'], 'Raio do botão');
  expect('.g-card:not(.g-card--tile)', 'borderTopLeftRadius', ['14px'], 'Raio do card');
  expect('.g-input,.g-select:not(.g-select--compact)', 'height', ['44px'], 'Altura do input');
  expect('.g-kpi__value', 'fontWeight', ['800'], 'Peso do valor KPI');
  expect('.g-kpi__icon', 'color', ['rgb(255, 107, 74)'], 'Ícone KPI coral');
  expect('.g-sidebar .g-nav-item.is-active', 'backgroundColor', ['rgb(255, 231, 225)'], 'Menu ativo coral-soft');
  expect('.g-page-head__icon', 'backgroundColor', ['rgb(27, 31, 59)'], 'Ícone do cabeçalho Ink');
  if (!mobile) { expect('.g-sidebar', 'width', ['232px'], 'Largura da sidebar'); expect('.g-topbar', 'height', ['72px'], 'Altura da topbar'); }

  // 9. Gradientes / cor em style inline
  all.forEach(el => {
    if (getComputedStyle(el).backgroundImage.includes('gradient') && !el.matches('.g-skeleton')) add('FAIL', 'Gradiente proibido', '', label(el));
    const st = el.getAttribute('style');
    if (st && /#[0-9a-f]{3,6}|rgb\(/i.test(st)) add('WARN', 'Cor em style inline', st.slice(0, 60), label(el));
  });

  // 10. Mobile: alvos de toque, sidebar oculta, bottom nav, rolagem
  if (mobile) {
    all.filter(el => visible(el) && el.matches('button,a.g-btn,.g-nav-item,.g-bottomnav a,.g-tile,.g-list__item,input[type=checkbox]')).forEach(el => {
      const r = el.getBoundingClientRect(); const min = el.matches('input[type=checkbox]') ? 20 : 44;
      if (r.height < min - 0.5) add('FAIL', 'Alvo de toque', `${Math.round(r.height)}px < ${min}px`, label(el));
    });
    const sb = document.querySelector('.g-sidebar'); if (sb && visible(sb)) add('FAIL', 'Sidebar deve sumir no mobile', '', '.g-sidebar');
    // v1.3: a barra inferior só é exigida nas telas do app (com .g-app visível); login e site não têm
    const app = document.querySelector('.g-app');
    if (app && visible(app)) { const bn = document.querySelector('.g-bottomnav'); bn && visible(bn) ? add('PASS', 'Bottom nav visível', bn.querySelectorAll('a,button').length + ' itens') : add('FAIL', 'Bottom nav visível', 'ausente'); }
    if (document.documentElement.scrollWidth > window.innerWidth + 1) add('FAIL', 'Rolagem horizontal', `${document.documentElement.scrollWidth}px > ${window.innerWidth}px`);
  }

  // 11. Acessibilidade básica
  all.filter(el => el.tagName === 'BUTTON' && !el.textContent.trim() && !el.getAttribute('aria-label')).forEach(el => add('FAIL', 'Botão só-ícone sem aria-label', '', label(el)));
  all.filter(el => el.matches('input,select,textarea') && el.type !== 'hidden').forEach(el => { if (!(el.labels && el.labels.length) && !el.getAttribute('aria-label')) add('FAIL', 'Campo sem label', '', label(el)); });

  const pass = items.filter(i => i.status === 'PASS').length, fail = items.filter(i => i.status === 'FAIL').length, warn = items.filter(i => i.status === 'WARN').length;
  console.log(`%c2Gather visual audit v1.2 — ${fail ? 'REPROVADO' : 'APROVADO'}  ·  PASS ${pass} · FAIL ${fail} · WARN ${warn}  ·  viewport ${window.innerWidth}px`, `font-weight:bold;color:${fail ? '#C62F3A' : '#1F8A5B'}`);
  console.table(items.filter(i => i.status !== 'PASS'));
  window.__g_audit = { version: '1.2', pass, fail, warn, viewport: window.innerWidth, items };
  return window.__g_audit;
})();
