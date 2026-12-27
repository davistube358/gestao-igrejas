/* Liga a casca do app aos módulos reais (só para as capturas do tutorial). */
(function () {
  'use strict';
  var D = MOCK.D, aba = 'ministerios';
  var cfg = function () { return { aba: aba, token: 'supabase-v39', usuario: { igrejaId: MOCK.CH, pessoaId: D[D.quem], nome: MOCK.P(D[D.quem]).nome } }; };
  function modal(h) { $('modal-sheet').innerHTML = '<div class="grab"></div>' + h; $('modal').classList.add('on'); $('modal-sheet').scrollTop = 0; }
  function fechar() { $('modal').classList.remove('on'); }
  var ic = function (d) { return '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="' + d + '"/></svg>'; };
  var IC = { ini: 'M3 11l9-8 9 8M5 10v10h14V10', age: 'M5 5h14v15H5zM5 9h14M9 3v4M15 3v4', min: 'M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20c0-4 3-6 6-6s6 2 6 6M16 5a3 3 0 0 1 0 6M21 20c0-3-2-5-4-5.5', mais: 'M5 12h.01M12 12h.01M19 12h.01' };
  function pintarCasca() {
    $('h-tit').textContent = aba === 'ministerios' ? 'Ministérios' : 'Início';
    $('h-ico').innerHTML = ic(aba === 'ministerios' ? IC.min : IC.ini);
    $('h-sub').textContent = 'Igreja Demonstração';
    var h = [['', 'Início', IC.ini], ['agenda', 'Agenda', IC.age], ['ministerios', 'Ministérios', IC.min], ['mais', 'Mais', IC.mais]].map(function (x) {
      var on = (x[0] || 'inicio') === (aba === 'inicio' ? 'inicio' : aba);
      return '<button data-a="nav" data-v="' + x[0] + '" class="' + (on ? 'active on' : '') + '"' + (on ? ' aria-current="page"' : '') + '>' + ic(x[2]) + '<span>' + x[1] + '</span></button>';
    }).join('');
    $('g-bnav').innerHTML = h; $('nav').innerHTML = h;
  }
  function render() {
    pintarCasca();
    if (aba === 'ministerios') { $('main').innerHTML = G2_MIN.html(); G2_MIN.montar(); G2_ESCALA.aposRender(false); }
    else { $('main').innerHTML = ''; G2_ESCALA.aposRender(true); }
  }
  window.__gc = { toast: function (m, e) { toast(m, e); }, db: function () { return { pessoas: [], locais: [] }; }, cfg: cfg, render: render, sincronizar: function () {}, abrirModal: modal, fechar: fechar,
    irAba: function (a) { aba = a === 'ministerios' ? 'ministerios' : 'inicio'; render(); }, pode: function () { return D.quem === 'dani'; }, pessoas: function () { return []; },
    gPerguntar: gPerguntar, igreja: function () { return 'Igreja Demonstração'; } };
  document.addEventListener('click', function (e) { if (e.target.closest('[data-a="fechar"]')) fechar(); });
  /* Viver: entrada e saída do Kids saem sozinhas pelo WhatsApp */
  window.G2_AUTO = { sozinho: function (c) { return c === 'kids_lembrete' || c === 'kids_retirada'; }, marca: function () { return ''; }, modo: function () { return 'manual'; }, recarregar: function () {} };
  window.TUT = {
    render: render,
    /* troca de pessoa: dani (líder), camila, juliana, gustavo (voluntários) */
    quem: function (k, onde) { D.quem = k; fechar(); aba = onde || 'ministerios'; G2_MINI.limpar(); if (window.G2_KIDS) G2_KIDS.resetar(); if (G2_MIN.recarregar) G2_MIN.recarregar(); G2_ESCALA.recarregar(); render(); }
  };
  render();
})();
