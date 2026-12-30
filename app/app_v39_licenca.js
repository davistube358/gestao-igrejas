/* LIC-MENU-1: as telas seguem os módulos comprados (app.v39_minha_licenca). Só esconde quadros e itens de menu; quem trava é o banco.
   - Sem resposta (ou banco sem a função), mostra tudo, como antes.
   - Igreja que comprou só o Kids: entrando pelo 2Gather, vai para o app Kids (/app/kids/). Autorizado pelo Diogo (inclui a tela inicial). */
(function () {
  'use strict';
  if (window.G2_LIC) return;
  /* quadro/aba -> módulo vendido. Quem não está aqui é da base (Visitantes, Pessoas, Cultos, Relatórios, Gabinete...). */
  var MODULO = { gcs: 'gcs', chamada: 'gcs', gcind: 'gcs', lv: 'gcs', lar: 'gcs', lvcasas: 'gcs', financeiro: 'financial',
    instituto: 'institute', instcursos: 'institute', instmercado: 'institute', instfarmacia: 'institute', instpac: 'institute', instagenda: 'institute',
    cursos: 'training', ministerios: 'ministries', planejamento: 'planning', atendimento: 'whatsapp', mensagens: 'whatsapp' };
  var FORA_DO_SO_KIDS = ['gcs', 'financial', 'institute', 'training', 'planning'];
  var H = document.documentElement, igreja = null, mods = null, pedido = null;

  function G() { return window.__gc || {}; }
  function cfg() { try { return (G().cfg && G().cfg()) || {}; } catch (e) { return {}; } }
  function tem(m) { return !mods || mods.indexOf(m) >= 0; }
  function quadro(id) { var m = MODULO[id]; return !m || tem(m); }
  function soKids() { return !!mods && tem('kids') && !FORA_DO_SO_KIDS.some(tem); }

  function irAoKids() {
    if (!soKids() || H.getAttribute('data-produto') === 'kids') return;
    try { if (sessionStorage.getItem('g2SemKids')) return; } catch (e) { return; }   // o app Kids não achou o ministério desta pessoa: fica no 2Gather
    location.replace(new URL('kids/', document.baseURI).href + location.search + location.hash);
  }
  function aplicar(lista) {
    var antes = JSON.stringify(mods);
    mods = Array.isArray(lista) && lista.length ? lista : null;
    if (JSON.stringify(mods) !== antes && G().render) G().render();
    irAoKids();
  }
  function ler(ig) {
    var V = window.G2_V39 || {};
    var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pronto.then(function () {
      if (!V.client) throw new Error('Cliente Supabase indisponível.');
      return V.client.schema('app').rpc('v39_minha_licenca', { p_church_id: ig });
    }).then(function (r) { if (r.error) throw r.error; return (r.data && r.data.modulos) || null; });
  }
  function passo() {
    var c = cfg(), ig = c.token === 'supabase-v39' && c.usuario && c.usuario.igrejaId;
    if (!ig) return;
    if (ig !== igreja) {   // entrou ou trocou de igreja: começa pelo que já se sabe deste aparelho
      igreja = ig; pedido = null;
      var salvo = null; try { salvo = JSON.parse(localStorage.getItem('g2Lic:' + ig)); } catch (e) { /* sem cópia */ }
      aplicar(salvo);
    }
    if (pedido) return;
    pedido = ler(ig).then(function (lista) {
      if (ig !== igreja) return;
      try { localStorage.setItem('g2Lic:' + ig, JSON.stringify(lista)); } catch (e) { /* segue sem cópia */ }
      aplicar(lista);
    }, function (e) { console.warn('[2Gather][licença] leitura falhou; menus sem filtro', e); });
  }

  window.G2_LIC = { versao: 'LIC-MENU-1', tem: tem, quadro: quadro, soKids: soKids };
  setInterval(passo, 500);
  console.log('[2Gather] licença LIC-MENU-1');
})();
