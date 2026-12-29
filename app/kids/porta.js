/* 2Gather Kids · KIDS-APP-1: roda no <head> de app/kids/, antes de pintar. Mesma sessão do 2Gather (mesma origem):
   com sessão, a abertura cobre a tela desde o primeiro quadro (o login nunca aparece). Sem sessão, marca que a entrada
   começou pelo Kids, para a volta do Google cair aqui mesmo que o Supabase devolva para /app/ (ver publico_porta.js). */
(function () {
  try {   // a cada abertura começa pela outra cor (coral, lavanda, coral…)
    if (localStorage.getItem('g2_kids_cor') === 'coral') { document.documentElement.setAttribute('data-kids-cor', 'lavanda'); localStorage.setItem('g2_kids_cor', 'lavanda'); }
    else localStorage.setItem('g2_kids_cor', 'coral');
  } catch (e) { /* sem armazenamento: fica no coral */ }
  // Sem sessão: abertura antes do login, por 2 s; um toque pula. Na volta do Google (ou link de e-mail) não aparece.
  function entrada() {
    if (/[?#&](code|access_token|error_description|token_hash|type)=/.test(location.search + location.hash)) return;
    var H = document.documentElement, fim = function () { H.removeAttribute('data-kids-entrada'); };
    H.setAttribute('data-kids-entrada', '1');
    document.addEventListener('click', function (e) { if (e.target && e.target.id === 'kids-abertura') fim(); });
    document.addEventListener('DOMContentLoaded', function () { setTimeout(fim, 2000); });
  }
  try {
    var c = JSON.parse(localStorage.getItem('gcbv5_cfg') || 'null');
    if (c && c.token && c.usuario) document.documentElement.setAttribute('data-kids-sessao', '1');
    else { entrada(); sessionStorage.setItem('g2KidsVolta', String(Date.now())); }
  } catch (e) { /* sem armazenamento: segue para o app */ }
})();
