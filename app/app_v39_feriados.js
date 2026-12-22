/* 2Gather v39 · Feriados nas agendas · FERIADOS-1
   Só front, sem banco: os feriados são calculados para qualquer ano (os móveis saem da Páscoa).
   Nacionais valem para todos; estadual e municipais dependem da cidade da igreja (Configurações › endereço).
   Cidade nova: acrescentar em MUNICIPIOS, sempre com a fonte oficial.
   API: G2_FERIADOS.dia('AAAA-MM-DD', cidade?) → [{ nome, tipo }] · .texto(iso) · .selo(iso) · .classe(iso) */
(function () {
  'use strict';
  if (window.G2_FERIADOS) return;
  var F = window.G2_FERIADOS = { versao: 'FERIADOS-1' };
  console.info('[2Gather] feriados ' + F.versao);

  var NACIONAIS = [['01-01', 'Confraternização Universal'], ['04-21', 'Tiradentes'], ['05-01', 'Dia do Trabalho'], ['09-07', 'Independência do Brasil'],
    ['10-12', 'Nossa Senhora Aparecida'], ['11-02', 'Finados'], ['11-15', 'Proclamação da República'], ['11-20', 'Consciência Negra'], ['12-25', 'Natal']];
  var ESTADUAIS = { SP: [['07-09', 'Revolução Constitucionalista']] };
  /* moveis: dias em relação ao domingo de Páscoa.
     Matão/SP: edital do TJ-SP (Conselho Superior da Magistratura, DJE 25/11/2025). */
  var MUNICIPIOS = {
    'matao/SP': { fixos: [['08-06', 'Senhor Bom Jesus, padroeiro de Matão'], ['08-27', 'Aniversário de Matão']], moveis: [[60, 'Corpus Christi']] }
  };
  var ROTULO = { nacional: 'Feriado nacional', estadual: 'Feriado estadual', municipal: 'Feriado municipal', facultativo: 'Ponto facultativo' };

  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function sem(s) { return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim(); }
  function pascoa(a) {   // algoritmo de Meeus/Butcher
    var g = a % 19, b = Math.floor(a / 100), c = a % 100, d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25), h = (19 * g + b - d - Math.floor((b - f + 1) / 3) + 15) % 30,
      l = (32 + 2 * e + 2 * Math.floor(c / 4) - h - (c % 4)) % 7, m = Math.floor((g + 11 * h + 22 * l) / 451), x = h + l - 7 * m + 114;
    return new Date(a, Math.floor(x / 31) - 1, (x % 31) + 1);
  }
  /* "Matão/SP", "Matão - SP" ou só "Matão" → { chave: 'matao/SP', uf: 'SP' } */
  function local(cidade) {
    if (cidade == null) { try { cidade = typeof window.cidadeIgreja === 'function' ? window.cidadeIgreja() : ''; } catch (e) { cidade = ''; } }
    var m = /^(.*?)\s*[\/,-]\s*([A-Za-z]{2})$/.exec(String(cidade || '').trim()), nome = sem(m ? m[1] : cidade), uf = m ? m[2].toUpperCase() : '';
    if (!uf) Object.keys(MUNICIPIOS).some(function (k) { if (k.split('/')[0] !== nome) return false; uf = k.split('/')[1]; return true; });
    return { chave: nome + '/' + uf, uf: uf };
  }
  var CACHE = {};
  function doAno(ano, l) {
    var k = ano + '|' + l.chave;
    if (CACHE[k]) return CACHE[k];
    var mapa = {}, p = pascoa(ano), mun = MUNICIPIOS[l.chave];
    function por(md, nome, tipo) { var iso = ano + '-' + md; (mapa[iso] = mapa[iso] || []).push({ nome: nome, tipo: tipo }); }
    function movel(n, nome, tipo) { var d = new Date(p); d.setDate(d.getDate() + n); por(pad(d.getMonth() + 1) + '-' + pad(d.getDate()), nome, tipo); }
    NACIONAIS.forEach(function (x) { if (x[0] !== '11-20' || ano >= 2024) por(x[0], x[1], 'nacional'); });
    movel(-2, 'Sexta-feira Santa', 'nacional');
    movel(-47, 'Carnaval', 'facultativo');
    (ESTADUAIS[l.uf] || []).forEach(function (x) { por(x[0], x[1], 'estadual'); });
    if (mun) { mun.fixos.forEach(function (x) { por(x[0], x[1], 'municipal'); }); mun.moveis.forEach(function (x) { movel(x[0], x[1], 'municipal'); }); }
    else movel(60, 'Corpus Christi', 'facultativo');
    return (CACHE[k] = mapa);
  }
  F.dia = function (iso, cidade) {
    iso = String(iso || '').slice(0, 10);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(iso)) return [];
    return doAno(+iso.slice(0, 4), local(cidade))[iso] || [];
  };
  F.rotulo = function (tipo) { return ROTULO[tipo] || 'Feriado'; };
  F.texto = function (iso, cidade) { return F.dia(iso, cidade).map(function (f) { return f.nome; }).join(' · '); };
  F.dica = function (iso, cidade) { return F.dia(iso, cidade).map(function (f) { return ROTULO[f.tipo] + ': ' + f.nome; }).join(' · '); };
  F.classe = function (iso, cidade) { return F.dia(iso, cidade).length ? ' fer' : ''; };
  /* etiqueta completa: "Feriado municipal: Aniversário de Matão" */
  F.selo = function (iso, cidade) {
    var t = F.dica(iso, cidade);
    if (!t) return '';
    estilo();
    return '<span class="fer-selo">' + esc(t) + '</span>';
  };

  function estilo() {
    if (document.getElementById('css-feriados')) return;
    var s = document.createElement('style'); s.id = 'css-feriados';
    s.textContent = [
      '.fer-selo{display:inline-block;background:var(--g-warning-soft);color:var(--g-warning-ink,var(--g-graphite));border:1px solid var(--g-warning);border-radius:6px;padding:1px 7px;font-size:11px;font-weight:700;line-height:1.5;white-space:normal;text-transform:none;letter-spacing:0;vertical-align:middle}',
      '.dch.fer:not(.on){background:var(--g-warning-soft);border-color:var(--g-warning)}.dch.fer{position:relative}.dch.fer:after{content:"Feriado";display:block;font-size:9px;font-weight:800;color:var(--g-warning-ink,var(--g-graphite))}.dch.fer.on:after{color:var(--g-warning-soft)}'
    ].join('\n');
    document.head.appendChild(s);
  }
  estilo();
})();
