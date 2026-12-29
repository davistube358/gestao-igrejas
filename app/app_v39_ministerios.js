/* 2Gather v39 · Ministérios · MIN-17
   MIN-17 (CAL-1A): a Agenda do ministério ganha "Lista | Calendário". No calendário (app_v39_calendario.js), os eventos do
          ministério aparecem em cor e os cultos da igreja em cinza, só consulta. O clique no evento do ministério faz o mesmo
          que o card da lista (Ajustar/Editar ou Salas e escala, com as mesmas regras); o culto abre um resumo e
          "Abrir em Cultos e eventos". A lista continua igual e é o padrão.
   MIN-16 (PERFIS_FIM_C): "Líder de ministério" saiu e não sobra perfil de ministério para dar. O botão "Perfis" da Equipe só
          aparece para quem ainda tem perfil neste ministério (para tirar, com motivo); a linha "Perfis: …" continua.
          O campo "Perfil neste ministério" do Incluir/Alterar já some sozinho quando não há perfil para dar.
   MIN-15 (PERFIS_FIM_B): sai o quadro Perfis padrão do ministério.
   MIN-14 (MIN_PERM_2): o líder (quem tem "Editar detalhes do ministério" neste ministério, campo podeDetalhes da lista) edita
          descrição, propósito, observações, "acompanha os cultos" e idade máxima (Kids) pelo "Editar ministério"
          (v39_min_details_save). Nome, código, tipo, líder, auxiliar e situação continuam com pastor e master (v39_min_save).
          O cadastro do pastor/master ganha Propósito e Observações (antes o salvar apagava esses dois campos sem mostrar).
          Descrição e propósito aparecem no topo do ministério. Sem o MIN_PERM_2 no servidor, o líder segue só com logo e faixa.
   MIN-12 (PERFIS_2B): na janela "Incluir na equipe" / "Alterar", campo "Perfil neste ministério" (opcional): o líder escolhe tipo,
          perfil e funções de uma vez. Ao salvar, grava a equipe (v39_min_member_set) e depois dá o perfil (v39_user_profile_set,
          motivo automático). Sem conta no app, a pessoa entra na equipe e o perfil não é dado (avisa). "Funções" passa a se chamar
          "Funções na escala" (servem para a escala e as salas; não mudam acesso). Tirar perfil continua no botão "Perfis".
   MIN-11 (PERFIS_2): na aba Equipe, o líder do ministério (e o master/pastor) vê os perfis de cada pessoa NESTE ministério
          ("Perfis: Professor, Músico") e, pelo botão "Perfis", dá ou tira perfil com motivo (v39_ministry_team_profiles para ler,
          v39_user_profile_set para gravar, sempre com este ministério). O líder não dá "Líder de ministério" nem perfis da igreja toda
          (Secretaria, Tesouraria...): o banco confere. Tirar o último perfil deste ministério encerra a participação na equipe.
          Só aparece para quem tem conta no app e não aparece para a própria pessoa. Sem o PERFIS_2 no banco, nada muda.
   MIN-10: G2_MIN._u.fotoUrl (fotos já carregadas na Agenda, usadas nas salas do evento).
   MIN-9: botão "Retirar" na Equipe (encerra a participação com motivo; no Kids, sai das escalas futuras — KIDS_12).
   MIN-8: Agenda em cards (dia, mês e dia da semana, "amanhã/daqui a N dias", abas Próximas/Anteriores); no Kids, a escala de
          cada evento no card (fotos com a cor da resposta, confirmados/escalados, alerta < 24 h, salas sem professor, trocas) — KIDS_11.
   MIN-7: no Kids, o Ajustar/Editar evento da Agenda mostra as salas e a escala dos professores (KIDS-9); evento novo do Kids reabre para montar a escala.
   MIN-6: aba "Salas" no Kids (KIDS-5), G2_MIN.abrir e G2_MIN._u.membros.
   MIN-5: aba "Entrada e saída" no Kids (KIDS-3) e G2_MIN._u.eventos.
   MIN-4: aba "Crianças" no ministério Kids (módulo app_v39_kids.js, KIDS-2) e utilitários G2_MIN._u.
   MIN-3: logo e faixa dentro do cadastro do ministério (sem botão à parte); líder/auxiliar abre o cadastro só para as imagens.
   Carregar DEPOIS do app.js. Requer no Supabase: sql/KIDS_1_ministerios_aplicar.sql (MIN-1) e sql/MIN_2_imagens_aplicar.sql (logo/faixa).
   MIN-2: logo (quadrado) e faixa (larga) do ministério, como no GC. Bucket 2gather-media, pasta <igreja>/ministerios/<id>/.
          Quem troca: master/pastor e líder/auxiliar do ministério (o banco confere). Sem o MIN_2 no servidor o botão não aparece.
   - Lista de ministérios (master/pastor veem todos; líder e voluntário veem os seus).
   - Cadastro do ministério (master/pastor): nome, tipo (Geral | Kids), líder, auxiliar, acompanha os cultos, idade máxima (Kids),
     situação (ativo / inativo / encerrado com motivo).
   - Agenda: eventos do ministério. Ministério que acompanha os cultos (Kids) ganha sozinho um evento para cada culto;
     o líder ajusta local/observação, abre ou cancela (com motivo) e cria eventos próprios.
   - Equipe: pessoas da base única ligadas ao ministério, com tipo e funções; pausar/encerrar com motivo (nada é apagado).
   - Funções do ministério (Professor, Auxiliar, Recepção…).
   Quem autoriza é o banco (RPCs app.v39_min_*); o front só esconde botões.
   Diagnóstico no Console: G2_MIN.versao, G2_MIN._s */
(function () {
  'use strict';
  var VERSAO = 'MIN-39';   // MIN-39: estilos do novo Hoje. Antes: MIN-38: aba Escala em resumo (ESCALA-RESUMO-1). Antes: MIN-33: escala do líder por função, com troca direta na linha. Antes: MIN-32   // EVT-1: Detalhes, Salas e Local completos; cadastro de locais do ministério. Antes: MIN-31   // ESCALA-GERAL-1: cartão da escala (horário, sua função, três contadores) e Panorama por pessoa. Antes: MIN-30   // MUS-EV-1: abas Músicas e Roteiro. Antes: MIN-29   // ESCALA-EV-1: confirmar presença no evento e escala por Membros/Funções. Antes: MIN-28   // MIN-TELAS-1: linha abre a pessoa (tela única), busca e filtros; voluntário vê "Minha escala". Antes: MIN-27   // MIN-PADRAO-1: abas Hoje, Equipe, Escala e Mais e a escala completa do Kids em todos os ministérios.   // KIDS-24: no Kids, a aba "Mais" substitui o menu ⋯. Antes: MIN-25 //   // KIDS-20: no Kids, abas Hoje/Crianças/Escala e menu ⋯   // MIN-24: botão Excluir evento (cancela com motivo). Antes: MIN-23 //   // MIN-23 (MIN-APP-2): desktop igual ao mockup (abas sublinhadas, pílulas compactas, Evento em coral, sem Ativo repetido). Antes: MIN-22 (MIN-APP-1).
  var VERSAO_ANT3 = 'MIN-21';   // MIN-21 (MIN_ESC_1): aba Indisponibilidade (calendário) e escala por evento em todos os ministérios (app_v39_min_escala.js). Antes: MIN-20
  var VERSAO_ANT1 = 'MIN-20';   // MIN-20 (CULTO-FIN-1): botão Abrir em Cultos também para quem só vê ou lança os valores do culto. Antes: MIN-19   // MIN-19 (CAL-1C): arrastar evento próprio do ministério no calendário (salva pelo v39_min_event_save, como o Editar). Antes: MIN-18   // MIN-18 (CAL-1B): Local do cadastro de Locais, Quem vê e aprovação no evento do ministério. Antes: MIN-17   // MIN-17 (CAL-1A): Agenda do ministério em calendário (Lista | Calendário)
  var VERSAO_ANT0 = 'MIN-16';   // MIN-16 (PERFIS_FIM_C): botão Perfis da Equipe só para quem ainda tem perfil no ministério
  var VERSAO_ANT = 'MIN-15';   // MIN-15 (PERFIS_FIM_B): sai o quadro Perfis padrão do ministério (a equipe dá o acesso; adicional vai na ficha)
  var VERSAO_ANT2 = 'MIN-14';   // MIN-14 (MIN_PERM_2): líder edita os detalhes do ministério
  if (window.G2_MIN) return;
  var M = window.G2_MIN = { versao: VERSAO };
  console.info('[2Gather] ministerios ' + VERSAO);

  /* ───────── utilidades ───────── */
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || {}; }
  function cfg() { var g = G(); try { return (g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function uuid(x) { return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x || '')); }
  function igrejaId() {
    var V = window.G2_V39 || {};
    if (V.churchContext && typeof V.churchContext.ensure === 'function') { try { var c = V.churchContext.ensure(); if (uuid(c)) return c; } catch (e) { /* segue */ } }
    var u = cfg().usuario || {}; return uuid(u.igrejaId) ? u.igrejaId : null;
  }
  function rpc(nome, args) {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () {
      if (!V.client) throw new Error('Sem conexão com o servidor.');
      var b = V.client.schema('app'); args = args || {}; if (!('p_church_id' in args)) args.p_church_id = igrejaId();
      return (b.__rpcOriginal || b.rpc).call(b, nome, args);
    }).then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function cliente() {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client; });
  }

  /* ───────── MIN-2: logo e faixa ───────── */
  var BUCKET = '2gather-media', IMG = {}, IMG_PEDIDO = {};
  function temImagens(m) { return !!m && ('logo' in m); }   // servidor com MIN_2
  function urlImg(path) {
    if (!path) return '';
    var c = IMG[path]; if (c && c.ate > Date.now()) return c.url;
    if (!IMG_PEDIDO[path]) {
      IMG_PEDIDO[path] = true;
      cliente().then(function (cl) { return cl.storage.from(BUCKET).createSignedUrl(path, 3600); }).then(function (r) {
        IMG_PEDIDO[path] = false;
        if (r && r.data && r.data.signedUrl) { IMG[path] = { url: r.data.signedUrl, ate: Date.now() + 50 * 60000 }; pintar(); }
      }).catch(function () { IMG_PEDIDO[path] = false; });
    }
    return c ? c.url : '';
  }
  function iniciais(nome) { return String(nome || '?').trim().split(/\s+/).slice(0, 2).map(function (p) { return p.charAt(0).toUpperCase(); }).join(''); }
  var MIC = { rep: 'M9 18V5l11-2v13M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0zm11-2a3 3 0 1 1-6 0 3 3 0 0 1 6 0z', locais: 'M12 21s7-6 7-11a7 7 0 0 0-14 0c0 5 7 11 7 11zM12 12a2 2 0 1 0 0-4 2 2 0 0 0 0 4z',
    indisp: 'M5 5h14v15H5zM9 11l6 6M15 11l-6 6M9 3v4M15 3v4', mens: 'M4 5h16v11H9l-5 4z', funcoes: 'M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0M14 4v4M8 10v4M16 16v4', equipe: 'M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20a6 6 0 0 1 12 0M16 5a3 3 0 0 1 0 6M17 14a5 5 0 0 1 4 6',
    cal: 'M5 5h14v15H5zM5 9h14M9 3v4M15 3v4', editar: 'M4 20h4L19 9l-4-4L4 16zM13 7l4 4',
    vaq: 'M12 20s-8-5-8-11a4 4 0 0 1 8-2 4 4 0 0 1 8 2c0 6-8 11-8 11z', perfil: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c1-4 4-6 8-6M15 18l2 2 4-4' };
  function icone(n) { return '<span class="mn-ic" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="' + (MIC[n] || MIC.funcoes) + '"/></svg></span>'; }
  /* MIN-36: ícone da função/instrumento pelo nome cadastrado (traço, na cor do texto); nome sem desenho próprio usa o de pessoa */
  var FIC = [
    [/violino|viola de arco|cello/, 'M15 9l6-6M9 9c-1-1-4 0-4 2 0 1 1 1.5 0 2.500s-3 2-1 5 4 3 5.500 1.500S10 17 11 17s3 0 3-2-1-3-1-4 1-3-1-4z'],
    [/violao/, 'M14 10l6-6M18 3l3 3M10 9c-2 0-2 2-3.500 2.500S3 13 3 16s2 5 5 5 3.500-1.500 4-3 2.500-1.500 2.500-3.500c0-3-2-5.500-4.500-5.500zM10.500 14.500a1.500 1.500 0 1 1-3 0 1.500 1.500 0 0 1 3 0z'],
    [/guitarra|baixo/, 'M13 11l7-7M18 3l3 3M13 9l-3 2-4-1-1 3 2 2-4 1 1 4 4 1 1-4 2 2 3-1-1-4 2-3z'],
    [/bateria/, 'M4 10c0-1.700 3.600-3 8-3s8 1.300 8 3-3.600 3-8 3-8-1.300-8-3zM4 10v7c0 1.700 3.600 3 8 3s8-1.300 8-3v-7M8 13v6.500M16 13v6.500M3 3l7 5M21 3l-7 5'],
    [/percuss|cajon|pandeiro|conga/, 'M6 4h12v16H6zM12 10a2.500 2.500 0 1 0 0 5 2.500 2.500 0 0 0 0-5z'],
    [/teclado|piano|orgao|sintet/, 'M3 6h18v12H3zM9 13v5M15 13v5M7.500 6h3v7h-3zM13.500 6h3v7h-3z'],
    [/sax|trompete|trombone|flauta|sopro|clarinet|gaita/, 'M3 10h11l7-4v12l-7-4H3zM6 10V7M10 10V7'],
    [/vocal|voz|cant|ministr|soprano|contralto|tenor|back/, 'M12 3a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3zM5 11a7 7 0 0 0 14 0M12 18v3M9 21h6'],
    [/som|audio|mesa/, 'M6 4v16M12 4v16M18 4v16M4 9h4M10 15h4M16 8h4'],
    [/proje|slide|telao|multimidia|transmiss|live/, 'M3 5h18v11H3zM9 20h6M12 16v4'],
    [/camera|foto|video|film/, 'M3 8h4l2-3h6l2 3h4v11H3zM12 10a3.500 3.500 0 1 0 0 7 3.500 3.500 0 0 0 0-7z'],
    [/luz|ilumina/, 'M9 18h6M10 21h4M12 3a6 6 0 0 0-3 11v2h6v-2a6 6 0 0 0-3-11z']
  ];
  var FIC_PADRAO = 'M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0';
  function funIcone(nome, caixa) {
    var t = String(nome || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, ''), d = FIC_PADRAO;
    for (var i = 0; i < FIC.length; i++) if (FIC[i][0].test(t)) { d = FIC[i][1]; break; }
    return '<span class="' + (caixa ? 'mn-ic' : 'mn-fi') + '" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="' + d + '"/></svg></span>';
  }
  window.G2_FUNICO = funIcone;
  /* linha com ícone, título e detalhe (mockup A dos ministérios) */
  function linhaIcone(n, titulo, sub, attr) {
    return '<button type="button" class="mn-lin" ' + attr + '>' + icone(n) + '<span class="mn-lin__t"><b>' + titulo + '</b>' + (sub ? '<small>' + sub + '</small>' : '') + '</span><span class="mn-chev" aria-hidden="true">›</span></button>';
  }
  window.G2_MLIN = linhaIcone;
  window.G2_LOUVOR = function (m) { return ehLouvor(m); };
  function logoHtml(m, lado) {
    var u = urlImg(m.logo), r = Math.round(lado * 0.28);
    if (u) return '<div style="width:' + lado + 'px;height:' + lado + 'px;flex:0 0 ' + lado + 'px;border-radius:' + r + 'px;background:var(--g-surface) center/cover no-repeat url(\'' + esc(u) + '\');box-shadow:var(--g-shadow)"></div>';
    var cor = m.tipo === 'kids' ? 'var(--g-coral-deep)' : 'var(--pri)';
    return '<div style="width:' + lado + 'px;height:' + lado + 'px;flex:0 0 ' + lado + 'px;border-radius:' + r + 'px;background:' + cor + ';color:var(--g-on-ink);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:' + Math.round(lado * 0.36) + 'px">' + esc(iniciais(m.nome)) + '</div>';
  }
  function dataUrlBlob(u) {
    var p = String(u).split(','), mime = (p[0].match(/data:([^;]+)/) || [])[1] || 'image/jpeg', b = atob(p[1] || ''), a = new Uint8Array(b.length);
    for (var i = 0; i < b.length; i++) a[i] = b.charCodeAt(i);
    return new Blob([a], { type: mime });
  }
  /* recorta no centro (proporção w:h) e reduz; logo 512x512, faixa 1200x400 */
  function processarImg(file, tipo, pronto) {
    if (!file) return;
    if (!/^image\/(jpeg|png|webp)$/i.test(file.type || '')) return toast('Use uma imagem JPG, PNG ou WEBP.', true);
    var fr = new FileReader();
    fr.onload = function () {
      var img = new Image();
      img.onload = function () {
        var W = tipo === 'logo' ? 512 : 1200, H = tipo === 'logo' ? 512 : 400, alvo = W / H;
        var sw = img.width, sh = img.height;
        if (sw / sh > alvo) sw = Math.round(sh * alvo); else sh = Math.round(sw / alvo);
        var sx = Math.round((img.width - sw) / 2), sy = Math.round((img.height - sh) / 2), url = '';
        for (var t = 0; t < 5; t++) {
          var cv = document.createElement('canvas'); cv.width = W; cv.height = H;
          var cx = cv.getContext('2d');
          if (tipo === 'logo') { cx.fillStyle = gTok('--g-surface') || 'white'; cx.fillRect(0, 0, W, H); }
          cx.drawImage(img, sx, sy, sw, sh, 0, 0, W, H);
          url = cv.toDataURL('image/jpeg', 0.85);
          if (url.length < 900000) break;
          W = Math.round(W * 0.8); H = Math.round(H * 0.8);
        }
        pronto(url);
      };
      img.onerror = function () { toast('Arquivo de imagem inválido.', true); };
      img.src = fr.result;
    };
    fr.readAsDataURL(file);
  }
  function enviarImg(m, tipo, dado) {
    var pasta = S.igreja + '/ministerios/' + m.id;
    return cliente().then(function (cl) {
      var b = cl.storage.from(BUCKET);
      return b.list(pasta, { limit: 100 }).then(function (r) {
        var velhos = ((r && r.data) || []).filter(function (o) { return o.name.indexOf(tipo + '-') === 0; }).map(function (o) { return pasta + '/' + o.name; });
        if (dado === '__remover__') return velhos.length ? b.remove(velhos).then(function (x) { if (x && x.error) throw x.error; }) : null;
        var caminho = pasta + '/' + tipo + '-' + Date.now() + '.jpg';
        return b.upload(caminho, dataUrlBlob(dado), { contentType: 'image/jpeg', upsert: false }).then(function (u) {
          if (u.error) throw u.error;
          if (velhos.length) b.remove(velhos).catch(function () {});   // como no GC: a imagem anterior sai
        });
      });
    });
  }
  /* MIN-3: logo e faixa ficam dentro do cadastro do ministério (sem botão à parte) */
  function blocoImagens(m) {
    S.imgNova = { logo: null, faixa: null };
    var lg = urlImg(m.logo), fx = urlImg(m.faixa);
    return '<div style="margin-top:14px;padding-top:10px;border-top:1px solid var(--ln)"><label>Logo <span style="font-weight:500;color:var(--g-muted)">(quadrado)</span></label>' +
      '<div style="display:flex;gap:12px;align-items:center"><div class="fotoprev" data-m="escolherImg" data-v="logo" id="mi-logo" style="height:88px;width:88px;flex:0 0 88px;border-radius:22px;background-size:cover;background-position:center;font-size:11px;' +
        (lg ? "background-image:url('" + esc(lg) + "');border:none;color:transparent" : '') + '">Escolher</div>' +
      '<div><div class="ini-sub" style="margin:0 0 6px">Aparece na lista de ministérios. A imagem é recortada no centro.</div>' +
      '<span class="g-badge g-badge--neutral ' + (m.logo ? '' : 'hide') + '" id="mi-logo-rem" data-m="removerImg" data-v="logo" style="cursor:pointer">remover logo</span></div></div>' +
      '<label style="margin-top:12px">Faixa <span style="font-weight:500;color:var(--g-muted)">(larga, 3:1 · topo da tela do ministério)</span></label>' +
      '<div class="fotoprev" data-m="escolherImg" data-v="faixa" id="mi-faixa" style="height:110px;width:100%;border-radius:14px;background-size:cover;background-position:center;font-size:11px;' +
        (fx ? "background-image:url('" + esc(fx) + "');border:none;color:transparent" : '') + '">Escolher</div>' +
      '<div style="text-align:right;margin-top:6px"><span class="g-badge g-badge--neutral ' + (m.faixa ? '' : 'hide') + '" id="mi-faixa-rem" data-m="removerImg" data-v="faixa" style="cursor:pointer">remover faixa</span></div>' +
      '<input type="file" id="mi-arq" accept="image/jpeg,image/png,image/webp" style="display:none"></div>';
  }
  function pintarPrevImg(tipo, url) {
    var p = $('mi-' + tipo); if (!p) return;
    p.style.backgroundImage = url ? "url('" + url + "')" : ''; p.style.border = url ? 'none' : ''; p.style.color = url ? 'transparent' : '';
    var r = $('mi-' + tipo + '-rem'); if (r) r.classList.toggle('hide', !url);
  }
  /* envia as imagens escolhidas no formulário; devolve quantas foram gravadas */
  function enviarImagensPendentes(id) {
    var n = S.imgNova || {}, tipos = ['logo', 'faixa'].filter(function (t) { return n[t]; });
    if (!tipos.length || !id) return Promise.resolve(0);
    var m = { id: id };
    return tipos.reduce(function (p, t) { return p.then(function () { return enviarImg(m, t, n[t]); }); }, Promise.resolve())
      .then(function () { S.imgNova = null; return tipos.length; });
  }
  function erroImg(e) {
    var t = String((e && (e.message || e.statusCode)) || '');
    return /row-level security|403|Unauthorized/i.test(t) ? 'Só o líder do ministério, o pastor ou o master trocam as imagens.' : traduz(e);
  }
  function servidorTemImagens() { var l = S.lista || []; return !l.length || l.some(temImagens); }
  document.addEventListener('change', function (ev) {
    if (!ev.target || ev.target.id !== 'mi-arq') return;
    var tipo = ev.target.getAttribute('data-tipo'), f = ev.target.files && ev.target.files[0];
    ev.target.value = '';
    processarImg(f, tipo, function (url) { if (!S.imgNova) return; S.imgNova[tipo] = url; pintarPrevImg(tipo, url); });
  });
  var MSG = {
    PERMISSION_DENIED: 'Sem permissão neste ministério.', ACCESS_DENIED: 'Sem acesso ativo a esta igreja.', MINISTRY_NOT_FOUND: 'Ministério não encontrado.',
    MIN_NAME_REQUIRED: 'Informe o nome do ministério.', MIN_NAME_DUPLICATE: 'Já existe um ministério com este nome.', MIN_PERSON_INVALID: 'A pessoa precisa estar ativa nesta igreja.',
    MIN_LEADERS_EQUAL: 'Líder e auxiliar devem ser pessoas diferentes.', MIN_CLOSED: 'Ministério encerrado não pode ser alterado nem reaberto.',
    MIN_STATUS_INVALID: 'Situação inválida.', REASON_REQUIRED: 'Informe o motivo.',
    MINISTRY_REQUIRED: 'Escolha o ministério deste perfil.', MINISTRY_NOT_ALLOWED: 'Este perfil vale para a igreja toda: só o master dá, pela ficha do usuário.',
    FUNCTION_UNCHANGED: 'Nada mudou: a pessoa já tem (ou já não tem) este perfil neste ministério.', FUNCTION_NOT_AVAILABLE: 'Este perfil não está disponível.',
    SELF_ACTION_FORBIDDEN: 'Você não pode alterar os seus próprios perfis.', MASTER_ONLY: 'Somente o Master altera os perfis de Master ou Pastor.',
    USER_ACCESS_NOT_FOUND: 'Esta pessoa não tem acesso ao app nesta igreja.', MIN_INACTIVE: 'Este ministério não está ativo.', MIN_FUNCTION_NAME_REQUIRED: 'Informe o nome da função.',
    MIN_FUNCTION_DUPLICATE: 'Já existe uma função com este nome.', MIN_FUNCTION_INVALID: 'Função inválida ou inativa.', MIN_LEADER_ACTIVE: 'Troque o líder/auxiliar no cadastro do ministério antes de pausar ou encerrar.',
    MIN_MEMBER_NOT_FOUND: 'A pessoa não participa deste ministério.', MIN_INACTIVE: 'O ministério não está ativo.', EVENT_TITLE_REQUIRED: 'Informe o nome do evento.',
    EVENT_START_REQUIRED: 'Informe a data.', EVENT_DATES_INVALID: 'O término está antes do início.', EVENT_NOT_FOUND: 'Evento não encontrado.',
    EVENT_CANCELLED_CANNOT_REOPEN: 'Evento cancelado não pode ser reaberto.', EVENT_COMPLETED: 'Evento encerrado: peça ao Pastor Presidente ou ao Master para reabrir.',
    REGISTRO_TRAVADO: 'Evento encerrado há mais de 24h: edição travada. Peça ao Pastor Presidente ou ao Master para reabrir.', MIN_EVENT_LINK_IMMUTABLE: 'O vínculo do evento com o ministério não pode ser alterado.'
  };
  function traduz(e) {
    var t = String((e && (e.message || e.code)) || e || '');
    if (window.G2_LOC && /^(LOCATION_|VISIBILITY_)/.test(t)) return G2_LOC.msg(e);   // CAL-1B: choque de local e Quem vê (texto do banco)
    for (var k in MSG) if (t.indexOf(k) === 0) return MSG[k];
    if (t.indexOf('MIN_NEVER_TOGETHER') === 0) return 'Há duas pessoas marcadas como "nunca junto com" neste evento.';
    if (/PGRST202|find the function/i.test(t)) return 'O servidor ainda não tem o módulo de Ministérios (rodar o KIDS_1).';
    if (/Failed to fetch|NetworkError/i.test(t)) return 'Sem conexão. Tente novamente.';
    return 'Não foi possível concluir. Tente novamente.';
  }
  function semFuncao(e) { return /PGRST202|find the function/i.test(String((e && (e.message || e.code)) || '')); }
  function toast(msg, erro) {
    var gm = G(); if (gm && gm.gMsg) return gm.gMsg(msg, erro);   // MSG-TELAS-1
    var d = document.createElement('div');
    d.textContent = msg; d.setAttribute('role', 'status');
    d.style.cssText = 'position:fixed;left:50%;bottom:84px;transform:translateX(-50%);z-index:9999;max-width:90vw;padding:10px 16px;border-radius:12px;font-size:13.5px;font-weight:600;color:var(--g-on-ink);box-shadow:var(--g-shadow-lg);background:' + (erro ? 'var(--g-danger)' : 'var(--g-success)');
    document.body.appendChild(d); setTimeout(function () { d.remove(); }, erro ? 4200 : 2600);
  }
  function modal(html) { var g = G(); if (g.abrirModal) g.abrirModal(html); }
  function fecharModal() { var g = G(); if (g.fechar) g.fechar(); }
  function dataBr(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }); }
  function horaBr(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function dia(iso) { if (!iso) return ''; var d = new Date(iso); if (isNaN(d)) return ''; return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function moeda(v) { var n = Number(v || 0); try { return n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }); } catch (e) { return 'R$ ' + n.toFixed(2); } }
  function pill(txt, cor) { return '<span class="g-badge ' + gBadgeCls(cor) + '">' + esc(txt) + '</span>'; }   // DS-1: mapa de badges do DESIGN.md §8
  var ST_EV = { draft: ['Rascunho', 'var(--g-muted)'], planned: ['Planejado', 'var(--pri)'], open: ['Aberto', 'var(--g-success)'], completed: ['Encerrado', 'var(--g-muted)'], cancelled: ['Cancelado', 'var(--g-danger)'] };
  var ST_MIN = { planned: ['Planejado', 'var(--pri)'], active: ['Ativo', 'var(--g-success)'], inactive: ['Inativo', 'var(--g-warning-ink)'], closed: ['Encerrado', 'var(--g-danger)'] };
  var TIPO = { leader: 'Líder', assistant: 'Auxiliar', coordinator: 'Coordenador', volunteer: 'Voluntário', support: 'Apoio', other: 'Outro' };
  var PAPEL = { admin: 'Administração', leader: 'Liderança', volunteer: 'Voluntário' };

  /* ───────── estado ───────── */
  var S = { igreja: null, lista: null, carregando: false, erro: '', semServidor: false, podeCriar: false,
            atual: null, aba: 'agenda', evDet: null, evTab: 'd', eventos: {}, membros: {}, carregandoDet: {}, busca: { q: '', res: [], sel: null, t: 0 },
            perfisEq: {} };   // MIN-11: perfis da equipe por ministério (null = banco sem PERFIS_2 ou sem permissão)
  M._s = S;
  function minAtual() { return (S.lista || []).filter(function (m) { return m.id === S.atual; })[0] || null; }
  function ehLider(m) { return m && (m.meuPapel === 'admin' || m.meuPapel === 'leader'); }
  function ehAdmin() { return S.podeCriar; }
  function podeDetalhes(m) { return !!(m && m.podeDetalhes && m.status !== 'closed'); }   // MIN-14 (MIN_PERM_2)

  function resetSeTrocouIgreja() {
    var ig = igrejaId();
    if (ig !== S.igreja) { S.igreja = ig; S.lista = null; S.atual = null; S.eventos = {}; S.membros = {}; S.perfisEq = {}; S.erro = ''; S.semServidor = false; S.podeCriar = false; }
  }
  function carregarLista(forcar) {
    resetSeTrocouIgreja();
    if (!S.igreja || S.carregando || (S.lista && !forcar)) return Promise.resolve();
    S.carregando = true;
    var pPerm = rpc('has_permission', { p_permission_code: 'ministries.manage', p_church_id: S.igreja, p_scope_type: null, p_scope_id: null })
      .then(function (r) { S.podeCriar = r === true; }).catch(function () { S.podeCriar = false; });
    var pLista = rpc('v39_min_list', {}).then(function (r) { S.lista = Array.isArray(r) ? r : []; S.erro = ''; })
      .catch(function (e) { S.lista = []; S.semServidor = semFuncao(e); S.erro = traduz(e); });
    return Promise.all([pPerm, pLista]).then(function () {
      S.carregando = false;
      if (S.atual && !minAtual()) S.atual = null;
      pintar();
    });
  }
  function carregarDetalhe(id, forcar) {
    if (!id || S.carregandoDet[id]) return;
    if (!forcar && S.eventos[id] && S.membros[id]) return;
    S.carregandoDet[id] = true; if (forcar) delete AG.resumo[id];
    Promise.all([
      rpc('v39_min_events', { p_ministry_id: id, p_de: null, p_ate: null }).then(function (r) { S.eventos[id] = r || []; }).catch(function (e) { S.eventos[id] = { erro: traduz(e) }; }),
      rpc('v39_min_members', { p_ministry_id: id, p_incluir_encerrados: false }).then(function (r) { S.membros[id] = r || []; }).catch(function (e) { S.membros[id] = { erro: traduz(e) }; })
    ]).then(function () { S.carregandoDet[id] = false; pintar(); });
    if (forcar) delete S.perfisEq[id];
  }

  /* ───────── telas ───────── */

  /* MIN-APP-1: visual de app (referência docs/mockups/ministerios-app-1.html). Só tokens; sem regra de negócio. */
  var CSS_MIN = '' +
    '.mn-seg{display:flex;gap:4px;padding:4px;background:var(--g-surface);border:0;box-shadow:var(--g-shadow);border-radius:var(--g-r-full);margin:12px 0;overflow-x:auto}.mn-seg::-webkit-scrollbar{height:0}' +
    '.mn-seg button{flex:1 0 auto;min-height:44px;padding:0 12px;border-radius:var(--g-r-full);border:0;background:none;font:600 14px var(--g-font-ui);color:var(--g-muted);white-space:nowrap;cursor:pointer}' +
    '.mn-seg button.on{background:var(--g-ink);color:var(--g-on-ink);box-shadow:var(--g-shadow)}' +
    '.mn-mc{position:relative;display:block;background:var(--g-surface);border:1px solid var(--g-line);border-radius:var(--g-r-lg);box-shadow:var(--g-shadow);overflow:hidden;margin-bottom:12px;cursor:pointer}' +
    '.mn-lista{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,340px),1fr));gap:12px;margin-top:12px;align-items:start}.mn-lista .mn-mc{margin:0}.mn-mc.mn-mc--curto{display:flex;align-items:center;gap:14px;padding:14px}.mn-mc--curto .mn-mc__bd{padding:0;flex:1;min-width:0}.mn-mc__cv{height:84px;background:var(--g-cloud) center/cover no-repeat}.mn-mc__lg{position:absolute;left:14px;top:56px;border:3px solid var(--g-surface);border-radius:var(--g-r-lg);background:var(--g-surface);line-height:0}' +
    '.mn-mc__bd{padding:34px 14px 14px}.mn-mc__nm{display:flex;justify-content:space-between;gap:8px;align-items:flex-start;font:800 18px/24px var(--g-font-display);color:var(--g-ink)}' +
    '.mn-mc__sb{color:var(--g-muted);font-size:13px;margin-top:2px}.mn-mc__tags{display:flex;gap:6px;flex-wrap:wrap;margin-top:10px}' +
    '.mn-dayh{display:flex;align-items:baseline;gap:10px;margin:18px 0 8px}.mn-dayh__d{font:800 30px/1 var(--g-font-display);color:var(--g-ink);min-width:38px}' +
    '.mn-dayh__w{font:600 15px var(--g-font-ui);color:var(--g-ink)}.mn-dayh__r{font-size:13px;color:var(--g-muted)}.mn-dayh__ln{flex:1;border-top:1px solid var(--g-line);align-self:center}' +
    '@media(max-width:1100px){.mn-hub.mn-hub--res .mn-hub__side{display:none}}' +
    '.mn-hj{margin:0 0 12px}.mn-hj__eb{font:700 12px var(--g-font-ui);text-transform:uppercase;letter-spacing:.04em;color:var(--g-muted)}.mn-hj__nm{display:flex;align-items:center;gap:8px;font:800 20px/28px var(--g-font-display);color:var(--g-ink)}.g-card.mn-voce{border:2px solid var(--g-coral)}.mn-voce__bt{display:flex;gap:8px;flex-wrap:wrap;margin-top:10px}.mn-voce__bt:empty{display:none}' +
    '.g-card.mn-songs{padding:4px 14px}.mn-song{display:flex;gap:10px;align-items:center;padding:12px 0}.mn-song+.mn-song{border-top:1px solid var(--g-line)}.mn-song .info{flex:1;min-width:0}.mn-song__n{width:18px;font:800 16px var(--g-font-display);color:var(--g-muted)}.mn-song__lk{display:flex;gap:6px;flex-wrap:wrap;margin-top:8px}.mn-song__tom{min-width:52px;height:52px;padding:0 8px;border-radius:var(--g-r-md);background:var(--g-ink);color:var(--g-on-ink);display:grid;place-items:center;font:800 20px var(--g-font-display)}' +
    '.mn-kvh{display:flex;justify-content:space-between;gap:12px;padding:6px 0}.mn-kvh b{text-align:right}' +
    '.mn-res__topo{display:flex;justify-content:flex-end;gap:8px;margin:0 0 10px}.mn-res__ib{width:44px;height:44px;border-radius:var(--g-r-md);border:1px solid var(--g-line);background:var(--g-surface);color:var(--g-ink);display:grid;place-items:center;cursor:pointer}.mn-res__ib.on{background:var(--g-ink);color:var(--g-on-ink)}' +
    '.mn-res__l{display:flex;justify-content:space-between;align-items:center;gap:8px;margin-top:8px;min-height:32px}.mn-res__f{display:flex;align-items:center;gap:6px;font:600 14px var(--g-font-ui);color:var(--g-ink)}.mn-res__av{display:flex;align-items:center;padding-left:6px}.mn-res__mais{margin-left:4px;font:800 12px var(--g-font-ui);color:var(--g-muted)}' +
    '.mn-res__ft{display:flex;gap:16px;align-items:center;margin-top:10px}.mn-res__n{display:inline-flex;gap:4px;align-items:center;font:700 13px var(--g-font-ui);color:var(--g-muted)}.mn-res__cores{display:inline-flex;gap:3px}.mn-res__cores i{width:16px;height:16px;border-radius:var(--g-r-full);border:1px solid var(--g-muted)}' +
    '.mn-res__av2,.mn-res__bt{display:flex;gap:8px;flex-wrap:wrap;margin-top:10px}' +
    '.mn-ev__h{font:800 14px/20px var(--g-font-display);color:var(--g-muted)}.mn-pan{display:flex;flex-wrap:wrap;gap:6px;margin-top:6px}' +
    '.mn-pan__c{background:var(--g-surface);color:var(--g-ink);border:2px solid var(--g-line);border-radius:var(--g-r-full);padding:2px 10px;min-height:32px;font:600 12px var(--g-font-ui);cursor:pointer}' +
    '.g-card.mn-ev{border-radius:var(--g-r-lg);padding:14px 16px;margin:0 0 10px}.mn-ev__nm{font:800 18px/24px var(--g-font-display);color:var(--g-ink)}' +
    '.mn-pp{display:flex;align-items:center;gap:12px;padding:12px 0}.mn-pp+.mn-pp{border-top:1px solid var(--g-line)}.mn-pp .info{flex:1;min-width:0}' +
    '.mn-av{flex:0 0 auto;width:40px;height:40px;border-radius:50%;background:var(--g-coral-soft);color:var(--g-coral-deep);display:grid;place-items:center;font:800 13px var(--g-font-display)}' +
    '.mn-pp--abre{cursor:pointer}.mn-pp[hidden]{display:none}.mn-chev{color:var(--g-muted);font-size:22px;line-height:1}' +
    '#g2min .mn-busca{width:100%;margin:0 0 10px;min-height:44px;border-radius:var(--g-r-full);padding:0 16px}' +
    '.mn-chips{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 12px}.mn-chips button{min-height:44px;padding:0 16px;border-radius:var(--g-r-full);border:1px solid var(--g-line);background:var(--g-surface);font:600 14px var(--g-font-ui);color:var(--g-ink);cursor:pointer}' +
    '.mn-chips button.on{background:var(--g-ink);border-color:var(--g-ink);color:var(--g-on-ink)}' +
    '.mn-quem{display:flex;gap:14px;align-items:center;margin:8px 0 12px}.mn-av.mn-av--lg{width:64px;height:64px;font-size:20px}.mn-quem__nm{font:800 22px/28px var(--g-font-display);color:var(--g-ink)}' +
    '.mn-2{display:grid;grid-auto-flow:column;grid-auto-columns:1fr;gap:8px;margin:12px 0}.mn-2 .g-btn{width:100%;justify-content:center;text-align:center;text-decoration:none}' +
    '.mn-sec{font:800 15px var(--g-font-display);color:var(--g-ink);margin:18px 0 8px}' +
    '#g2min .g-card{border:0;border-radius:var(--g-r-xl);box-shadow:var(--g-shadow)}#g2min .mn-next + .g-alert{margin-top:0}#g2min .g-btn{border-radius:var(--g-r-full)}' +
    '.mn-titulo{display:flex;align-items:center;gap:10px;flex:1 1 auto}.mn-titulo__n{font:800 26px/32px var(--g-font-display);color:var(--g-ink);letter-spacing:-.02em;overflow-wrap:break-word}' +
    '.mn-volta-r{flex:0 0 auto;width:44px;height:44px;border-radius:50%;border:0;background:var(--g-surface);color:var(--g-ink);box-shadow:var(--g-shadow);font-size:24px;line-height:1;cursor:pointer}' +
    '.g-card.mn-lista,#g2min .g-card.mn-lista{padding:0;overflow:hidden;margin-bottom:12px}.mn-lin{display:flex;align-items:center;gap:12px;width:100%;padding:12px 14px;border:0;background:none;text-align:left;color:var(--g-ink);cursor:pointer}' +
    '.mn-lin+.mn-lin{border-top:1px solid var(--g-line)}.mn-lin__t{flex:1;min-width:0}.mn-lin__t b{display:block;font:700 14px var(--g-font-display)}.mn-lin__t small{display:block;font:400 12.5px var(--g-font-ui);color:var(--g-muted)}' +
    '.mn-ic{display:grid;place-items:center;width:40px;height:40px;flex:0 0 auto;border-radius:12px;background:var(--g-coral-soft);color:var(--g-coral-deep)}.mn-ic svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}.mn-fi{display:inline-block;width:18px;height:18px;margin-right:6px;vertical-align:-4px}.mn-fi svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}' +
    '.mn-prog{height:6px;border-radius:var(--g-r-full);background:color-mix(in srgb,currentColor 18%,transparent);margin-top:12px;overflow:hidden}.mn-prog i{display:block;height:100%;background:var(--g-coral)}' +
    '#g2min .mn-chips button{border:0;box-shadow:var(--g-shadow)}#g2min .mn-chips button.on{background:var(--g-ink)}#g2min .mn-busca{border:0;box-shadow:var(--g-shadow)}' +
    '.mn-pres{padding:14px 16px;margin-bottom:8px}.mn-pres .mn-2{display:flex;flex-wrap:wrap;margin:10px 0 0}.mn-pres .mn-2 .g-btn{width:auto;flex:1}' +
    '.mn-act{display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end}' +
    '@media (min-width:769px){.mn-seg--sm{display:inline-flex;max-width:460px}.mn-seg--sm button{padding:0 22px}' +
    '.mn-tabs{background:none;border:0;border-radius:0;border-bottom:1px solid var(--g-line);padding:0;gap:6px;margin:12px 0 16px}.mn-tabs button{flex:0 0 auto;border-radius:0;border-bottom:2px solid transparent;margin-bottom:-1px;padding:0 14px;font-weight:500}' +
    '.mn-tabs button.on{background:none;box-shadow:none;border-radius:0;border-bottom-color:var(--g-coral);color:var(--g-ink);font-weight:600}}' +
    '.mn-head{display:flex;align-items:flex-start;justify-content:space-between;gap:12px;flex-wrap:wrap}.mn-head__t{min-width:0;flex:1 1 260px}.mn-head__a{flex:0 0 auto;margin-top:4px}' +
    '.mn-top{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:10px;margin-bottom:8px}' +
    '.mn-hub{display:grid;gap:16px}.mn-hub__side:empty{display:none}' +
    '@media (min-width:1101px){.mn-hub{grid-template-columns:minmax(0,1.5fr) minmax(0,1fr);align-items:start}.mn-hub__main{grid-column:1;grid-row:1}.mn-hub__side{grid-column:2;grid-row:1}}' +
    '.mn-next{background:var(--g-ink);color:var(--g-on-ink);border-radius:var(--g-r-xl);padding:20px;margin-bottom:16px}.mn-next__eb{font:600 12px/16px var(--g-font-ui);letter-spacing:.06em;text-transform:uppercase;color:var(--g-lavender)}' +
    '.mn-next__nm{font:800 24px/30px var(--g-font-display);margin:4px 0}.mn-next__s{font-size:13px;color:var(--g-lavender)}.mn-next .g-btn{margin-top:12px}.mn-next .g-btn--secondary{background:var(--g-surface);color:var(--g-ink);border:0}' +
    '.mn-kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(72px,1fr));gap:8px;margin-bottom:12px}.mn-kpi{background:var(--g-cloud);border-radius:var(--g-r-lg);padding:10px 8px;text-align:center}' +
    '.mn-kpi b{display:block;font:800 22px/28px var(--g-font-display);color:var(--g-ink)}.mn-kpi span{font-size:12px;color:var(--g-muted)}' +
    '.mn-kv{display:flex;align-items:flex-start;gap:12px;padding:12px 0}.mn-kv+.mn-kv{border-top:1px solid var(--g-line)}.mn-kv b{display:block;font:600 15px var(--g-font-ui);color:var(--g-ink)}.mn-kv span{font-size:13px;color:var(--g-muted)}' +
    '.mn-acts{margin:8px 0}.mn-acts button{display:flex;align-items:center;width:100%;min-height:56px;padding:0 4px;background:none;border:0;border-top:1px solid var(--g-line);font:500 16px var(--g-font-ui);color:var(--g-ink);text-align:left;cursor:pointer}.mn-acts button:first-child{border-top:0}.mn-acts .is-danger{color:var(--g-danger-ink)}';
  function estiloMin() {
    if (document.getElementById('mn-css')) return;
    var st = document.createElement('style'); st.id = 'mn-css'; st.textContent = CSS_MIN; document.head.appendChild(st);
  }
  function html() {
    estiloMin();
    resetSeTrocouIgreja();
    if (!cfg().usuario || cfg().token !== 'supabase-v39') return '<div class="g-card"><div class="g-empty">Ministérios disponível só na versão com Supabase.</div></div>';
    return '<div id="g2min">' + corpo() + '</div>';
  }
  function corpo() {
    if (S.lista === null) return '<div class="ini-ola" style="font-size:22px">Ministérios</div><div class="g-empty">Carregando…</div>';
    if (S.atual && minAtual()) return telaMinisterio(minAtual());
    return telaLista();
  }
  function kidsNoInicio() { return window.G2_ATALHOS && G2_ATALHOS.kidsDe ? G2_ATALHOS.kidsDe(S.lista) : null; }
  function telaLista() {
    var h = '<div class="ini-ola" style="font-size:22px">Ministérios</div><div class="ini-sub">Equipes, funções e agenda de cada ministério da igreja.</div>';
    if (S.erro) h += '<div class="g-alert g-alert--danger" style="margin-top:10px">' + esc(S.erro) + '</div>';
    if (ehAdmin() && !S.semServidor) h += '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="novoMin">+ Novo ministério</button>';
    var l = S.lista || [];
    if (!l.length && !S.erro) {
      h += '<div class="g-card" style="margin-top:12px"><div class="g-empty">' + (ehAdmin() ? 'Nenhum ministério cadastrado. Comece pelo Kids.' : 'Você ainda não participa de nenhum ministério. Fale com a liderança.') + '</div></div>';
      return h;
    }
    var noInicio = kidsNoInicio();   // KIDS-APP-1: o Kids ativo com atalho no Início não se repete aqui (pausado/encerrado continua)
    if (noInicio) l = l.filter(function (m) { return m.id !== noInicio.id; });
    if (!l.length && noInicio) h += '<div class="g-card" style="margin-top:12px"><div class="g-empty">O Kids está no atalho da tela Início.</div></div>';
    h += '<div class="mn-lista">' + l.map(function (m) {
      var st = ST_MIN[m.status] || [m.status, 'var(--g-muted)'], fx = m.faixa ? urlImg(m.faixa) : '';
      var nome = '<div class="mn-mc__nm"><span>' + esc(m.nome) + '</span>' + pill(st[0], st[1]) + '</div>' +
        '<div class="mn-mc__sb">' + (m.liderNome ? 'Líder: ' + esc(m.liderNome) : 'Sem líder definido') + (m.auxiliarNome ? ' · aux.: ' + esc(m.auxiliarNome) : '') + '</div>' +
        '<div class="mn-mc__tags"><span class="g-badge g-badge--neutral">' + (m.membrosAtivos || 0) + ' na equipe</span>' + (m.tipo === 'kids' ? pill('Kids', 'var(--g-coral-deep)') : '') +
        (m.meuPapel ? '<span class="g-badge g-badge--lavender">você: ' + esc(PAPEL[m.meuPapel] || m.meuPapel) + '</span>' : '') + '</div>';
      /* VARREDURA-GAB-1: sem capa, cartão curto (sem a faixa cinza vazia) */
      return '<div class="mn-mc' + (m.faixa ? '' : ' mn-mc--curto') + '" role="button" tabindex="0" data-m="abrirMin" data-v="' + esc(m.id) + '">' +
        (m.faixa ? '<div class="mn-mc__cv"' + (fx ? ' style="background-image:url(\'' + esc(fx) + '\')"' : '') + '></div>' + (temImagens(m) ? '<div class="mn-mc__lg">' + logoHtml(m, 56) + '</div>' : '') : logoHtml(m, 56)) +
        '<div class="mn-mc__bd">' + nome + '</div></div>';
    }).join('') + '</div>';
    return h;
  }
  function extrasMin(m, lid, kids) {   // KIDS-20
    var l = [['equipe', 'Equipe']];
    if (lid) l.push(['funcoes', 'Funções']);
    if (kids && window.G2_KIDS.telaSalas) l.push(['salas', 'Salas']);
    if (m.status === 'active' && window.G2_MINESC && G2_MINESC.ativo()) l.push(['indisp', 'Indisponibilidade']);
    if (window.G2_REP && ehLouvor(m)) l.push(['rep', 'Repertório']);   // REP-1
    if (window.G2_EVX && !kids && m.tipo !== 'kids' && !ehLouvor(m)) l.push(['locais', 'Locais']);   // EVT-1: orientações por local nos demais ministérios
    if (window.G2_VAQ) l.push(['vaq', 'Vaquinha']);   // VAQ-1: vaquinha e pedido ao pastor
    return l;
  }
  /* KIDS-24: a aba "Mais" substitui o menu ⋯ do Kids (cada função à vista, com uma frase) */
  var DESC_MAIS = { equipe: 'Quem serve no ministério', funcoes: 'O que cada pessoa faz', salas: 'Salas padrão, idades e capacidade',
    indisp: 'Dias em que não dá para servir', rep: 'Músicas, tons e links', locais: 'Onde acontece, orientações e materiais', vaq: 'Arrecadação e pedido ao pastor' };
  function cardMais(acao, v, titulo, desc) {
    return '<button class="kd-card" data-m="' + acao + '" data-v="' + esc(v) + '"><span><b>' + titulo + '</b><span class="sb">' + desc + '</span></span><span class="chev">›</span></button>';
  }
  function telaMais(m, lid) {
    var edita = ehAdmin() || podeDetalhes(m) || (lid && temImagens(m) && m.status !== 'closed');
    var kids = m.tipo === 'kids', st = ST_MIN[m.status] || [m.status];
    var info = [m.status !== 'active' ? st[0] : '', m.tipo === 'kids' ? 'Kids · até ' + (m.idadeMax || 12) + ' anos' : '', m.acompanhaCultos ? 'acompanha os cultos' : '', m.liderNome ? 'líder: ' + m.liderNome : '', m.auxiliarNome ? 'auxiliar: ' + m.auxiliarNome : ''].filter(Boolean).join(' · ');
    return '<div class="ini-sub">' + esc(info) + '</div>' + (m.descricao ? '<div class="ini-sub">' + esc(m.descricao) + '</div>' : '') + (m.proposito ? '<div class="ini-sub"><b>Propósito:</b> ' + esc(m.proposito) + '</div>' : '') +
      (kids ? '<div class="kd-cards">' + extrasMin(m, lid, kids).map(function (a) { return cardMais('abaMin', a[0], a[1], DESC_MAIS[a[0]] || ''); }).join('') +
          (edita ? cardMais('editarMin', m.id, 'Editar ministério', 'Nome, líder, auxiliar, idade e imagens') : '') + '</div>'
        : '<div class="g-card mn-lista">' + extrasMin(m, lid, kids).filter(function (a) { return a[0] !== 'equipe'; }).map(function (a) { return linhaIcone(a[0], a[1], DESC_MAIS[a[0]] || '', 'data-m="abaMin" data-v="' + esc(a[0]) + '"'); }).join('') +
          (edita ? linhaIcone('editar', 'Editar ministério', 'Nome, líder, auxiliar e imagens', 'data-m="editarMin" data-v="' + esc(m.id) + '"') : '') + '</div>') +
      (m.meuPapel && m.meuPapel !== 'admin' && window.G2_MINESC ? '<div class="g-card mn-lista">' + linhaIcone('perfil', 'Meu perfil na escala', 'Instrumentos, funções e restrições', 'data-x="perfil" data-v="' + esc(m.id) + '"') + '</div>' : '') +
      (window.G2_KIDS && G2_KIDS.menuItens ? G2_KIDS.menuItens(m) : '');
  }
  function telaMinisterio(m) {
    var st = ST_MIN[m.status] || [m.status, 'var(--g-muted)'], lid = ehLider(m);
    if (S.evDet && Array.isArray(S.eventos[m.id])) { var ee = S.eventos[m.id].filter(function (x) { return x.id === S.evDet; })[0]; if (ee) return telaEvento(m, lid, ee); }   // MIN-APP-1: detalhe do evento em abas
    if (S.pessoa && S.aba === 'equipe') { var pp = podeAbrirPessoa(m, lid) && membroDe(S.pessoa); if (pp) { carregarPerfisEq(m.id); return telaPessoa(m, lid, pp); } S.pessoa = null; }
    var h = '<div class="mn-top"><div class="mn-titulo"><button type="button" class="mn-volta-r" data-m="voltarLista" aria-label="' + (S.doAtalho ? 'Voltar ao Início' : 'Voltar aos ministérios') + '">‹</button><div class="mn-titulo__n">' + esc(m.nome) + '</div>' + (m.status !== 'active' ? pill((ST_MIN[m.status] || [m.status])[0], (ST_MIN[m.status] || [0, 'var(--g-muted)'])[1]) : '') + '</div></div>';   // TELAS-AJUSTES-1: sem seletor; troca-se pela lista (‹)
    if (temImagens(m)) {   // MIN-2: faixa no topo com o logo por cima (sem faixa, só o logo ao lado do nome)
      var fx = urlImg(m.faixa);
      if (m.faixa) h += '<div style="position:relative;margin-bottom:34px"><div style="width:100%;aspect-ratio:3/1;max-height:220px;border-radius:16px;background:var(--g-cloud) center/cover no-repeat' + (fx ? " url('" + esc(fx) + "')" : '') + '"></div>' +
        '<div style="position:absolute;left:16px;bottom:-28px;border:3px solid var(--g-surface);border-radius:20px;background:var(--g-surface)">' + logoHtml(m, 64) + '</div></div>';
      else if (m.logo) h += '<div style="margin:4px 0 8px">' + logoHtml(m, 56) + '</div>';
    }
    // MIN-PADRAO-1: todos os ministérios usam o formato do Kids (KIDS-20/24); "Editar ministério", descrição e propósito ficam em "Mais"
    var geral = m.tipo !== 'kids';
    if (m.status === 'closed' && m.motivoEncerramento) h += '<div class="g-alert g-alert--danger">Encerrado: ' + esc(m.motivoEncerramento) + '</div>';
    var temHoje = geral && m.status === 'active' && !!(window.G2_MINESC && G2_MINESC.ativo());
    var kids = m.tipo === 'kids' && m.status === 'active' && !!(window.G2_KIDS && window.G2_KIDS.telaSala);   // KIDS-20
    var abas = kids ? [['sala', 'Hoje'], ['criancas', 'Crianças'], ['agenda', 'Escala'], ['mais', 'Mais']]
      : (temHoje ? [['hoje', 'Hoje']] : []).concat([['equipe', 'Equipe'], ['agenda', geral ? 'Escala' : 'Agenda'], ['mais', 'Mais']]);
    if (m.status === 'active' && window.G2_MINI) abas = [['inicio', 'Início']].concat(abas);   // MIN-INICIO-1
    var extras = extrasMin(m, lid, kids).filter(function (a) { return !abas.some(function (b) { return b[0] === a[0]; }); });
    var validas = abas.concat(extras).map(function (a) { return a[0]; });
    if (validas.indexOf(S.aba) < 0) S.aba = abas[0][0] === 'inicio' ? 'inicio' : kids ? 'sala' : temHoje ? 'hoje' : 'agenda';
    var sub = extras.filter(function (a) { return a[0] === S.aba; })[0];   // tela aberta a partir de "Mais": as abas continuam à vista
    h += '<div class="mn-seg mn-tabs">' + abas.map(function (a) {
      return '<button data-m="abaMin" data-v="' + a[0] + '" class="' + (S.aba === a[0] || (sub && a[0] === 'mais') ? 'on' : '') + '">' + a[1] + '</button>'; }).join('') + '</div>';
    if (sub) h += '<div class="mn-volta"><button class="g-btn g-btn--outline g-btn--sm" data-m="abaMin" data-v="mais">‹ Mais</button><b>' + sub[1] + '</b></div>';
    if (S.aba === 'inicio') h += G2_MINI.tela(m, lid);
    else if (S.aba === 'hoje') { carregarResumo(m); h += (!lid && G2_MINESC.minha ? G2_MINESC.minha : G2_MINESC.hoje)(m, lid, S.eventos[m.id]); }
    else if (S.aba === 'agenda') h += '<div class="mn-hub' + (m.tipo === 'kids' ? '' : ' mn-hub--res') + '"><div class="mn-hub__side">' + hubLado(m) + '</div><div class="mn-hub__main">' + telaAgenda(m, lid) + '</div></div>';
    else if (S.aba === 'criancas') h += window.G2_KIDS.tela(m);
    else if (S.aba === 'sala') h += window.G2_KIDS.telaSala(m);
    else if (S.aba === 'mais') h += telaMais(m, lid);
    else if (S.aba === 'salas') h += window.G2_KIDS.telaSalas(m);
    else if (S.aba === 'equipe') h += telaEquipe(m, lid);
    else if (S.aba === 'vaq') h += window.G2_VAQ.tela(m);   // VAQ-1
    else if (S.aba === 'rep' && window.G2_REP) h += G2_REP.tela(m);
    else if (S.aba === 'locais' && window.G2_EVX) h += G2_EVX.locais(m);   // EVT-1
    else if (S.aba === 'indisp') h += G2_MINESC.tela(m, lid, S.eventos[m.id]);   // MIN-21
    else h += telaFuncoes(m);
    return h;
  }
  /* ───────── MIN-8: Agenda em cards (data, evento, escala) ───────── */
  var AG = { quem: 'minhas', resumo: {}, extras: {}, carregando: {}, fotos: {}, pedidas: {}, aba: 'prox', modo: 'lista' };   // MIN-17: modo lista | cal
  var MESES = ['JAN', 'FEV', 'MAR', 'ABR', 'MAI', 'JUN', 'JUL', 'AGO', 'SET', 'OUT', 'NOV', 'DEZ'];
  var SEMANA = ['Domingo', 'Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira', 'Sexta-feira', 'Sábado'];
  var COR_RESP = { confirmed: 'var(--g-success)', pending: 'var(--g-warning-ink)', declined: 'var(--g-danger)' };
  function relativo(iso) {
    var a = new Date(); a.setHours(0, 0, 0, 0); var d = new Date(iso); d.setHours(0, 0, 0, 0);
    var n = Math.round((d - a) / 864e5);
    return n === 0 ? 'Hoje' : n === 1 ? 'Amanhã' : n === -1 ? 'Ontem' : n > 1 ? 'daqui a ' + n + ' dias' : 'há ' + (-n) + ' dias';
  }
  function carregarResumo(m) {
    if (!m || AG.carregando[m.id] || AG.resumo[m.id] !== undefined) return;
    AG.carregando[m.id] = true;
    rpc(m.tipo === 'kids' ? 'v39_kids_schedule_summary' : 'v39_min_schedule_summary', { p_ministry_id: m.id }).then(function (l) {
      var mp = {}; (Array.isArray(l) ? l : []).forEach(function (x) { mp[x.eventoId] = x; }); AG.resumo[m.id] = mp; carregarFotosAg(l || []);
    }).catch(function (e) { AG.resumo[m.id] = semFuncao(e) ? null : {}; })
      .then(function () { AG.carregando[m.id] = false; pintar(); });
  }
  function carregarFotosAg(l) {
    var ids = [];
    l.forEach(function (x) { (x.escalados || []).forEach(function (p) { if (p.temFoto && !AG.pedidas[p.pessoaId]) { AG.pedidas[p.pessoaId] = true; ids.push(p.pessoaId); } }); });
    if (!ids.length) return;
    rpc('v39_people_photos', { p_person_ids: ids }).then(function (r) {
      return cliente().then(function (cl) {
        return Promise.all((r || []).map(function (x) {
          return cl.storage.from('person-photos').createSignedUrl(x.path, 3600).then(function (s) { if (s && s.data && s.data.signedUrl) AG.fotos[x.id] = s.data.signedUrl; }).catch(function () {});
        }));
      });
    }).then(function () { pintar(); }).catch(function () {});
  }
  function avatar(p) {
    var cor = COR_RESP[p.resposta] || 'var(--g-muted)', u = AG.fotos[p.pessoaId], ini = String(p.nome || '?').trim().split(/\s+/).map(function (s) { return s[0]; }).slice(0, 2).join('').toUpperCase();
    var t = esc(p.nome + ' · ' + (p.sala || '') + ' · ' + ({ confirmed: 'confirmado', pending: 'aguardando', declined: 'não pode' }[p.resposta] || ''));
    return '<span title="' + t + '" style="width:30px;height:30px;flex:0 0 30px;border-radius:50%;margin-left:-6px;border:2px solid ' + cor + ';box-shadow:0 0 0 2px var(--g-surface);display:inline-flex;align-items:center;justify-content:center;font-size:10.5px;font-weight:800;color:var(--g-muted);' +
      (u ? 'background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')' : 'background:var(--g-cloud)') + '">' + (u ? '' : esc(ini)) + '</span>';
  }
  var IC = {
    ok: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 10v11M15 5.9 14 10h5.8a2 2 0 0 1 2 2.4l-1.4 7A2 2 0 0 1 18.4 21H7V10l4-8a3 3 0 0 1 4 3.9Z"/></svg>',
    sino: '<svg viewBox="0 0 24 24" width="15" height="15" fill="currentColor"><path d="M12 2a6 6 0 0 0-6 6c0 6-3 8-3 8h18s-3-2-3-8a6 6 0 0 0-6-6Zm-2 18a2 2 0 0 0 4 0Z"/></svg>',
    sala: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 21h18M5 21V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16M14 12h.01"/></svg>',
    troca: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 7h13l-3-3M17 17H4l3 3"/></svg>',
    semEscala: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 13-6M3 3l18 18"/></svg>'
  };
  function minhasFuncoes(es) {   // ESCALA-GERAL-1
    return es.filter(function (p) { return p.eu; }).map(function (p) { return p.funcao || p.sala || ''; }).filter(function (f, i, a) { return f && a.indexOf(f) === i; }).join(', ');
  }
  function linhaEscala(m, e) {
    var kids = m.tipo === 'kids', mp = AG.resumo[m.id];
    if (mp === null) return '';
    if (mp === undefined) return '<div class="sb" style="margin-top:6px">Carregando escala…</div>';
    var x = mp[e.id];
    if (!x || (kids && !x.salas)) return e.status === 'cancelled' ? '' : '<div class="sb" style="margin-top:8px;display:flex;align-items:center;gap:5px;color:var(--g-muted)">' + IC.semEscala + (kids ? ' Salas e escala ainda não montadas' : ' Equipe ainda não escalada') + '</div>';
    var es = x.escalados || [], mostra = es.slice(0, 6), mais = es.length - mostra.length;
    var cont = function (ic, txt, cor, tit) { return '<span title="' + esc(tit) + '" style="display:inline-flex;align-items:center;gap:3px;color:' + (cor || 'var(--g-muted)') + ';font-size:12.5px;font-weight:700">' + ic + txt + '</span>'; };
    return '<div style="display:flex;align-items:center;margin-top:8px;padding-left:6px;min-height:30px">' +
        (es.length ? mostra.map(avatar).join('') + (mais > 0 ? '<span style="margin-left:4px;font-size:11.5px;font-weight:800;color:var(--g-muted);background:var(--g-cloud);border-radius:99px;padding:3px 7px">+' + mais + '</span>' : '')
          : '<span class="sb" style="display:inline-flex;align-items:center;gap:5px;color:var(--g-danger);margin-left:-6px">' + IC.semEscala + ' Ninguém escalado</span>') + '</div>' +
      '<div style="display:flex;gap:14px;flex-wrap:wrap;margin-top:6px;align-items:center">' +
        (x.semResposta24h ? cont(IC.sino, x.confirmados + '/' + x.total, 'var(--g-danger)', 'Sem resposta e o evento é em menos de 24 h') : cont(IC.ok, x.confirmados + '/' + x.total, x.total && x.confirmados === x.total ? 'var(--g-success)' : null, 'Confirmados / escalados')) +
        cont('? ', es.filter(function (p) { return p.resposta === 'pending' && !p.rascunho; }).length, 'var(--g-warning-ink)', 'Aguardando resposta') +
        (x.rascunhos ? '<span class="g-badge g-badge--warning">' + x.rascunhos + ' em rascunho</span>' : '') +
        cont('✕ ', x.recusados || 0, x.recusados ? 'var(--g-danger)' : null, 'Não podem') +
        (kids ? cont(IC.sala, x.salas, x.salasSemProfessor ? 'var(--g-danger)' : null, x.salasSemProfessor ? x.salasSemProfessor + ' sala(s) sem professor' : 'Salas abertas') : '') +
        (x.trocas ? cont(IC.troca, x.trocas, 'var(--pri)', 'Trocas em andamento') : '') +
        (x.euEscalado || minhasFuncoes(es) ? '<span class="g-badge g-badge--coral">' + (minhasFuncoes(es) ? 'você: ' + esc(minhasFuncoes(es)) : 'você está escalado') + '</span>' : '') +
      '</div>';
  }
  function acaoEvento(m, lid, e) {   // MIN-17: o que o clique no evento faz (antes dentro do cardEvento; mesma regra na lista e no calendário)
    var podeAjustar = lid && !e.travado && e.status !== 'cancelled' && e.status !== 'completed';
    var rs = AG.resumo[m.id] && AG.resumo[m.id][e.id], semSalasPassado = e.status === 'completed' && !(rs && rs.salas);   // não abrir (e copiar salas) em evento encerrado sem escala
    return podeAjustar ? 'ajustarEv' : (m.tipo === 'kids' && e.status !== 'cancelled' && !semSalasPassado && window.G2_KIDS ? 'verSalasEv' : '');
  }
  function cardEvento(m, lid, e) {
    var s = ST_EV[e.status] || [e.status, 'var(--g-muted)'], r = e.resumo || null;
    var res = r && (r.presentes != null || r.dizimo || r.oferta || r.outras)
      ? '<div class="sb">' + (r.presentes != null ? r.presentes + ' presentes' : '') + (r.dizimo ? ' · dízimos ' + moeda(r.dizimo) : '') + (r.oferta ? ' · ofertas ' + moeda(r.oferta) : '') + (r.outras ? ' · outras ' + moeda(r.outras) : '') + '</div>' : '';
    var acao = acaoEvento(m, lid, e);
    return '<div class="g-card mn-ev"' + ' data-m="abrirEv" data-v="' + esc(e.id) + '" style="cursor:pointer;' + (e.status === 'cancelled' ? 'opacity:.6;' : '') + '">' +
      '<div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div style="min-width:0">' +
        '<div class="mn-ev__h">' + esc(horaBr(e.inicio)) + (e.fim ? '–' + esc(horaBr(e.fim)) : '') + '</div>' +
        '<div class="mn-ev__nm">' + (e.travado ? '🔒 ' : '') + esc(e.nome) + '</div>' +
        '<div class="sb" style="margin-top:2px">' + (e.local ? esc(e.local) + ' · ' : '') + (e.cultoId ? 'acompanha: ' + esc(e.cultoNome || 'culto') : 'evento próprio') + '</div>' + (window.G2_LOC ? G2_LOC.seloAprovacao(e) : '') + '</div>' + pill(s[0], s[1]) + '</div>' +   // CAL-1B: Quem vê / aprovação
      (e.status === 'cancelled' && e.motivoCancelamento ? '<div class="sb">Motivo: ' + esc(e.motivoCancelamento) + '</div>' : '') + res + linhaEscala(m, e) +
      
      (acao ? '<div style="margin-top:8px;text-align:right"><span class="sb" style="font-weight:700;color:var(--pri)">' +
        (acao === 'ajustarEv' ? (e.cultoId ? 'Ajustar' : 'Editar') + (m.tipo === 'kids' ? ' · salas e escala' : ' · escala') : 'Salas e escala') + ' ›</span></div>' : '') +
      '</div>';
  }
  /* ESCALA-RESUMO-1: na aba Escala (menos Kids) o cartão traz só o resumo do culto */
  function carregarExtras(m) {
    if (AG.extras[m.id] !== undefined) return;
    AG.extras[m.id] = {};
    rpc('v39_min_schedule_extras', { p_ministry_id: m.id }).then(function (l) {
      var mp = {}; (Array.isArray(l) ? l : []).forEach(function (x) { mp[x.eventoId] = x; }); AG.extras[m.id] = mp; pintar();
    }).catch(function () {});   // sem a função no banco, o cartão sai sem músicas, comentários e cores
  }
  var IR = {
    gente: '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c0-3.5 3-5.5 6.5-5.5s6.5 2 6.5 5.5M16 5a3.5 3.5 0 0 1 0 6.5M18 15c2.2.6 3.5 2.3 3.5 5"/></svg>',
    nota: '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 18V5l10-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="16" cy="16" r="3"/></svg>',
    balao: '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 5h16v11H9l-5 4z"/></svg>',
    cal: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>',
    mais: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>'
  };
  function cardResumo(m, lid, e) {
    var mp = AG.resumo[m.id], x = mp && mp[e.id], es = (x && x.escalados) || [], ex = (AG.extras[m.id] || {})[e.id];
    var meus = window.G2_ESCALA && G2_ESCALA.minhas ? G2_ESCALA.minhas().filter(function (q) { return q.eventoId === e.id; }) : [];
    var fun = es.filter(function (p) { return p.eu; }).map(function (p) { return p.funcao; }).filter(function (f, i, a) { return f && a.indexOf(f) === i; });
    if (!fun.length) fun = meus.map(function (q) { return q.funcao; });
    var ico = function (i, n, t) { return '<span class="mn-res__n" title="' + t + '">' + i + n + '</span>'; };
    var avisos = (e.status === 'cancelled' || e.status === 'completed' ? pill((ST_EV[e.status] || [e.status])[0], (ST_EV[e.status] || [])[1] || 'var(--g-muted)') : '') +
      (x && x.rascunhos ? '<span class="g-badge g-badge--warning">' + x.rascunhos + ' em rascunho</span>' : '') +
      (x && x.semResposta24h ? '<span class="g-badge g-badge--danger">sem resposta</span>' : '') +
      (lid && x && x.recusados ? '<span class="g-badge g-badge--danger">' + x.recusados + ' não pode(m)</span>' : '') +
      (x && x.trocas ? '<span class="g-badge g-badge--lavender">' + x.trocas + ' troca(s)</span>' : '') + (window.G2_LOC ? G2_LOC.seloAprovacao(e) : '');
    var cores = ex ? (ex.cores || []).filter(function (c) { return /^#[0-9A-Fa-f]{6}$/.test(c); }) : [];
    var h = '<div class="g-card mn-ev mn-res"' + (e.status === 'cancelled' ? ' style="opacity:.6"' : '') + '><div data-m="abrirEv" data-v="' + esc(e.id) + '" style="cursor:pointer">' +
      '<div class="mn-ev__h">' + esc(horaBr(e.inicio)) + (e.travado ? ' · travado' : '') + '</div><div class="mn-ev__nm">' + esc(e.nome) + '</div>' +
      '<div class="mn-res__l"><span class="' + (fun.length ? 'mn-res__f' : 'sb') + '">' + (fun.length ? fun.map(function (f) { return (window.G2_FUNICO ? G2_FUNICO(f) : '') + esc(f); }).join(', ') : es.length ? 'Você não está nesta escala' : mp === undefined ? 'Carregando escala…' : 'Equipe ainda não escalada') + '</span>' +
      '<span class="mn-res__av">' + es.slice(0, 6).map(avatar).join('') + (es.length > 6 ? '<span class="mn-res__mais">+' + (es.length - 6) + '</span>' : '') + '</span></div>' +
      '<div class="mn-res__ft">' + ico(IR.gente, es.length, 'Pessoas escaladas') + (ex && ehLouvor(m) ? ico(IR.nota, ex.musicas, 'Músicas') : '') + (ex ? ico(IR.balao, ex.comentarios, 'Comentários') : '') +
      (cores.length ? '<span class="mn-res__cores" title="' + esc('Cores da roupa' + (ex.paleta ? ': ' + ex.paleta : '')) + '">' + cores.map(function (c) { return '<i style="background:' + c + '"></i>'; }).join('') + '</span>' : '') + '</div>' +   // ds-exception: cor gravada pela igreja
      (avisos ? '<div class="mn-res__av2">' + avisos + '</div>' : '') + '</div>';
    meus.forEach(function (q) {
      if (e.status === 'cancelled' || e.status === 'completed') return;
      var b = q.resposta !== 'confirmed' ? '<button class="g-btn g-btn--primary g-btn--sm" data-e="mConfirmar" data-v="' + esc(q.staffId) + '">Confirmo</button>' +
        (q.resposta !== 'declined' ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="mNaoPosso" data-v="' + esc(q.staffId) + '">Não posso</button>' : '') : '';
      h += '<div class="mn-res__bt">' + (q.transferencia ? '<span class="sb">Troca pedida para ' + esc(q.transferencia.para) + '</span>' : b || '<span class="g-badge g-badge--success">confirmado</span>') + '</div>';
    });
    return h + '</div>';
  }
  function topoResumo(m, lid) {
    var itens = (window.G2_ESCAUTO ? G2_ESCAUTO.botao(m, lid) : '') + (window.G2_BLOQ && m.status === 'active' ? G2_BLOQ.botaoDe({ min: m.id }) : '') +
      (lid && m.status === 'active' ? '<button class="g-btn g-btn--outline" data-m="novoEv">+ Evento do ministério</button><div class="gap"></div>' : '');
    var h = '<div class="mn-res__topo">' + (window.G2_CAL ? '<button type="button" class="mn-res__ib' + (AG.modo === 'cal' ? ' on' : '') + '" data-m="agModo" data-v="' + (AG.modo === 'cal' ? 'lista' : 'cal') + '" aria-label="' + (AG.modo === 'cal' ? 'Ver em lista' : 'Ver em calendário') + '" aria-pressed="' + (AG.modo === 'cal') + '">' + IR.cal + '</button>' : '') +
      (itens ? '<button type="button" class="mn-res__ib' + (AG.mais ? ' on' : '') + '" data-m="agMais" aria-label="Adicionar" aria-expanded="' + !!AG.mais + '">' + IR.mais + '</button>' : '') + '</div>';
    if (itens && AG.mais) h += '<div class="g-card">' + itens + (m.acompanhaCultos ? '<div class="sb">Cada culto da igreja gera automaticamente um evento deste ministério.</div>' : '') + '</div>';
    return h;
  }
  function telaAgenda(m, lid) {
    var ev = S.eventos[m.id], h = '', kids = m.tipo === 'kids';
    if (!kids) {
      if (window.G2_ESCALA && G2_ESCALA.blocoMin) h += G2_ESCALA.blocoMin(m.id, null, true);   // pedidos de troca
      h += topoResumo(m, lid);
      if (!ev) return h + '<div class="g-empty">Carregando agenda…</div>';
      if (ev.erro) return h + '<div class="g-alert g-alert--danger">' + esc(ev.erro) + '</div>';
      carregarResumo(m); carregarExtras(m);
      if (AG.modo === 'cal' && window.G2_CAL) return h + calMinisterio(m, lid, ev);
    } else {
    if (window.G2_ESCAUTO) h += G2_ESCAUTO.botao(m, lid);   // ESC-AUTO-1
    if (window.G2_BLOQ && m.status === 'active') h += G2_BLOQ.botaoDe({ min: m.id });   // BLOQUEIO-2
    if (lid && m.status === 'active') h += '<button class="g-btn g-btn--outline" data-m="novoEv">+ Evento do ministério</button><div class="gap"></div>';
    if (!ev) return h + '<div class="g-empty">Carregando agenda…</div>';
    if (ev.erro) return h + '<div class="g-alert g-alert--danger">' + esc(ev.erro) + '</div>';
    carregarResumo(m);
    if (window.G2_CAL) h += '<div class="mn-seg mn-seg--sm"><button data-m="agModo" data-v="lista" class="' + (AG.modo !== 'cal' ? 'on' : '') + '">Lista</button>' +
      '<button data-m="agModo" data-v="cal" class="' + (AG.modo === 'cal' ? 'on' : '') + '">Calendário</button></div>';   // MIN-17
    if (AG.modo === 'cal' && window.G2_CAL) return h + calMinisterio(m, lid, ev);
    }
    var hj = dia(new Date().toISOString());
    var prox = ev.filter(function (e) { return dia(e.inicio) >= hj; }), pass = ev.filter(function (e) { return dia(e.inicio) < hj; }).reverse();
    if (kids && m.acompanhaCultos) h += '<div class="ini-sub" style="margin:0 0 8px">Cada culto da igreja gera automaticamente um evento deste ministério (mesma data e horário).</div>';
    h += '<div class="mn-seg mn-seg--sm"><button data-m="agAba" data-v="prox" class="' + (AG.aba !== 'ant' && AG.aba !== 'pan' ? 'on' : '') + '">Próximas (' + prox.length + ')</button>' +
      '<button data-m="agAba" data-v="ant" class="' + (AG.aba === 'ant' ? 'on' : '') + '">Anteriores (' + pass.length + ')</button>' +
      '<button data-m="agAba" data-v="pan" class="' + (AG.aba === 'pan' ? 'on' : '') + '">Panorama</button></div>';
    if (AG.aba === 'pan') return h + panorama(m, lid, prox);
    var arr = AG.aba === 'ant' ? pass : prox;
    if (!kids) {   // ESCALA-RESUMO-1: começa nas escalas em que a pessoa está; "Todas" mostra as demais
      var mp = AG.resumo[m.id], meus = {};
      if (window.G2_ESCALA && G2_ESCALA.minhas) G2_ESCALA.minhas().forEach(function (q) { meus[q.eventoId] = 1; });
      var minhas = arr.filter(function (e) { return meus[e.id] || (mp && mp[e.id] && mp[e.id].euEscalado); });
      h += '<div class="mn-chips">' + [['minhas', 'Minhas (' + minhas.length + ')'], ['todas', 'Todas (' + arr.length + ')']].map(function (q) {
        return '<button type="button" data-m="agQuem" data-v="' + q[0] + '" class="' + (AG.quem === q[0] ? 'on' : '') + '" aria-pressed="' + (AG.quem === q[0]) + '">' + q[1] + '</button>'; }).join('') + '</div>';
      if (AG.quem !== 'todas') {
        if (mp === undefined) return h + '<div class="g-empty">Carregando escala…</div>';
        arr = minhas;
        if (!arr.length) h += '<div class="g-card"><div class="g-empty">Você não está em nenhuma escala aqui. <button type="button" class="g-btn g-btn--outline g-btn--sm" data-m="agQuem" data-v="todas">Ver todas</button></div></div>';
      }
    }
    if (!arr.length && (kids || AG.quem === 'todas')) return h + '<div class="g-card"><div class="g-empty">Nenhum evento.</div></div>';
    arr.forEach(function (e) {
      var d = new Date(e.inicio);
      h += '<div class="mn-dayh"><span class="mn-dayh__d">' + d.getDate() + '</span><span class="mn-dayh__w">' + SEMANA[d.getDay()] + '</span>' +
        '<span class="mn-dayh__r">' + MESES[d.getMonth()].toLowerCase() + ' · ' + esc(relativo(e.inicio)) + '</span><span class="mn-dayh__ln"></span></div>' + (kids ? cardEvento(m, lid, e) : cardResumo(m, lid, e));
    });
    if (!kids && m.meuPapel && m.meuPapel !== 'admin' && window.G2_MLIN) h += '<div class="g-card mn-lista">' + window.G2_MLIN('indisp', 'Informar dias que não posso', 'Viagem, trabalho, prova…', 'data-m="abaMin" data-v="indisp"') +
      (window.G2_MINESC && G2_MINESC.ativo() ? window.G2_MLIN('perfil', 'Meu perfil na escala', 'Instrumentos, funções e restrições', 'data-x="perfil" data-v="' + esc(m.id) + '"') : '') + '</div>';
    return h;
  }
  /* ESCALA-GERAL-1: quem está em quê nos próximos eventos */
  var PAN_MAX = 8;
  function diaMes(iso) { var d = new Date(iso); return ('0' + d.getDate()).slice(-2) + '/' + ('0' + (d.getMonth() + 1)).slice(-2); }
  function panorama(m, lid, prox) {
    var mp = AG.resumo[m.id], evs = prox.filter(function (e) { return e.status !== 'cancelled'; }).slice(0, PAN_MAX);
    if (mp === undefined) return '<div class="g-card"><div class="g-empty">Carregando escala…</div></div>';
    if (mp === null || !evs.length) return '<div class="g-card"><div class="g-empty">Nada para mostrar nos próximos eventos.</div></div>';
    var pes = {}, vazios = [];
    evs.forEach(function (e) {
      var es = (mp[e.id] && mp[e.id].escalados) || [];
      if (!es.length) vazios.push(e);
      es.forEach(function (q) {
        var p = pes[q.pessoaId] || (pes[q.pessoaId] = { id: q.pessoaId, nome: q.nome, eu: false, evs: [], por: {} });
        var x = p.por[e.id]; if (!x) { x = p.por[e.id] = { e: e, f: [], r: q.resposta }; p.evs.push(x); }
        var f = q.funcao || q.sala; if (f && x.f.indexOf(f) < 0) x.f.push(f);
        if (q.resposta === 'declined' || (q.resposta === 'pending' && x.r === 'confirmed')) x.r = q.resposta;
        if (q.eu) p.eu = true;
      });
    });
    var lista = Object.keys(pes).map(function (k) { return pes[k]; }).sort(function (a, b) { return (b.eu - a.eu) || (b.evs.length - a.evs.length) || String(a.nome).localeCompare(String(b.nome)); });
    var h = '<div class="ini-sub" style="margin:0 0 8px">' + (evs.length === 1 ? 'Próximo evento' : 'Próximos ' + evs.length + ' eventos') + '. Verde confirmou, amarelo aguarda, vermelho não pode.</div>';
    var chip = function (e, texto, cor, tit) { return '<button type="button" class="mn-pan__c" data-m="abrirEv" data-v="' + esc(e.id) + '" title="' + esc(tit) + '" style="border-color:' + cor + '">' + esc(texto) + '</button>'; };
    h += lista.length ? '<div class="g-card" style="padding:4px 16px">' + lista.map(function (p) {
      var u = AG.fotos[p.id];
      return '<div class="mn-pp"><span class="mn-av"' + (u ? ' style="background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')"' : '') + '>' + (u ? '' : esc(iniciais(p.nome))) + '</span><div class="info"><div class="nm">' + esc(p.nome) + (p.eu ? ' ' + pill('Você', 'var(--g-lavender-ink)') : '') + '</div>' +
        '<div class="mn-pan">' + p.evs.map(function (x) { return chip(x.e, diaMes(x.e.inicio) + (x.f.length ? ' · ' + x.f.join(', ') : ''), COR_RESP[x.r] || 'var(--g-line)', (x.e.nome || '') + ' · ' + (RESP_TXT[x.r] || '')); }).join('') + '</div></div>' +
        '<b title="Escalas">' + p.evs.length + '</b></div>';
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Ninguém escalado ainda.</div></div>';
    if (lid && vazios.length) h += '<div class="g-card"><b>Eventos sem ninguém escalado</b><div class="mn-pan">' + vazios.map(function (e) { return chip(e, diaMes(e.inicio) + ' · ' + (e.nome || ''), 'var(--g-danger)', 'Sem escala'); }).join('') + '</div></div>';
    if (lid && Array.isArray(S.membros[m.id])) {
      var fora = S.membros[m.id].filter(function (x) { return x.status === 'active' && !pes[x.pessoaId]; });
      if (fora.length) h += '<div class="g-card"><b>Sem escala nestes eventos (' + fora.length + ')</b><div class="sb">' + fora.map(function (x) { return esc(x.nome); }).join(' · ') + '</div></div>';
    }
    return h;
  }
  /* MIN-17 (CAL-1A): Agenda do ministério em calendário */
  function hhmm(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2); }
  function cultosIgreja() { var g = G(), db = {}; try { db = (g.db && g.db()) || {}; } catch (e) { db = {}; } return (db.eventos || []).filter(function (x) { return !x.deleted && x.data; }); }
  function calMinisterio(m, lid, ev) {
    return window.G2_CAL.html('min-' + m.id, function () {
      var itens = ev.map(function (e) {
        var a = acaoEvento(m, lid, e);
        return { id: e.id, titulo: e.nome || m.nome, data: dia(e.inicio), ini: hhmm(e.inicio), fim: hhmm(e.fim), camada: 'min', cor: 'var(--g-lavender)', tipo: m.nome, local: e.local || '',
          cancelado: e.status === 'cancelled', icone: e.travado ? '🔒' : '', sub: (e.cultoId ? 'acompanha: ' + (e.cultoNome || 'culto') : 'evento próprio') + (e.local ? ' · ' + e.local : ''),
          attrs: a ? 'data-m="' + a + '" data-v="' + esc(e.id) + '"' : 'data-m="calInfoEv" data-v="' + esc(e.id) + '"',
          movel: a === 'ajustarEv' && !e.cultoId,   // CAL-1C: só quem edita (líder), sem trava, não encerrado/cancelado; evento do culto acompanha o culto
          notaMover: (e.visibilidade === 'church' && e.aprovacao === 'approved' ? 'Ele está aprovado para a igreja toda: ao mudar o horário, volta para aprovação (a não ser que você seja quem aprova). ' : '') + 'O banco confere se o local está livre.' };
      });
      cultosIgreja().forEach(function (c) {
        itens.push({ id: 'c-' + c.id, titulo: c.titulo || 'Culto', data: c.data, ini: c.inicio || '', fim: c.fim || '', camada: 'igreja', cor: 'var(--g-muted)', cinza: true, tipo: c.tipo || 'Culto', local: c.local || '',
          sub: (c.tipo || 'Culto') + ' da igreja · consulta', attrs: 'data-m="calCulto" data-v="' + esc(c.id) + '"' });
      });
      return { itens: itens, camadas: [{ id: 'min', nome: m.nome, cor: 'var(--g-lavender)', rotulo: lid ? 'edita' : 'vê' }, { id: 'igreja', nome: 'Cultos da igreja', cor: 'var(--g-muted)', rotulo: 'consulta' }] };
    }, {
      nomeArquivo: 'ministerio-' + String(m.nome || '').toLowerCase().replace(/[^a-z0-9]+/g, '-'),
      novoAttrs: lid && m.status === 'active' ? 'data-m="novoEv"' : '', novoRotulo: 'Evento do ministério',
      onMover: function (it, novo) { return moverEv(m, it.id, novo); },   // CAL-1C
      notaCamadas: 'Os cultos aparecem em cinza, só para consulta: servem para encaixar ensaio, sala e escala.',
      legenda: '<span>cinza = culto da igreja (só consulta)</span><span>🔒 travado</span><span>riscado = cancelado</span>'
    });
  }
  function calCulto(id) {
    var c = cultosIgreja().filter(function (x) { return x.id === id; })[0]; if (!c) return;
    var g = G(), pd = function (k) { try { return !!(g.pode && g.pode(k)); } catch (e) { return false; } };
    var temCultos = pd('eventos') || pd('financeiro') || pd('recados') || pd('relFin') || pd('cultoValores') || pd('cultoValoresVer');   // CULTO-FIN-1
    var d = new Date(c.data + 'T12:00:00');
    modal('<div class="g-card"><div class="g-card__head" style="margin-bottom:0"><div style="min-width:0"><div class="g-eyebrow">' + esc(String(c.tipo || 'Culto').toUpperCase()) + ' DA IGREJA · ' + SEMANA[d.getDay()].toUpperCase() + ', ' + esc(c.data.split('-').reverse().join('/')) +
      (c.inicio ? ' · ' + esc(c.inicio) + (c.fim ? '–' + esc(c.fim) : '') : '') + '</div><h3 class="g-h3" style="margin:4px 0 0">' + esc(c.titulo) + '</h3></div>' + pill('consulta', 'var(--g-muted)') + '</div>' +
      '<div class="g-card__body">' + (c.local ? '<b>Local:</b> ' + esc(c.local) + '<br>' : '') + (c.pregador ? '<b>Pregador:</b> ' + esc(c.pregador) + '<br>' : '') +
      '<span class="g-muted">Na Agenda do ministério os cultos são só consulta. Quem cuida do culto é quem tem a permissão de eventos, em Cultos e eventos.</span></div>' +
      (temCultos ? '<div class="g-actions"><button class="g-btn g-btn--outline g-btn--sm" data-m="calIrCultos" data-v="' + esc(c.data) + '">Abrir em Cultos e eventos</button></div>' : '') + '</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function calInfoEv(id) {
    var l = S.eventos[S.atual], e = Array.isArray(l) && l.filter(function (x) { return x.id === id; })[0], m = minAtual(); if (!e || !m) return;
    var s = ST_EV[e.status] || [e.status, 'var(--g-muted)'];
    modal('<div class="g-card"><div class="g-card__head" style="margin-bottom:0"><div style="min-width:0"><div class="g-eyebrow">' + esc(String(m.nome).toUpperCase()) + ' · ' + esc(dataBr(e.inicio)) + ' · ' + esc(horaBr(e.inicio)) + (e.fim ? '–' + esc(horaBr(e.fim)) : '') + '</div>' +
      '<h3 class="g-h3" style="margin:4px 0 0">' + (e.travado ? '🔒 ' : '') + esc(e.nome) + '</h3></div>' + pill(s[0], s[1]) + '</div><div class="g-card__body">' + (e.local ? '<b>Local:</b> ' + esc(e.local) + '<br>' : '') +
      (e.cultoId ? '<b>Acompanha:</b> ' + esc(e.cultoNome || 'culto') + '<br>' : '<b>Evento próprio do ministério</b><br>') + (e.status === 'cancelled' && e.motivoCancelamento ? '<b>Motivo:</b> ' + esc(e.motivoCancelamento) : '') + '</div></div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }

  /* MIN-11 (PERFIS_2): perfis da equipe neste ministério */
  function carregarPerfisEq(id) {
    if (!id || S.perfisEq[id] !== undefined) return;
    S.perfisEq[id] = 'carregando';
    rpc('v39_ministry_team_profiles', { p_church_id: S.igreja, p_ministry_id: id })
      .then(function (r) { S.perfisEq[id] = r || { pessoas: {}, disponiveis: [] }; })
      .catch(function () { S.perfisEq[id] = null; })   // banco sem PERFIS_2 ou sem permissão: a tela fica como antes
      .then(pintar);
  }
  function perfisDe(m, pid) { var pe = S.perfisEq[m.id]; return pe && typeof pe === 'object' && pe.pessoas ? pe.pessoas[pid] || null : null; }
  /* CAD-MIN-1: perfis padrão do ministério (o que a pessoa recebe ao ser liberada pelo cadastro: membro / líder).
     Master marca qualquer perfil; o líder, só os perfis de ministério (os da igreja toda aparecem travados). */
  S.padroes = S.padroes || {};
  function carregarPadroes(id, forcar) {
    if (!id || (!forcar && S.padroes[id] !== undefined)) return;
    S.padroes[id] = 'carregando';
    rpc('v39_ministry_default_profiles_get', { p_church_id: S.igreja, p_ministry_id: id })
      .then(function (r) { S.padroes[id] = r || null; })
      .catch(function () { S.padroes[id] = null; })   // banco sem CAD_MIN_1 ou sem permissão: o quadro não aparece
      .then(pintar);
  }
  function nomesPadrao(r, codes) {
    var nm = {}; (r.disponiveis || []).forEach(function (p) { nm[p.code] = p.name; });
    return (codes || []).map(function (c) { return esc(nm[c] || c); }).join(', ');
  }
  function cardPadroes(m) {
    var r = S.padroes[m.id];
    if (!r || typeof r !== 'object') return '';
    var mem = r.membros || [], lid = (r.lideres || []).filter(function (c) { return mem.indexOf(c) < 0; });
    return '<div class="g-card" style="padding:12px 14px;margin-bottom:10px"><div style="display:flex;justify-content:space-between;gap:10px;align-items:flex-start">' +
      '<div style="min-width:0"><div style="font-weight:800">Perfis padrão do ministério</div>' +
      '<div class="sb" style="margin-top:2px">Quem se cadastra dizendo que serve aqui já recebe, na liberação:</div>' +
      '<div class="sb" style="margin-top:4px">Membros: <b>' + (mem.length ? nomesPadrao(r, mem) : 'nenhum perfil') + '</b></div>' +
      '<div class="sb">Líderes, além desses: <b>' + (lid.length ? nomesPadrao(r, lid) : 'nenhum') + '</b></div></div>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-m="padroesMin">Configurar</button></div></div>';
  }
  function formPadroes() {
    var m = minAtual(), r = m && S.padroes[m.id]; if (!m || !r || typeof r !== 'object') return;
    var disp = r.disponiveis || [];
    var grupo = function (lado, marcados) {
      return disp.map(function (p) {
        var on = (marcados || []).indexOf(p.code) >= 0, trava = !p.editavel;
        return '<label style="display:flex;gap:10px;align-items:flex-start;padding:7px 0;border-top:1px solid var(--g-line);font-weight:600;cursor:' + (trava ? 'default' : 'pointer') + ';margin:0;' + (trava ? 'opacity:.6' : '') + '">' +
          '<input type="checkbox" data-pad="' + lado + '" value="' + esc(p.code) + '"' + (on ? ' checked' : '') + (trava ? ' disabled' : '') + ' style="width:20px;height:20px;flex:0 0 20px;margin:1px 0 0">' +
          '<span style="flex:1;font-size:14px">' + esc(p.name) + (p.escopo === 'church' || p.escopo === 'gc' ? '<br><span style="font-size:11.5px;color:var(--g-warning-ink);font-weight:500">vale na igreja toda' + (trava ? ' · só o master muda' : '') + '</span>' : '') + '</span></label>';
      }).join('');
    };
    modal('<h2 class="g-h2">Perfis padrão · ' + esc(m.nome) + '</h2><div class="ini-sub">Valem para os próximos cadastros liberados. Quem já está na equipe não muda. Acessos extras você dá pelo botão "Perfis" de cada pessoa.</div>' +
      '<div style="font-weight:700;margin:12px 0 4px">Para membros</div>' + grupo('m', r.membros) +
      '<div style="font-weight:700;margin:14px 0 4px">Para líderes <span style="font-weight:500;color:var(--g-muted)">(somam aos de membro)</span></div>' + grupo('l', r.lideres) +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarPadroes">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function salvarPadroes() {
    var m = minAtual(); if (!m) return;
    var pega = function (lado) { var l = []; document.querySelectorAll('#modal input[data-pad="' + lado + '"]').forEach(function (c) { if (c.checked && !c.disabled) l.push(c.value); }); return l; };
    rpc('v39_ministry_default_profiles_set', { p_church_id: S.igreja, p_ministry_id: m.id, p_membros: pega('m'), p_lideres: pega('l') })
      .then(function (r) { S.padroes[m.id] = r || null; fecharModal(); toast('Perfis padrão salvos ✓'); pintar(); })
      .catch(function (e) { toast(traduz(e), true); });
  }
  /* MIN-TELAS-1: equipe (a linha abre a pessoa) e tela única da pessoa. Mesmas RPCs e permissões de antes. */
  var MOTIVOS = ['Viagem', 'Saúde', 'Estudo', 'Outro'];
  function membroDe(pid) { var l = S.membros[S.atual]; return Array.isArray(l) && l.filter(function (x) { return x.pessoaId === pid; })[0] || null; }
  function podeAbrirPessoa(m, lid) { return !!(lid && m.status !== 'closed'); }
  function telaEquipe(m, lid) {
    var mb = S.membros[m.id], h = '';
    if ((lid || ehAdmin()) && m.status !== 'closed') carregarPerfisEq(m.id);   // MIN-15 (PERFIS_FIM_B): sem o quadro Perfis padrão (CAD-MIN-1)
    var incluir = lid && m.status !== 'closed' ? '<div class="gap"></div><button class="g-btn g-btn--primary g-btn-pc" style="width:100%" data-m="novoMembro">Incluir pessoa na equipe</button>' : '';
    if (!mb) return h + '<div class="g-empty">Carregando equipe…</div>';
    if (mb.erro) return h + '<div class="g-alert g-alert--danger">' + esc(mb.erro) + '</div>';
    if (!mb.length) return h + '<div class="g-card"><div class="g-empty">Ninguém na equipe ainda.</div></div>' + incluir;
    var temFun = (m.funcoes || []).length > 0, abre = podeAbrirPessoa(m, lid);
    var semFun = mb.filter(function (p) { return !(p.funcoes || []).length; }).length, paus = mb.filter(function (p) { return p.status === 'paused'; }).length;
    var chip = function (v, t) { return '<button type="button" data-m="filtroEq" data-v="' + v + '" class="' + ((S.fEq || '') === v ? 'on' : '') + '">' + t + '</button>'; };
    h += '<input type="search" id="mn-busca" class="mn-busca" data-mn-busca placeholder="Buscar na equipe" aria-label="Buscar na equipe" value="' + esc(S.qEq || '') + '">';
    if ((temFun && semFun) || paus) h += '<div class="mn-chips">' + chip('', 'Todos ' + mb.length) + (temFun && semFun ? chip('sem', 'Sem função ' + semFun) : '') + (paus ? chip('paus', 'Pausados ' + paus) : '') + '</div>';
    h += '<div class="g-card mn-equipe" style="padding:4px 16px">' + mb.map(function (p) {
      var fun = (p.funcoes || []).map(function (f) { return f.nome; }).join(', ');
      return '<div class="mn-pp' + (abre ? ' mn-pp--abre" role="button" tabindex="0" data-m="verPessoa" data-v="' + esc(p.pessoaId) + '"' : '"') +
        ' data-nome="' + esc(String(p.nome).toLowerCase()) + '" data-semf="' + (fun ? '' : '1') + '" data-paus="' + (p.status === 'paused' ? '1' : '') + '"' + (linhaVisivel(p) ? '' : ' hidden') + '>' +
        '<span class="mn-av" aria-hidden="true">' + esc(iniciais(p.nome)) + '</span><div class="info"><div class="nm">' + esc(p.nome) + '</div>' +
        '<div class="sb">' + (fun ? esc(fun) : 'sem função definida') + '</div></div>' +
        (abre ? '<span class="mn-chev" aria-hidden="true">›</span>' : '') + '</div>';
    }).join('') + '</div>';
    return h + incluir;
  }
  function linhaVisivel(p) {
    var q = String(S.qEq || '').trim().toLowerCase(), f = S.fEq || '';
    if (q && String(p.nome).toLowerCase().indexOf(q) < 0) return false;
    return !(f === 'sem' && (p.funcoes || []).length) && !(f === 'paus' && p.status !== 'paused');
  }
  function filtrarEquipe() {   // esconde linhas sem repintar (o campo de busca não perde o foco)
    var l = S.membros[S.atual]; if (!Array.isArray(l)) return;
    document.querySelectorAll('#g2min .mn-pp[data-nome]').forEach(function (el, i) { if (l[i]) el.hidden = !linhaVisivel(l[i]); });
  }
  function telefoneDe(m, pid) {
    var t = '', evs = (AG.resumo || {})[m.id];
    (Array.isArray(evs) ? evs : []).forEach(function (e) { (e.equipe || []).forEach(function (x) { if (x.pessoaId === pid && x.whatsapp) t = x.whatsapp; }); });
    if (!t) { var g = G(), l = []; try { l = (g.pessoas && g.pessoas()) || []; } catch (e) { l = []; } l.forEach(function (x) { if (x.id === pid) t = x.whatsapp || x.telefone || x.celular || t; }); }
    return String(t || '').replace(/\D/g, '');
  }
  function telaPessoa(m, lid, p) {
    var ativo = m.status === 'active', pausa = p.status === 'paused', x = perfisDe(m, p.pessoaId), pe = S.perfisEq[m.id];
    var tel = telefoneDe(m, p.pessoaId), tem = {}; (p.funcoes || []).forEach(function (f) { tem[f.id] = true; });
    var dias = window.G2_MINESC && G2_MINESC.diasDe ? G2_MINESC.diasDe(m, p.pessoaId) : null;
    var linha = function (titulo, sub, attr) { return '<div class="mn-pp' + (attr ? ' mn-pp--abre" role="button" tabindex="0" ' + attr : '"') + '><div class="info"><div class="nm">' + titulo + '</div><div class="sb">' + sub + '</div></div>' + (attr ? '<span class="mn-chev" aria-hidden="true">›</span>' : '') + '</div>'; };
    var h = '<div class="mn-top"><button class="g-btn g-btn--outline g-btn--sm" data-m="verEquipe">‹ Equipe</button></div>' +
      '<div class="mn-quem"><span class="mn-av mn-av--lg" aria-hidden="true">' + esc(iniciais(p.nome)) + '</span><div><div class="mn-quem__nm">' + esc(p.nome) + '</div><div class="sb">' + esc(TIPO[p.tipo] || p.tipo) + ' · ' + (pausa ? 'pausado' : 'ativo') + (p.temLogin ? '' : ' · sem acesso ao app') + '</div></div></div>' +
      (pausa && p.motivoPausa ? '<div class="g-alert g-alert--warning">Pausa: ' + esc(p.motivoPausa) + '</div>' : '');
    var bts = (tel ? '<a class="g-btn g-btn--outline" href="https://wa.me/' + (tel.length <= 11 ? '55' : '') + tel + '" target="_blank" rel="noopener">WhatsApp</a>' : '') +
      (ativo && !pausa && p.temLogin ? '<button class="g-btn g-btn--outline" data-m="abaMin" data-v="agenda">Escalar</button>' : '');
    if (bts) h += '<div class="mn-2">' + bts + '</div>';
    h += '<div class="mn-sec">Funções na escala</div>' + ((m.funcoes || []).length ? '<div class="ini-sub" style="margin:-4px 0 8px">Toque para marcar ou desmarcar. Salva na hora.</div>' : '');
    h += (m.funcoes || []).length ? '<div class="mn-chips">' + (m.funcoes || []).map(function (f) {
      return '<button type="button" data-m="funcaoPessoa" data-v="' + esc(f.id) + '" class="' + (tem[f.id] ? 'on' : '') + '" aria-pressed="' + !!tem[f.id] + '">' + funIcone(f.nome) + esc(f.nome) + '</button>'; }).join('') + '</div>'
      : '<div class="ini-sub">Cadastre as funções em Mais › Funções para marcar aqui.</div>';
    if ((p.funcoes || []).length > 1) h += '<div class="ini-sub" style="margin:10px 0 6px">Função principal (já vem escolhida na escala)</div><div class="mn-chips">' + p.funcoes.map(function (f, i) {
      var on = p.principalId ? p.principalId === f.id : i === 0;
      return '<button type="button" data-m="funcaoPrincipal" data-v="' + esc(f.id) + '" class="' + (on ? 'on' : '') + '" aria-pressed="' + on + '">' + funIcone(f.nome) + esc(f.nome) + '</button>'; }).join('') + '</div>';
    if (dias !== null || (window.G2_ESCAUTO && ativo)) {
      h += '<div class="mn-sec">Disponibilidade</div><div class="g-card" style="padding:0 16px">';
      if (dias !== null) h += linha(dias.length ? 'Não pode em ' + dias.map(function (d) { return d.dia.slice(8, 10) + '/' + d.dia.slice(5, 7); }).join(', ') : 'Nenhum dia marcado',
        dias.map(function (d) { return d.motivo; }).filter(Boolean).map(esc).join(' · ') || 'Dias informados pela própria pessoa', '');
      if (window.G2_ESCAUTO && ativo) h += linha('Restrições da escala', G2_ESCAUTO.info(m, 'regras', p.pessoaId) || 'Nenhuma', 'data-ea="regra" data-v="' + esc(p.pessoaId) + '"');
      h += '</div>';
    }
    h += '<div class="mn-sec">No ministério</div><div class="g-card" style="padding:0 16px">' + linha('Papel', esc(TIPO[p.tipo] || p.tipo), 'data-m="papelMembro"') +
      (x && !x.eu && (x.perfis.length || (pe && (pe.disponiveis || []).length)) ? linha('Perfis de acesso', x.perfis.length ? x.perfis.map(function (f) { return esc(f.name); }).join(', ') : 'Nenhum neste ministério', 'data-m="perfisMembro" data-v="' + esc(p.pessoaId) + '"') : '') + '</div>';
    var retirar = p.pessoaId !== m.liderId && p.pessoaId !== m.auxiliarId;
    h += '<div class="mn-2">' + (pausa ? '<button class="g-btn g-btn--primary" data-m="reativarMembro">Reativar</button>' : '<button class="g-btn g-btn--outline" data-m="pausarMembro">Pausar</button>') +
      (retirar ? '<button class="g-btn g-btn--outline" style="color:var(--g-danger)" data-m="retirarMembro" data-v="' + esc(p.pessoaId) + '">Retirar</button>' : '') + '</div>';
    return h;
  }
  /* grava o vínculo mantendo tudo o que não foi mudado (mesma RPC do formulário) */
  function gravarMembro(p, muda, aviso) {
    var d = { ministerioId: S.atual, pessoaId: p.pessoaId, tipo: muda.tipo || p.tipo, funcoes: muda.funcoes || (p.funcoes || []).map(function (f) { return f.id; }),
              status: muda.status || p.status, motivo: 'motivo' in muda ? muda.motivo : (p.status === 'paused' ? p.motivoPausa || 'Pausado' : null) };
    if (S.salvandoMb) return; S.salvandoMb = true;
    var id = S.atual;
    rpc('v39_min_member_set', { p: d }).then(function () { fecharModal(); toast(aviso); return rpc('v39_min_members', { p_ministry_id: id, p_incluir_encerrados: false }).then(function (r) { S.membros[id] = r || []; }); })
      .catch(function (e) { toast(traduz(e), true); }).then(function () { S.salvandoMb = false; pintar(); });
  }
  function alternarFuncao(fid) {
    var p = membroDe(S.pessoa), m = minAtual(); if (!p || !m) return;
    var ids = (p.funcoes || []).map(function (f) { return f.id; }), i = ids.indexOf(fid);
    if (i < 0) ids.push(fid); else ids.splice(i, 1);
    gravarMembro(p, { funcoes: ids }, i < 0 ? 'Função marcada ✓' : 'Função desmarcada ✓');
  }
  function formPapel() {
    var p = membroDe(S.pessoa); if (!p) return;
    modal('<h2 class="g-h2">Papel de ' + esc(p.nome) + '</h2><select id="mn-tipo">' + opcoesTipo(p.tipo) + '</select>' + '<div class="sb mm-coord"' + (p.tipo === 'coordinator' ? '' : ' hidden') + '>O coordenador tem as mesmas funções do líder neste ministério.</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarPapel">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function formPausar() {
    var p = membroDe(S.pessoa), m = minAtual(); if (!p || !m) return;
    S.motivoPausar = '';
    modal('<h2 class="g-h2">Pausar ' + esc(p.nome) + '</h2><div class="ini-sub">Não entra em escalas até você reativar. O histórico fica.' + (m.tipo === 'kids' ? ' <b>No Kids, sai das escalas dos próximos cultos.</b>' : '') + '</div>' +
      '<label>Motivo *</label><div class="mn-chips">' + MOTIVOS.map(function (t) { return '<button type="button" data-m="motivoPausar" data-v="' + t + '">' + t + '</button>'; }).join('') + '</div>' +
      '<input id="mn-motivo" maxlength="300" placeholder="Escreva o motivo" hidden>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="confirmarPausar">Pausar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }

  function telaFuncoes(m) {
    var f = m.funcoes || [], h = '';
    if (m.status !== 'closed') h += '<button class="g-btn g-btn--outline" data-m="novaFuncao">+ Nova função</button><div class="gap"></div>';
    if (!f.length) return h + '<div class="g-card"><div class="g-empty">Nenhuma função. Ex.: Professor, Auxiliar, Recepção.</div></div>';
    return h + '<div class="g-card" style="padding:4px 16px">' + f.map(function (x) {
      return '<div class="mn-pp"><div class="info"><div class="nm">' + esc(x.nome) + (x.lideranca ? ' ' + pill('Liderança', 'var(--g-lavender-ink)') : '') + (x.ativo ? '' : ' ' + pill('Inativa', 'var(--g-muted)')) + '</div>' +
        (x.descricao ? '<div class="sb">' + esc(x.descricao) + '</div>' : '') + (window.G2_ESCAUTO ? G2_ESCAUTO.info(m, 'funcoes', x.id) : '') + '</div>' +
        (m.status !== 'closed' ? '<button class="g-btn g-btn--outline g-btn--sm" data-m="editarFuncao" data-v="' + esc(x.id) + '">Editar</button>' : '') + '</div>';
    }).join('') + '</div>';
  }

  /* MIN-APP-1: lateral da agenda (próximo evento + números) e detalhe do evento em abas */
  function hubLado(m) {
    var ev = S.eventos[m.id]; if (!Array.isArray(ev)) return '';
    var hj = dia(new Date().toISOString());
    var prox = ev.filter(function (e) { return dia(e.inicio) >= hj && e.status !== 'cancelled'; }), n = prox[0];
    if (!n) return '';
    var rs = AG.resumo[m.id] && AG.resumo[m.id][n.id], d = new Date(n.inicio);
    var kp = function (v, r) { return '<div class="mn-kpi"><b>' + esc(v) + '</b><span>' + esc(r) + '</span></div>'; };
    return '<div class="mn-next"><div class="mn-next__eb">Próximo evento · ' + esc(relativo(n.inicio)) + '</div><div class="mn-next__nm">' + esc(n.nome) + '</div>' +
      '<div class="mn-next__s">' + SEMANA[d.getDay()] + ' · ' + esc(horaBr(n.inicio)) + (n.fim ? '–' + esc(horaBr(n.fim)) : '') + (n.local ? ' · ' + esc(n.local) : '') + '</div>' +
      '<button class="g-btn g-btn--primary" data-m="abrirEv" data-v="' + esc(n.id) + '">Ver detalhes</button></div>' +
      '<div class="mn-kpis">' + kp(m.membrosAtivos || 0, 'Equipe') + kp(prox.length, 'Próximos') + (rs && rs.total != null ? kp(rs.confirmados + '/' + rs.total, 'Confirmados') : '') + (rs && rs.salas != null ? kp(rs.salas, 'Salas') : '') + '</div>';
  }
  var RESP_TXT = { confirmed: 'Confirmado', pending: 'Aguardando resposta', declined: 'Não pode' };
  /* ESCALA-EV-1: minha presença no evento (mesmas respostas do card "Minhas escalas") */
  function minhaPresenca(m, e) {
    var l = window.G2_ESCALA && G2_ESCALA.minhas ? G2_ESCALA.minhas().filter(function (x) { return x.eventoId === e.id; }) : [];
    return l.map(function (x) {
      var tr = x.transferencia, ok = x.resposta === 'confirmed';
      return '<div class="g-card mn-pres"><div class="nm">' + (ok ? 'Presença confirmada' : x.resposta === 'declined' ? 'Você avisou que não pode' : 'Você está na escala') + '</div><div class="sb">' + esc(x.funcao) +
        (tr ? ' · troca pedida para ' + esc(tr.para) : '') + '</div>' + (tr ? '<button class="g-btn g-btn--outline g-btn--sm" data-e="mCancelarTroca" data-v="' + esc(tr.id) + '">Cancelar pedido de troca</button>' : '<div class="mn-2">' +
          (ok ? '' : '<button class="g-btn g-btn--primary" data-e="mConfirmar" data-v="' + esc(x.staffId) + '">Confirmo</button>') +
          (x.resposta === 'declined' ? '' : '<button class="g-btn g-btn--outline" data-e="mNaoPosso" data-v="' + esc(x.staffId) + '">Não posso</button>') +
          (x.podeTrocar ? '<button class="g-btn g-btn--outline" data-e="mTransferir" data-v="' + esc(x.staffId) + '">Passar para outro</button>' : '') + '</div>') + '</div>';
    }).join('');
  }
  function linhaEv(q, sub) {
    var u = AG.fotos[q.pessoaId];
    return '<div class="mn-pp"><span class="mn-av"' + (u ? ' style="background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')"' : '') + '>' + (u ? '' : esc(iniciais(q.nome))) + '</span><div class="info"><div class="nm">' + esc(q.nome) +
      (q.eu ? ' ' + pill('Você', 'var(--g-lavender-ink)') : '') + '</div><div class="sb">' + sub + '</div></div>' + (q.rascunho ? pill('Rascunho', 'var(--g-muted)') : pill(RESP_TXT[q.resposta] || '', COR_RESP[q.resposta] || 'var(--g-muted)')) + '</div>';
  }
  function abaEscalaEv(m, e, rs, acao) {
    var l = (rs && rs.escalados) || [];
    var rasc = l.filter(function (q) { return q.rascunho; }).length;
    var avisoRasc = rasc ? '<div class="g-alert g-alert--warning">Escala em rascunho: ' + rasc + (rasc > 1 ? ' pessoas ainda não foram avisadas.' : ' pessoa ainda não foi avisada.') + ' Só a liderança vê. Para avisar, use "Publicar e avisar" em Ajustar a escala.</div>' : '';
    if (!l.length) return '<div class="g-card">' + (linhaEscala(m, e) || '<div class="g-empty">Ninguém escalado ainda.</div>') + '</div>';
    var fun = {}, pes = {}, ordem = [];
    l.forEach(function (q) { var f = q.funcao || q.sala || 'Sem função'; (fun[f] = fun[f] || []).push(q); if (!pes[q.pessoaId]) { pes[q.pessoaId] = []; ordem.push(q); } pes[q.pessoaId].push(f); });
    var vagas = m.tipo === 'kids' ? [] : (m.funcoes || []).map(function (f) { return f.nome; }).filter(function (n) { return !fun[n]; });
    // MIN-33: quem monta a escala começa vendo por função (como no mockup) e troca tocando na linha
    var troca = acao === 'ajustarEv' && m.tipo !== 'kids' && !!(window.G2_MINESC && G2_MINESC.trocarFuncao);
    var nomes = Object.keys(fun), porFun = S.evVer ? S.evVer === 'f' : troca;
    var toca = function (pid, f) { return ' mn-pp--abre" role="button" tabindex="0" data-x="trocarFun" data-v="' + esc([e.id, pid, f].join('|')) + '"'; };
    var chip = function (v, t) { return '<button type="button" data-m="verEscala" data-v="' + v + '" class="' + ((porFun ? 'f' : 'm') === v ? 'on' : '') + '">' + t + '</button>'; };
    var h = avisoRasc + '<div class="mn-chips">' + chip('m', 'Membros ' + ordem.length) + chip('f', 'Funções ' + (nomes.length + vagas.length)) + '</div><div class="g-card" style="padding:4px 16px">';
    if (porFun && troca) h += nomes.map(function (f) {
      return fun[f].map(function (q) { return '<div class="mn-pp' + toca(q.pessoaId, f) + '><div class="info"><div class="nm">' + funIcone(f) + esc(f) + '</div><div class="sb">' + esc(q.nome) + ' · ' + esc(q.rascunho ? 'rascunho' : (RESP_TXT[q.resposta] || '').toLowerCase()) + '</div></div><span class="mn-chev" aria-hidden="true">›</span></div>'; }).join('');
    }).join('') + vagas.map(function (f) {
      return '<div class="mn-pp' + toca('', f) + '><div class="info"><div class="nm">' + funIcone(f) + esc(f) + ' · vago</div><div class="sb">Tocar para escolher quem</div></div><span class="mn-chev" aria-hidden="true">›</span></div>';
    }).join('');
    else if (!porFun) h += ordem.map(function (q) { return linhaEv(q, esc(pes[q.pessoaId].join(', '))); }).join('');
    else h += nomes.map(function (f) { return '<div class="mn-sec">' + (m.tipo === 'kids' ? '' : funIcone(f)) + esc(f) + '</div>' + fun[f].map(function (q) { return linhaEv(q, ''); }).join(''); }).join('') +
      vagas.map(function (f) {
        var pode = acao === 'ajustarEv';
        return '<div class="mn-pp' + (pode ? ' mn-pp--abre" role="button" tabindex="0" data-m="' + (m.tipo === 'kids' ? 'ajustarEv' : 'escalar') + '" data-v="' + esc(e.id) + '"' : '"') + '><div class="info"><div class="nm">' + esc(f) + '</div><div class="sb">Sem ninguém escalado</div></div>' + (pode ? '<span class="mn-chev" aria-hidden="true">›</span>' : '') + '</div>';
      }).join('');
    return h + '</div>';
  }
  /* arquivo .ics gerado no aparelho; nada é enviado */
  function agendaCel(id) {
    var m = minAtual(), e = m && (S.eventos[m.id] || []).filter(function (x) { return x.id === id; })[0]; if (!e) return;
    var dt = function (d) { return new Date(d).toISOString().replace(/[-:]|\.\d{3}/g, ''); }, tx = function (t) { return String(t || '').replace(/([\\;,])/g, '\\$1').replace(/\r?\n/g, '\\n'); };
    var ics = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//2Gather//PT-BR', 'BEGIN:VEVENT', 'UID:' + e.id + '@2gather', 'DTSTAMP:' + dt(Date.now()), 'DTSTART:' + dt(e.inicio),
      'DTEND:' + dt(e.fim || new Date(new Date(e.inicio).getTime() + 36e5)), 'SUMMARY:' + tx(e.nome + ' · ' + m.nome), 'LOCATION:' + tx(e.local), 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
    var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ics], { type: 'text/calendar;charset=utf-8' })); a.download = 'escala.ics';
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(function () { URL.revokeObjectURL(a.href); }, 4000);
  }

  // provisório: não há tipo "louvor" no cadastro; na fase 2 as abas viram configuração do ministério
  function ehLouvor(m) { return !!m && (m.usaRepertorio === undefined ? /louvor|m[uú]sica/i.test(m.nome || '') : !!m.usaRepertorio); }   // MIN-INICIO-1: vale a chave, não o nome
  function telaEvento(m, lid, e) {
    var s = ST_EV[e.status] || [e.status, 'var(--g-muted)'], d = new Date(e.inicio), acao = acaoEvento(m, lid, e), kids = m.tipo === 'kids';
    carregarResumo(m);
    var rs = AG.resumo[m.id] && AG.resumo[m.id][e.id];
    var abas = [['d', 'Detalhes'], ['e', 'Escala' + (rs && rs.total != null ? ' ' + rs.confirmados + '/' + rs.total : '')]];   // ESCALA-EV-1: mesmo layout em todos; abas extras por ministério entram aqui
    if (kids) abas.push(['s', 'Salas' + (rs && rs.salas != null ? ' ' + rs.salas : '')]);
    else if (ehLouvor(m) && window.G2_REP) {   // MUS-EV-1
      var nm = G2_REP.total(m, e.id); abas.splice(1, 0, ['m', 'Músicas' + (nm != null ? ' ' + nm : '')]); abas.push(['r', 'Roteiro']); }
    else if (!ehLouvor(m)) abas.push(['l', 'Local']);   // ESCALA-EV-1: "Local" nos demais (Kids tem Salas; Louvor terá Músicas e Roteiro)
    if (!abas.some(function (a) { return a[0] === S.evTab; })) S.evTab = 'd';
    var h = '<button class="g-btn g-btn--outline g-btn--sm" data-m="fecharEv" style="margin-bottom:8px">‹ Agenda · ' + esc(m.nome) + '</button>' +
      '<div class="g-eyebrow">' + SEMANA[d.getDay()] + ' · ' + esc(horaBr(e.inicio)) + ' · ' + d.getDate() + ' ' + MESES[d.getMonth()].toLowerCase() + ' ' + d.getFullYear() + '</div>' +
      '<div class="h-page" style="font:800 28px/34px var(--g-font-display);color:var(--g-ink);letter-spacing:-.02em">' + (e.travado ? '🔒 ' : '') + esc(e.nome) + '</div>' +
      '<div class="ini-sub">' + esc(relativo(e.inicio)) + ' · ' + esc(m.nome) + ' ' + pill(s[0], s[1]) + '</div>' +
      '<div class="mn-seg">' + abas.map(function (a) { return '<button data-m="abaEv" data-v="' + a[0] + '" class="' + (S.evTab === a[0] ? 'on' : '') + '">' + esc(a[1]) + '</button>'; }).join('') + '</div>';
    if (S.evTab === 'd') {
      var r = e.resumo || null, kv = function (t, sb) { return '<div class="mn-kv"><div><b>' + t + '</b>' + (sb ? '<span>' + sb + '</span>' : '') + '</div></div>'; };
      h += minhaPresenca(m, e);
      if (window.G2_EVX) h += G2_EVX.detalhes(m, e, rs);   // EVT-1: horário e equipe, minha agenda, histórico e comentários
      h += '<div class="g-card" style="padding:4px 16px">' + kv('Situação: ' + esc(s[0]), '') +
        (e.local ? kv(esc(e.local), '') : '') + kv(e.cultoId ? 'Acompanha: ' + esc(e.cultoNome || 'culto') : 'Evento próprio', '') +
        (window.G2_LOC ? '<div class="mn-kv"><div>' + G2_LOC.seloAprovacao(e) + '</div></div>' : '') +
        (e.status === 'cancelled' && e.motivoCancelamento ? kv('Cancelado', 'Motivo: ' + esc(e.motivoCancelamento)) : '') +
        (r && (r.presentes != null || r.dizimo || r.oferta || r.outras) ? kv((r.presentes != null ? r.presentes + ' presentes' : 'Resumo'), (r.dizimo ? 'dízimos ' + moeda(r.dizimo) : '') + (r.oferta ? ' · ofertas ' + moeda(r.oferta) : '') + (r.outras ? ' · outras ' + moeda(r.outras) : '')) : '') +
        (rs && rs.trocas ? kv(rs.trocas + ' troca(s) em andamento', '') : '') + '</div>';
      if (!window.G2_EVX) h += '<button class="g-btn g-btn--outline" style="width:100%;margin-bottom:8px" data-m="agendaCel" data-v="' + esc(e.id) + '">Adicionar à minha agenda</button>';
      if (rs && rs.semResposta24h) h += '<div class="g-alert g-alert--danger">Há pessoas sem resposta e o evento é em menos de 24 h.</div>';
      if (acao === 'ajustarEv' && !kids && window.G2_MINESC) h += '<button class="g-btn g-btn--primary" data-m="escalar" data-v="' + esc(e.id) + '">Ajustar a escala</button><div class="gap"></div><button class="g-btn g-btn--outline" data-m="ajustarEv" data-v="' + esc(e.id) + '">' + (e.cultoId ? 'Ajustar' : 'Editar') + ' evento</button>';
      else if (acao) h += '<button class="g-btn g-btn--primary" data-m="' + acao + '" data-v="' + esc(e.id) + '">' + (acao === 'ajustarEv' ? (e.cultoId ? 'Ajustar' : 'Editar') + (kids ? ' salas e escala' : ' escala') : 'Salas e escala') + '</button>';
    } else if (S.evTab === 'e') {
      h += abaEscalaEv(m, e, rs, acao);
      if (!kids && acao === 'ajustarEv') h += '<button class="g-btn g-btn--outline" data-m="escalar" data-v="' + esc(e.id) + '">+ Escalar pessoa</button>';
      if (!kids && acao === 'ajustarEv' && window.G2_EVX) h += G2_EVX.lembrar(m, e, rs);
    } else if (S.evTab === 'm') {
      h += G2_REP.evento(m, e);
    } else if (S.evTab === 'r') {
      h += G2_REP.roteiro(m, e);
    } else if (S.evTab === 'l' && window.G2_EVX) {
      h += G2_EVX.local(m, e);
    } else if (S.evTab === 'l') {
      h += '<div class="g-card">' + (e.local ? '<div class="nm">' + esc(e.local) + '</div>' : '<div class="g-empty">Local ainda não informado.</div>') +
        (window.G2_LOC ? '<div style="margin-top:8px">' + G2_LOC.seloAprovacao(e) + '</div>' : '') + '</div>';
      if (acao === 'ajustarEv') h += '<button class="g-btn g-btn--outline" style="width:100%" data-m="ajustarEv" data-v="' + esc(e.id) + '">' + (e.local ? 'Trocar o local' : 'Informar o local') + '</button>';
    } else {
      if (window.G2_EVX) h += G2_EVX.salas(m, e, rs);
      if (!window.G2_EVX || (rs && rs.salas)) h += '<div class="g-card">' + (rs && rs.salas ? '<div class="nm">' + rs.salas + ' sala(s) aberta(s)</div>' + (rs.salasSemProfessor ? '<div class="g-alert g-alert--danger" style="margin-top:8px">' + rs.salasSemProfessor + ' sala(s) sem professor.</div>' : '<div class="sb">Todas as salas têm professor.</div>') : '<div class="g-empty">Salas ainda não montadas.</div>') + '</div>';
      if (acao) h += '<button class="g-btn g-btn--outline" data-m="' + (window.G2_KIDS ? 'verSalasEv' : acao) + '" data-v="' + esc(e.id) + '">Abrir salas e escala</button>';
    }
    return h;
  }

  function pintar() {
    var el = $('g2min');
    if (!el || String(cfg().aba || '') !== 'ministerios') return;
    el.innerHTML = corpo();
  }
  function montar() {
    resetSeTrocouIgreja();
    pintar();
    if (S.lista === null) carregarLista(false);
    else if (S.atual) carregarDetalhe(S.atual, false);
  }

  /* ───────── formulários (modal do app) ───────── */
  function campoPessoa(id, rotulo, atualId, atualNome) {
    return '<label>' + rotulo + '</label><input type="hidden" id="' + id + '" value="' + esc(atualId || '') + '">' +
      '<div id="' + id + '-nome" class="sb" style="margin:2px 0 6px">' + (atualNome ? 'Selecionado: <b>' + esc(atualNome) + '</b> <a href="#" data-m="limparPessoa" data-v="' + id + '">trocar</a>' : 'Nenhuma pessoa selecionada') + '</div>' +
      '<input id="' + id + '-q" data-busca-pessoa="' + id + '" placeholder="Digite parte do nome para buscar" autocomplete="off">' +
      '<div id="' + id + '-res"></div>';
  }
  function temChaveMusica() { return (S.lista || []).some(function (x) { return x.usaRepertorio !== undefined; }); }
  function camposMusica(m) {   // MIN-INICIO-1
    if (!temChaveMusica()) return '';
    var fontes = (S.lista || []).filter(function (x) { return x.usaRepertorio && !x.repertorioDe && x.id !== m.id && x.status !== 'closed'; });
    var sel = m.repertorioDe || (!m.id && fontes[0] ? fontes[0].id : '');
    return '<label><input type="checkbox" id="mn-musica"' + (m.usaRepertorio ? ' checked' : '') + ' style="width:auto;margin-right:6px">Ministério de música (liga Repertório e músicas na escala, com qualquer nome)</label>' +
      (fontes.length ? '<label>Lista de músicas (se for de música)</label><select id="mn-lista">' + fontes.map(function (x) {
        return '<option value="' + esc(x.id) + '"' + (sel === x.id ? ' selected' : '') + '>A mesma de ' + esc(x.nome) + '</option>'; }).join('') +
        '<option value=""' + (sel ? '' : ' selected') + '>Lista própria</option></select>' : '');
  }
  function formMin(m) {
    m = m || { tipo: 'kids', status: 'active', acompanhaCultos: true, idadeMax: 12 };
    var novo = !m.id, img = servidorTemImagens() && m.status !== 'closed';
    S.imgNova = null;
    if (!ehAdmin()) {   // MIN-3: líder/auxiliar troca logo e faixa; MIN-14: com podeDetalhes, também os detalhes
      var det = podeDetalhes(m);
      modal('<h2 class="g-h2">Editar ministério · ' + esc(m.nome) + '</h2>' +
        '<div class="ini-sub">Nome, líder, auxiliar e situação são alterados pelo pastor ou master.</div>' +
        (det ? camposDetalhes(m) : '') + (temImagens(m) && m.status !== 'closed' ? blocoImagens(m) : '') +
        '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarMin" data-v="' + esc(m.id) + '">Salvar</button>' +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
      return;
    }
    modal('<h2 class="g-h2">' + (novo ? 'Novo ministério' : 'Editar ministério') + '</h2>' +
      '<div class="g-card"><h3 class="g-section-title">Identidade</h3><label>Nome *</label><input id="mn-nome" value="' + esc(m.nome) + '" placeholder="Ex.: Kids">' +
      '<div class="g2"><div><label>Tipo</label><select id="mn-tipo"><option value="kids"' + (m.tipo === 'kids' ? ' selected' : '') + '>Kids (crianças)</option><option value="general"' + (m.tipo !== 'kids' ? ' selected' : '') + '>Geral</option></select></div>' +
      '<div><label>Idade máxima (Kids)</label><input id="mn-idade" type="number" min="1" max="18" value="' + esc(m.idadeMax || '') + '"></div></div>' +
      '<label><input type="checkbox" id="mn-cultos"' + (m.acompanhaCultos ? ' checked' : '') + ' style="width:auto;margin-right:6px">Acompanha os cultos (cada culto gera um evento deste ministério)</label>' + camposMusica(m) +
      '</div><div class="g-card"><h3 class="g-section-title">Liderança</h3>' + campoPessoa('mn-lider', 'Líder', m.liderId, m.liderNome) +
      campoPessoa('mn-aux', 'Auxiliar (opcional)', m.auxiliarId, m.auxiliarNome) + '</div><div class="g-card"><h3 class="g-section-title">Sobre</h3>' +
      '<label>Descrição</label><input id="mn-desc" value="' + esc(m.descricao) + '">' +
      '<label>Propósito</label><input id="mn-prop" value="' + esc(m.proposito) + '" placeholder="Para que existe este ministério">' +   // MIN-14
      '<label>Observações</label><textarea id="mn-obs" rows="2">' + esc(m.obs) + '</textarea>' +
      '</div>' + (novo ? '' : '<div class="g-card"><h3 class="g-section-title">Situação</h3><div class="g2"><div><label>Situação</label><select id="mn-status">' +
        [['active', 'Ativo'], ['inactive', 'Inativo'], ['closed', 'Encerrado']].map(function (o) { return '<option value="' + o[0] + '"' + (m.status === o[0] ? ' selected' : '') + '>' + o[1] + '</option>'; }).join('') +
        '</select></div><div><label>Motivo (inativar/encerrar)</label><input id="mn-motivo"></div></div>' +
        '<div class="ini-sub" style="margin:4px 0">Inativar ou encerrar cancela os eventos futuros do ministério. Encerrado não volta.</div></div>') +
      (img ? '<div class="g-card"><h3 class="g-section-title">Imagens</h3>' + blocoImagens(m) + '</div>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarMin" data-v="' + esc(m.id || '') + '">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    S.busca = { q: '', res: [], sel: null, t: 0, ministerio: m.id || null };
  }
  function camposDetalhes(m) {   // MIN-14: o que o líder edita (MIN_PERM_2)
    return '<label>Descrição</label><input id="mn-desc" value="' + esc(m.descricao) + '">' +
      '<label>Propósito</label><input id="mn-prop" value="' + esc(m.proposito) + '" placeholder="Para que existe este ministério">' +
      '<label>Observações</label><textarea id="mn-obs" rows="2">' + esc(m.obs) + '</textarea>' +
      (m.tipo === 'kids' ? '<label>Idade máxima (Kids)</label><input id="mn-idade" type="number" min="1" max="18" value="' + esc(m.idadeMax || '') + '">' : '') +
      '<label><input type="checkbox" id="mn-cultos"' + (m.acompanhaCultos ? ' checked' : '') + ' style="width:auto;margin-right:6px">Acompanha os cultos (cada culto gera um evento deste ministério)</label>';
  }
  function travarBotao(sim) { var bt = document.querySelector('[data-m="salvarMin"]'); if (bt) { bt.disabled = sim; bt.textContent = sim ? 'Salvando…' : 'Salvar'; } }
  function salvarMin(id) {
    if (!ehAdmin()) {   // líder: imagens; MIN-14: e os detalhes, se pode
      var mm = (S.lista || []).filter(function (x) { return x.id === id; })[0];
      var d = null;
      if (podeDetalhes(mm) && $('mn-desc')) {
        d = { descricao: $('mn-desc').value.trim(), proposito: $('mn-prop').value.trim(), obs: $('mn-obs').value.trim(), acompanhaCultos: $('mn-cultos').checked };
        if ($('mn-idade')) {
          d.idadeMax = $('mn-idade').value ? Number($('mn-idade').value) : null;
          if (d.idadeMax != null && !(d.idadeMax >= 1 && d.idadeMax <= 18)) return toast('Idade máxima entre 1 e 18 anos.', true);
        }
      }
      travarBotao(true);
      var rd = null;
      return (d ? rpc('v39_min_details_save', { p_ministry_id: id, p: d }) : Promise.resolve(null)).then(function (r) {
        rd = r;
        return (temImagens(mm) ? enviarImagensPendentes(id) : Promise.resolve(0)).catch(function (e) { toast((d ? 'Os detalhes foram salvos, mas a imagem não: ' : '') + erroImg(e), true); return 0; });
      }).then(function (n) {
        fecharModal();
        var t = rd ? 'Ministério salvo.' : (n ? 'Imagens salvas.' : '');
        if (rd && rd.eventosCriados) t += ' ' + rd.eventosCriados + ' evento(s) criado(s) a partir dos cultos.';
        if (t) toast(t);
        if (rd) delete S.eventos[id];
        return carregarLista(true).then(function () { if (S.atual) carregarDetalhe(S.atual, true); });
      }, function (e) { travarBotao(false); toast(traduz(e), true); });
    }
    var p = { id: id || null, nome: $('mn-nome').value.trim(), tipo: $('mn-tipo').value, acompanhaCultos: $('mn-cultos').checked,
              idadeMax: $('mn-idade').value || null, liderId: $('mn-lider').value || null, auxiliarId: $('mn-aux').value || null,
              descricao: $('mn-desc').value.trim() || null,
              proposito: $('mn-prop').value.trim() || null, obs: $('mn-obs').value.trim() || null };   // MIN-14: não apaga mais propósito/observações
    if ($('mn-status')) { p.status = $('mn-status').value; p.motivo = $('mn-motivo').value.trim() || null; }
    if (!p.nome) return toast('Informe o nome do ministério.', true);
    if (p.tipo !== 'kids') p.idadeMax = p.idadeMax || null;
    var mus = null;
    if ($('mn-musica')) {
      var antes = (S.lista || []).filter(function (x) { return x.id === id; })[0] || {};
      var usa = $('mn-musica').checked, de = usa && $('mn-lista') ? $('mn-lista').value || null : null;
      if (usa !== !!antes.usaRepertorio || (usa && de !== (antes.repertorioDe || null))) mus = { musica: usa, listaDe: de };
    }
    travarBotao(true);
    var res = null;
    rpc('v39_min_save', { p: p }).then(function (r) {
      res = r || {};
      var chave = mus && res.status !== 'closed' ? rpc('v39_min_music_set', { p: { id: res.id, musica: mus.musica, listaDe: mus.listaDe } }).catch(function (e) { toast('O ministério foi salvo, mas a lista de músicas não: ' + traduz(e), true); }) : Promise.resolve();
      return chave.then(function () {
      // imagens depois do cadastro (ministério novo já tem id); encerrado não grava imagem
      return (res.status === 'closed' ? Promise.resolve(0) : enviarImagensPendentes(res.id)).catch(function (e) { toast('O ministério foi salvo, mas a imagem não: ' + erroImg(e), true); return 0; });
      });
    }).then(function () {
      fecharModal();
      var t = 'Ministério salvo.'; if (res.eventosCriados) t += ' ' + res.eventosCriados + ' evento(s) criado(s) a partir dos cultos.'; if (res.eventosCancelados) t += ' ' + res.eventosCancelados + ' evento(s) futuro(s) cancelado(s).';
      toast(t); if (res.id) { S.atual = res.id; delete S.eventos[res.id]; delete S.membros[res.id]; }
      return carregarLista(true).then(function () { if (S.atual) carregarDetalhe(S.atual, true); });
    }, function (e) { travarBotao(false); toast(traduz(e), true); });
  }
  function formFuncao(f) {
    f = f || { ativo: true };
    modal('<h2 class="g-h2">' + (f.id ? 'Editar função' : 'Nova função') + '</h2>' +
      '<label>Nome *</label><input id="mf-nome" value="' + esc(f.nome) + '" placeholder="Ex.: Professor">' +
      '<label>Descrição</label><input id="mf-desc" value="' + esc(f.descricao) + '">' +
      '<label><input type="checkbox" id="mf-lid"' + (f.lideranca ? ' checked' : '') + ' style="width:auto;margin-right:6px">Função de liderança</label>' +
      '<label><input type="checkbox" id="mf-ativo"' + (f.ativo !== false ? ' checked' : '') + ' style="width:auto;margin-right:6px">Ativa</label>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarFuncao" data-v="' + esc(f.id || '') + '">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function salvarFuncao(id) {
    var p = { id: id || null, ministerioId: S.atual, nome: $('mf-nome').value.trim(), descricao: $('mf-desc').value.trim() || null,
              lideranca: $('mf-lid').checked, ativo: $('mf-ativo').checked };
    if (!p.nome) return toast('Informe o nome da função.', true);
    rpc('v39_min_function_save', { p: p }).then(function () { fecharModal(); toast('Função salva.'); return carregarLista(true); })
      .catch(function (e) { toast(traduz(e), true); });
  }
  function checksFuncoes(m, marcadas) {
    var f = (m.funcoes || []).filter(function (x) { return x.ativo; });
    if (!f.length) return '<div class="ini-sub">Cadastre as funções na aba Funções para atribuir aqui.</div>';
    return f.map(function (x) {
      return '<label style="font-weight:500"><input type="checkbox" class="mm-fun" value="' + esc(x.id) + '"' + (marcadas.indexOf(x.id) >= 0 ? ' checked' : '') + ' style="width:auto;margin-right:6px">' + esc(x.nome) + '</label>';
    }).join('');
  }
  // DELEG-3: aviso ao escolher Coordenador
  document.addEventListener('change', function (ev) {
    var s = ev.target; if (!s || (s.id !== 'mn-tipo' && s.id !== 'mm-tipo')) return;
    var d = s.parentNode && s.parentNode.querySelector('.mm-coord'); if (d) d.hidden = s.value !== 'coordinator';
  });
  function opcoesTipo(atual) {
    var ts = ehAdmin() ? ['volunteer', 'coordinator', 'support', 'other', 'assistant', 'leader'] : ['volunteer', 'coordinator', 'support', 'other'];
    return ts.map(function (t) { return '<option value="' + t + '"' + (t === atual ? ' selected' : '') + '>' + TIPO[t] + '</option>'; }).join('');
  }
  /* MIN-12: perfil escolhido junto com a equipe (só com o PERFIS_2 e permissão de dar perfil) */
  function campoPerfilEq(m, p) {
    var pe = S.perfisEq[m.id]; if (!pe || typeof pe !== 'object' || !pe.disponiveis) return '';
    var x = p ? perfisDe(m, p.pessoaId) : null;
    if (p && (!x || x.eu)) return '';   // sem conta no app ou a própria pessoa: perfil não se mexe aqui
    var tem = {}; ((x && x.perfis) || []).forEach(function (f) { tem[f.code] = true; });
    var disp = pe.disponiveis.filter(function (f) { return !tem[f.code]; });
    if (!disp.length && !(x && x.perfis.length)) return '';
    return '<label>' + (p ? 'Somar perfil neste ministério' : 'Perfil neste ministério') + ' <span style="font-weight:500;color:var(--g-muted)">(opcional)</span></label>' +
      (x && x.perfis.length ? '<div class="sb" style="margin-bottom:4px">Já tem: <b>' + x.perfis.map(function (f) { return esc(f.name); }).join(', ') + '</b> (para tirar, use o botão Perfis)</div>' : '') +
      (disp.length ? '<select id="mm-perfil"><option value="">' + (p ? 'Nenhum a mais' : 'Sem perfil por enquanto') + '</option>' +
        disp.map(function (f) { return '<option value="' + esc(f.code) + '">' + esc(f.name) + '</option>'; }).join('') + '</select>' : '') +
      '<div class="sb">O perfil diz o que a pessoa faz neste ministério (ex.: Professor). Só para quem tem acesso ao app.</div>';
  }
  function formMembro(p) {
    var m = minAtual(); if (!m) return;
    var novo = !p, marc = p ? (p.funcoes || []).map(function (f) { return f.id; }) : [];
    modal('<h2 class="g-h2">' + (novo ? 'Incluir na equipe' : esc(p.nome)) + '</h2>' +
      (novo ? campoPessoa('mm-pessoa', 'Pessoa (base única de pessoas) *', null, null) +
        '<div class="ini-sub" style="margin:2px 0 6px">Não achou? A pessoa precisa estar cadastrada na igreja (Cadastro de pessoas). Só quem tem acesso ao app pode ser escalado.</div>' :
        '<input type="hidden" id="mm-pessoa" value="' + esc(p.pessoaId) + '">') +
      '<label>Tipo</label><select id="mm-tipo">' + opcoesTipo(p ? p.tipo : 'volunteer') + '</select>' +
      '<div class="sb mm-coord"' + ((p && p.tipo) === 'coordinator' ? '' : ' hidden') + '>O coordenador tem as mesmas funções do líder neste ministério.</div>' +
      campoPerfilEq(m, p) +   // MIN-12
      '<label>Funções na escala</label>' + checksFuncoes(m, marc) +
      (novo ? '' : '<label>Situação</label><select id="mm-status"><option value="active"' + (p.status === 'active' ? ' selected' : '') + '>Ativo</option><option value="paused"' + (p.status === 'paused' ? ' selected' : '') + '>Pausado</option><option value="ended">Encerrar participação</option></select>' +
        '<label>Motivo (obrigatório para pausar ou encerrar)</label><input id="mm-motivo">' + (minAtual() && minAtual().tipo === 'kids' ? '<div class="sb">Ao pausar ou encerrar, a pessoa sai das escalas dos próximos cultos do Kids.</div>' : '')) +
      (window.G2_ESCAUTO ? G2_ESCAUTO.botaoRestricoes(m, p) : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarMembro">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    S.busca = { q: '', res: [], sel: null, t: 0, ministerio: m.id };
  }
  /* MIN-11 (PERFIS_2): dar ou tirar perfil neste ministério */
  function formPerfis(pid) {
    var m = minAtual(), l = S.membros[S.atual], p = Array.isArray(l) && l.filter(function (x) { return x.pessoaId === pid; })[0];
    var x = m && perfisDe(m, pid), pe = S.perfisEq[S.atual]; if (!m || !p || !x) return;
    var tem = {}; x.perfis.forEach(function (f) { tem[f.code] = true; });
    var disp = ((pe && pe.disponiveis) || []).filter(function (f) { return !tem[f.code]; });
    modal('<h2 class="g-h2">Perfis de ' + esc(p.nome) + '</h2><div class="ini-sub">Em ' + esc(m.nome) + '. O perfil diz o que a pessoa faz neste ministério (ex.: Professor, Músico). ' +
      'Perfis da igreja toda (Secretaria, Tesouraria...) só o master dá, pela ficha do usuário.</div>' +
      '<div class="g-card" style="padding:2px 14px;margin-top:10px">' + (x.perfis.length ? x.perfis.map(function (f) {
        return '<div class="row"><div class="info"><div class="nm">' + esc(f.name) + '</div></div><button class="g-btn g-btn--outline g-btn--sm" style="color:var(--g-danger)" data-m="tirarPerfil" data-v="' + esc(f.code) + '" data-pessoa="' + esc(pid) + '" data-nome="' + esc(f.name) + '">Tirar</button></div>';
      }).join('') : '<div class="g-empty">Nenhum perfil neste ministério.</div>') + '</div>' +
      (x.perfis.length === 1 ? '<div class="sb" style="color:var(--g-warning-ink)">Tirar o único perfil deste ministério também tira a pessoa da equipe (o histórico fica).</div>' : '') +
      (disp.length ? '<label>Dar perfil</label><select id="mp-perfil"><option value="">Escolha o perfil...</option>' +
        disp.map(function (f) { return '<option value="' + esc(f.code) + '">' + esc(f.name) + '</option>'; }).join('') + '</select>' : '') +
      '<label>Motivo *</label><input id="mp-motivo" maxlength="300" placeholder="Ex.: passou a dar aula na sala 2">' +
      (disp.length ? '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="darPerfil" data-v="' + esc(pid) + '">Dar perfil</button>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function mudarPerfil(pid, code, ligar, nome) {
    var x = perfisDe(minAtual(), pid); if (!x) return;
    var mot = $('mp-motivo') ? $('mp-motivo').value.trim() : ''; if (mot.length < 3) return toast('Informe o motivo (pelo menos 3 letras).', true);
    rpc('v39_user_profile_set', { p_church_id: S.igreja, p_user_account_id: x.contaId, p_profile_code: code, p_ministry_id: S.atual, p_ligar: ligar, p_reason: mot })
      .then(function () {
        toast((ligar ? 'Perfil dado: ' : 'Perfil retirado: ') + nome + '. Vale no próximo acesso da pessoa.');
        var id = S.atual; carregarDetalhe(id, true);   // equipe pode mudar (entrou ou saiu); limpa os perfis da equipe
        S.perfisEq[id] = 'carregando';
        return rpc('v39_ministry_team_profiles', { p_church_id: S.igreja, p_ministry_id: id })
          .then(function (r) { S.perfisEq[id] = r || { pessoas: {}, disponiveis: [] }; }).catch(function () { S.perfisEq[id] = null; })
          .then(function () { if (perfisDe(minAtual(), pid)) formPerfis(pid); else fecharModal(); pintar(); });
      })
      .catch(function (e) { toast(traduz(e), true); });
  }

  /* MIN-9: retirar da equipe = encerrar a participação (nada é apagado; histórico fica) */
  function formRetirar(p) {
    var m = minAtual(); if (!m) return;
    modal('<h2 class="g-h2">Retirar ' + esc(p.nome) + '</h2><div class="ini-sub">A pessoa sai da equipe de ' + esc(m.nome) + '. O histórico fica guardado e ela pode ser incluída de novo depois.' +
      (m.tipo === 'kids' ? '<br><b>No Kids, ela também sai das escalas dos próximos cultos</b> e recebe um aviso no app.' : '') + '</div>' +
      '<label>Motivo *</label><input id="mr-motivo" maxlength="300" placeholder="Ex.: mudou de igreja">' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" style="background:var(--g-danger)" data-m="confirmarRetirar" data-v="' + esc(p.pessoaId) + '">Retirar da equipe</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function confirmarRetirar(pid) {
    var l = S.membros[S.atual], p = Array.isArray(l) && l.filter(function (x) { return x.pessoaId === pid; })[0]; if (!p) return;
    var mot = $('mr-motivo') ? $('mr-motivo').value.trim() : ''; if (!mot) return toast('Informe o motivo.', true);
    rpc('v39_min_member_set', { p: { ministerioId: S.atual, pessoaId: pid, tipo: p.tipo, funcoes: (p.funcoes || []).map(function (f) { return f.id; }), status: 'ended', motivo: mot } }).then(function () {
      fecharModal(); toast(p.nome + ' saiu da equipe.'); var id = S.atual; delete S.membros[id]; delete AG.resumo[id];
      if (window.G2_ESCALA && G2_ESCALA.recarregar) G2_ESCALA.recarregar();
      return carregarLista(true).then(function () { carregarDetalhe(id, true); });
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function salvarMembro() {
    var pes = $('mm-pessoa') && $('mm-pessoa').value;
    if (!pes) return toast('Escolha a pessoa.', true);
    var fun = [].slice.call(document.querySelectorAll('.mm-fun:checked')).map(function (x) { return x.value; });
    var p = { ministerioId: S.atual, pessoaId: pes, tipo: $('mm-tipo').value, funcoes: fun,
              status: $('mm-status') ? $('mm-status').value : 'active', motivo: $('mm-motivo') ? ($('mm-motivo').value.trim() || null) : null };
    if (p.status !== 'active' && !p.motivo) return toast('Informe o motivo.', true);
    var sp = $('mm-perfil'), perfil = sp && sp.value && p.status === 'active' ? sp.value : '', nomePerf = perfil ? sp.options[sp.selectedIndex].textContent : '';
    var id = S.atual, novo = !$('mm-status');
    rpc('v39_min_member_set', { p: p }).then(function () {
      fecharModal();
      if (!perfil) return 'Equipe atualizada.';
      // MIN-12: dá o perfil depois de gravar a equipe (precisa da conta da pessoa, que vem da leitura da equipe)
      return rpc('v39_ministry_team_profiles', { p_church_id: S.igreja, p_ministry_id: id }).then(function (r) {
        S.perfisEq[id] = r || { pessoas: {}, disponiveis: [] };
        var x = r && r.pessoas && r.pessoas[pes];
        if (!x) return 'Equipe atualizada. O perfil ' + nomePerf + ' não foi dado: a pessoa não tem acesso ao app.';
        if (x.eu) return 'Equipe atualizada. Você não pode dar perfil para si mesmo.';
        return rpc('v39_user_profile_set', { p_church_id: S.igreja, p_user_account_id: x.contaId, p_profile_code: perfil, p_ministry_id: id, p_ligar: true,
                                             p_reason: novo ? 'Incluída na equipe com o perfil' : 'Perfil somado ao alterar a equipe' })
          .then(function () { return 'Equipe atualizada e perfil ' + nomePerf + ' dado. Vale no próximo acesso da pessoa.'; })
          .catch(function (e) { return 'Equipe atualizada, mas o perfil não foi dado: ' + traduz(e); });
      });
    }).then(function (msg) {
      toast(msg, /não foi dado|não pode/.test(msg)); delete S.membros[id];
      return carregarLista(true).then(function () { carregarDetalhe(id, true); });
    }).catch(function (e) { toast(traduz(e), true); });
  }
  /* MIN-7: salas e escala do Kids dentro do evento (só eventos já salvos) */
  function blocoKids(e) {
    var m = minAtual(); if (m && m.tipo !== 'kids') return window.G2_MINESC ? G2_MINESC.blocoEvento(e) : '';   // MIN-21: escala (pessoas e funções) dos outros ministérios
    if (!m || m.tipo !== 'kids' || !window.G2_KIDS || !G2_KIDS.blocoEvento) return '';
    if (!e || !e.id) return '<div class="sb" style="margin-top:12px">Depois de salvar, o evento reabre para você montar as salas e a escala dos professores.</div>';
    if (e.status === 'cancelled') return '';
    return G2_KIDS.blocoEvento(e.id, m.id, function () { delete AG.resumo[m.id]; pintar(); M.ajustarEvento(e.id); });
  }
  /* MIN-21: Excluir evento = cancelar com motivo (nada é apagado do banco; o evento sai das salas e fica como Cancelado no histórico) */
  function btnExcluirEv(e) {
    return e && e.id && e.status !== 'cancelled' ? '<button class="g-btn g-btn--outline" data-m="excluirEv" data-v="' + esc(e.id) + '" style="color:var(--g-danger)">Excluir evento</button><div class="gap"></div>' : '';
  }
  function excluirEv(id) {
    var sel = $('me-status'); if (!sel) return;
    window.gPedirTexto({ texto: 'Excluir este evento? Ele deixa de aparecer na agenda e nas escalas e fica no histórico como Cancelado.\nInforme o motivo (mín. 3 letras):', valor: '' }).then(function (mot) {
      mot = String(mot || '').trim();
      if (mot === '') return;
      if (mot.length < 3) return toast('Informe o motivo (mín. 3 letras).', true);
      sel.value = 'cancelled';
      var mo = $('me-motivo'); if (mo) mo.value = mot;
      salvarEv(id);
    });
  }
  function formEvento(e) {
    var filho = e && e.cultoId;
    if (filho) {
      modal('<h2 class="g-h2">Ajustar evento</h2><div class="ini-sub">' + esc(e.nome) + ' · ' + esc(dataBr(e.inicio)) + ' ' + esc(horaBr(e.inicio)) + '<br>Data e horário acompanham o culto.</div>' +
        (window.G2_LOC ? G2_LOC.select('me-locid', e.localId, e.localNome, 'Local (cadastro de Locais)') : '') +   // CAL-1B
        '<label>' + (window.G2_LOC && G2_LOC.disponivel() ? 'Local (descrição)' : 'Local') + '</label><input id="me-local" value="' + esc(e.local) + '" placeholder="' + ((minAtual() || {}).tipo === 'kids' ? 'Ex.: Sala Kids' : 'Ex.: Templo') + '">' +
        '<label>Observação</label><input id="me-obs" value="' + esc(e.obs) + '">' +
        '<label>Situação</label><select id="me-status">' + [['planned', 'Planejado'], ['open', 'Aberto'], ['cancelled', 'Cancelar (não haverá neste culto)']].map(function (o) {
          return '<option value="' + o[0] + '"' + (e.status === o[0] ? ' selected' : '') + '>' + o[1] + '</option>'; }).join('') + '</select>' +
        '<label>Motivo (obrigatório para cancelar)</label><input id="me-motivo">' +
        '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarEv" data-v="' + esc(e.id) + '">Salvar</button><div class="gap"></div>' + btnExcluirEv(e) + '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>' + blocoKids(e));
      if (window.G2_LOC) G2_LOC.vigiar({ sel: 'me-locid', dataFixa: dia(e.inicio), iniFixo: hhmm(e.inicio), fimFixo: hhmm(e.fim), evento: e.id, culto: e.cultoId, texto: 'me-local' });   // CAL-1B
      return;
    }
    e = e || { status: 'planned' };
    modal('<h2 class="g-h2">' + (e.id ? 'Editar evento' : 'Novo evento do ministério') + '</h2>' +
      '<label>Nome *</label><input id="me-nome" value="' + esc(e.nome) + '" placeholder="Ex.: Tarde Kids">' +
      '<div class="g2"><div><label>Data *</label><input id="me-data" type="date" value="' + esc(e.inicio ? dia(e.inicio) : '') + '"></div>' +
      '<div><label>' + (window.G2_LOC && G2_LOC.disponivel() ? 'Local (descrição)' : 'Local') + '</label><input id="me-local" value="' + esc(e.local) + '"></div></div>' +
      '<div class="g2"><div><label>Início</label><input id="me-ini" type="time" value="' + esc(horaBr(e.inicio)) + '"></div><div><label>Término</label><input id="me-fim" type="time" value="' + esc(horaBr(e.fim)) + '"></div></div>' +
      (window.G2_LOC ? G2_LOC.select('me-locid', e.localId, e.localNome, 'Local (cadastro de Locais)') + G2_LOC.selectVis('me-vis', e.visibilidade) + (e.id ? G2_LOC.seloAprovacao(e) : '') : '') +   // CAL-1B
      '<label>Observação</label><input id="me-obs" value="' + esc(e.obs) + '">' +
      '<label>Situação</label><select id="me-status">' + [['planned', 'Planejado'], ['open', 'Aberto']].concat(e.id ? [['cancelled', 'Cancelar evento']] : []).map(function (o) {
        return '<option value="' + o[0] + '"' + (e.status === o[0] ? ' selected' : '') + '>' + o[1] + '</option>'; }).join('') + '</select>' +
      (e.id ? '<label>Motivo (obrigatório para cancelar)</label><input id="me-motivo">' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-m="salvarEv" data-v="' + esc(e.id || '') + '">Salvar</button><div class="gap"></div>' + btnExcluirEv(e) + '<button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>' + blocoKids(e));
    if (window.G2_LOC) G2_LOC.vigiar({ sel: 'me-locid', data: 'me-data', ini: 'me-ini', fim: 'me-fim', evento: e.id, texto: 'me-local' });   // CAL-1B
  }
  /* MIN-7: visualizar salas e escala (equipe sem edição, ou evento encerrado) */
  function verSalasEv(e) {
    modal('<h2 class="g-h2">' + esc(e.nome) + '</h2><div class="ini-sub">' + esc(dataBr(e.inicio)) + ' · ' + esc(horaBr(e.inicio)) + '</div>' + blocoKids(e) +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  /* CAL-1C: arrastar no calendário = o mesmo v39_min_event_save do Editar, com os dados atuais do evento e só data/horário novos.
     Sem localId e visibilidade no envio: o banco mantém local e Quem vê (e confere choque de local e aprovação). */
  function moverEv(m, id, novo) {
    var l = S.eventos[m.id], e = Array.isArray(l) && l.filter(function (x) { return x.id === id; })[0];
    if (!e) { toast('Evento não encontrado. Atualize a agenda.', true); return; }
    if (e.cultoId) { toast('Este evento acompanha o culto: mude a data do culto em Cultos e eventos.', true); return; }
    var p = { id: e.id, ministerioId: m.id, nome: e.nome, data: novo.data, inicio: novo.ini || null, fim: novo.fim || null,
              local: e.local || null, obs: e.obs || null, status: e.status, motivo: null };
    return rpc('v39_min_event_save', { p: p }).then(function () {
      toast('Evento reagendado.'); delete AG.resumo[m.id]; carregarDetalhe(m.id, true);
    }).catch(function (x) { toast(traduz(x), true); });
  }
  function salvarEv(id) {
    var p = { id: id || null, ministerioId: S.atual, local: $('me-local').value.trim() || null, obs: $('me-obs').value.trim() || null,
              status: $('me-status').value, motivo: $('me-motivo') ? ($('me-motivo').value.trim() || null) : null };
    if ($('me-nome')) {
      p.nome = $('me-nome').value.trim(); p.data = $('me-data').value; p.inicio = $('me-ini').value || null; p.fim = $('me-fim').value || null;
      if (!p.nome) return toast('Informe o nome do evento.', true);
      if (!p.data) return toast('Informe a data.', true);
    }
    if (p.status === 'cancelled' && !p.motivo) return toast('Informe o motivo do cancelamento.', true);
    if (window.G2_LOC) { var lid = G2_LOC.valor('me-locid'); if (lid !== undefined) p.localId = lid || null; if ($('me-vis')) p.visibilidade = $('me-vis').value; }   // CAL-1B: sem o campo, o banco mantém local e Quem vê
    var mAt = minAtual(), reabrir = !id && mAt && ((mAt.tipo === 'kids' && window.G2_KIDS && G2_KIDS.blocoEvento) || (mAt.tipo !== 'kids' && window.G2_MINESC && G2_MINESC.ativo() && ehLider(mAt)));   // MIN-21
    rpc('v39_min_event_save', { p: p }).then(function (r) {
      fecharModal(); toast('Evento salvo.' + (reabrir ? ' Agora monte ' + (mAt.tipo === 'kids' ? 'as salas e ' : '') + 'a escala.' : '')); carregarDetalhe(S.atual, true);
      if (reabrir && r && r.id) { var tent = 0, ab = function () { var l = S.eventos[S.atual], e = Array.isArray(l) && l.filter(function (x) { return x.id === r.id; })[0];
        if (e) formEvento(e); else if (++tent < 20) setTimeout(ab, 250); }; setTimeout(ab, 300); }
    })
      .catch(function (e) { toast(traduz(e), true); });
  }

  /* busca de pessoas (líder/admin): só nome, pelo servidor */
  function buscarPessoa(campo, q) {
    clearTimeout(S.busca.t);
    var res = $(campo + '-res'); if (!res) return;
    if (String(q || '').trim().length < 2) { res.innerHTML = ''; return; }
    S.busca.t = setTimeout(function () {
      rpc('v39_min_people_search', { p_ministry_id: S.busca.ministerio || null, p_q: q }).then(function (l) {
        var r = $(campo + '-res'); if (!r) return;
        l = l || [];
        r.innerHTML = l.length ? '<div class="g-card" style="padding:2px 12px;margin:4px 0">' + l.map(function (p) {
          return '<div class="row cl" data-m="escolherPessoa" data-v="' + esc(p.id) + '" data-campo="' + campo + '" data-nome="' + esc(p.nome) + '" style="cursor:pointer;padding:8px 0">' +
            '<div class="info"><div class="nm">' + esc(p.nome) + '</div><div class="sb">' + (p.jaMembro ? 'já está no ministério · ' : '') + (p.temLogin ? 'tem acesso ao app' : 'sem acesso ao app') + '</div></div></div>';
        }).join('') + '</div>' : '<div class="sb" style="margin:4px 0">Ninguém encontrado com esse nome.</div>';
      }).catch(function (e) { var r = $(campo + '-res'); if (r) r.innerHTML = '<div class="sb">' + esc(traduz(e)) + '</div>'; });
    }, 350);
  }

  /* ───────── eventos de clique/digitação (só o que tem data-m) ───────── */
  var ACOES = {
    novoMin: function (v) { var o = (S.lista || []).filter(function (x) { return x.id === v; })[0]; formMin(o && o.usaRepertorio ? { tipo: 'general', status: 'active', acompanhaCultos: true, usaRepertorio: true, repertorioDe: o.repertorioDe || o.id } : null); },
    editarMin: function (v) { var m = (S.lista || []).filter(function (x) { return x.id === v; })[0]; if (m) formMin(m); },
    salvarMin: salvarMin,
    escolherImg: function (v) { var a = $('mi-arq'); if (!a) return; a.setAttribute('data-tipo', v); a.click(); },
    removerImg: function (v) { if (!S.imgNova) return; S.imgNova[v] = '__remover__'; pintarPrevImg(v, ''); },
    abrirMin: function (v) { S.doAtalho = false; S.pessoa = null; S.qEq = ''; S.fEq = ''; S.atual = v; S.evDet = null; S.aba = ''; if (window.g2Sub) g2Sub.abrir('min', function () { if (!S.atual) return false; S.pessoa = null; S.atual = null; S.evDet = null; pintar(); carregarLista(true); }); pintar(); window.scrollTo(0, 0); carregarDetalhe(v, false); },
    voltarLista: function () { if (S.doAtalho) { var g = G(), md = cfg().modo; S.doAtalho = false; S.pessoa = null; S.atual = null; S.evDet = null; if (g.irAba) g.irAba(md === 'lv' ? 'inicio' : md === 'ger' ? 'bi' : 'painel'); window.scrollTo(0, 0); return; }   // KIDS-APP-1: veio do atalho, volta ao Início
      if (window.g2Sub && g2Sub.voltar('min')) return; S.pessoa = null; S.atual = null; S.evDet = null; pintar(); window.scrollTo(0, 0); carregarLista(true); },
    abrirEvM: function (v) { ACOES.abrirEv(v); S.evTab = 'm'; pintar(); },
    abaMin: function (v) { S.aba = v; S.evDet = null; S.pessoa = null; pintar(); },
    agQuem: function (v) { AG.quem = v; pintar(); },
    agMais: function () { AG.mais = !AG.mais; pintar(); },
    abrirEv: function (v) { delete AG.extras[S.atual]; S.evDet = v; S.evTab = 'd'; if (window.g2Sub) g2Sub.abrir('ev', function () { if (!S.evDet) return false; S.evDet = null; pintar(); }); pintar(); window.scrollTo(0, 0); },   // MIN-APP-1
    fecharEv: function () { if (window.g2Sub && g2Sub.voltar('ev')) return; S.evDet = null; pintar(); },
    abaEv: function (v) { S.evTab = v; pintar(); },
    verEscala: function (v) { S.evVer = v; pintar(); },
    agendaCel: agendaCel,
    verPessoa: function (v) { S.pessoa = v; if (window.g2Sub) g2Sub.abrir('pessoa', function () { if (!S.pessoa) return false; S.pessoa = null; pintar(); }); pintar(); window.scrollTo(0, 0); },
    verEquipe: function () { if (window.g2Sub && g2Sub.voltar('pessoa')) return; S.pessoa = null; pintar(); },
    filtroEq: function (v, t) { S.fEq = v; t.parentNode.querySelectorAll('button').forEach(function (b) { b.classList.toggle('on', b === t); }); filtrarEquipe(); },
    funcaoPessoa: alternarFuncao,
    funcaoPrincipal: function (v) {
      var p = membroDe(S.pessoa), id = S.atual; if (!p || S.salvandoMb) return; S.salvandoMb = true;
      rpc('v39_min_member_primary_set', { p: { ministerioId: id, pessoaId: p.pessoaId, funcaoId: v } }).then(function () { toast('Função principal ✓'); return rpc('v39_min_members', { p_ministry_id: id, p_incluir_encerrados: false }).then(function (r) { S.membros[id] = r || []; }); })
        .catch(function (e) { toast(traduz(e), true); }).then(function () { S.salvandoMb = false; pintar(); });
    },
    papelMembro: formPapel,
    salvarPapel: function () { var p = membroDe(S.pessoa); if (p && $('mn-tipo')) gravarMembro(p, { tipo: $('mn-tipo').value }, 'Papel atualizado ✓'); },
    pausarMembro: formPausar,
    motivoPausar: function (v, t) { S.motivoPausar = v; t.parentNode.querySelectorAll('button').forEach(function (b) { b.classList.toggle('on', b === t); }); var c = $('mn-motivo'); if (c) c.hidden = v !== 'Outro'; },
    confirmarPausar: function () { var p = membroDe(S.pessoa), c = $('mn-motivo'), mot = S.motivoPausar === 'Outro' ? (c ? c.value.trim() : '') : S.motivoPausar; if (!p) return; if (!mot) return toast('Informe o motivo.', true); gravarMembro(p, { status: 'paused', motivo: mot }, 'Pausado ✓'); },
    reativarMembro: function () { var p = membroDe(S.pessoa); if (p) gravarMembro(p, { status: 'active', motivo: null }, 'Reativado ✓'); },
    novaFuncao: function () { formFuncao(null); },
    editarFuncao: function (v) { var m = minAtual(); var f = m && (m.funcoes || []).filter(function (x) { return x.id === v; })[0]; if (f) formFuncao(f); },
    salvarFuncao: salvarFuncao,
    novoMembro: function () { formMembro(null); },
    editarMembro: function (v) { var l = S.membros[S.atual]; var p = Array.isArray(l) && l.filter(function (x) { return x.pessoaId === v; })[0]; if (p) formMembro(p); },
    salvarMembro: salvarMembro,
    retirarMembro: function (v) { var l = S.membros[S.atual]; var p = Array.isArray(l) && l.filter(function (x) { return x.pessoaId === v; })[0]; if (p) formRetirar(p); },
    confirmarRetirar: confirmarRetirar,
    perfisMembro: function (v) { formPerfis(v); },   // MIN-11
    padroesMin: function () { formPadroes(); },   // CAD-MIN-1
    salvarPadroes: salvarPadroes,
    darPerfil: function (v) { var s = $('mp-perfil'); if (!s || !s.value) return toast('Escolha o perfil.', true); mudarPerfil(v, s.value, true, s.options[s.selectedIndex].textContent); },
    tirarPerfil: function (v, t) { mudarPerfil(t.getAttribute('data-pessoa'), v, false, t.getAttribute('data-nome')); },
    novoEv: function () { formEvento(null); },
    escalar: function (v) { if (window.G2_MINESC) G2_MINESC.abrirEscala(v); },
    ajustarEv: function (v) { var l = S.eventos[S.atual]; var e = Array.isArray(l) && l.filter(function (x) { return x.id === v; })[0]; if (e) formEvento(e); },
    salvarEv: salvarEv,
    excluirEv: excluirEv,
    agAba: function (v) { AG.aba = v === 'ant' || v === 'pan' ? v : 'prox'; pintar(); },
    agModo: function (v) { AG.modo = v === 'cal' ? 'cal' : 'lista'; pintar(); },   // MIN-17
    calCulto: calCulto, calInfoEv: calInfoEv,
    calIrCultos: function (v) { fecharModal(); var g = G(); window.filtroCulto = 'cal'; if (g.irAba) g.irAba('cultos'); setTimeout(function () { if (window.G2_CAL) G2_CAL.irPara('cultos', v, 'dia'); }, 80); },
    verSalasEv: function (v) { var l = S.eventos[S.atual]; var e = Array.isArray(l) && l.filter(function (x) { return x.id === v; })[0]; if (e) verSalasEv(e); },
    escolherPessoa: function (v, t) {
      var c = t.getAttribute('data-campo'), nm = t.getAttribute('data-nome');
      if ($(c)) $(c).value = v;
      if ($(c + '-nome')) $(c + '-nome').innerHTML = 'Selecionado: <b>' + esc(nm) + '</b> <a href="#" data-m="limparPessoa" data-v="' + c + '">trocar</a>';
      if ($(c + '-res')) $(c + '-res').innerHTML = ''; if ($(c + '-q')) $(c + '-q').value = '';
    },
    limparPessoa: function (v) { if ($(v)) $(v).value = ''; if ($(v + '-nome')) $(v + '-nome').textContent = 'Nenhuma pessoa selecionada'; if ($(v + '-q')) $(v + '-q').focus(); }
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest('[data-m]'); if (!t) return;
    var a = t.getAttribute('data-m'); if (!ACOES[a]) return;
    if (!t.closest('#g2min') && !t.closest('#modal')) return;
    ev.preventDefault(); ev.stopPropagation();
    try { ACOES[a](t.getAttribute('data-v'), t); } catch (e) { console.warn('[2Gather] ministerios', e); toast('Não foi possível concluir.', true); }
  });
  document.addEventListener('input', function (ev) { var t = ev.target; if (t && t.hasAttribute && t.hasAttribute('data-mn-busca')) { S.qEq = t.value; filtrarEquipe(); } });
  document.addEventListener('keydown', function (ev) { var t = ev.target; if ((ev.key === 'Enter' || ev.key === ' ') && t && t.matches && t.matches('#g2min .mn-pp--abre')) { ev.preventDefault(); t.click(); } });
  document.addEventListener('input', function (ev) {
    var c = ev.target && ev.target.getAttribute && ev.target.getAttribute('data-busca-pessoa');
    if (c) buscarPessoa(c, ev.target.value);
  });

  M.html = html;
  M.montar = montar;
  M.mudouEscala = function () { AG.resumo = {}; if (window.G2_MINESC) G2_MINESC.limparHoje(); pintar(); };
  M.recarregar = function () { if (window.G2_MINESC) G2_MINESC.limpar(); AG.resumo = {}; S.lista = null; S.eventos = {}; S.membros = {}; S.perfisEq = {}; return carregarLista(true); };
  M._t = { traduz: traduz, corpo: corpo, telaLista: telaLista, telaMinisterio: telaMinisterio };
  // KIDS-2: utilitários para o módulo app_v39_kids.js (mesma conexão, modal e toast)
  M._u = { rpc: rpc, cliente: cliente, toast: toast, modal: modal, fecharModal: fecharModal, traduz: traduz, pintar: pintar,
           igrejaId: function () { return S.igreja; }, minAtual: minAtual, eventos: function (id) { return S.eventos[id]; }, membros: function (id) { return S.membros[id]; }, fotoUrl: function (id) { return AG.fotos[id]; },
           escalados: function (eid) { var m2 = minAtual(), rs = m2 && AG.resumo[m2.id] && AG.resumo[m2.id][eid]; return (rs && rs.escalados) || []; },
           telefone: function (pid) { var mm = minAtual(); return mm ? telefoneDe(mm, pid) : ''; },
           lista: function () { return S.lista || []; }, admin: ehAdmin, logo: logoHtml, resumo: function (id) { return AG.resumo[id]; }, carregarResumo: carregarResumo, carregarExtras: carregarExtras, carregarDetalhe: carregarDetalhe, cardResumo: cardResumo };   // MIN-INICIO-1
  // KIDS-5: abrir um ministério numa aba (volta da tela de visitante)
  /* MIN-21: Excluir evento direto da tela da sala do Kids (cancela com motivo; nada é apagado do banco) */
  M.excluirEventoDireto = function (minId, evId, depois) {
    var l = S.eventos[minId], e = Array.isArray(l) && l.filter(function (x) { return x.id === evId; })[0];
    if (!e) { toast('Evento não encontrado. Atualize a tela.', true); return; }
    window.gPedirTexto({ texto: 'Excluir o evento "' + e.nome + '"? Ele deixa de aparecer na agenda e nas escalas e fica no histórico como Cancelado.\nInforme o motivo (mín. 3 letras):', valor: '' }).then(function (mot) {
      mot = String(mot || '').trim(); if (mot === '') return;
      if (mot.length < 3) return toast('Informe o motivo (mín. 3 letras).', true);
      var p = { id: e.id, ministerioId: minId, local: e.local || null, obs: e.obs || null, status: 'cancelled', motivo: mot };
      if (!e.cultoId) { p.nome = e.nome; p.data = dia(e.inicio); p.inicio = hhmm(e.inicio) || null; p.fim = e.fim ? hhmm(e.fim) : null; }
      return rpc('v39_min_event_save', { p: p }).then(function () {
        toast('Evento excluído.'); delete AG.resumo[minId];
        return rpc('v39_min_events', { p_ministry_id: minId, p_de: null, p_ate: null }).then(function (r) { S.eventos[minId] = r || []; });
      }).then(function () { if (depois) depois(); pintar(); }).catch(function (x) { toast(traduz(x), true); });
    });
  };
  M.ajustarEvento = function (id) { ACOES.ajustarEv(id); };   // MIN-7: volta da sala/professores para o evento
  M.abrir = function (id, aba) { var g = G(); if (g.irAba) g.irAba('ministerios'); S.doAtalho = false; S.atual = id; S.aba = aba || ''; setTimeout(function () { pintar(); carregarDetalhe(id, true); }, 50); };
})();
