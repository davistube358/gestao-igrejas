/* TEMA-1 · botão de modo claro/escuro. Preferência por aparelho (localStorage). Só aparência:
   o tema vale dentro do app; a tela de entrada continua como é. */
(function () {
  var CHAVE = 'g2-tema', app = document.getElementById('s-app'), raiz = document.documentElement;
  var acoes = app && app.querySelector('.g-apphead .g-topbar__actions');
  if (!app || !acoes) return;
  var LUA = '<path d="M21 13A9 9 0 1 1 11 3a7 7 0 0 0 10 10z"/>';
  var SOL = '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M19.1 4.9l-1.4 1.4M6.3 17.7l-1.4 1.4"/>';
  var meta = document.querySelector('meta[name="theme-color"]'), metaClaro = meta ? meta.content : '';
  var escuro = false;
  try { escuro = localStorage.getItem(CHAVE) === 'escuro'; } catch (e) { /* sem armazenamento: fica no claro */ }

  var b = document.createElement('button');
  b.type = 'button'; b.id = 'b-tema'; b.className = 'g-btn g-btn--ghost g-btn--icon';
  acoes.insertBefore(b, acoes.firstChild);

  function aplicar() {
    var vale = escuro && !app.classList.contains('hide');
    if (vale) raiz.setAttribute('data-theme', 'dark'); else raiz.removeAttribute('data-theme');
    var rotulo = escuro ? 'Usar modo claro' : 'Usar modo escuro';
    b.setAttribute('aria-label', rotulo); b.title = rotulo;
    b.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true">' + (escuro ? SOL : LUA) + '</svg>';
    if (meta) meta.content = vale ? getComputedStyle(raiz).getPropertyValue('--g-canvas').trim() : metaClaro;
  }
  b.addEventListener('click', function () {
    escuro = !escuro;
    try { localStorage.setItem(CHAVE, escuro ? 'escuro' : 'claro'); } catch (e) { /* vale só nesta visita */ }
    aplicar();
  });
  if (typeof MutationObserver !== 'undefined') new MutationObserver(aplicar).observe(app, { attributes: true, attributeFilter: ['class'] });
  aplicar();
  console.log('[2Gather] tema TEMA-1');
})();
