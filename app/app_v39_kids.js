/* 2Gather v39 · Kids · KIDS-12
   KIDS-12: salas e professores do evento no estilo de app de escalas (cards por sala, fotos com a cor da resposta,
            contadores, "+ Escalar professores"); escolha de professores com busca, foto e "já na sala X".
   KIDS-11: ao salvar professores, o sino e Minhas escalas atualizam na hora (quem se escala vê o aviso sem esperar).
   KIDS-10: saiu o botão "Salas deste culto" de Entrada e saída (a função fica no evento da Agenda), a pedido do Diogo.
   KIDS-9: salas e escala dos professores dentro do evento da Agenda (Ajustar/Editar evento); K.blocoEvento.
   KIDS-8: escala com confirmação (status de cada professor na sala, "sem resposta" a menos de 24 h, WhatsApp do líder
           registrado); quem retira precisa ter mais de 12 anos (13 ou mais). Sino e "Minhas escalas": app_v39_escala.js.
   KIDS-7: nascimento digitado como dd/mm/aaaa (o campo de data vinha vazio ao salvar em alguns aparelhos); parentesco da
           criança deduzido do parentesco do responsável e do sexo (sem perguntar dos dois lados).
   KIDS-6: "Posição na lista" explicada na sala; mensagem quando a criança já está em outro culto/sala no mesmo horário (KIDS_6).
   KIDS-5: cadastro a partir da criança (responsável da base ou tela de visitante, sem etapa "família"); grau de parentesco;
           câmera ao vivo; salas (padrão do Kids e por culto) com professores; entrada com sala automática ou escolhida;
           vínculos no cadastro de pessoas (G2_KIDS.blocoVinculos). Requer sql/KIDS_5_unificado_aplicar.sql.
   KIDS-3: aba "Entrada e saída": entrada com código de 4 dígitos (irmãos usam o mesmo), etiqueta térmica 62x29 mm,
           WhatsApp ao responsável (wa.me), retirada com código ou pela foto (com motivo), cancelar com motivo;
           contagem "Kids" no culto (G2_KIDS.cultoKids) e aviso de quem falta retirar ao encerrar (G2_KIDS.pendentesCulto).
           Requer sql/KIDS_3_entrada_aplicar.sql.
   Arquivo NOVO. Carregar DEPOIS do app_v39_ministerios.js (MIN-3+). Requer no Supabase: sql/KIDS_2_familias_aplicar.sql.
   Aba "Crianças" do ministério Kids:
   - Famílias: responsável -> criança -> quem pode retirar (mais de 12 anos). Base única de pessoas (busca antes de cadastrar).
   - Foto do rosto (câmera do celular) da criança e de quem retira; exige a autorização (kids_care) da pessoa.
   - Autorização do responsável pela criança (LGPD); adulto autoriza por si. Revogar exige motivo.
   - Ficha da criança (alergias, doenças, restrições, medicamentos): cifrada no banco; cada abertura fica na auditoria.
   - "Completaram 12 anos": o líder conclui a saída do Kids (cadastro vai para o geral da igreja).
   Quem autoriza é o banco (RPCs app.v39_kids_*); o front só esconde botões.
   Diagnóstico no Console: G2_KIDS.versao, G2_KIDS._s */
(function () {
  'use strict';
  var VERSAO = 'KIDS-31';   // KIDS-31: Ajuda com o tutorial na aba Mais. Antes: KIDS-28: telas no padrão (listas em cartões, sem emoji como ícone, botão do WhatsApp e nome/papel corrigidos). Antes: KIDS-26 // KIDS-26: salas com busca, ativas/inativas e orientações. Antes: KIDS-25   // KIDS-24: funções à vista (salas e excluir na tela Hoje, Editar família na ficha; o menu ⋯ virou a aba Mais). Antes: KIDS-23: responsável confirma autorização e foto pelo QR code. Antes: KIDS-21   // KIDS-20: telas simples (Hoje, Entrada, Saída, menu da criança, Resolver). Antes: KIDS-19   // KIDS-19: antes de criar pessoa, mostra quem já existe na igreja com o mesmo nome (KIDS_19). Antes: KIDS-18: criança já retirada pode entrar de novo no mesmo evento (KIDS_18). Antes: KIDS-17: com o envio automático funcionando, não mostra o botão manual de WhatsApp na entrada e na retirada. Antes: KIDS-16: Enviar mensagem aos responsáveis de quem está na sala (KIDS_17). Antes: KIDS-15: aviso de retirada ao responsável (botão do WhatsApp; o automático sai pelo banco, KIDS_15). Antes: KIDS-14 (CAL-1B): sala padrão ligada a um local (reserva o local no culto). Antes: KIDS-13 · PROMPT-1: motivos pela janela própria (gPedirTexto). Antes: KIDS-12
  if (window.G2_KIDS) return;
  var K = window.G2_KIDS = { versao: VERSAO };
  console.info('[2Gather] kids ' + VERSAO);

  function U() { return (window.G2_MIN && window.G2_MIN._u) || null; }
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function rpc(n, a) { return U().rpc(n, a); }
  function toast(t, e) { U().toast(t, e); }
  function modal(h) { U().modal(h); }
  function fechar() { U().fecharModal(); }
  function pintar() { U().pintar(); }
  function pill(txt, cor) { return '<span class="g-badge ' + gBadgeCls(cor) + '">' + esc(txt) + '</span>'; }   // DS-1: mapa de badges do DESIGN.md §8
  function fone(d) { d = String(d || '').replace(/\D/g, ''); return d.length === 11 ? '(' + d.slice(0, 2) + ') ' + d.slice(2, 7) + '-' + d.slice(7) : d.length === 10 ? '(' + d.slice(0, 2) + ') ' + d.slice(2, 6) + '-' + d.slice(6) : d; }
  function uuid4() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    var b = new Uint8Array(16); (window.crypto || {}).getRandomValues ? crypto.getRandomValues(b) : b.forEach(function (_, i) { b[i] = Math.floor(Math.random() * 256); });
    b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
    var h = [].map.call(b, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
    return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
  }
  var MSG = {
    MIN_NEVER_TOGETHER: 'Há duas pessoas marcadas como "nunca junto com" neste culto. Troque uma delas.', MIN_TRANSFER_NO_FUNCTION: 'Essa pessoa não tem a sua função cadastrada. Escolha alguém com a mesma função.', KIDS_PHONE_REQUIRED: 'Informe o WhatsApp do responsável.', KIDS_PHONE_INVALID: 'WhatsApp inválido: use DDD + número.',
    KIDS_BIRTH_REQUIRED: 'Informe a data de nascimento.', KIDS_BIRTH_INVALID: 'A data de nascimento está no futuro.',
    KIDS_AGE_OVER: 'A criança já passou da idade do Kids.', KIDS_AGE_UNDER: 'A criança ainda não completou a idade de saída do Kids.',
    KIDS_PERSON_DUPLICATE: 'Já existe alguém com este nome na igreja. Atualize o aplicativo e busque a pessoa antes de cadastrar.',
    KIDS_PICKUP_AGE: 'Quem retira (ou é responsável) precisa ter mais de 12 anos.', KIDS_KINSHIP_INVALID: 'Grau de parentesco inválido.', KIDS_CHILD_AGE: 'Criança do Kids: menos de 12 anos e com data de nascimento.',
    KIDS_ROOM_AGE_INVALID: 'Faixa de idade inválida (anos até 18; meses até 48).', KIDS_ROOM_DUPLICATE: 'Já existe sala com este nome.', KIDS_ROOM_NOT_FOUND: 'Sala não encontrada ou fechada.',
    KIDS_ROOM_HAS_CHILDREN: 'Há crianças nesta sala: troque-as de sala antes de fechar.', KIDS_STAFF_NOT_MEMBER: 'O professor precisa estar na equipe ativa do Kids.', KIDS_STAFF_NO_LOGIN: 'Só quem tem acesso ao app pode ser escalado.',
    KIDS_ROOM_NAME_REQUIRED: 'Informe o nome da sala.',
    KIDS_STAFF_NOT_FOUND: 'Escala não encontrada (talvez já tenha sido alterada).', KIDS_STATUS_INVALID: 'Resposta inválida.',
    KIDS_TRANSFER_TARGET_INVALID: 'Escolha outra pessoa da equipe do Kids com acesso ao app (e que não esteja nesta sala).', KIDS_TRANSFER_PENDING: 'Já existe um pedido de troca em andamento para esta escala.',
    KIDS_TRANSFER_NOT_FOUND: 'Pedido de troca não encontrado ou já respondido.', KIDS_TRANSFER_NOT_READY: 'Quem recebe ainda não aceitou a troca.',
    KIDS_CHECKIN_CONFLICT: 'A criança já está em outro culto ou sala neste horário (ou ainda não foi retirada do anterior).', KIDS_CONSENT_REQUIRED: 'Registre antes a autorização do responsável.',
    KIDS_GUARDIAN_REQUIRED: 'Escolha o responsável que autoriza.', KIDS_GUARDIAN_INVALID: 'Quem autoriza precisa ser responsável na mesma família.',
    KIDS_FAMILY_NAME_REQUIRED: 'Informe o nome da família.', KIDS_FAMILY_INACTIVE: 'Família inativa.', KIDS_PERSON_INVALID: 'Esta pessoa não pode ser usada.',
    KIDS_PERSON_NOT_IN_FAMILY: 'A pessoa não está em uma família do Kids.', KIDS_CHILD_NOT_FOUND: 'Criança não encontrada no Kids.',
    KIDS_CONSENT_NOT_FOUND: 'Não há autorização ativa.', KIDS_PROFILE_TOO_LONG: 'Texto muito longo.', KIDS_SEX_INVALID: 'Sexo inválido.',
    KIDS_MINISTRY_REQUIRED: 'Use o ministério Kids.', CPF_INVALID: 'CPF inválido.', PERSON_REQUIRED_FIELD: 'Informe o nome.', PERSON_REQUIRED: 'Informe a pessoa.',
    REASON_REQUIRED: 'Informe o motivo.', PERMISSION_DENIED: 'Sem permissão para esta ação (algumas são só do líder).', MIN_INACTIVE: 'O ministério não está ativo.',
    KIDS_PHOTO_REQUIRED: 'Falta a foto do rosto, ou ela tem mais de 12 meses.', KIDS_ADULT_PHOTO_REQUIRED: 'Entrada travada: a foto de quem está trazendo a criança falta ou tem mais de 12 meses.', KIDS_ALREADY_IN: 'A criança já está na sala.', KIDS_CODE_INVALID: 'Código não confere.',
    KIDS_EVENT_CLOSED: 'Evento encerrado ou cancelado.', KIDS_PICKUP_NOT_AUTHORIZED: 'Esta pessoa não está autorizada a retirar a criança.', KIDS_NOT_PRESENT: 'A criança não está mais na sala.',
    KIDS_BROUGHT_BY_INVALID: 'Quem trouxe precisa ser responsável ou autorizado na família.', KIDS_BROUGHT_BY_REQUIRED: 'Informe quem trouxe a criança.', KIDS_CODE_EXHAUSTED: 'Não foi possível gerar um código livre. Tente de novo.',
    KIDS_CHECKIN_NOT_FOUND: 'Entrada não encontrada.', REGISTRO_TRAVADO: 'Evento encerrado há mais de 24h: travado. Peça ao Pastor Presidente ou ao Master para reabrir.',
    PHOTO_SIZE_INVALID: 'A foto deve ter até 5 MB.',
    KIDS_BIRTH_REQUIRED: 'Informe antes a data de nascimento da criança (Editar dados).', KIDS_LINK_NOTHING: 'Este responsável não tem nada para atualizar.',
    KIDS_LINK_CLOSED: 'Este link já foi encerrado.', KIDS_LINK_PENDING: 'Ainda falta salvar a foto ou a autorização.', KIDS_LINK_STATE: 'O responsável ainda não enviou.', PHOTO_OWNED_BY_OTHER_CHURCH: 'A foto desta pessoa pertence a outra igreja.'
  };
  function traduz(e) {
    var t = String((e && (e.message || e.code)) || e || '');
    for (var k in MSG) if (t.indexOf(k) === 0) return MSG[k];
    if (/PGRST202|find the function/i.test(t)) return 'O servidor ainda não tem o cadastro do Kids (rodar o KIDS_2).';
    if (/row-level security|403|Unauthorized/i.test(t)) return 'Sem permissão para gravar a foto (confira a autorização da pessoa).';
    return U() ? U().traduz(e) : 'Não foi possível concluir.';
  }

  /* ───────── estado ───────── */
  var S = { min: null, lista: null, carregando: false, erro: '', q: '', aberta: null, fotos: {}, fotoPedida: {}, form: null };
  K._s = S;
  function familia(id) { return (S.lista || []).filter(function (f) { return f.id === id; })[0] || null; }
  function membro(fam, fmId) {   // KIDS-5: procura no núcleo aberto e, se não achar, em todos (a criança pode ter mais de um núcleo)
    var x = fam && (fam.membros || []).filter(function (y) { return y.id === fmId; })[0];
    if (x) return x;
    (S.lista || []).some(function (f) { x = (f.membros || []).filter(function (y) { return y.id === fmId; })[0]; return !!x; });
    return x;
  }
  function lider(m) { return m && (m.meuPapel === 'admin' || m.meuPapel === 'leader'); }

  function carregar(m, forcar) {
    if (S.min !== m.id) { S.min = m.id; S.lista = null; S.aberta = null; S.fotos = {}; S.fotoPedida = {}; }
    if (S.carregando || (S.lista && !forcar)) return Promise.resolve();
    S.carregando = true;
    return rpc('v39_kids_families', { p_ministry_id: m.id, p_q: null, p_incluir_inativas: false })
      .then(function (r) { S.lista = Array.isArray(r) ? r : []; S.erro = ''; })
      .catch(function (e) { S.lista = []; S.erro = traduz(e); })
      .then(function () { S.carregando = false; carregarFotos(); pintar(); });
  }
  /* fotos: caminho por v39_people_photos e URL assinada do bucket person-photos (a política só libera o que a equipe pode ver) */
  function carregarFotos() {
    var ids = [];
    (S.lista || []).forEach(function (f) { (f.membros || []).forEach(function (p) { if (p.temFoto && !S.fotoPedida[p.pessoaId]) { ids.push(p.pessoaId); S.fotoPedida[p.pessoaId] = true; } }); });
    if (!ids.length) return;
    rpc('v39_people_photos', { p_person_ids: ids }).then(function (l) {
      return U().cliente().then(function (cl) {
        return Promise.all((l || []).map(function (x) {
          return cl.storage.from('person-photos').createSignedUrl(x.path, 3600).then(function (r) { if (r && r.data && r.data.signedUrl) S.fotos[x.id] = r.data.signedUrl; }).catch(function () {});
        }));
      });
    }).then(function () { pintar(); }).catch(function () {});
  }
  function foto(p, lado) {
    var u = S.fotos[p.pessoaId], r = Math.round(lado / 2);
    if (u) return '<div style="width:' + lado + 'px;height:' + lado + 'px;flex:0 0 ' + lado + 'px;border-radius:' + r + 'px;background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')"></div>';
    return '<div style="width:' + lado + 'px;height:' + lado + 'px;flex:0 0 ' + lado + 'px;border-radius:' + r + 'px;background:var(--g-cloud);color:var(--g-muted);display:flex;align-items:center;justify-content:center;font-size:10px;text-align:center">' + (p.temFoto ? '…' : 'sem<br>foto') + '</div>';
  }

  /* ───────── telas ───────── */
  function tela(m) {
    if (!U()) return '';
    if (S.min !== m.id || S.lista === null) { setTimeout(function () { carregar(m, false); }, 0); return '<div class="g-empty">Carregando crianças…</div>'; }
    if (S.aberta && familia(S.aberta)) return telaFamilia(m, familia(S.aberta));
    var h = '';
    if (S.erro) h += '<div class="g-alert g-alert--danger">' + esc(S.erro) + '</div>';
    h += '<input data-k-busca="1" value="' + esc(S.q) + '" placeholder="Buscar família, criança ou responsável" style="margin-top:4px">';
    h += '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="novaFamilia">+ Nova família</button>';
    var q = S.q.trim().toLowerCase(), l = (S.lista || []).filter(function (f) {
      return !q || f.nome.toLowerCase().indexOf(q) >= 0 || (f.membros || []).some(function (p) { return String(p.nomeCompleto || p.nome || '').toLowerCase().indexOf(q) >= 0; });
    });
    var doze = [];
    (S.lista || []).forEach(function (f) { (f.membros || []).forEach(function (p) { if (p.papel === 'crianca' && p.completouIdade) doze.push({ f: f, p: p }); }); });
    if (doze.length) {
      h += '<div class="g-card" style="margin-top:12px;padding:10px 16px;border-left:4px solid var(--g-warning)"><b>Completaram ' + esc(m.idadeMax || 12) + ' anos</b>' +
        '<div class="sb" style="margin:2px 0 6px">Saem do Kids e vão para o cadastro geral da igreja.' + (lider(m) ? '' : ' O líder conclui a saída.') + '</div>' +
        doze.map(function (x) {
          return '<div class="row" style="padding:6px 0">' + foto(x.p, 34) + '<div class="info" style="margin-left:10px"><div class="nm">' + esc(x.p.nome) + ' · ' + esc(x.p.idade) + ' anos</div><div class="sb">' + esc(x.f.nome) + '</div></div>' +
            (lider(m) ? '<button class="g-btn g-btn--outline g-btn--sm" data-k="concluir" data-v="' + esc(x.p.pessoaId) + '" data-f="' + esc(x.f.id) + '">Concluir Kids</button>' : '') + '</div>';
        }).join('') + '</div>';
    }
    if (!l.length) return h + '<div class="g-card" style="margin-top:12px"><div class="g-empty">' + (S.q ? 'Nada encontrado.' : 'Nenhuma família cadastrada. Comece pelo responsável.') + '</div></div>';
    h += '<div class="g-card" style="padding:4px 16px;margin-top:12px">' + l.map(function (f) {
      var cr = (f.membros || []).filter(function (p) { return p.papel === 'crianca'; }), rs = (f.membros || []).filter(function (p) { return p.papel === 'responsavel'; });
      var alertas = [];
      if (cr.some(function (p) { return p.temAlergia; })) alertas.push(pill('alergia', 'var(--g-danger)'));
      if ((f.membros || []).some(function (p) { return (p.papel === 'crianca' || p.podeRetirar) && !fotoOk(p); })) alertas.push(pill('falta foto', 'var(--g-warning-ink)'));
      if ((f.membros || []).some(function (p) { return (p.papel === 'crianca' || p.podeRetirar) && !p.consentimento; })) alertas.push(pill('falta autorização', 'var(--g-warning-ink)'));
      return '<div class="row cl" data-k="abrir" data-v="' + esc(f.id) + '" style="cursor:pointer"><div class="info"><div class="nm">' + esc(f.nome) + ' ' + alertas.join(' ') + '</div>' +
        '<div class="sb">' + (cr.length ? cr.map(function (p) { return esc(p.nome) + ' (' + esc(p.idade) + ')'; }).join(', ') : 'sem crianças') +
        (rs.length ? ' · resp.: ' + rs.map(function (p) { return esc(p.nome); }).join(', ') : ' · sem responsável') + '</div></div><span style="color:var(--tx3);font-size:18px">›</span></div>';
    }).join('') + '</div>';
    return h;
  }
  function linhaMembro(m, f, p) {
    var tags = [];
    if (p.papel === 'crianca') {
      tags.push(esc(p.idade) + ' anos');
      if (p.temAlergia) tags.push('<b style="color:var(--g-danger)">⚠ alergia</b>');
      if (p.temRestricao) tags.push('<b style="color:var(--g-danger)">restrição</b>');
      tags.push(p.situacao === 'visiting' ? 'visitante' : 'frequenta');
    } else {
      if (p.idade != null) tags.push(esc(p.idade) + ' anos');
      if (p.whatsapp) tags.push(esc(fone(p.whatsapp)));
      if (p.podeRetirar) tags.push('<b style="color:var(--g-success-ink)">pode retirar</b>');
      if (p.contatoPrincipal) tags.push('contato principal');
    }
    if (recebe(p)) tags.push(faltasDe(p).length ? '<b style="color:var(--g-warning-ink)">' + faltasDe(p).join(', ') + '</b>' : '<b style="color:var(--g-success-ink)">tudo ok</b>');
    return '<button class="kd-row" data-k="acoesPessoa" data-v="' + esc(p.id) + '">' + foto(p, 48) +
      '<span class="info"><span class="nm">' + esc(p.nomeCompleto || p.nome) + '</span><span class="sb" style="display:block">' + tags.join(' · ') + '</span></span><span class="chev">›</span></button>';
  }
  /* KIDS-21: cada ponto obrigatório com status; pendência trava a entrada até a revisão (o banco confere de novo) */
  function fotoOk(p) { return !!p.temFoto && p.fotoValida !== false; }
  function recebe(p) { return p.papel === 'crianca' || p.papel === 'responsavel' || p.podeRetirar; }
  function pontos(p) {
    if (!recebe(p)) return [];
    // KIDS-21: autorização e foto valem 12 meses (o banco calcula; fotoValida só falta antes da migração)
    var ate = function (d) { return d ? 'vale até ' + new Date(d).toLocaleDateString('pt-BR') : ''; };
    var l = [{ ok: !!p.consentimento, nome: p.papel === 'crianca' ? 'Autorização do responsável' : 'Autorização', falta: 'sem autorização válida (vale 12 meses)', ate: ate(p.autorizacaoAte), acao: 'autorizacao', rot: 'Registrar' },
             { ok: fotoOk(p), nome: p.papel === 'crianca' ? 'Foto da criança' : 'Foto', falta: p.temFoto ? 'foto com mais de 12 meses' : 'sem foto', ate: ate(p.fotoAte), acao: 'foto', rot: p.temFoto ? 'Nova foto' : 'Tirar foto' }];
    if (p.papel === 'responsavel') l.push({ ok: !!p.whatsapp, nome: 'WhatsApp', falta: 'sem WhatsApp', acao: 'editarMembro', rot: 'Informar' });
    return l;
  }
  function faltasDe(p, semFone) { return pontos(p).filter(function (i) { return !i.ok && !(semFone && i.acao === 'editarMembro'); }).map(function (i) { return i.falta; }); }
  function linhasStatus(p, lista) {
    return (lista || pontos(p)).map(function (i) {
      return '<div class="kd-row"><div class="info"><div class="nm">' + i.nome + '</div>' + (i.ok ? (i.ate ? '<div class="sb">' + i.ate + '</div>' : '') : '<div class="sb">' + i.falta + '</div>') + '</div>' +
        (i.ok ? pill('OK', 'var(--g-success-ink)') : '<button class="g-btn g-btn--primary g-btn--sm" data-k="' + i.acao + '" data-v="' + esc(p.id) + '">' + i.rot + '</button>') + '</div>';
    }).join('');
  }
  function quemTraz(f) { return (f.membros || []).filter(function (p) { return p.papel !== 'crianca' && (p.papel === 'responsavel' || p.podeRetirar); }); }
  function temFone(f) { return (f.membros || []).some(function (p) { return p.papel === 'responsavel' && p.whatsapp; }); }
  function pendEntrada(f, c) {
    var l = faltasDe(c), q = quemTraz(f);
    if (!q.some(function (a) { return !faltasDe(a, true).length; })) l.push(q.length ? 'responsável sem foto ou autorização' : 'sem responsável');
    if (q.length && !temFone(f)) l.push('responsável sem WhatsApp');
    return l;
  }
  function acoesDe(m, p) {
    function ac(k, txt, cls) { return '<button class="kd-act' + (cls || '') + '" data-k="' + k + '" data-v="' + esc(p.id) + '">' + txt + '</button>'; }
    var st = linhasStatus(p);
    return (st ? st + '<div class="gap"></div>' : '') +
      '<div class="kd-menu">' + ac('foto', p.temFoto ? 'Trocar foto' : 'Tirar foto') + ac('autorizacao', 'Autorização') + (p.papel === 'crianca' ? ac('ficha', 'Saúde e observações (ficha)') : '') +
      ac('editarMembro', 'Editar dados') + (lider(m) ? ac('encerrarMembro', 'Desvincular', ' kd-act--d') : '') + '</div>';
  }
  function acoesPessoa(fmId) {
    var m = U().minAtual(), p = membro(familia(S.aberta), fmId); if (!m || !p) return;
    modal('<h2 class="g-h2">' + esc(p.nomeCompleto || p.nome) + '</h2>' + acoesDe(m, p) + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function telaFamilia(m, f) {
    var g = { responsavel: [], crianca: [], outro: [] };
    (f.membros || []).forEach(function (p) { (g[p.papel] || g.outro).push(p); });
    var h = '<button class="g-btn g-btn--outline g-btn--sm" data-k="voltar" style="margin-bottom:8px">‹ Famílias</button>' +
      '<div class="ini-ola" style="font-size:20px">' + esc(f.nome) + '</div>' + (f.obs ? '<div class="ini-sub">' + esc(f.obs) + '</div>' : '') +
      '<div style="display:flex;flex-wrap:wrap;gap:6px;margin:10px 0">' +
      '<button class="g-btn g-btn--secondary g-btn--sm" data-k="addMembro" data-v="responsavel">+ Responsável</button>' +
      '<button class="g-btn g-btn--secondary g-btn--sm" data-k="addMembro" data-v="crianca">+ Criança</button>' +
      '<button class="g-btn g-btn--secondary g-btn--sm" data-k="addMembro" data-v="outro">+ Outra pessoa que retira</button>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-k="editarFamilia" data-v="' + esc(f.id) + '">Editar família</button></div>';
    g.crianca.forEach(function (c) {
      var pend = pendEntrada(f, c);
      h += pend.length ? '<div class="g-alert g-alert--danger"><b>' + esc(c.nome) + ': entrada travada.</b> ' + esc(pend.join(', ')) + '.</div>' : '<div class="g-alert g-alert--success">' + esc(c.nome) + ': tudo ok para receber.</div>';
    });
    [['responsavel', 'Responsáveis'], ['crianca', 'Crianças'], ['outro', 'Outras pessoas']].forEach(function (s) {
      if (!g[s[0]].length && s[0] === 'outro') return;
      h += '<div class="g-card" style="padding:4px 16px;margin-top:10px"><div style="font-weight:700;margin:8px 0 2px">' + s[1] + '</div>' +
        (g[s[0]].length ? g[s[0]].map(function (p) { return linhaMembro(m, f, p); }).join('') : '<div class="sb" style="padding:8px 0">Ninguém ainda.</div>') + '</div>';
    });
    return h;
  }

  /* ───────── formulários ───────── */
  function formFamilia(f, m) {
    f = f || {};
    modal('<h2 class="g-h2">' + (f.id ? 'Editar família' : 'Nova família') + '</h2>' +
      '<label>Nome da família *</label><input id="kf-nome" value="' + esc(f.nome) + '" placeholder="Ex.: Família Souza">' +
      '<label>Observação</label><input id="kf-obs" value="' + esc(f.obs) + '">' +
      (f.id && lider(m) ? '<label><input type="checkbox" id="kf-inativar" style="width:auto;margin-right:6px">Inativar a família (só o líder)</label><input id="kf-motivo" placeholder="Motivo da inativação">' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarFamilia" data-v="' + esc(f.id || '') + '">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function salvarFamilia(id) {
    var p = { ministerioId: S.min, id: id || null, nome: $('kf-nome').value.trim(), obs: $('kf-obs').value.trim() || null };
    if ($('kf-inativar') && $('kf-inativar').checked) { p.status = 'inactive'; p.motivo = $('kf-motivo').value.trim(); }
    if (!p.nome) return toast('Informe o nome da família.', true);
    rpc('v39_kids_family_save', { p: p }).then(function (r) {
      fechar(); toast(p.status === 'inactive' ? 'Família inativada.' : 'Família salva.');
      S.aberta = p.status === 'inactive' ? null : (r && r.id) || S.aberta;
      return recarregar();
    }).catch(function (e) { toast(traduz(e), true); });
  }
  var PAPEL = { responsavel: 'Responsável', crianca: 'Criança', outro: 'Outra pessoa que retira' };
  function formMembro(papel, p) {
    var novo = !p, f = familia(S.aberta);
    S.form = { papel: p ? p.papel : papel, pessoaId: p ? p.pessoaId : null, fmId: p ? p.id : null, t: 0 };
    var ehCr = S.form.papel === 'crianca', podeEditarDados = !p || p.origem === 'kids';
    if (novo && !ehCr) return formVinculoKids(S.form.papel);   // KIDS-5: adulto novo vem da base (busca) ou da tela de visitante
    modal('<h2 class="g-h2">' + (novo ? 'Adicionar ' + PAPEL[S.form.papel].toLowerCase() : 'Editar ' + esc(p.nome)) + '</h2>' +
      (novo ? '<div class="ini-sub">Busque antes para não cadastrar a mesma pessoa duas vezes.</div>' +
        '<input id="km-busca" data-k-pessoa="1" placeholder="Nome ou final do telefone" autocomplete="off"><div id="km-res"></div>' +
        '<div id="km-sel" class="sb" style="margin:6px 0"></div>' : '') +
      '<div id="km-dados">' +
      '<label>Nome completo' + (novo ? ' *' : '') + '</label><input id="km-nome" value="' + esc(p ? p.nomeCompleto : '') + '"' + (podeEditarDados ? '' : ' disabled') + '>' +
      '<div class="g2"><div><label>Como é chamado(a)</label><input id="km-apelido"' + (podeEditarDados ? '' : ' disabled') + '></div>' +
      '<div><label>Nascimento' + (ehCr || S.form.papel === 'outro' ? ' *' : '') + '</label>' + campoData('km-nasc', p && p.nascimento) + '</div></div>' +
      '<div class="g2"><div><label>Sexo</label><select id="km-sexo"' + (podeEditarDados ? '' : ' disabled') + '><option value=""></option><option' + (p && p.sexo === 'Feminino' ? ' selected' : '') + '>Feminino</option><option' + (p && p.sexo === 'Masculino' ? ' selected' : '') + '>Masculino</option></select></div>' +
      (ehCr ? '<div><label>Situação</label><select id="km-sit"><option value="">segue a família</option><option value="visiting"' + (p && p.situacao === 'visiting' ? ' selected' : '') + '>Visitante</option><option value="active"' + (p && p.situacao === 'active' ? ' selected' : '') + '>Frequenta</option></select></div>'
            : '<div><label>WhatsApp' + (S.form.papel === 'responsavel' ? ' *' : '') + '</label><input id="km-fone" inputmode="tel" placeholder="(11) 98888-7777" value="' + esc(p && p.whatsapp ? fone(p.whatsapp) : '') + '"></div>') + '</div>' +
      '</div>' +
      '<label>Grau de parentesco</label>' + selectParentesco('km-par', S.form.papel, p && p.parentesco) +
      (ehCr ? '' : '<label><input type="checkbox" id="km-retira"' + (!p || p.podeRetirar ? ' checked' : '') + ' style="width:auto;margin-right:6px">Pode retirar a criança (mais de 12 anos, com foto)</label>' +
        '<label><input type="checkbox" id="km-princ"' + (p && p.contatoPrincipal ? ' checked' : '') + ' style="width:auto;margin-right:6px">Contato principal (recebe o WhatsApp da entrada)</label>') +
      (!podeEditarDados ? '<div class="sb">Cadastro geral da igreja: aqui só se completa o que falta (nascimento, WhatsApp).</div>' : '') +
      '<div id="k-dup"></div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarMembro">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    if (f && !novo) S.form.familia = f.id;
  }
  /* KIDS-19: o banco parou o cadastro porque o nome já existe; a pessoa decide dentro da mesma janela (o que foi digitado fica) */
  function mostrarDuplicados(e, salvar) {
    var d = null, box = $('k-dup');
    if (String((e && e.message) || '').indexOf('KIDS_PERSON_DUPLICATE') !== 0 || !box) return false;
    try { d = JSON.parse(e.details).detail.candidatos; } catch (x) { return false; }
    if (!d || !d.length) return false;
    S.form.salvar = salvar; S.form.escolha = null;
    box.innerHTML = '<div class="g-card" style="margin-top:12px;padding:10px 16px;border-left:4px solid var(--g-warning)"><b>Já existe alguém com este nome na igreja</b>' +
      '<div class="sb">Confira antes de criar outro cadastro.</div>' + d.map(function (c) {
        var quando = c.cadastradoEm ? String(c.cadastradoEm).split('-').reverse().join('/') : '';
        return '<div class="row" style="padding:8px 0"><div class="info"><div class="nm">' + esc(c.nome) + '</div><div class="sb">' +
          (c.nascimento ? 'nasc. ' + String(c.nascimento).split('-').reverse().join('/') : 'sem data de nascimento') +
          (c.finalFone ? ' · tel. final ' + esc(c.finalFone) : '') + (c.situacao === 'visiting' ? ' · visitante' : ' · da igreja') +
          (c.emFamilia ? ' · já em família do Kids' : '') + (quando ? ' · cadastro de ' + quando : '') + '</div></div>' +
          '<button class="g-btn g-btn--outline g-btn--sm" data-k="dupEsta" data-v="' + esc(c.pessoaId) + '">É esta pessoa</button></div>';
      }).join('') + '<button class="g-btn g-btn--outline g-btn--sm" data-k="dupOutra">É outra pessoa: cadastrar mesmo assim</button></div>';
    if (box.scrollIntoView) box.scrollIntoView({ block: 'nearest' });
    return true;
  }
  function decidirDuplicado(escolha) {
    if (!S.form || !S.form.salvar) return;
    S.form.escolha = escolha; S.form.salvar();
  }
  function buscarPessoa(q) {
    clearTimeout(S.form && S.form.t);
    var res = $('km-res'); if (!res) return;
    if (String(q || '').trim().length < 2) { res.innerHTML = ''; return; }
    S.form.t = setTimeout(function () {
      rpc('v39_kids_people_search', { p_ministry_id: S.min, p_q: q }).then(function (l) {
        var r = $('km-res'); if (!r) return; l = l || [];
        r.innerHTML = l.length ? '<div class="g-card" style="padding:2px 12px;margin:4px 0">' + l.map(function (x) {
          return '<div class="row cl" data-k="escolherPessoa" data-v="' + esc(x.id) + '" data-nome="' + esc(x.nome) + '" style="cursor:pointer;padding:8px 0"><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
            '<div class="sb">' + (x.idade != null ? x.idade + ' anos · ' : '') + (x.finalFone ? 'tel. final ' + esc(x.finalFone) + ' · ' : '') + (x.situacao === 'visiting' ? 'visitante' : 'da igreja') + (x.emFamilia ? ' · já em família do Kids' : '') + '</div></div></div>';
        }).join('') + '</div>' : '<div class="sb" style="margin:4px 0">Ninguém encontrado: preencha abaixo para cadastrar.</div>';
      }).catch(function (e) { var r = $('km-res'); if (r) r.innerHTML = '<div class="sb">' + esc(traduz(e)) + '</div>'; });
    }, 350);
  }
  function salvarMembro() {
    var F = S.form || {}, f = familia(S.aberta); if (!f) return;
    var p = { ministerioId: S.min, familiaId: f.id, papel: F.papel };
    if (F.fmId) p.id = F.fmId;
    if (F.pessoaId) p.pessoaId = F.pessoaId;
    var nascM = lerData('km-nasc'); if (nascM === null) return toast('Data de nascimento inválida: use dd/mm/aaaa.', true);
    var pes = { nome: ($('km-nome') || {}).value, apelido: ($('km-apelido') || {}).value, nascimento: nascM || null,
                sexo: ($('km-sexo') || {}).value || null, whatsapp: $('km-fone') ? $('km-fone').value : null };
    Object.keys(pes).forEach(function (k) { if (typeof pes[k] === 'string') pes[k] = pes[k].trim(); if (pes[k] === '') pes[k] = null; });
    p.pessoa = pes;
    if ($('km-par')) p.parentesco = $('km-par').value || null;
    if (!p.pessoaId && !pes.nome) return toast('Informe o nome ou escolha alguém na busca.', true);
    if (F.papel !== 'crianca') { p.podeRetirar = !!($('km-retira') && $('km-retira').checked); p.contatoPrincipal = !!($('km-princ') && $('km-princ').checked); }
    else if ($('km-sit') && $('km-sit').value) p.situacao = $('km-sit').value;
    var escM = F.escolha || {}; F.escolha = null;   // KIDS-19
    if (escM.id) p.pessoaId = escM.id;
    if (escM.nova) p.confirmaNovaPessoa = true;
    rpc('v39_kids_member_save', { p: p }).then(function () { fechar(); toast('Salvo.'); return recarregar(); })
      .catch(function (e) { if (!mostrarDuplicados(e, salvarMembro)) toast(traduz(e), true); });
  }
  function semMotivo(v) { return v.trim() ? '' : 'Informe o motivo.'; }   // PROMPT-1: validação das janelas de motivo do Kids
  function encerrarMembro(fmId) {
    var f = familia(S.aberta), p = membro(f, fmId); if (!p) return;
    window.gPedirTexto({ texto: 'Motivo para tirar ' + p.nome + ' da família ' + f.nome + ':', erro: semMotivo }).then(function (motivo) {   // PROMPT-1
      if (motivo === null) return;
      rpc('v39_kids_member_save', { p: { ministerioId: S.min, id: fmId, status: 'ended', motivo: motivo.trim() } })
        .then(function () { toast('Retirado da família.'); return recarregar(); }).catch(function (e) { toast(traduz(e), true); });
    });
  }

  /* autorização (LGPD) */
  var TERMO = 'Autorizo a igreja a guardar o cadastro, a foto do rosto (para conferência na entrega) e, no caso da criança, alergias, doenças e restrições, para o cuidado no Kids enquanto a criança participar (até 12 anos).';
  function formAutorizacao(fmId) {
    var f = familia(S.aberta), p = membro(f, fmId); if (!p) return;
    var menor = p.papel === 'crianca' || (p.idade != null && p.idade < 18);
    var resp = (f.membros || []).filter(function (x) { return x.papel === 'responsavel'; });
    S.form = { fmId: fmId, pessoaId: p.pessoaId };
    modal('<h2 class="g-h2">Autorização · ' + esc(p.nome) + '</h2>' +
      '<div class="g-card" style="padding:10px 14px;font-size:13px;line-height:1.5;background:var(--g-cloud)">' + esc(TERMO) + '</div><div class="sb">A autorização vale por 12 meses.</div>' +
      (p.consentimento
        ? '<div class="g-alert g-alert--warning" style="margin-top:10px">Autorização registrada.</div><label>Para revogar, informe o motivo</label><input id="ka-motivo">' +
          (menor ? '<label>Responsável</label><select id="ka-por">' + resp.map(function (x) { return '<option value="' + esc(x.pessoaId) + '">' + esc(x.nome) + '</option>'; }).join('') + '</select>' : '') +
          '<div class="gap"></div><button class="g-btn g-btn--secondary" data-k="revogar">Revogar autorização</button>'
        : (menor ? (resp.length ? '<label>Quem autoriza (responsável) *</label><select id="ka-por">' + resp.map(function (x) { return '<option value="' + esc(x.pessoaId) + '">' + esc(x.nome) + '</option>'; }).join('') + '</select>'
                                : '<div class="g-alert g-alert--danger" style="margin-top:10px">Cadastre antes um responsável nesta família.</div>')
                 : '<div class="sb" style="margin-top:8px">A própria pessoa autoriza.</div>') +
          '<div class="sb">Leia o texto acima para a pessoa e registre só depois que ela concordar.</div>' +
          (menor && !resp.length ? '' : '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="autorizar">Registrar autorização</button>')) +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function gravarAutorizacao(status) {
    var F = S.form || {}, p = { ministerioId: S.min, pessoaId: F.pessoaId, status: status };
    if ($('ka-por')) p.autorizadoPorId = $('ka-por').value;
    if (status === 'revoked') { p.motivo = ($('ka-motivo') || {}).value; if (!p.motivo || !p.motivo.trim()) return toast('Informe o motivo.', true); }
    rpc('v39_kids_consent_set', { p: p }).then(function () { fechar(); toast(status === 'granted' ? 'Autorização registrada.' : 'Autorização revogada.'); return recarregar(); })
      .catch(function (e) { toast(traduz(e), true); });
  }

  /* ficha da criança (abre só quando pedida: cada abertura fica na auditoria) */
  function abrirFicha(fmId) {
    var f = familia(S.aberta), p = membro(f, fmId); if (!p) return;
    if (!p.consentimento) return toast('Registre antes a autorização do responsável.', true);
    rpc('v39_kids_child_profile', { p_ministry_id: S.min, p_person_id: p.pessoaId }).then(function (k) {
      k = k || {}; S.form = { pessoaId: p.pessoaId };
      function campo(id, rot, v, ph) { return '<label>' + rot + '</label><textarea id="kp-' + id + '" rows="2" placeholder="' + esc(ph || '') + '">' + esc(v || '') + '</textarea>'; }
      modal('<h2 class="g-h2">Ficha · ' + esc(p.nome) + '</h2><div class="sb">Informação de saúde: uso só da equipe do Kids. Quem abre fica registrado.</div>' +
        campo('alergias', 'Alergias', k.alergias, 'Ex.: amendoim, dipirona') + campo('doencas', 'Doenças / condições', k.doencas) +
        campo('restricoes', 'Restrições (alimentação, atividades)', k.restricoes) + campo('medicamentos', 'Medicamentos', k.medicamentos) +
        campo('obs', 'Outras observações', k.obs) +
        '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarFicha">Salvar ficha</button>' +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function salvarFicha() {
    var p = { ministerioId: S.min, pessoaId: (S.form || {}).pessoaId };
    ['alergias', 'doencas', 'restricoes', 'medicamentos', 'obs'].forEach(function (k) { p[k] = ($('kp-' + k) || {}).value || null; });
    rpc('v39_kids_child_profile_save', { p: p }).then(function () { fechar(); toast('Ficha salva.'); return recarregar(); })
      .catch(function (e) { toast(traduz(e), true); });
  }

  /* foto do rosto: câmera do celular, reduz no aparelho, envia ao bucket person-photos e registra */
  function pedirFoto(fmId) {
    var f = familia(S.aberta), p = membro(f, fmId); if (!p) return;
    if (!p.consentimento) return toast('Registre antes a autorização' + (p.papel === 'crianca' ? ' do responsável.' : ' da pessoa.'), true);
    abrirCamera('Foto · ' + p.nome, function (blob) { enviarFotoBlob(p, blob); });   // KIDS-5: câmera ao vivo (galeria como opção)
  }
  function reduzirEEnviar(p, arq) {
    var fr = new FileReader();
    fr.onload = function () {
      var img = new Image();
      img.onload = function () {
        var max = 800, e = Math.min(1, max / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.round(img.width * e); cv.height = Math.round(img.height * e);
        cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
        cv.toBlob(function (blob) {
          if (!blob) return toast('Não foi possível ler a foto.', true);
          var ig = U().igrejaId(), caminho = ig + '/people/' + p.pessoaId + '/' + uuid4().toLowerCase() + '.jpg';
          toast('Enviando foto…');
          U().cliente().then(function (cl) {
            return cl.storage.from('person-photos').upload(caminho, blob, { contentType: 'image/jpeg', upsert: false });
          }).then(function (u) {
            if (u && u.error) throw u.error;
            return rpc('v39_inst_register_photo', { p_person_id: p.pessoaId, p_storage_path: caminho, p_original_file_name: 'kids.jpg', p_checksum_sha256: null });
          }).then(function () { delete S.fotoPedida[p.pessoaId]; delete S.fotos[p.pessoaId]; toast('Foto salva.'); return recarregar(); })
            .catch(function (er) { toast(traduz(er), true); });
        }, 'image/jpeg', 0.82);
      };
      img.onerror = function () { toast('Arquivo de imagem inválido.', true); };
      img.src = fr.result;
    };
    fr.readAsDataURL(arq);
  }

  /* saída aos 12 anos (líder) */
  function formConcluir(pessoaId, famId) {
    var f = familia(famId), p = f && (f.membros || []).filter(function (x) { return x.pessoaId === pessoaId; })[0]; if (!p) return;
    S.form = { pessoaId: pessoaId };
    modal('<h2 class="g-h2">Concluir Kids · ' + esc(p.nome) + '</h2>' +
      '<div class="ini-sub">A ficha de saúde é encerrada e apagada, a criança sai da família no Kids e o cadastro vai para o geral da igreja (a foto fica).</div>' +
      (p.temCpf ? '<div class="sb">Tem CPF: passa a membro.</div>' : '<label>CPF (opcional)</label><input id="kc-cpf" inputmode="numeric" placeholder="Sem CPF: fica como frequentador com pendência">') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="confirmarConcluir">Concluir</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function concluir() {
    var p = { ministerioId: S.min, pessoaId: (S.form || {}).pessoaId };
    if ($('kc-cpf') && $('kc-cpf').value.trim()) p.cpf = $('kc-cpf').value.trim();
    rpc('v39_kids_child_graduate', { p: p }).then(function (r) {
      fechar(); toast(r && r.pendenciaCpf ? 'Saiu do Kids. Ficou como frequentador (pendência de CPF).' : 'Saiu do Kids e passou a membro.');
      return recarregar();
    }).catch(function (e) { toast(traduz(e), true); });
  }

  function recarregar() {
    var m = { id: S.min };
    return Promise.resolve(carregar(m, true)).then(function (r) {
      if (S.resolver && Date.now() - S.resolver.t < 180000) resolver(S.resolver.id);   // KIDS-20: completou o que faltava, volta para a entrada
      return r;
    });
  }

  /* ═════════ KIDS-5: cadastro a partir da criança (sem etapa "família"), parentesco, câmera ═════════ */
  var PAR_ADULTO = ['Pai', 'Mãe', 'Padrasto', 'Madrasta', 'Avô', 'Avó', 'Tio', 'Tia', 'Irmão', 'Irmã', 'Primo', 'Prima', 'Tutor legal', 'Cônjuge', 'Outro'];
  var PAR_CRIANCA = ['Filho', 'Filha', 'Neto', 'Neta', 'Enteado', 'Enteada', 'Sobrinho', 'Sobrinha', 'Irmão', 'Irmã', 'Primo', 'Prima', 'Outro'];
  var PAR_TODOS = PAR_ADULTO.concat(['Filho', 'Filha', 'Neto', 'Neta', 'Enteado', 'Enteada', 'Sobrinho', 'Sobrinha']);
  function selectParentesco(id, papel, atual) {
    var l = papel === 'crianca' ? PAR_CRIANCA : papel === 'todos' ? PAR_TODOS : PAR_ADULTO;
    return '<select id="' + id + '"><option value="">— escolha —</option>' + l.map(function (x) { return '<option' + (x === atual ? ' selected' : '') + '>' + esc(x) + '</option>'; }).join('') + '</select>';
  }
  /* KIDS-7: data digitada como dd/mm/aaaa (o campo de data do navegador vinha vazio em alguns aparelhos) */
  function campoData(id, iso) {
    var v = iso ? String(iso).slice(0, 10).split('-').reverse().join('/') : '';
    return '<input id="' + id + '" data-k-data="1" inputmode="numeric" maxlength="10" placeholder="dd/mm/aaaa" autocomplete="off" value="' + esc(v) + '">';
  }
  function mascaraData(v) { var d = String(v || '').replace(/\D/g, '').slice(0, 8); return d.length > 4 ? d.slice(0, 2) + '/' + d.slice(2, 4) + '/' + d.slice(4) : d.length > 2 ? d.slice(0, 2) + '/' + d.slice(2) : d; }
  /* devolve 'aaaa-mm-dd', '' (vazio) ou null (inválida) */
  function lerData(id) {
    var el = $(id); if (!el) return '';
    var v = String(el.value || '').trim(); if (!v) return '';
    if (/^\d{4}-\d{2}-\d{2}$/.test(v)) return v;
    var m = v.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/); if (!m) return null;
    var d = +m[1], mo = +m[2], a = +m[3], dt = new Date(a, mo - 1, d);
    if (dt.getFullYear() !== a || dt.getMonth() !== mo - 1 || dt.getDate() !== d || dt > new Date() || a < 1900) return null;
    return a + '-' + ('0' + mo).slice(-2) + '-' + ('0' + d).slice(-2);
  }
  /* parentesco da criança deduzido do parentesco do responsável e do sexo da criança */
  function parentescoInverso(parResp, sexo) {
    var f = sexo === 'Feminino';
    var m = { 'Pai': f ? 'Filha' : 'Filho', 'Mãe': f ? 'Filha' : 'Filho', 'Padrasto': f ? 'Enteada' : 'Enteado', 'Madrasta': f ? 'Enteada' : 'Enteado',
              'Avô': f ? 'Neta' : 'Neto', 'Avó': f ? 'Neta' : 'Neto', 'Tio': f ? 'Sobrinha' : 'Sobrinho', 'Tia': f ? 'Sobrinha' : 'Sobrinho',
              'Irmão': f ? 'Irmã' : 'Irmão', 'Irmã': f ? 'Irmã' : 'Irmão', 'Primo': f ? 'Prima' : 'Primo', 'Prima': f ? 'Prima' : 'Primo' };
    return parResp ? (m[parResp] || 'Outro') : null;
  }
  /* crianças (uma linha por criança, juntando os núcleos em que ela aparece) */
  function criancas() {
    var mapa = {}, l = [];
    (S.lista || []).forEach(function (f) { (f.membros || []).forEach(function (p) {
      if (p.papel !== 'crianca') return;
      if (!mapa[p.pessoaId]) { mapa[p.pessoaId] = { p: p, familias: [] }; l.push(mapa[p.pessoaId]); }
      mapa[p.pessoaId].familias.push(f);
    }); });
    return l.sort(function (a, b) { return String(a.p.nome).localeCompare(String(b.p.nome)); });
  }
  function adultosDa(x) {
    var vistos = {}, l = [];
    x.familias.forEach(function (f) { (f.membros || []).forEach(function (p) { if (p.papel !== 'crianca' && !vistos[p.pessoaId]) { vistos[p.pessoaId] = true; l.push(p); } }); });
    return l.sort(function (a, b) { return (a.papel === 'responsavel' ? 0 : 1) - (b.papel === 'responsavel' ? 0 : 1); });
  }
  function telaCriancas(m) {
    if (!U()) return '';
    if (S.min !== m.id || S.lista === null) { setTimeout(function () { carregar(m, false); }, 0); return '<div class="g-empty">Carregando crianças…</div>'; }
    var l = criancas();
    if (S.crianca) { var x = l.filter(function (y) { return y.p.pessoaId === S.crianca; })[0]; if (x) return telaCrianca(m, x); S.crianca = null; }
    var h = '';
    if (S.erro) h += '<div class="g-alert g-alert--danger">' + esc(S.erro) + '</div>';
    h += '<input data-k-busca="1" value="' + esc(S.q) + '" placeholder="Buscar criança ou responsável" style="margin-top:4px">';
    h += '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="novaCrianca">+ Criança</button>';
    var doze = l.filter(function (x) { return x.p.completouIdade; });
    if (doze.length) {
      h += '<div class="g-card" style="margin-top:12px;padding:10px 16px;border-left:4px solid var(--g-warning)"><b>Completaram ' + esc(m.idadeMax || 12) + ' anos</b>' +
        '<div class="sb" style="margin:2px 0 6px">Saem do Kids e vão para o cadastro geral da igreja.' + (lider(m) ? '' : ' O líder conclui a saída.') + '</div>' +
        doze.map(function (x) {
          return '<div class="row" style="padding:6px 0">' + foto(x.p, 34) + '<div class="info" style="margin-left:10px"><div class="nm">' + esc(x.p.nome) + ' · ' + esc(x.p.idade) + ' anos</div></div>' +
            (lider(m) ? '<button class="g-btn g-btn--outline g-btn--sm" data-k="concluir" data-v="' + esc(x.p.pessoaId) + '" data-f="' + esc(x.familias[0].id) + '">Concluir Kids</button>' : '') + '</div>';
        }).join('') + '</div>';
    }
    var q = S.q.trim().toLowerCase();
    var vis = l.filter(function (x) { return !q || String(x.p.nomeCompleto || x.p.nome).toLowerCase().indexOf(q) >= 0 || adultosDa(x).some(function (a) { return String(a.nomeCompleto || a.nome).toLowerCase().indexOf(q) >= 0; }); });
    if (!vis.length) return h + '<div class="g-card" style="margin-top:12px"><div class="g-empty">' + (q ? 'Nada encontrado.' : 'Nenhuma criança cadastrada.') + '</div></div>';
    h += '<div class="g-card" style="padding:4px 16px;margin-top:12px">' + vis.map(function (x) {
      var p = x.p, rs = adultosDa(x).filter(function (a) { return a.papel === 'responsavel'; }), al = [];
      if (p.temAlergia) al.push(pill('alergia', 'var(--g-danger)'));
      var pend = pendEntrada(x.familias[0], p);
      al.push(pend.length ? pill('entrada travada', 'var(--g-danger)') : pill('OK', 'var(--g-success-ink)'));
      return '<div class="row cl" data-k="abrirCrianca" data-v="' + esc(p.pessoaId) + '" style="cursor:pointer;gap:10px">' + foto(p, 40) +
        '<div class="info"><div class="nm">' + esc(p.nome) + ' <span class="sb">' + esc(p.idade) + ' anos</span> ' + al.join(' ') + '</div>' +
        '<div class="sb">' + (rs.length ? rs.map(function (a) { return esc(a.nome) + (a.parentesco ? ' (' + esc(a.parentesco) + ')' : ''); }).join(', ') : 'sem responsável') + '</div></div>' +
        '<span style="color:var(--tx3);font-size:18px">›</span></div>';
    }).join('') + '</div>';
    return h;
  }
  /* ═════════ KIDS-23: o responsável confirma pelo QR code; a equipe confere antes de liberar ═════════ */
  function adultosQr(x) { return adultosDa(x).filter(function (a) { return a.papel === 'responsavel' || a.podeRetirar; }); }
  function carregarLinks(x) {
    var id = x.p.pessoaId; S.links = S.links || {};
    if (S.links[id] !== undefined) return;
    S.links[id] = null;   // null = sem resposta (ou sem permissão / servidor sem KIDS_23): o botão não aparece
    rpc('v39_kids_link_list', { p: { ministerioId: S.min, pessoas: adultosQr(x).map(function (a) { return a.pessoaId; }) } })
      .then(function (l) { S.links[id] = l || []; pintar(); }).catch(function () {});
  }
  function blocoQr(x) {
    carregarLinks(x);
    var l = S.links[x.p.pessoaId], h = ''; if (!l) return '';
    l.filter(function (k) { return k.status === 'sent'; }).forEach(function (k) {
      h += '<div class="g-alert g-alert--warning"><b>' + esc(k.nome) + ' enviou pelo celular.</b> Confira antes de liberar.</div>' +
        '<button class="g-btn g-btn--primary" data-k="qrConferir" data-v="' + esc(k.id) + '" style="width:100%;margin-bottom:8px">Conferir</button>';
    });
    var falta = faltasDe(x.p, true).length || adultosQr(x).some(function (a) { return faltasDe(a, true).length; });
    if (!h && falta && adultosQr(x).length) h = '<button class="g-btn g-btn--secondary" data-k="qrAbrir" data-v="' + esc(x.p.pessoaId) + '" style="width:100%;margin-bottom:8px">Atualizar pelo QR code</button>';
    return h;
  }
  function qrAbrir() {
    var x = S.qrCrianca; if (!x) return;
    modal('<h2 class="g-h2">Quem vai atualizar?</h2><div class="sb">O link é só dessa pessoa.</div><div class="gap"></div>' + adultosQr(x).map(function (a) {
      return '<button class="g-btn g-btn--secondary" data-k="qrGerar" data-v="' + esc(a.pessoaId) + '" style="width:100%;margin-bottom:8px">' + esc(a.nome) + (a.parentesco ? ' (' + esc(a.parentesco) + ')' : '') + '</button>';
    }).join('') + '<button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function urlQr(token) { return location.origin + location.pathname.replace(/[^\/]*$/, '') + 'confirmar.html#' + token; }
  function libQr() {
    if (window.qrcode) return Promise.resolve();
    return new Promise(function (ok, no) { var s = document.createElement('script'); s.src = 'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.js'; s.crossOrigin = 'anonymous'; s.onload = ok; s.onerror = no; document.head.appendChild(s); });
  }
  function criarLink(gid, canal) {
    return rpc('v39_kids_link_create', { p: { ministerioId: S.min, responsavelId: gid, canal: canal } });
  }
  function qrGerar(gid) {
    var x = S.qrCrianca, a = x && adultosQr(x).filter(function (y) { return y.pessoaId === gid; })[0]; if (!a) return;
    criarLink(gid, 'presencial').then(function (r) {
      S.qr = { id: r.id, resp: a, ate: new Date(r.expiraEm).getTime(), crianca: x.p.pessoaId };
      delete S.links[x.p.pessoaId];
      modal('<h2 class="g-h2">Peça para ' + esc(a.nome) + ' apontar a câmera</h2>' +
        '<div id="qr-img" style="width:220px;height:220px;margin:12px auto"></div>' +
        '<div class="sb" id="qr-tempo" style="text-align:center"></div>' +
        '<div class="g-alert g-alert--warning" id="qr-espera">Aguardando ' + esc(a.nome) + ' enviar. Esta tela atualiza sozinha.</div>' +
        '<div id="qr-wa">' + (a.whatsapp ? '<button class="g-btn g-btn--secondary" data-k="qrWhats" style="width:100%">Enviar por WhatsApp (vale 7 dias)</button>' : '') + '</div>' +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="qrCancelar">Cancelar este link</button> <button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
      libQr().then(function () { var el = $('qr-img'); if (!el) return; var g = window.qrcode(0, 'M'); g.addData(urlQr(r.token)); g.make(); el.innerHTML = g.createSvgTag({ scalable: true }); })
        .catch(function () { var el = $('qr-img'); if (el) el.textContent = 'Não foi possível desenhar o QR code.'; });
      vigiarQr();
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function vigiarQr() {
    clearInterval(S.qrTimer);
    var n = 0;
    S.qrTimer = setInterval(function () {
      var el = $('qr-tempo'); if (!el || !S.qr) return clearInterval(S.qrTimer);
      var seg = Math.max(0, Math.round((S.qr.ate - Date.now()) / 1000));
      el.textContent = seg ? 'Restam ' + Math.floor(seg / 60) + ':' + ('0' + seg % 60).slice(-2) + ' · um envio só' : 'Link vencido. Feche e gere outro.';
      if (++n % 5) return;
      var q = S.qr;
      rpc('v39_kids_link_list', { p: { ministerioId: S.min, pessoas: [q.resp.pessoaId] } }).then(function (l) {
        var k = (l || []).filter(function (y) { return y.id === q.id && y.status === 'sent'; })[0];
        if (!k || S.qr !== q || !$('qr-tempo')) return;
        clearInterval(S.qrTimer); S.links[q.crianca] = l; conferir(k); pintar();
      }).catch(function () {});
    }, 1000);
  }
  function qrWhats() {
    var q = S.qr; if (!q) return;
    criarLink(q.resp.pessoaId, 'whatsapp').then(function (r) {
      clearInterval(S.qrTimer); S.qr = null;
      var texto = 'Olá, ' + q.resp.nome + '! Para atualizar o cadastro do Kids, abra o link (vale 7 dias, só para você): ' + urlQr(r.token);
      modal('<h2 class="g-h2">Link pronto</h2><div class="sb">O QR code anterior deixou de valer.</div><div class="gap"></div>' +
        '<a class="g-btn g-btn--primary" style="width:100%" target="_blank" rel="noopener" href="https://wa.me/55' + esc(String(q.resp.whatsapp).replace(/\D/g, '')) + '?text=' + encodeURIComponent(texto) + '">Abrir o WhatsApp</a>' +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function fecharLink(id, acao) { return rpc('v39_kids_link_close', { p: { ministerioId: S.min, id: id, acao: acao } }); }
  function qrCancelar() {
    if (!S.qr) return; var q = S.qr; clearInterval(S.qrTimer);
    fecharLink(q.id, 'cancelar').then(function () { delete S.links[q.crianca]; S.qr = null; fechar(); toast('Link cancelado.'); pintar(); }).catch(function (e) { toast(traduz(e), true); });
  }
  function conferir(k) {
    S.conf = k;
    modal('<h2 class="g-h2">Conferir o envio de ' + esc(k.nome) + '</h2>' + (k.itens || []).map(function (i) {
      return (i.autorizacao ? '<div class="g-alert g-alert--success">Autorização aceita' + (i.quem === 'crianca' ? ' para ' + esc(i.nome) : '') + ', pelo celular.</div>' : '') +
        (i.foto ? '<div style="font-weight:700;margin:8px 0 4px">Foto de ' + esc(i.nome) + '</div><img src="' + esc(i.imagem || '') + '" alt="Foto enviada" style="width:100%;max-height:300px;object-fit:contain">' : '');
    }).join('') + '<div class="gap"></div><b>A foto é mesmo de quem está na sua frente?</b><div class="gap"></div>' +
      '<button class="g-btn g-btn--primary" data-k="qrAprovar" style="width:100%">Sim, aprovar e liberar</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-k="qrRecusar">Não, recusar</button> <button class="g-btn g-btn--outline" data-a="fechar">Depois</button>');
  }
  function qrConferir(id) {
    var x = S.qrCrianca, k = x && (S.links[x.p.pessoaId] || []).filter(function (y) { return y.id === id; })[0]; if (k) conferir(k);
  }
  function blobDe(dataUrl) {
    var bin = atob(String(dataUrl).split(',')[1] || ''), a = new Uint8Array(bin.length), i;
    for (i = 0; i < bin.length; i++) a[i] = bin.charCodeAt(i);
    return new Blob([a], { type: 'image/jpeg' });
  }
  function salvarFotoQr(f) {
    var caminho = U().igrejaId() + '/people/' + f.pessoaId + '/' + uuid4().toLowerCase() + '.jpg';
    return U().cliente().then(function (cl) { return cl.storage.from('person-photos').upload(caminho, blobDe(f.imagem), { contentType: 'image/jpeg', upsert: false }); })
      .then(function (u) { if (u && u.error) throw u.error; return rpc('v39_inst_register_photo', { p_person_id: f.pessoaId, p_storage_path: caminho, p_original_file_name: 'kids-qr.jpg', p_checksum_sha256: null }); })
      .then(function () { delete S.fotos[f.pessoaId]; delete S.fotoPedida[f.pessoaId]; });
  }
  function qrAprovar(v, botao) {
    var k = S.conf; if (!k) return; if (botao) botao.disabled = true;
    fecharLink(k.id, 'autorizar')
      .then(function (r) { return (r.fotos || []).reduce(function (p, f) { return p.then(function () { return salvarFotoQr(f); }); }, Promise.resolve()); })
      .then(function () { return fecharLink(k.id, 'concluir'); })
      .then(function () { S.conf = null; S.links = {}; fechar(); toast('Cadastro atualizado.'); return recarregar(); })
      .catch(function (e) { if (botao) botao.disabled = false; toast(traduz(e), true); });
  }
  function qrRecusar() {
    var k = S.conf; if (!k) return;
    fecharLink(k.id, 'recusar').then(function () { S.conf = null; S.links = {}; fechar(); toast('Envio recusado. Gere outro QR code.'); pintar(); }).catch(function (e) { toast(traduz(e), true); });
  }
  function telaCrianca(m, x) {
    S.qrCrianca = x;
    var f = x.familias[0]; S.aberta = f.id;
    var ad = adultosDa(x), irmaos = [];
    x.familias.forEach(function (fa) { (fa.membros || []).forEach(function (p) { if (p.papel === 'crianca' && p.pessoaId !== x.p.pessoaId && irmaos.indexOf(p) < 0) irmaos.push(p); }); });
    var h = '<button class="g-btn g-btn--outline g-btn--sm" data-k="voltarCriancas" style="margin-bottom:8px">‹ Crianças</button>' +
      '<div class="g-card" style="padding:12px 16px"><div style="display:flex;gap:12px;align-items:center">' + foto(x.p, 72) + '<div><div class="nm" style="font-size:18px">' + esc(x.p.nomeCompleto || x.p.nome) + '</div><div class="sb">' + esc(x.p.idade) + ' anos · ' + (x.p.situacao === 'visiting' ? 'visitante' : 'frequenta') + '</div></div></div>' +
      (pendEntrada(f, x.p).length ? '<div class="g-alert g-alert--danger"><b>Entrada travada.</b> Revise: ' + esc(pendEntrada(f, x.p).join(', ')) + '.</div>' : '<div class="g-alert g-alert--success">Tudo ok para receber.</div>') +
      (x.p.temAlergia || x.p.temRestricao ? '<div class="g-alert g-alert--danger">' + (x.p.temAlergia ? 'Alergia' : 'Restrição') + ' na ficha.</div>' : '') + blocoQr(x) + acoesDe(m, x.p) + '</div>' +
      '<div class="g-card" style="padding:4px 16px;margin-top:10px"><div style="font-weight:700;margin:8px 0 2px">Responsáveis e quem pode retirar</div>' +
      (ad.length ? ad.map(function (p) { return linhaMembro(m, f, p); }).join('') : '<div class="sb" style="padding:8px 0">Nenhum responsável ainda.</div>') +
      '<div style="display:flex;gap:6px;flex-wrap:wrap;margin:10px 0"><button class="g-btn g-btn--secondary g-btn--sm" data-k="addVinculo" data-v="responsavel">+ Responsável</button>' +
      '<button class="g-btn g-btn--secondary g-btn--sm" data-k="addVinculo" data-v="outro">+ Outra pessoa que retira</button></div></div>';
    // KIDS-24: a edição da família tinha ficado só na tela antiga por família, sem caminho até ela
    x.familias.forEach(function (fa) { h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="editarFamilia" data-v="' + esc(fa.id) + '" style="width:100%">Editar família (' + esc(fa.nome) + ')</button>'; });
    if (irmaos.length) h += '<div class="g-card" style="padding:4px 16px;margin-top:10px"><div style="font-weight:700;margin:8px 0 2px">Irmãos no Kids</div>' + irmaos.map(function (p) {
      return '<div class="row cl" data-k="abrirCrianca" data-v="' + esc(p.pessoaId) + '" style="cursor:pointer;gap:10px">' + foto(p, 32) + '<div class="info"><div class="nm">' + esc(p.nome) + ' <span class="sb">' + esc(p.idade) + ' anos</span></div></div></div>';
    }).join('') + '</div>';
    return h;
  }
  /* busca na base (nome ou final do telefone) para escolher responsável/quem retira */
  function caixaBusca(id, rotulo) {
    return '<label>' + rotulo + '</label><input id="' + id + '-q" data-k-base="' + id + '" placeholder="Nome ou final do telefone" autocomplete="off">' +
      '<div id="' + id + '-res"></div><div id="' + id + '-sel" class="sb" style="margin:6px 0">Ninguém escolhido.</div>' +
      '<button class="g-btn g-btn--outline g-btn--sm" data-k="cadastrarVisitante">Não achou? Cadastrar na tela de visitante</button>';
  }
  function buscarBase(campo, q) {
    clearTimeout(S.tBase);
    var res = $(campo + '-res'); if (!res) return;
    if (String(q || '').trim().length < 2) { res.innerHTML = ''; return; }
    S.tBase = setTimeout(function () {
      rpc('v39_kids_people_search', { p_ministry_id: S.min, p_q: q }).then(function (l) {
        var r = $(campo + '-res'); if (!r) return; l = (l || []).filter(function (x) { return x.idade == null || x.idade >= 13; });
        r.innerHTML = l.length ? '<div class="g-card" style="padding:2px 12px;margin:4px 0">' + l.map(function (x) {
          return '<div class="row cl" data-k="escolherBase" data-v="' + esc(x.id) + '" data-campo="' + campo + '" data-nome="' + esc(x.nome) + '" style="cursor:pointer;padding:8px 0"><div class="info"><div class="nm">' + esc(x.nome) + '</div>' +
            '<div class="sb">' + (x.idade != null ? x.idade + ' anos · ' : '') + (x.finalFone ? 'tel. final ' + esc(x.finalFone) : 'sem telefone') + ' · ' + (x.situacao === 'visiting' ? 'visitante' : 'da igreja') + '</div></div></div>';
        }).join('') + '</div>' : '<div class="sb" style="margin:4px 0">Ninguém encontrado na base da igreja.</div>';
      }).catch(function (e) { var r = $(campo + '-res'); if (r) r.innerHTML = '<div class="sb">' + esc(traduz(e)) + '</div>'; });
    }, 350);
  }
  function formNovaCrianca(retorno) {
    S.form = { respId: retorno && retorno.respId || null };
    modal('<h2 class="g-h2">Nova criança</h2>' +
      '<label>Nome completo *</label><input id="kc-nome">' +
      '<div class="g2"><div><label>Como é chamada</label><input id="kc-apelido"></div><div><label>Nascimento *</label>' + campoData('kc-nasc') + '</div></div>' +
      '<div class="g2"><div><label>Sexo *</label><select id="kc-sexo"><option value=""></option><option>Feminino</option><option>Masculino</option></select></div>' +
      '<div><label>Situação</label><select id="kc-sit"><option value="">segue o responsável</option><option value="visiting">Visitante</option><option value="active">Frequenta</option></select></div></div>' +
      '<div style="margin-top:12px;padding-top:10px;border-top:1px solid var(--ln)">' + caixaBusca('kc-resp', 'Responsável (da base da igreja) *') +
      '<label style="margin-top:8px">O responsável é (da criança)</label>' + selectParentesco('kc-parresp', 'responsavel') +
      '<div class="sb">O parentesco da criança é deduzido (ex.: Pai → Filho/Filha, conforme o sexo).</div></div>' +
      '<div class="sb" style="margin-top:6px">Depois de salvar: foto, autorização, ficha e outras pessoas que podem retirar.</div>' +
      '<div id="k-dup"></div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarNovaCrianca">Salvar criança</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
    if (retorno && retorno.respId) marcarEscolhido('kc-resp', retorno.respId, retorno.respNome);
  }
  function marcarEscolhido(campo, id, nome) {
    if (campo === 'kc-resp') S.form.respId = id; else S.form.vinId = id;
    var s = $(campo + '-sel'); if (s) s.innerHTML = 'Escolhido: <b>' + esc(nome) + '</b>';
    var r = $(campo + '-res'); if (r) r.innerHTML = '';
    var q = $(campo + '-q'); if (q) q.value = '';
  }
  function salvarNovaCrianca() {
    var nasc = lerData('kc-nasc');
    var c = { nome: $('kc-nome').value.trim(), apelido: $('kc-apelido').value.trim() || null, nascimento: nasc || null, sexo: $('kc-sexo').value || null };
    if (!c.nome) return toast('Informe o nome da criança.', true);
    if (nasc === null) return toast('Data de nascimento inválida: use dd/mm/aaaa.', true);
    if (!c.nascimento) return toast('Informe a data de nascimento.', true);
    c.parentesco = parentescoInverso($('kc-parresp').value, c.sexo);
    if (!c.sexo) return toast('Informe o sexo (define a sala).', true);
    if (!S.form.respId) return toast('Escolha o responsável na busca ou cadastre pela tela de visitante.', true);
    var p = { ministerioId: S.min, responsavelId: S.form.respId, parentescoResponsavel: $('kc-parresp').value || null, crianca: c, situacao: $('kc-sit').value || null };
    var escC = S.form.escolha || {}; S.form.escolha = null;   // KIDS-19
    if (escC.id) p.criancaId = escC.id;
    if (escC.nova) p.confirmaNovaPessoa = true;
    rpc('v39_kids_child_register', { p: p }).then(function (r) {
      fechar(); toast((escC.id ? 'Cadastro existente ligado ao Kids.' : 'Criança cadastrada.') + ' Agora a foto e a autorização.'); S.crianca = r && r.criancaId; return recarregar();
    }).catch(function (e) { if (!mostrarDuplicados(e, salvarNovaCrianca)) toast(traduz(e), true); });
  }
  function formVinculoKids(papel) {
    S.form = { papel: papel, vinId: null };
    modal('<h2 class="g-h2">' + (papel === 'responsavel' ? 'Adicionar responsável' : 'Outra pessoa que pode retirar') + '</h2>' + caixaBusca('kv', 'Pessoa da base da igreja *') +
      '<label style="margin-top:8px">Grau de parentesco com a criança</label>' + selectParentesco('kv-par', 'responsavel') +
      '<label><input type="checkbox" id="kv-retira" checked style="width:auto;margin-right:6px">Pode retirar a criança (mais de 12 anos, com foto)</label>' +
      (papel === 'responsavel' ? '<label><input type="checkbox" id="kv-princ" style="width:auto;margin-right:6px">Contato principal (recebe o WhatsApp da entrada)</label>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarVinculoKids">Salvar</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function salvarVinculoKids() {
    var F = S.form || {};
    if (!F.vinId) return toast('Escolha a pessoa na busca ou cadastre pela tela de visitante.', true);
    var p = { ministerioId: S.min, familiaId: S.aberta, papel: F.papel, pessoaId: F.vinId, parentesco: $('kv-par').value || null,
              podeRetirar: !!($('kv-retira') && $('kv-retira').checked), contatoPrincipal: !!($('kv-princ') && $('kv-princ').checked), pessoa: {} };
    rpc('v39_kids_member_save', { p: p }).then(function () { fechar(); toast('Vínculo salvo.'); return recarregar(); })
      .catch(function (e) { toast(traduz(e), true); });
  }
  /* responsável não cadastrado: tela de visitante do culto e volta para o Kids (decisão 5) */
  var VOLTA = 'g2_kids_volta';
  function irCadastroVisitante() {
    var g = window.__gc || {};
    if (g.pode && !g.pode('visitantes')) return toast('Seu perfil ainda não tem a liberação de cadastro de visitantes. Peça ao master.', true);
    var ctx = { ministerio: S.min, crianca: S.crianca || null, tipo: S.form && S.form.papel ? 'vinculo' : 'crianca', papel: (S.form && S.form.papel) || 'responsavel', em: Date.now() };
    try { sessionStorage.setItem(VOLTA, JSON.stringify(ctx)); } catch (e) { /* segue */ }
    fechar(); toast('Cadastre o responsável e você volta para o Kids.');
    if (g.irAba) g.irAba('lvnovo');
  }
  K.aposCadastroVisitante = function (pessoa) {
    var ctx = null; try { ctx = JSON.parse(sessionStorage.getItem(VOLTA) || 'null'); sessionStorage.removeItem(VOLTA); } catch (e) { ctx = null; }
    if (!ctx || Date.now() - (ctx.em || 0) > 30 * 60000 || !pessoa) return;
    var nome = String(pessoa.nome || '').trim(), tent = 0;
    toast('Voltando ao Kids…');
    function achar() {
      tent++;
      rpc('v39_kids_people_search', { p_ministry_id: ctx.ministerio, p_q: nome }).then(function (l) {
        var x = (l || []).filter(function (y) { return String(y.nome).toLowerCase() === nome.toLowerCase() || String(y.nome).toLowerCase().indexOf(nome.toLowerCase()) === 0; })[0];
        if (!x && tent < 10) return setTimeout(achar, 2500);   // ainda sincronizando
        if (window.G2_MIN && G2_MIN.abrir) G2_MIN.abrir(ctx.ministerio, 'criancas');
        S.crianca = ctx.crianca;
        setTimeout(function () {
          if (ctx.tipo === 'crianca') formNovaCrianca(x ? { respId: x.id, respNome: x.nome } : null);
          else { formVinculoKids(ctx.papel); if (x) marcarEscolhido('kv', x.id, x.nome); }
          if (!x) toast('O cadastro ainda está sincronizando: busque pelo nome em instantes.', true);
        }, 400);
      }).catch(function () { if (tent < 10) setTimeout(achar, 2500); });
    }
    setTimeout(achar, 1500);
  };

  /* câmera ao vivo (frontal/traseira) com captura; galeria continua como opção */
  var CAM = { stream: null, frente: true, pronto: null };
  function pararCamera() { if (CAM.stream) { CAM.stream.getTracks().forEach(function (t) { try { t.stop(); } catch (e) { /* segue */ } }); CAM.stream = null; } }
  function abrirCamera(titulo, pronto) {
    CAM.pronto = pronto;
    modal('<h2 class="g-h2">' + esc(titulo) + '</h2><div style="position:relative;background:var(--g-ink);border-radius:14px;overflow:hidden;aspect-ratio:3/4;max-height:60vh">' +
      '<video id="kcam-v" autoplay playsinline muted style="width:100%;height:100%;object-fit:cover"></video></div>' +
      '<div id="kcam-msg" class="sb" style="margin:6px 0">Abrindo a câmera…</div>' +
      '<div style="display:flex;gap:8px;flex-wrap:wrap"><button class="g-btn g-btn--primary" data-k="camCapturar">📸 Tirar foto</button><button class="g-btn g-btn--secondary" data-k="camTrocar">Trocar câmera</button>' +
      '<button class="g-btn g-btn--outline" data-k="camGaleria">Escolher da galeria</button></div><div class="gap"></div><button class="g-btn g-btn--outline" data-k="camFechar">Cancelar</button>');
    ligarCamera();
  }
  function ligarCamera() {
    pararCamera();
    var msg = $('kcam-msg');
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) { if (msg) msg.textContent = 'Este aparelho não liberou a câmera aqui. Use "Escolher da galeria".'; return; }
    navigator.mediaDevices.getUserMedia({ video: { facingMode: CAM.frente ? 'user' : 'environment', width: { ideal: 1280 } }, audio: false }).then(function (s) {
      var v = $('kcam-v'); if (!v) { s.getTracks().forEach(function (t) { t.stop(); }); return; }
      CAM.stream = s; v.srcObject = s; var mm = $('kcam-msg'); if (mm) mm.textContent = 'Enquadre o rosto e toque em "Tirar foto".';
      var vigia = setInterval(function () { if (!document.getElementById('kcam-v')) { clearInterval(vigia); pararCamera(); } }, 1000);   // modal fechado por fora
    }).catch(function () { var mm = $('kcam-msg'); if (mm) mm.textContent = 'Não foi possível abrir a câmera (permissão negada?). Use "Escolher da galeria".'; });
  }
  function capturar() {
    var v = $('kcam-v'); if (!v || !v.videoWidth) return toast('A câmera ainda não abriu.', true);
    var max = 800, e = Math.min(1, max / Math.max(v.videoWidth, v.videoHeight)), cv = document.createElement('canvas');
    cv.width = Math.round(v.videoWidth * e); cv.height = Math.round(v.videoHeight * e);
    cv.getContext('2d').drawImage(v, 0, 0, cv.width, cv.height);
    pararCamera();
    cv.toBlob(function (b) { var f = CAM.pronto; CAM.pronto = null; fechar(); if (b && f) f(b); }, 'image/jpeg', 0.82);
  }
  function galeria() {
    var f = CAM.pronto, inp = document.createElement('input'); inp.type = 'file'; inp.accept = 'image/*';
    inp.onchange = function () { var a = inp.files && inp.files[0]; if (!a) return; pararCamera(); CAM.pronto = null; fechar(); reduzirArquivo(a, f); };
    inp.click();
  }
  function reduzirArquivo(arq, pronto) {
    var fr = new FileReader();
    fr.onload = function () {
      var img = new Image();
      img.onload = function () {
        var max = 800, e = Math.min(1, max / Math.max(img.width, img.height)), cv = document.createElement('canvas');
        cv.width = Math.round(img.width * e); cv.height = Math.round(img.height * e);
        cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
        cv.toBlob(function (b) { if (b) pronto(b); else toast('Não foi possível ler a foto.', true); }, 'image/jpeg', 0.82);
      };
      img.onerror = function () { toast('Arquivo de imagem inválido.', true); };
      img.src = fr.result;
    };
    fr.readAsDataURL(arq);
  }
  function enviarFotoBlob(p, blob) {
    var ig = U().igrejaId(), caminho = ig + '/people/' + p.pessoaId + '/' + uuid4().toLowerCase() + '.jpg';
    toast('Enviando foto…');
    U().cliente().then(function (cl) { return cl.storage.from('person-photos').upload(caminho, blob, { contentType: 'image/jpeg', upsert: false }); })
      .then(function (u) { if (u && u.error) throw u.error; return rpc('v39_inst_register_photo', { p_person_id: p.pessoaId, p_storage_path: caminho, p_original_file_name: 'kids.jpg', p_checksum_sha256: null }); })
      .then(function () { delete S.fotoPedida[p.pessoaId]; delete S.fotos[p.pessoaId]; toast('Foto salva.'); return recarregar(); })
      .catch(function (er) { toast(traduz(er), true); });
  }

  /* ═════════ KIDS-5: salas (padrão do Kids e de cada culto) e professores ═════════ */
  var GEN = { '': 'Todos', Feminino: 'Meninas', Masculino: 'Meninos' };
  function faixa(r) { return r.unidade === 'meses' ? r.idadeMin + ' a ' + r.idadeMax + ' meses' : r.idadeMin + ' a ' + r.idadeMax + ' anos'; }
  var SALAS = { min: null, lista: null, aba: 'active', q: '' };
  function telaSalas(m) {
    if (!U()) return '';
    if (SALAS.min !== m.id || SALAS.lista === null) {
      SALAS.min = m.id; SALAS.lista = null;
      rpc('v39_kids_rooms', { p_ministry_id: m.id }).then(function (l) { SALAS.lista = l || []; pintar(); }).catch(function (e) { SALAS.lista = []; toast(traduz(e), true); pintar(); });
      return '<div class="g-empty">Carregando salas…</div>';
    }
    var h = '<div class="ini-sub" style="margin-top:4px">Salas padrão do Kids: são copiadas para cada culto, onde o líder ajusta e escala os professores.</div>';
    // KIDS-26: busca por nome e separação entre salas ativas e inativas
    var ativas = SALAS.lista.filter(function (r) { return r.status === 'active'; }), inativas = SALAS.lista.filter(function (r) { return r.status !== 'active'; });
    var chip = function (v, t) { return '<button type="button" data-k="abaSalas" data-v="' + v + '" class="' + (SALAS.aba === v ? 'on' : '') + '">' + t + '</button>'; };
    var vistas = SALAS.aba === 'active' ? ativas : inativas;
    h += '<input type="search" data-k-sala="1" placeholder="Nome da sala" aria-label="Buscar sala" value="' + esc(SALAS.q) + '" style="width:100%;min-height:44px;margin-top:8px;padding:8px 14px;border:1px solid var(--g-line);border-radius:14px;background:var(--g-surface);color:var(--g-ink);font:14px var(--g-font-ui)">' +
      '<div class="mn-chips">' + chip('active', 'Salas ' + ativas.length) + chip('inactive', 'Inativas ' + inativas.length) + '</div>';
    var auto = lider(m) && window.G2_ESCAUTO;
    h += '<div class="g-card" style="padding:4px 16px;margin-top:12px">' + (vistas.length ? vistas.map(function (r) {
      var some = SALAS.q && String(r.nome).toLowerCase().indexOf(SALAS.q.toLowerCase()) < 0;
      return '<div' + (some ? ' hidden' : '') + ' data-sala-nome="' + esc(String(r.nome).toLowerCase()) + '" class="row' + (lider(m) ? ' cl" data-k="editarSala" data-v="' + esc(r.id) + '" style="cursor:pointer' : '" style="') + ';' + (r.status === 'active' ? '' : 'opacity:.55') + '"><div class="info"><div class="nm">' + esc(r.nome) +
        (r.status === 'active' ? '' : ' ' + pill('inativa', 'var(--g-muted)')) + '</div><div class="sb">' + esc(faixa(r)) + ' · ' + esc(GEN[r.genero || '']) + (r.capacidade ? ' · até ' + esc(r.capacidade) : '') + (r.localNome ? ' · local: ' + esc(r.localNome) : '') + ('orientacoes' in r ? (r.orientacoes ? ' · com orientações' : ' · orientações e materiais') : '') + '</div>' + (auto ? G2_ESCAUTO.info(m, 'salas', r.id) : '') + '</div></div>';   // CAL-1B
    }).join('') : '<div class="g-empty">' + (SALAS.aba === 'active' ? 'Nenhuma sala cadastrada.' : 'Nenhuma sala inativa.') + '</div>') + '</div>';
    if (lider(m)) h += '<button class="g-btn g-btn--primary kd-add" style="width:100%" data-k="novaSala">+ Cadastrar sala</button>';
    return h;
  }
  function camposSala(r, comStatus, ehEvento) {
    r = r || { unidade: 'anos', idadeMin: 0 };
    return '<label>Nome *</label><input id="ks-nome" value="' + esc(r.nome) + '" placeholder="Ex.: Berçário, Pequenos, Juniores">' +
      '<div class="g2"><div><label>Idade em</label><select id="ks-un"><option value="anos"' + (r.unidade !== 'meses' ? ' selected' : '') + '>anos</option><option value="meses"' + (r.unidade === 'meses' ? ' selected' : '') + '>meses (berçário)</option></select></div>' +
      '<div><label>Para</label><select id="ks-gen"><option value="">Todos</option><option value="Feminino"' + (r.genero === 'Feminino' ? ' selected' : '') + '>Meninas</option><option value="Masculino"' + (r.genero === 'Masculino' ? ' selected' : '') + '>Meninos</option></select></div></div>' +
      '<div class="g2"><div><label>Idade mínima</label><input id="ks-min" type="number" min="0" value="' + esc(r.idadeMin) + '"></div><div><label>Idade máxima *</label><input id="ks-max" type="number" min="0" value="' + esc(r.idadeMax == null ? '' : r.idadeMax) + '"></div></div>' +
      '<div class="g2"><div><label>Capacidade (opcional)</label><input id="ks-cap" type="number" min="1" value="' + esc(r.capacidade || '') + '"></div><div><label>Posição na lista</label><input id="ks-ord" type="number" value="' + esc(r.ordem || 0) + '"></div></div>' +
      '<div class="sb" style="margin-top:-2px">Posição: 1 aparece primeiro na lista. Se duas salas servirem para a criança e estiverem igualmente cheias, a de posição menor é a sugerida.</div>' +
      (comStatus ? '<div class="g2"><div><label>Situação</label><select id="ks-st">' + (ehEvento ? '<option value="open"' + (r.status !== 'closed' ? ' selected' : '') + '>Aberta</option><option value="closed"' + (r.status === 'closed' ? ' selected' : '') + '>Fechada</option>'
        : '<option value="active"' + (r.status !== 'inactive' ? ' selected' : '') + '>Ativa</option><option value="inactive"' + (r.status === 'inactive' ? ' selected' : '') + '>Inativa</option>') + '</select></div><div><label>Motivo (fechar/inativar)</label><input id="ks-mot"></div></div>' : '');
  }
  function lerSala() {
    return { nome: $('ks-nome').value.trim(), unidade: $('ks-un').value, genero: $('ks-gen').value || null, idadeMin: $('ks-min').value || 0, idadeMax: $('ks-max').value,
             capacidade: $('ks-cap').value || null, ordem: $('ks-ord').value || 0, status: $('ks-st') ? $('ks-st').value : undefined, motivo: $('ks-mot') ? $('ks-mot').value.trim() || null : null };
  }
  function formSala(r) {
    SALAS.localAntes = r ? ('localId' in r ? (r.localId || '') : '__?') : '';   // CAL-1B: '__?' = servidor sem CAL_1B2 (local atual desconhecido)
    modal('<h2 class="g-h2">' + (r ? 'Editar sala' : 'Nova sala') + '</h2>' + camposSala(r, !!r, false) + campoLocalSala(r) + campoOrientacoes(r) +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarSala" data-v="' + esc(r ? r.id : '') + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  /* CAL-1B: a sala padrão do Kids pode ficar ligada a um local da igreja; no culto, a sala aberta reserva o local no horário do culto */
  function campoLocalSala(r) {
    if (!window.G2_LOC) return '';
    var h = G2_LOC.select('ks-local', r && r.localId, r && r.localNome, 'Local da sala');
    if (!h) return '';
    return h + (r && !('localId' in r) ? '<div class="sb" style="margin-top:2px">O local já escolhido para esta sala ainda não aparece aqui; escolha só se for trocar.</div>' : '') +
      '<div class="sb" style="margin-top:2px">Com local escolhido, a sala aberta no culto reserva esse local durante o culto.</div>';
  }
  function campoOrientacoes(r) {
    var tem = r ? 'orientacoes' in r : (SALAS.lista || []).some(function (x) { return 'orientacoes' in x; });
    return tem ? '<label>Orientações e materiais</label><textarea id="ks-ori" rows="4" maxlength="2000" data-antes="' + esc((r && r.orientacoes) || '') + '">' + esc((r && r.orientacoes) || '') + '</textarea>' : '';
  }
  function salvarSala(id) {
    var p = lerSala(); p.ministerioId = S.min || SALAS.min; p.id = id || null;
    if (!p.nome || p.idadeMax === '') return toast('Informe o nome e a idade máxima.', true);
    var locDepois = window.G2_LOC ? G2_LOC.valor('ks-local') : undefined, locAntes = SALAS.localAntes;
    if (locAntes === '__?' && !locDepois) locDepois = undefined;   // sem saber o local atual, "sem local" não apaga nada
    var ori = $('ks-ori'), novaOri = ori && ori.value.trim() !== ori.getAttribute('data-antes') ? ori.value.trim() : null;
    rpc('v39_kids_room_save', { p: p }).then(function (r) {
      var salaId = id || (r && (r.id || r.salaId)) || (typeof r === 'string' ? r : null);
      var loc = window.G2_LOC ? G2_LOC.gravarSalaKids(salaId, locAntes === '__?' ? '' : locAntes, locDepois).catch(function (e) { toast('Sala salva, mas o local não: ' + G2_LOC.msg(e), true); return 'erro'; }) : Promise.resolve(false);
      var guia = novaOri === null || !salaId ? Promise.resolve() : rpc('v39_kids_room_guidance_set', { p: { salaId: salaId, orientacoes: novaOri } }).catch(function (e) { toast('Sala salva, mas as orientações não: ' + traduz(e), true); return 'erro'; });
      return Promise.all([loc, guia]).then(function (x) { fechar(); if (x.indexOf('erro') < 0) toast('Sala salva.'); SALAS.lista = null; pintar(); });
    }).catch(function (e) { toast(traduz(e), true); });
  }
  /* salas deste culto (líder): ajustar, abrir/fechar, professores, sala só deste culto */
  /* KIDS-12: salas e escala no estilo de app de escalas (cards, fotos, cor da resposta, contadores) */
  var CORR = { confirmed: 'var(--g-success)', pending: 'var(--g-warning-ink)', declined: 'var(--g-danger)' };
  var TXTR = { confirmed: 'confirmado', pending: 'aguardando', declined: 'não pode' };
  function av(p, lado) {
    lado = lado || 34;
    var u = (U().fotoUrl && U().fotoUrl(p.pessoaId)) || S.fotos[p.pessoaId], cor = CORR[p.resposta] || 'var(--g-muted)';
    var ini = String(p.nome || '?').trim().split(/\s+/).map(function (s) { return s[0]; }).slice(0, 2).join('').toUpperCase();
    return '<span style="width:' + lado + 'px;height:' + lado + 'px;flex:0 0 ' + lado + 'px;border-radius:50%;border:2.5px solid ' + cor + ';display:inline-flex;align-items:center;justify-content:center;font-size:' + Math.round(lado / 3) + 'px;font-weight:800;color:var(--g-muted);' +
      (u ? 'background:var(--g-cloud) center/cover no-repeat url(\'' + esc(u) + '\')' : 'background:var(--g-cloud)') + '">' + (u ? '' : esc(ini)) + '</span>';
  }
  function chip(txt, cor, fundo) { return '<span style="display:inline-flex;align-items:center;gap:4px;font-size:12px;font-weight:700;color:' + (cor || 'var(--g-muted)') + ';background:' + (fundo || 'var(--g-cloud)') + ';border-radius:99px;padding:3px 9px">' + txt + '</span>'; }
  function htmlSalasEvento() {
    var m = U().minAtual(), l = SALA.salas || [], ld = lider(m);
    var ab = l.filter(function (r) { return r.status === 'open'; }), tot = 0, conf = 0, rec = 0, sem = 0, alerta = false;
    ab.forEach(function (r) { if (!r.professores.length) sem++; r.professores.forEach(function (x) { tot++; if (x.resposta === 'confirmed') conf++; if (x.resposta === 'declined') rec++; if (x.semResposta24h) alerta = true; }); });
    var h = '<div style="display:flex;gap:6px;flex-wrap:wrap;margin:8px 0 10px">' +
      chip(conf + '/' + tot + ' confirmados', alerta ? 'var(--g-danger)' : (tot && conf === tot ? 'var(--g-success)' : null), alerta ? 'var(--g-danger-soft)' : null) +
      chip(ab.length + ' sala(s)') + (sem ? chip(sem + ' sem professor', 'var(--g-danger)', 'var(--g-danger-soft)') : '') + (rec ? chip(rec + ' não pode(m)', 'var(--g-danger)', 'var(--g-danger-soft)') : '') + '</div>' +
      (ld && window.G2_AUTO ? G2_AUTO.marca('min_escala') : '');   // ATEND-ETQ-1
    if (!l.length) h += '<div class="g-card" style="text-align:center;padding:18px"><div class="sb">Nenhuma sala. Cadastre as salas padrão na aba Salas.</div></div>';
    l.forEach(function (r) {
      var fechada = r.status === 'closed', cf = r.professores.filter(function (x) { return x.resposta === 'confirmed'; }).length;
      h += '<div class="g-card" style="padding:12px 14px;margin:0 0 10px;' + (fechada ? 'opacity:.55' : '') + '">' +
        '<div style="display:flex;justify-content:space-between;gap:8px;align-items:flex-start"><div style="min-width:0">' +
          '<div style="font-weight:800;color:var(--pri);text-transform:uppercase;font-size:14px">' + esc(r.nome) + (fechada ? ' ' + pill('fechada', 'var(--g-muted)') : '') + '</div>' +
          '<div class="sb">' + esc(faixa(r)) + (r.genero && GEN[r.genero] ? ' · ' + esc(GEN[r.genero]) : '') + ' · ' + r.presentes + (r.capacidade ? '/' + r.capacidade : '') + ' criança(s)</div></div>' +
          (ld ? '<button class="g-btn g-btn--outline g-btn--sm" data-k="editarSalaEvento" data-v="' + esc(r.id) + '" title="Ajustar sala">Ajustar</button>' : '') + '</div>';
      if (!r.professores.length) {
        h += ld && !fechada ? '<div data-k="professoresSala" data-v="' + esc(r.id) + '" style="margin-top:10px;border:1.5px dashed var(--g-line);border-radius:12px;padding:12px;text-align:center;color:var(--g-danger);font-weight:700;cursor:pointer">+ Escalar professores</div>'
          : '<div class="sb" style="margin-top:8px;color:var(--g-danger)">Sem professor</div>';
      } else {
        h += '<div style="display:flex;align-items:center;gap:8px;margin-top:10px"><div style="display:flex;padding-left:6px">' +
          r.professores.slice(0, 6).map(function (x) { return '<span style="margin-left:-6px;box-shadow:0 0 0 2px var(--g-surface);border-radius:50%;display:inline-flex">' + av(x, 30) + '</span>'; }).join('') + '</div>' +
          chip(cf + '/' + r.professores.length + ' confirmados', cf === r.professores.length ? 'var(--g-success)' : null) + '</div>' +
          '<div style="margin-top:6px">' + r.professores.map(function (x) { return linhaProfessor(r, x, ld); }).join('') + '</div>';
        if (ld && !fechada) h += '<button class="g-btn g-btn--outline g-btn--sm" style="margin-top:8px;width:100%" data-k="professoresSala" data-v="' + esc(r.id) + '">Editar professores</button>';
      }
      h += '</div>';
    });
    if (ld) h += '<div data-k="novaSalaEvento" style="border:1.5px dashed var(--g-line);border-radius:12px;padding:12px;text-align:center;font-weight:700;color:var(--pri);cursor:pointer">+ Sala só deste culto</div>';
    return h;
  }
  function formSalasEvento() {
    SALA.volta = null;
    modal('<h2 class="g-h2">Salas deste culto</h2><div class="sb">Vêm das salas padrão do Kids. O que mudar aqui vale só para este culto.</div>' + htmlSalasEvento() +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  /* KIDS-9: volta para onde a sala foi aberta (evento da Agenda ou Entrada e saída) */
  function voltarSalas() { if (SALA.volta) SALA.volta(); else formSalasEvento(); }
  K.blocoEvento = function (eventoId, ministerioId, voltar) {
    S.min = ministerioId || S.min; SALA.ev = eventoId; SALA.salas = null; SALA.board = null; SALA.volta = voltar || null;
    setTimeout(function () {
      rpc('v39_kids_event_rooms', { p_ministry_id: S.min, p_event_id: eventoId }).then(function (l) {
        if (SALA.ev !== eventoId) return; SALA.salas = l || []; var b = $('kse-box'); if (b) b.innerHTML = htmlSalasEvento();
      }).catch(function (e) { var b = $('kse-box'); if (b) b.innerHTML = '<div class="g-alert g-alert--danger">' + esc(traduz(e)) + '</div>'; });
    }, 0);
    return '<h2 class="g-section-title" style="margin:16px 0 0">Salas e escala do Kids</h2><div class="sb">Vêm das salas padrão do Kids; o que mudar aqui vale só para este evento. Cada professor escalado recebe aviso no app para confirmar.</div>' +
      (window.G2_ESCAUTO && G2_ESCAUTO.noEvento && window.G2_MIN && G2_MIN._u ? G2_ESCAUTO.noEvento(G2_MIN._u.minAtual(), (G2_MIN._u.eventos(S.min) || []).filter(function (x) { return x.id === eventoId; })[0]) : '') +
      '<div id="kse-box"><div class="g-empty">Carregando salas…</div></div>';
  };
  /* KIDS-8/12: resposta de cada professor à escala */
  var RESP = { pending: ['aguardando', 'var(--g-warning-ink)'], confirmed: ['confirmado', 'var(--g-success)'], declined: ['não pode', 'var(--g-danger)'] };
  function linhaProfessor(r, x, ehLider) {
    var st = RESP[x.resposta] || null, tr = x.transferencia;
    return '<div style="display:flex;gap:10px;align-items:center;padding:8px 0;border-top:1px solid var(--ln)">' + av(x, 38) +
      '<div style="flex:1;min-width:0"><div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap"><b style="font-size:14px">' + esc(x.nome) + '</b>' +
        '<span class="sb">' + (x.funcao === 'auxiliar' ? 'auxiliar' : 'professor') + '</span></div>' +
        '<div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap;margin-top:2px">' + (st ? pill(st[0], st[1]) : '') + (x.semResposta24h ? pill('sem resposta · < 24 h', 'var(--g-danger)') : '') + '</div>' +
        (x.resposta === 'declined' && x.motivoRecusa ? '<div class="sb">Motivo: ' + esc(x.motivoRecusa) + '</div>' : '') +
        (tr ? '<div class="sb">⇄ Troca para ' + esc(tr.para) + ' · ' + (tr.status === 'pending_leader' ? '<b>aceita, falta você autorizar (Início)</b>' : 'aguardando quem recebe') + '</div>' : '') +
        (ehLider && x.whatsappEm ? '<div class="sb">WhatsApp enviado ' + esc(diaHora(x.whatsappEm)) + '</div>' : '') + '</div>' +
      (ehLider && x.whatsapp && x.resposta !== 'confirmed' ? '<button class="g-btn g-btn--outline g-btn--sm"' + (x.semResposta24h || x.whatsappEm ? '' : ' data-g2-man="min_escala"') + ' style="flex:0 0 auto" title="' + (x.whatsappEm ? 'Lembrar' : 'Avisar') + ' pelo WhatsApp" data-k="whatsEscala" data-v="' + esc(x.staffId) + '" data-sala="' + esc(r.id) + '">' + (x.whatsappEm ? 'Lembrar' : 'Avisar') + ' 💬</button>' : '') +
      '</div>';
  }
  function textoEscala(r, x) {
    var ev = ((U().eventos && U().eventos(S.min)) || []).filter ? ((U().eventos(S.min) || []).filter(function (e) { return e.id === SALA.ev; })[0] || null) : null;
    return 'Olá, ' + x.nome + '! Você está na escala do Kids: sala ' + r.nome + (ev ? ' · ' + ev.nome + ' · ' + diaHora(ev.inicio) : '') + ' (' + x.funcao + ').\n' +
      'Confirme pelo app 2Gather, em "Minhas escalas" na tela inicial (Confirmo, Não posso ou Passar para outro voluntário).';
  }
  function whatsEscala(staffId, t) {
    var r = (SALA.salas || []).filter(function (s) { return s.id === t.getAttribute('data-sala'); })[0]; if (!r) return;
    var x = r.professores.filter(function (p) { return p.staffId === staffId; })[0]; if (!x || !x.whatsapp) return;
    var tel = String(x.whatsapp).replace(/\D/g, '');
    window.open('https://wa.me/55' + tel + '?text=' + encodeURIComponent(textoEscala(r, x)), '_blank');
    rpc('v39_kids_schedule_whatsapp_sent', { p: { staffId: staffId } }).then(function () { return carregarSalasEvento().then(voltarSalas); }).catch(function (e) { toast(traduz(e), true); });
  }
  function formSalaEvento(r) {
    modal('<h2 class="g-h2">' + (r ? 'Ajustar ' + esc(r.nome) : 'Sala só deste culto') + '</h2>' + camposSala(r, !!r, true) +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarSalaEvento" data-v="' + esc(r ? r.id : '') + '">Salvar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-k="voltarSalasEvento">Voltar</button>');
  }
  function salvarSalaEvento(id) {
    var p = lerSala(); p.ministerioId = S.min; p.eventoId = SALA.ev; p.id = id || null;
    if (!p.nome || p.idadeMax === '') return toast('Informe o nome e a idade máxima.', true);
    rpc('v39_kids_event_room_save', { p: p }).then(function () { toast('Sala salva.'); return carregarSalasEvento().then(voltarSalas); }).catch(function (e) { toast(traduz(e), true); });
  }
  function formProfessores(salaId) {
    var r = (SALA.salas || []).filter(function (x) { return x.id === salaId; })[0]; if (!r) return;
    var eq = (U().membros && U().membros(S.min)) || [], marc = {}, outra = {};
    r.professores.forEach(function (x) { marc[x.pessoaId] = x.funcao; });
    (SALA.salas || []).forEach(function (s) { if (s.id !== r.id && s.status === 'open') s.professores.forEach(function (x) { outra[x.pessoaId] = s.nome; }); });
    eq = (Array.isArray(eq) ? eq : []).filter(function (x) { return x.status === 'active'; })
      .sort(function (a, b) { return (b.temLogin ? 1 : 0) - (a.temLogin ? 1 : 0) || String(a.nome).localeCompare(String(b.nome)); });
    modal('<h2 class="g-h2">Professores · ' + esc(r.nome) + '</h2><div class="sb">Toque para escalar. Só quem está na equipe do Kids e tem acesso ao app; cada professor novo recebe aviso no app para confirmar.</div>' +
      '<input data-k-filtro="1" placeholder="Buscar na equipe" style="margin-top:10px">' +
      '<div class="sb" id="kp-cont" style="margin:6px 2px">' + Object.keys(marc).length + ' escalado(s) nesta sala</div>' +
      '<div class="g-card" style="padding:2px 12px">' + (eq.length ? eq.map(function (x) {
        var dis = !x.temLogin, on = !!marc[x.pessoaId];
        return '<label class="kp-row" data-nome="' + esc(String(x.nome).toLowerCase()) + '" style="display:flex;align-items:center;gap:10px;padding:9px 0;border-bottom:1px solid var(--ln);cursor:' + (dis ? 'default' : 'pointer') + (dis ? ';opacity:.45' : '') + '">' +
          '<input type="checkbox" class="kp-sel" value="' + esc(x.pessoaId) + '"' + (on ? ' checked' : '') + (dis ? ' disabled' : '') + ' style="width:20px;height:20px;flex:0 0 20px;accent-color:var(--pri)">' +
          av({ pessoaId: x.pessoaId, nome: x.nome }, 36) +
          '<span style="flex:1;min-width:0"><b style="font-size:14px">' + esc(x.nome) + '</b><br><span class="sb">' +
            (dis ? 'sem acesso ao app' : outra[x.pessoaId] ? 'já na sala ' + esc(outra[x.pessoaId]) + ' neste culto' : ((x.funcoes || []).map(function (f) { return f.nome; }).join(', ') || 'equipe do Kids')) + '</span></span>' +
          '<select class="kp-fun" data-p="' + esc(x.pessoaId) + '" style="width:auto;flex:0 0 auto;border-radius:99px;padding:4px 8px;font-size:12.5px"' + (dis ? ' disabled' : '') + '><option value="professor">Professor</option><option value="auxiliar"' + (marc[x.pessoaId] === 'auxiliar' ? ' selected' : '') + '>Auxiliar</option></select></label>';
      }).join('') : '<div class="g-empty">Abra a aba Equipe para carregar a equipe do Kids.</div>') + '</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="salvarProfessores" data-v="' + esc(salaId) + '">Salvar escala da sala</button><div class="gap"></div><button class="g-btn g-btn--outline" data-k="voltarSalasEvento">Voltar</button>');
  }
  function salvarProfessores(salaId) {
    var prof = [].slice.call(document.querySelectorAll('.kp-sel:checked')).map(function (c) {
      var f = document.querySelector('.kp-fun[data-p="' + c.value + '"]'); return { pessoaId: c.value, funcao: f ? f.value : 'professor' }; });
    rpc('v39_kids_event_room_staff_set', { p: { ministerioId: S.min, salaId: salaId, professores: prof } })
      .then(function () { toast('Professores salvos.'); if (window.G2_ESCALA && G2_ESCALA.recarregar) G2_ESCALA.recarregar(); return carregarSalasEvento().then(voltarSalas); }).catch(function (e) { toast(traduz(e), true); });
  }
  function carregarSalasEvento() {
    if (!SALA.ev) return Promise.resolve();
    return rpc('v39_kids_event_rooms', { p_ministry_id: S.min, p_event_id: SALA.ev }).then(function (l) { SALA.salas = l || []; pintar(); }).catch(function () { SALA.salas = SALA.salas || []; });
  }
  function trocarSala(checkinId) {
    var x = ((SALA.board || {}).entradas || []).filter(function (e) { return e.id === checkinId; })[0]; if (!x) return;
    var l = (SALA.salas || []).filter(function (r) { return r.status === 'open'; });
    if (!l.length) return toast('Nenhuma sala aberta neste culto.', true);
    modal('<h2 class="g-h2">Trocar sala · ' + esc(x.crianca) + '</h2><select id="kt-sala">' + l.map(function (r) { return '<option value="' + esc(r.id) + '"' + (r.id === x.salaId ? ' selected' : '') + '>' + esc(r.nome + ' · ' + faixa(r) + ' · ' + r.presentes + (r.capacidade ? '/' + r.capacidade : '')) + '</option>'; }).join('') + '</select>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="confirmarTrocaSala" data-v="' + esc(checkinId) + '">Trocar</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Cancelar</button>');
  }
  function confirmarTrocaSala(checkinId) {
    rpc('v39_kids_checkin_move', { p: { ministerioId: S.min, checkinId: checkinId, salaId: $('kt-sala').value } })
      .then(function (r) { fechar(); toast('Agora na sala ' + (r && r.sala || '') + '.'); carregarSala({ id: S.min }, true); }).catch(function (e) { toast(traduz(e), true); });
  }

  /* ═════════ KIDS-5: vínculos no cadastro de pessoas (app.js chama G2_KIDS.blocoVinculos) ═════════ */
  var PAPEL_VIN = { responsavel: 'Responsável', crianca: 'Criança sob responsabilidade', outro: 'Outro familiar' };
  K.blocoVinculos = function (pessoaId) {
    if (!/^[0-9a-f-]{36}$/i.test(String(pessoaId || '')) || !U()) return '';
    setTimeout(function () { carregarVinculos(pessoaId); }, 0);
    return '<h2 class="g-section-title">Família (vínculos)</h2><div class="g-card" id="kvin-' + esc(pessoaId) + '"><div class="sb">Carregando…</div></div>';
  };
  function carregarVinculos(pessoaId) {
    rpc('v39_family_links', { p_person_id: pessoaId }).then(function (r) {
      var el = $('kvin-' + pessoaId); if (!el) return;
      var l = []; ((r && r.nucleos) || []).forEach(function (n) { (n.membros || []).forEach(function (x) { if (!x.euMesmo) l.push(x); }); });
      el.innerHTML = (l.length ? l.map(function (x) {
        return '<div class="row" style="padding:7px 0;gap:8px"><div class="info"><div class="nm">' + esc(x.nome) + (x.idade != null ? ' <span class="sb">' + x.idade + ' anos</span>' : '') + '</div>' +
          '<div class="sb">' + esc(x.parentesco || 'parentesco não informado') + ' · ' + esc(PAPEL_VIN[x.papel] || x.papel) + (x.podeRetirar ? ' · pode retirar no Kids' : '') + '</div></div>' +
          (r.podeEditar ? '<button class="g-btn g-btn--outline g-btn--sm" data-k="desvincular" data-v="' + esc(x.id) + '" data-p="' + esc(pessoaId) + '">Desvincular</button>' : '') + '</div>';
      }).join('') : '<div class="sb" style="padding:6px 0">Nenhum vínculo.</div>') +
        (r && r.podeEditar ? '<div class="gap"></div><button class="g-btn g-btn--outline g-btn--sm" data-k="addVinculoPessoa" data-v="' + esc(pessoaId) + '">+ Vincular familiar</button>' : '');
    }).catch(function () { var el = $('kvin-' + pessoaId); if (el) el.innerHTML = '<div class="sb">Sem acesso aos vínculos.</div>'; });
  }
  function formVinculoPessoa(pessoaId) {
    S.formVin = { pessoaId: pessoaId, vinId: null, html: (document.getElementById('modal') || {}).innerHTML };
    var html = '<div id="kvp" class="g-card" style="padding:10px 14px;margin-top:8px"><b>Vincular familiar</b>' +
      '<input id="kvp-q" data-k-local="1" placeholder="Nome da pessoa" autocomplete="off" style="margin-top:6px"><div id="kvp-res"></div><div id="kvp-sel" class="sb" style="margin:6px 0">Ninguém escolhido.</div>' +
      '<div class="g2"><div><label>Ele(a) é</label>' + selectParentesco('kvp-par', 'todos') + '</div><div><label>Papel</label><select id="kvp-papel"><option value="outro">Outro familiar</option>' +
      '<option value="responsavel">Responsável</option><option value="crianca">Criança sob responsabilidade</option></select></div></div>' +
      '<label><input type="checkbox" id="kvp-ret" style="width:auto;margin-right:6px">Pode retirar criança no Kids (mais de 12 anos)</label>' +
      '<div class="gap"></div><button class="g-btn g-btn--primary g-btn--sm" data-k="salvarVinculoPessoa">Salvar vínculo</button></div>';
    var el = $('kvin-' + pessoaId); if (el) el.insertAdjacentHTML('beforeend', html);
  }
  function buscarLocal(q) {
    var res = $('kvp-res'); if (!res) return;
    q = String(q || '').trim().toLowerCase(); if (q.length < 2) { res.innerHTML = ''; return; }
    var g = window.__gc || {}, l = (g.pessoas ? g.pessoas() : []).filter(function (p) { return /^[0-9a-f-]{36}$/i.test(String(p.id)) && p.id !== S.formVin.pessoaId && String(p.nome || '').toLowerCase().indexOf(q) >= 0; }).slice(0, 15);
    res.innerHTML = l.length ? l.map(function (p) { return '<div class="row cl" data-k="escolherLocal" data-v="' + esc(p.id) + '" data-nome="' + esc(p.nome) + '" style="cursor:pointer;padding:6px 0"><div class="info"><div class="nm">' + esc(p.nome) + '</div></div></div>'; }).join('')
      : '<div class="sb">Ninguém com esse nome.</div>';
  }
  function salvarVinculoPessoa() {
    var F = S.formVin || {}; if (!F.vinId) return toast('Escolha a pessoa.', true);
    var p = { pessoaId: F.pessoaId, vinculadoId: F.vinId, parentescoVinculado: $('kvp-par').value || null, papelVinculado: $('kvp-papel').value, podeRetirar: !!$('kvp-ret').checked };
    rpc('v39_family_link_set', { p: p }).then(function () { toast('Vínculo salvo.'); carregarVinculos(F.pessoaId); S.lista = null; })
      .catch(function (e) { toast(traduz(e), true); });
  }
  function desvincular(id, t) {
    window.gPedirTexto({ texto: 'Motivo para desfazer o vínculo:', erro: semMotivo }).then(function (motivo) {   // PROMPT-1
      if (motivo === null) return;
      rpc('v39_family_link_end', { p: { id: id, motivo: motivo.trim() } }).then(function () { toast('Vínculo desfeito.'); carregarVinculos(t.getAttribute('data-p')); S.lista = null; })
        .catch(function (e) { toast(traduz(e), true); });
    });
  }

  /* ═════════ KIDS-3: entrada e retirada (sala) ═════════ */
  var SALA = { ev: null, board: null, carregando: false, codigos: {}, achados: null, cultos: null, cultosEm: 0, cultosPedido: false };
  K._sala = SALA;
  function hora(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function diaHora(iso) { if (!iso) return ''; var d = new Date(iso); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR', { weekday: 'short', day: '2-digit', month: '2-digit' }) + ' ' + hora(iso); }
  function eventosSala(m) {
    var l = (U().eventos && U().eventos(m.id)) || [];
    if (!Array.isArray(l)) return [];
    var agora = Date.now();
    return l.filter(function (e) { var t = new Date(e.inicio).getTime(); return e.status !== 'cancelled' && t > agora - 2 * 864e5 && t < agora + 2 * 864e5; });
  }
  function eventoPadrao(m) {
    var l = eventosSala(m), agora = Date.now(), melhor = null, dist = Infinity;
    l.forEach(function (e) { if (e.status === 'completed') return; var d = Math.abs(new Date(e.inicio).getTime() - agora); if (d < dist) { dist = d; melhor = e; } });
    return melhor || l[0] || null;
  }
  function carregarSala(m, forcar) {
    if (!SALA.ev) { var e = eventoPadrao(m); SALA.ev = e ? e.id : null; }
    if (!SALA.ev || SALA.carregando || (SALA.board && SALA.board.evento && SALA.board.evento.id === SALA.ev && !forcar)) return Promise.resolve();
    SALA.carregando = true;
    if (window.G2_AUTO) G2_AUTO.recarregar();   // KIDS-17: saber antes da entrada se o envio é automático
    if (S.min !== m.id || S.lista === null) carregar(m, false);
    return rpc('v39_kids_board', { p_ministry_id: m.id, p_event_id: SALA.ev })
      .then(function (b) { SALA.board = b; SALA.erro = ''; return carregarSalasEvento(); })
      .catch(function (e) { SALA.board = null; SALA.erro = traduz(e); })
      .then(function () { SALA.carregando = false; pintar(); });
  }
  function telaSala(m) {
    if (!U()) return '';
    var evs = eventosSala(m);
    if (!evs.length) return botaoAtualizar() + '<div class="g-card" style="margin-top:8px"><div class="g-empty">Nenhum evento do Kids entre ontem e amanhã. Os eventos aparecem sozinhos quando o culto é criado.</div></div>';
    if (!SALA.ev || !evs.some(function (e) { return e.id === SALA.ev; })) { SALA.ev = (eventoPadrao(m) || evs[0]).id; SALA.board = null; }
    if (!SALA.board || !SALA.board.evento || SALA.board.evento.id !== SALA.ev) setTimeout(function () { carregarSala(m, false); }, 0);
    var b = SALA.board && SALA.board.evento && SALA.board.evento.id === SALA.ev ? SALA.board : null;
    var h = '<div class="kd-topo"><select data-k-evento="1">' + evs.map(function (e) {
      return '<option value="' + esc(e.id) + '"' + (e.id === SALA.ev ? ' selected' : '') + '>' + esc(diaHora(e.inicio) + ' · ' + e.nome) + (e.status === 'completed' ? ' (encerrado)' : '') + '</option>'; }).join('') + '</select><button class="g-btn g-btn--outline g-btn--sm kd-rec" data-k="atualizarSala" aria-label="Atualizar" title="Atualizar"><svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.6-6.4M21 3v6h-6"/></svg></button></div>';
    if (SALA.erro) h += '<div class="g-alert g-alert--danger">' + esc(SALA.erro) + '</div>';
    if (!b) return h + '<div class="g-empty">Carregando a sala…</div>';
    var fechado = b.evento.status === 'completed' || b.evento.travado;
    if (b.evento.travado) h += '<div class="g-alert g-alert--warning">Evento travado (encerrado há mais de 24h).</div>';
    else h += '<div class="kd-duo">' + (fechado ? '' : '<button class="kd-big kd-in" data-k="entrada">' + IC_IN + 'Entrada</button>') +
      '<button class="kd-big kd-out" data-k="retirarCodigo">' + IC_OUT + 'Saída</button></div>';
    var pres = (b.entradas || []).filter(function (x) { return x.status === 'present'; }), sai = (b.entradas || []).filter(function (x) { return x.status === 'picked_up'; });
    h += '<div class="kd-sec">Na sala agora · ' + b.presentes + '<small>' + b.retiradas + ' já saíram · ' + b.visitantes + ' visitante(s)</small></div>' +
      (pres.length && !b.evento.travado ? '<div class="sb">Toque na criança para enviar mensagem, trocar de sala ou entregar sem código.</div>' : '') +
      (pres.length ? '<div class="g-card kd-lista">' + pres.map(function (x) {
        var tag = b.evento.travado ? 'div' : 'button';
        return '<' + tag + ' class="kd-row"' + (b.evento.travado ? '' : ' data-k="acoesCrianca" data-v="' + esc(x.id) + '"') + '><span class="info"><span class="nm">' + esc(x.crianca) + '</span> ' + selos(x) +
          '<span class="sb" style="display:block">' + (x.sala ? esc(x.sala) : '<b style="color:var(--g-warning-ink)">sem sala</b>') + ' · ' + esc(x.idade) + ' anos</span></span>' + (b.evento.travado ? '' : '<span class="chev">›</span>') + '</' + tag + '>';
      }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhuma criança na sala.</div></div>');
    var salasAb = (SALA.salas || []).filter(function (r) { return r.status === 'open'; });
    if (salasAb.length) h += '<div class="kd-sec">Salas deste culto</div><div class="g-card kd-lista">' + salasAb.map(function (r) { return '<div class="kd-row"><div class="info"><div class="nm">' + esc(r.nome) + ' <span class="sb">' + esc(faixa(r)) + (r.genero ? ' · ' + esc(GEN[r.genero]) : '') + '</span></div><div class="sb">' + (r.professores.length ? r.professores.map(function (x) { return esc(x.nome); }).join(', ') : 'sem professor') + '</div></div><b>' + r.presentes + (r.capacidade ? '/' + r.capacidade : '') + '</b></div>'; }).join('') + '</div>';
    if (!b.evento.travado) h += '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="salasEvento" style="width:100%">' + (lider(m) ? 'Ajustar salas e professores' : 'Ver salas e professores') + '</button>';
    if (sai.length) h += '<div class="kd-sec">Já saíram · ' + sai.length + '</div><div class="g-card kd-lista">' + sai.map(function (x) {
      return '<div class="kd-row"><div class="info"><div class="nm">' + esc(x.crianca) + '</div><div class="sb">retirada às ' + hora(x.retirada) + ' por ' + esc(x.retiradoPor) +
        (x.metodo === 'photo' ? ' · <b>sem código</b>: ' + esc(x.motivoFoto) : ' · com código') + '</div></div></div>';
    }).join('') + '</div>';
    if (lider(m)) h += botaoExcluir();
    return h;
  }
  function botaoAtualizar() { return '<button class="g-btn g-btn--outline g-btn--sm" data-k="atualizarSala">Atualizar</button>'; }
  function botaoExcluir() {
    var b = SALA.board;
    return b && b.evento && b.evento.id === SALA.ev && b.evento.status !== 'completed' && !b.evento.travado
      ? '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="excluirEvento" style="width:100%;color:var(--g-danger-ink)">Excluir este evento (' + esc(b.evento.nome || 'selecionado') + ')</button>' : '';
  }
  var IC_IN = '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4M10 17l5-5-5-5M15 12H3"/></svg>';
  var IC_OUT = '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9"/></svg>';
  function selos(x) { return (x.temAlergia ? pill('alergia', 'var(--g-danger)') : '') + (x.temRestricao ? ' ' + pill('restrição', 'var(--g-danger)') : '') + (x.situacao === 'visiting' ? ' ' + pill('visitante', 'var(--pri)') : ''); }
  function entradaDe(id) { return ((SALA.board || {}).entradas || []).filter(function (e) { return e.id === id; })[0]; }
  function acoesCrianca(id) {
    var x = entradaDe(id); if (!x) return;
    function ac(k, txt, cls) { return '<button class="kd-act' + (cls || '') + '" data-k="' + k + '" data-v="' + esc(x.id) + '">' + txt + '</button>'; }
    modal('<h2 class="g-h2">' + esc(x.crianca) + '</h2><div>' + selos(x) + '</div><div class="sb">' + esc(x.idade) + ' anos · ' + (x.sala ? esc(x.sala) : 'sem sala') + ' · trouxe: ' + esc(x.trazidoPor) + ' · entrou ' + hora(x.entrada) + '</div>' +
      '<div class="kd-menu">' + ac('mensagem', 'Enviar mensagem') + ac('trocarSala', 'Trocar de sala') + ac('retirarFoto', 'Entregar sem código') + ac('cancelarEntradaMenu', 'Cancelar entrada', ' kd-act--d') + '</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function semCodigo() {
    var l = ((SALA.board || {}).entradas || []).filter(function (e) { return e.status === 'present'; });
    modal('<h2 class="g-h2">Qual criança?</h2>' + (l.length ? l.map(function (x) { return '<button class="kd-row" data-k="retirarFoto" data-v="' + esc(x.id) + '"><span class="info"><span class="nm">' + esc(x.crianca) + '</span></span><span class="chev">›</span></button>'; }).join('') : '<div class="g-empty">Nenhuma criança na sala.</div>') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }

  /* entrada */
  function criancasElegiveis() {
    var dentro = {}; ((SALA.board || {}).entradas || []).forEach(function (x) { if (x.status === 'present') dentro[x.criancaId] = true; });
    var l = [];
    (S.lista || []).forEach(function (f) { (f.membros || []).forEach(function (p) { if (p.papel === 'crianca' && !p.completouIdade) l.push({ f: f, p: p, dentro: !!dentro[p.pessoaId] }); }); });
    return l.sort(function (a, b) { return String(a.p.nome).localeCompare(String(b.p.nome)); });
  }
  function formEntrada(q) {
    var l = criancasElegiveis(), qq = String(q || '').trim().toLowerCase();
    if (qq) l = l.filter(function (x) { return (x.p.nomeCompleto || x.p.nome).toLowerCase().indexOf(qq) >= 0 || x.f.nome.toLowerCase().indexOf(qq) >= 0; });
    S.resolver = null;
    modal('<h2 class="g-h2">Quem chegou?</h2><input data-k-entrada="1" value="' + esc(q || '') + '" placeholder="Nome da criança ou da família" autocomplete="off">' +
      '<div id="ke-lista">' + listaEntrada(l) + '</div><div class="gap"></div><button class="g-btn g-btn--outline g-btn--lg" data-k="novaCrianca">+ Criança nova</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function listaEntrada(l) {
    if (S.lista === null) return '<div class="g-empty">Carregando famílias…</div>';
    if (!l.length) return '<div class="g-empty">Nenhuma criança encontrada.</div>';
    return l.slice(0, 40).map(function (x) {
      var falta = pendEntrada(x.f, x.p);
      return '<div class="kd-row">' + foto(x.p, 40) + '<div class="info"><div class="nm">' + esc(x.p.nome) + ' <span class="sb">' + esc(x.p.idade) + ' anos</span></div><div class="sb">' + esc(x.f.nome) +
        (falta.length ? ' · <b style="color:var(--g-warning-ink)">' + falta.join(', ') + '</b>' : '') + '</div></div>' +
        (x.dentro ? '<b class="sb">já está na sala</b>' : '<button class="g-btn g-btn--sm ' + (falta.length ? 'g-btn--outline" data-k="resolver' : 'g-btn--primary" data-k="escolherCrianca') + '" data-v="' + esc(x.p.pessoaId) + '">' + (falta.length ? 'Resolver' : 'Entrar') + '</button>') + '</div>';
    }).join('');
  }
  function resolver(pid) {
    var x = criancasElegiveis().filter(function (y) { return y.p.pessoaId === pid; })[0]; if (!x) return;
    if (!pendEntrada(x.f, x.p).length) { S.resolver = null; return escolherCrianca(pid); }
    S.resolver = { id: pid, t: Date.now() }; S.aberta = x.f.id;
    var q = quemTraz(x.f), semAdulto = !q.some(function (a) { return !faltasDe(a, true).length; }), semFone = !temFone(x.f);
    var adultos = q.filter(function (a) { return (semAdulto && faltasDe(a, true).length) || (semFone && a.papel === 'responsavel'); });
    modal('<h2 class="g-h2">' + esc(x.p.nome) + '</h2><div class="g-alert g-alert--danger">Entrada travada até a revisão dos itens pendentes.</div>' + linhasStatus(x.p) +
      adultos.map(function (a) { return '<label>' + esc(a.nome) + ' · ' + (a.papel === 'responsavel' ? 'responsável' : 'autorizado') + '</label>' + linhasStatus(a); }).join('') +
      (q.length ? '' : '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="addVinculo" data-v="responsavel">+ Responsável</button>') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="fecharResolver">Fechar</button>');
  }

  function escolherCrianca(pid) {
    var x = criancasElegiveis().filter(function (y) { return y.p.pessoaId === pid; })[0]; if (!x) return;
    var quem = quemTraz(x.f);
    var irmao = ((SALA.board || {}).entradas || []).some(function (e) { return e.familiaId === x.f.id && e.status === 'present'; });
    var codGuardado = SALA.codigos[SALA.ev + '|' + x.f.id] || '';
    quem.sort(function (a, b) { return (b.contatoPrincipal ? 1 : 0) - (a.contatoPrincipal ? 1 : 0); });
    var marcado = (quem.filter(function (p) { return p.pessoaId === (S.form || {}).trouxe; })[0] || quem.filter(function (p) { return !faltasDe(p, true).length; })[0] || {}).pessoaId;
    S.form = { criancaId: pid, familiaId: x.f.id };
    modal('<h2 class="g-h2">Entrada · ' + esc(x.p.nome) + '</h2>' + (x.p.temAlergia || x.p.temRestricao ? '<div class="g-alert g-alert--danger">Esta criança tem ' + (x.p.temAlergia ? 'alergia' : 'restrição') + ' na ficha.</div>' : '') +
      '<label>Quem trouxe? Toque na pessoa *</label>' + (quem.length ? '<div class="kd-faces" id="ke-faces">' + facesTrouxe(quem, marcado) + '</div><div id="ke-trava"></div>'
        : '<div class="g-alert g-alert--danger">A família não tem responsável.</div><button class="g-btn g-btn--outline" data-k="addVinculo" data-v="responsavel">+ Responsável</button>') +
      (irmao ? '<label>Código do irmão que já entrou</label><input id="ke-cod" inputmode="numeric" maxlength="4" value="' + esc(codGuardado) + '" placeholder="4 dígitos (vazio = código novo)">' +
        '<div class="sb">Irmãos no mesmo culto usam o mesmo código.</div>' : '') +
      ((SALA.salas || []).some(function (r) { return r.status === 'open'; }) ? '<label>Sala</label><select id="ke-sala"><option value="">Automática (idade e gênero, a menos cheia)</option>' +
        (SALA.salas || []).filter(function (r) { return r.status === 'open'; }).map(function (r) { return '<option value="' + esc(r.id) + '">' + esc(r.nome + ' · ' + faixa(r) + (r.genero ? ' · ' + GEN[r.genero] : '') + ' · ' + r.presentes + (r.capacidade ? '/' + r.capacidade : '')) + '</option>'; }).join('') + '</select>' : '') +
      (quem.length ? '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="confirmarEntrada">Confirmar entrada</button>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="fecharResolver">Cancelar</button>');
    S.aberta = x.f.id;
    travar();
    fotosDe(quem.map(function (p) { return p.pessoaId; })).then(function () {
      var el = $('ke-faces'); if (!el) return;
      var m = document.querySelector('input[name="ke-q"]:checked'); el.innerHTML = facesTrouxe(quem, m && m.value); travar();
    });
  }
  function facesTrouxe(quem, marcado) {
    return quem.map(function (p, i) {
      return '<label class="kd-face"><input type="radio" name="ke-q" value="' + esc(p.pessoaId) + '"' + ((marcado ? marcado === p.pessoaId : i === 0) ? ' checked' : '') + '>' + foto(p, 72) + '<b>' + esc(p.nome) + '</b><span class="sb">' + (p.papel === 'responsavel' ? 'responsável' : 'autorizado') + (faltasDe(p, true).length ? ' · pendente' : '') + '</span></label>';
    }).join('');
  }
  /* trava o botão enquanto quem está trazendo (ou a criança) tiver pendência */
  function travar() {
    var F = S.form || {}, el = $('ke-trava'), bt = document.querySelector('[data-k="confirmarEntrada"]'), f = familia(F.familiaId); if (!el || !f) return;
    var id = (document.querySelector('input[name="ke-q"]:checked') || {}).value;
    var a = quemTraz(f).filter(function (p) { return p.pessoaId === id; })[0];
    F.trouxe = id;
    var lista = a ? pontos(a).filter(function (i) { return i.acao !== 'editarMembro' || !temFone(f); }) : [];
    var travado = !a || lista.some(function (i) { return !i.ok; }) || !temFone(f);
    el.innerHTML = !a ? '<div class="g-alert g-alert--warning">Toque em quem trouxe.</div>'
      : (travado ? '<div class="g-alert g-alert--danger">Entrada travada: revise ' + esc(a.nome) + ' antes de receber a criança.</div>' : '') + linhasStatus(a, lista);
    if (bt) bt.disabled = travado;
    S.resolver = travado ? { id: F.criancaId, t: Date.now() } : null;
  }
  function confirmarEntrada() {
    var F = S.form || {}, p = { ministerioId: S.min, eventoId: SALA.ev, criancaId: F.criancaId, trazidoPorId: (document.querySelector('input[name="ke-q"]:checked') || {}).value };
    var c = $('ke-cod') && $('ke-cod').value.trim(); if (c) p.codigoFamilia = c;
    if ($('ke-sala') && $('ke-sala').value) p.salaId = $('ke-sala').value;
    var bt = document.querySelector('[data-k="confirmarEntrada"]'); if (bt) bt.disabled = true;
    rpc('v39_kids_checkin', { p: p }).then(function (r) {
      SALA.codigos[SALA.ev + '|' + r.familiaId] = r.codigo;
      mostrarCodigo(r); carregarSala({ id: S.min }, true);
    }).catch(function (e) { if (bt) bt.disabled = false; toast(traduz(e), true); });
  }
  function textoWhats(r) {
    return 'Olá! ' + r.crianca + ' deu entrada no Kids às ' + hora(r.entrada) + ' — ' + (r.culto || r.evento) + (r.igreja ? ' (' + r.igreja + ')' : '') + '.\n' +
      'Código de retirada: *' + r.codigo + '*\nApresente este código para retirar a criança.';
  }
  function sozinho(code) { return !!(window.G2_AUTO && G2_AUTO.sozinho && G2_AUTO.sozinho(code)); }   // KIDS-17
  function mostrarCodigo(r) {
    S.ultimaEntrada = r;
    var tel = String(r.whatsapp || '').replace(/\D/g, ''), link = tel ? 'https://wa.me/55' + tel + '?text=' + encodeURIComponent(textoWhats(r)) : '';
    modal('<h2 class="g-h2">Entrada registrada</h2><div class="nm" style="font-size:16px">' + esc(r.crianca) + '</div>' +
      '<div style="font-size:15px;margin-top:4px">' + (r.sala ? 'Levar para a sala <b>' + esc(r.sala) + '</b>' : '<b style="color:var(--g-warning-ink)">Nenhuma sala compatível aberta: escolha uma em "Trocar sala".</b>') + '</div>' +
      '<div style="font-size:48px;font-weight:900;letter-spacing:8px;text-align:center;margin:10px 0">' + esc(r.codigo) + '</div>' +
      (sozinho('kids_lembrete') && link ? '<div class="sb" style="text-align:center">Este código só aparece agora: imprima as etiquetas.</div><div class="g-alert g-alert--success">A mensagem com o código é enviada automaticamente a quem trouxe a criança.</div>'
        : '<div class="sb" style="text-align:center">Este código só aparece agora: imprima as etiquetas e envie pelo WhatsApp.</div>' + (window.G2_AUTO ? G2_AUTO.marca('kids_lembrete') : '')) +
      (r.temAlergia || r.temRestricao ? '<div class="g-alert g-alert--danger">⚠ ' + (r.temAlergia ? 'Alergia' : 'Restrição') + ' na ficha.</div>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="imprimir">Imprimir etiquetas</button>' +
      (link && !sozinho('kids_lembrete') ? '<div class="gap"></div><a class="g-btn g-btn--secondary kd-wpp" href="' + esc(link) + '" target="_blank" rel="noopener"><span>Enviar WhatsApp ao responsável<small>' + esc(fone(tel)) + '</small></span></a>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="entrada">Próxima criança</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  /* etiqueta térmica 62x29 mm: 1ª da criança, 2ª do responsável (retirada) */
  function imprimir() {
    var r = S.ultimaEntrada; if (!r) return;
    var alerta = r.temAlergia ? '⚠ ALERGIA' : r.temRestricao ? '⚠ RESTRIÇÃO' : '';
    var css = '@page{size:62mm 29mm;margin:0}*{box-sizing:border-box;font-family:Arial,Helvetica,sans-serif}body{margin:0}' +   // ds-exception: etiqueta térmica impressa 62x29 mm, fonte de impressora
      '.e{width:62mm;height:29mm;padding:2mm 3mm;page-break-after:always;overflow:hidden;position:relative}' +
      '.n{font-size:15pt;font-weight:800;line-height:1.05;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
      '.c{position:absolute;right:3mm;bottom:2mm;font-size:20pt;font-weight:900;letter-spacing:1.5mm}' +
      '.s{font-size:7.5pt;line-height:1.25}.a{font-size:10pt;font-weight:900;background:var(--g-ink);color:var(--g-on-ink);display:inline-block;padding:0 1.5mm;margin-top:1mm}';
    var quando = diaHora(r.entrada), culto = esc(r.culto || r.evento || '');
    var html = '<!doctype html><html><head><meta charset="utf-8"><style>' + css + '</style></head><body>' +
      '<div class="e"><div class="n">' + esc(r.crianca) + '</div><div class="s">' + (r.sala ? '<b>Sala: ' + esc(r.sala) + '</b><br>' : '') + culto + '<br>' + esc(quando) + ' · resp.: ' + esc(r.trazidoPor) + '</div>' +
      (alerta ? '<div class="a">' + alerta + '</div>' : '') + '<div class="c">' + esc(r.codigo) + '</div></div>' +
      '<div class="e"><div class="s"><b>RETIRADA KIDS</b> · ' + culto + '</div><div class="n" style="font-size:12pt">' + esc(r.crianca) + '</div>' +
      '<div class="s">Apresente este código para retirar.</div><div class="c">' + esc(r.codigo) + '</div></div></body></html>';
    var f = document.createElement('iframe'); f.style.cssText = 'position:fixed;width:0;height:0;border:0;right:0;bottom:0';
    document.body.appendChild(f);
    var d = f.contentWindow.document; d.open(); d.write(html); d.close();
    setTimeout(function () { try { f.contentWindow.focus(); f.contentWindow.print(); } catch (e) { toast('Não foi possível abrir a impressão.', true); } setTimeout(function () { f.remove(); }, 4000); }, 300);
  }

  /* retirada */
  function formRetirarCodigo() {
    SALA.achados = null;
    modal('<h2 class="g-h2">Código da etiqueta</h2><input id="kr-cod" class="kd-code" data-k-codigo="1" inputmode="none" autocomplete="off" maxlength="4" placeholder="····">' +
      '<div class="kd-keys" id="kr-keys">' + [1, 2, 3, 4, 5, 6, 7, 8, 9].map(function (n) { return '<button data-k="tecla" data-v="' + n + '">' + n + '</button>'; }).join('') +
      '<span></span><button data-k="tecla" data-v="0">0</button><button data-k="tecla" data-v="apagar" aria-label="Apagar">‹</button></div><div id="kr-res"></div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-k="semCodigo">Perdeu o código?</button><div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
  }
  function digitar(v) {
    var el = $('kr-cod'); if (!el) return;
    el.value = v === 'apagar' ? el.value.slice(0, -1) : (el.value.length < 4 ? el.value + v : v);
    codigoMudou(el);
  }
  function codigoMudou(el) {
    el.value = el.value.replace(/\D/g, '').slice(0, 4);
    var r = $('kr-res'), k = $('kr-keys'); if (r) r.innerHTML = ''; if (k) k.style.display = '';
    if (el.value.length === 4) buscarCodigo();
  }
  function fotosDe(ids) {
    var falta = ids.filter(function (id) { return !S.fotos[id] && !S.fotoPedida[id]; });
    if (!falta.length) return Promise.resolve();
    falta.forEach(function (id) { S.fotoPedida[id] = true; });
    return rpc('v39_people_photos', { p_person_ids: falta }).then(function (l) {
      return U().cliente().then(function (cl) {
        return Promise.all((l || []).map(function (x) { return cl.storage.from('person-photos').createSignedUrl(x.path, 3600).then(function (r) { if (r && r.data && r.data.signedUrl) S.fotos[x.id] = r.data.signedUrl; }); }));
      });
    }).catch(function () {});
  }
  function blocoRetirada(x, metodo) {
    var pes = x.podemRetirar || [];
    return '<div class="g-card" style="padding:10px 14px;margin-top:8px"><div class="row" style="padding:0">' + foto({ pessoaId: x.criancaId, temFoto: x.temFoto }, 56) +
      '<div class="info" style="margin-left:10px"><div class="nm">' + esc(x.crianca) + '</div><div class="sb">' + esc(x.familia) + ' · entrou ' + hora(x.entrada) + '</div></div></div>' +
      '<div class="sb" style="margin:8px 0 4px">Confira o rosto de quem está retirando:</div>' +
      (pes.length ? '<div class="kd-faces">' + pes.map(function (p) {
        var ok = p.temFoto && (p.idade == null || p.idade >= 13);
        return '<label class="kd-face"><input type="radio" name="kr-por-' + esc(x.id) + '" value="' + esc(p.pessoaId) + '" data-nome="' + esc(p.nome) + '" data-crianca="' + esc(x.crianca) + '" data-bt="' + esc(x.id) + '"' + (ok ? '' : ' disabled') + '>' +
          foto({ pessoaId: p.pessoaId, temFoto: p.temFoto }, 72) + '<b>' + esc(p.nome) + '</b><span class="sb">' + (p.papel === 'responsavel' ? 'responsável' : 'autorizado') + (p.temFoto ? '' : ' · sem foto: não pode retirar') + (p.idade != null && p.idade < 13 ? ' · 12 anos ou menos: não pode retirar' : '') + '</span></label>';
      }).join('') + '</div>' : '<div class="g-alert g-alert--danger">Ninguém autorizado a retirar nesta família.</div>') +
      (metodo === 'photo' ? '<label>Motivo da retirada sem código *</label><input id="kr-motivo-' + esc(x.id) + '" placeholder="Ex.: perdeu a etiqueta">' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--primary" data-k="confirmarRetirada" data-v="' + esc(x.id) + '" data-metodo="' + metodo + '" id="kr-bt-' + esc(x.id) + '">Confirmar retirada</button></div>';
  }
  function rotuloRetirada(i) {
    var b = $('kr-bt-' + i.getAttribute('data-bt'));
    if (b) { b.textContent = 'Entregar ' + String(i.getAttribute('data-crianca')).split(' ')[0] + ' para ' + String(i.getAttribute('data-nome')).split(' ')[0]; b.style.whiteSpace = 'normal'; }
  }
  function buscarCodigo() {
    var cod = ($('kr-cod') || {}).value; cod = String(cod || '').trim();
    if (!/^\d{4}$/.test(cod)) return toast('Digite os 4 dígitos.', true);
    rpc('v39_kids_checkin_find', { p_ministry_id: S.min, p_event_id: SALA.ev, p_codigo: cod }).then(function (l) {
      SALA.achados = { codigo: cod, lista: l || [] };
      var ids = []; (l || []).forEach(function (x) { ids.push(x.criancaId); (x.podemRetirar || []).forEach(function (p) { ids.push(p.pessoaId); }); });
      var desenhar = function () { if ((($('kr-cod') || {}).value || '') !== cod) return; var k = $('kr-keys'); if (k && l && l.length) k.style.display = 'none'; var marc = {}; [].forEach.call(document.querySelectorAll('#kr-res input:checked'), function (i) { marc[i.name] = i.value; }); setTimeout(function () { Object.keys(marc).forEach(function (n) { var i = document.querySelector('input[name="' + n + '"][value="' + marc[n] + '"]'); if (i) { i.checked = true; rotuloRetirada(i); } }); }, 0); var r = $('kr-res'); if (r) r.innerHTML = (l && l.length) ? l.map(function (x) { return blocoRetirada(x, 'code'); }).join('') : '<div class="g-alert g-alert--danger" style="margin-top:8px">Nenhuma criança na sala com este código.</div>'; };
      desenhar(); fotosDe(ids).then(desenhar);
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function formRetirarFoto(checkinId) {
    var x = ((SALA.board || {}).entradas || []).filter(function (e) { return e.id === checkinId; })[0]; if (!x) return;
    var f = familia(x.familiaId);
    var pes = f ? (f.membros || []).filter(function (p) { return p.papel !== 'crianca' && p.podeRetirar; }).map(function (p) { return { pessoaId: p.pessoaId, nome: p.nome, papel: p.papel, temFoto: p.temFoto, idade: p.idade }; }) : [];
    var item = Object.assign({}, x, { podemRetirar: pes });
    SALA.achados = { codigo: null, lista: [item] };
    modal('<h2 class="g-h2">Retirar sem código</h2><div class="sb">Só libere depois de conferir o rosto pela foto. Fica registrado quem liberou e o motivo.</div><div id="kr-res">' + blocoRetirada(item, 'photo') + '</div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    fotosDe(pes.map(function (p) { return p.pessoaId; }).concat([x.criancaId])).then(function () { var r = $('kr-res'); if (r) r.innerHTML = blocoRetirada(item, 'photo'); });
  }
  /* KIDS-15: aviso da retirada a quem trouxe a criança */
  function avisoRetirada(r) {
    var tel = String((r && r.whatsapp) || '').replace(/\D/g, '');
    if (!tel) return '';
    if (sozinho('kids_retirada')) return '<div class="g-alert g-alert--success">' + esc(r.crianca) + ': o aviso de saída é enviado automaticamente.</div>';
    var txt = 'Olá! ' + r.crianca + ' foi retirada do Kids às ' + hora(r.retirada) + ' por ' + r.retiradoPor + (r.igreja ? ' (' + r.igreja + ')' : '') + '.';
    return (window.G2_AUTO ? G2_AUTO.marca('kids_retirada') : '') +
      '<a class="g-btn g-btn--secondary" href="' + esc('https://wa.me/55' + tel + '?text=' + encodeURIComponent(txt)) + '" target="_blank" rel="noopener">Avisar pelo WhatsApp que ' + esc(r.crianca) + ' saiu</a>';
  }
  function confirmarRetirada(checkinId, t) {
    var metodo = t.getAttribute('data-metodo'), sel = document.querySelector('input[name="kr-por-' + checkinId + '"]:checked');
    if (!sel) return toast('Escolha quem está retirando.', true);
    var p = { ministerioId: S.min, checkinId: checkinId, retiradoPorId: sel.value, metodo: metodo };
    if (metodo === 'code') p.codigo = (SALA.achados || {}).codigo;
    else { p.motivo = (($('kr-motivo-' + checkinId) || {}).value || '').trim(); if (!p.motivo) return toast('Informe o motivo.', true); }
    rpc('v39_kids_checkout', { p: p }).then(function (r) {
      toast((r && r.crianca ? r.crianca + ' retirada' : 'Retirada') + ' por ' + (r && r.retiradoPor || '') + '.');
      var rest = ((SALA.achados || {}).lista || []).filter(function (x) { return x.id !== checkinId; });
      var aviso = avisoRetirada(r);
      if (rest.length) { SALA.achados.lista = rest; var el = $('kr-res'); if (el) el.innerHTML = aviso + rest.map(function (x) { return blocoRetirada(x, metodo); }).join(''); }
      else if (aviso) modal('<h2 class="g-h2">Retirada registrada</h2><div class="nm">' + esc(r.crianca) + '</div><div class="sb">por ' + esc(r.retiradoPor) + '</div>' + aviso + '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
      else fechar();
      carregarSala({ id: S.min }, true);
    }).catch(function (e) { toast(traduz(e), true); });
  }
  /* KIDS-16: mensagem aos pais/responsáveis durante o culto (sai pelo número da igreja) */
  var MSG = null;
  var PRONTAS = [['Venha até o Kids', 'Por favor, venha até a sala do Kids.'], ['Está chamando você', '{crianca} está chamando por você.'],
                 ['Banheiro / troca', '{crianca} precisa de você para ir ao banheiro ou trocar de roupa.'], ['Está tudo bem', 'Só para avisar: {crianca} está bem e participando.']];
  var MSG_FALHA = { sem_telefone: 'sem WhatsApp no cadastro', sem_canal: 'número da igreja desconectado', recusou: 'pediu para não receber (SAIR)', repetida: 'mesma mensagem enviada há menos de 1 minuto' };
  function formMensagem(checkinId) {
    rpc('v39_kids_message', { p: { ministerioId: S.min, checkinId: checkinId } }).then(function (r) {
      MSG = { id: checkinId, crianca: r.crianca, canal: r.canal, pessoas: r.pessoas || [] };
      modal('<h2 class="g-h2">Mensagem · ' + esc(r.crianca) + '</h2>' +
        (r.canal ? '' : '<div class="g-alert g-alert--warning">O número da igreja não está conectado: envie pelo seu WhatsApp, nos botões abaixo.</div>') +
        '<label>Para quem</label>' + (MSG.pessoas.length ? MSG.pessoas.map(function (p) {
          return '<label style="display:flex;gap:8px;align-items:center;padding:4px 0"><input type="checkbox" data-kmsg="' + esc(p.pessoaId) + '"' + (p.fone && (p.papel === 'responsavel' || p.trouxe) ? ' checked' : '') + (p.fone ? '' : ' disabled') + ' style="width:auto">' +
            '<span><b>' + esc(p.nome) + '</b> <span class="sb">' + (p.papel === 'responsavel' ? 'responsável' : 'autorizado') + (p.trouxe ? ' · trouxe hoje' : '') + (p.fone ? ' · ' + esc(fone(p.fone)) : ' · sem WhatsApp') + '</span></span></label>';
        }).join('') : '<div class="g-alert g-alert--danger">Nenhum responsável cadastrado nesta família.</div>') +
        '<div style="display:flex;gap:6px;flex-wrap:wrap;margin:8px 0">' + PRONTAS.map(function (x, i) { return '<button class="g-btn g-btn--outline g-btn--sm" data-k="msgPronta" data-v="' + i + '">' + esc(x[0]) + '</button>'; }).join('') + '</div>' +
        '<textarea id="km-msg" rows="4" maxlength="1000" placeholder="Escreva o que precisa pedir ou informar"></textarea><div id="km-res"></div>' +
        '<div class="gap"></div>' + (r.canal ? '<button class="g-btn g-btn--primary" data-k="enviarMensagem">Enviar mensagem</button>' : '<button class="g-btn g-btn--primary" data-k="mensagemManual">Preparar no meu WhatsApp</button>') +
        '<div class="gap"></div><button class="g-btn g-btn--outline" data-a="fechar">Fechar</button>');
    }).catch(function (e) { toast(traduz(e), true); });
  }
  function msgPronta(i) { var t = $('km-msg'); if (t && PRONTAS[i]) t.value = PRONTAS[i][1].replace('{crianca}', MSG.crianca); }
  function msgEscolha() {
    var txt = (($('km-msg') || {}).value || '').trim();
    var ids = [].slice.call(document.querySelectorAll('[data-kmsg]:checked')).map(function (c) { return c.getAttribute('data-kmsg'); });
    if (!ids.length) return toast('Escolha quem vai receber.', true);
    if (!txt) return toast('Escreva a mensagem.', true);
    return { ids: ids, txt: txt };
  }
  function linksMensagem(lista, txt) {
    return lista.filter(function (p) { return p.fone; }).map(function (p) {
      var tel = String(p.fone).replace(/\D/g, ''); if (tel.length <= 11) tel = '55' + tel;
      return '<div class="gap"></div><a class="g-btn g-btn--secondary" href="' + esc('https://wa.me/' + tel + '?text=' + encodeURIComponent('Kids · sobre ' + MSG.crianca + ':\n' + txt)) + '" target="_blank" rel="noopener">WhatsApp de ' + esc(p.nome) + '</a>';
    }).join('');
  }
  function mensagemManual() {
    var e = msgEscolha(); if (!e) return;
    var el = $('km-res'); if (el) el.innerHTML = linksMensagem(MSG.pessoas.filter(function (p) { return e.ids.indexOf(p.pessoaId) >= 0; }), e.txt);
  }
  function enviarMensagem() {
    var e = msgEscolha(); if (!e) return;
    var bt = document.querySelector('[data-k="enviarMensagem"]'); if (bt) bt.disabled = true;
    rpc('v39_kids_message', { p: { ministerioId: S.min, checkinId: MSG.id, para: e.ids, texto: e.txt } }).then(function (r) {
      var falhas = (r.pessoas || []).filter(function (p) { return p.resultado && p.resultado !== 'enviada'; });
      if (!falhas.length) { fechar(); return toast('Mensagem na fila: chega em até 1 minuto.'); }
      if (bt) bt.disabled = false;
      var el = $('km-res'); if (el) el.innerHTML = '<div class="g-alert g-alert--warning" style="margin-top:8px">' + (r.enviadas ? r.enviadas + ' enviada(s). ' : '') + 'Não enviada para: ' +
        falhas.map(function (p) { return esc(p.nome) + ' (' + esc(MSG_FALHA[p.resultado] || p.resultado) + ')'; }).join('; ') + '.</div>' +
        linksMensagem(falhas.filter(function (p) { return p.resultado === 'sem_canal'; }), e.txt);
    }).catch(function (er) { if (bt) bt.disabled = false; toast(traduz(er), true); });
  }
  function cancelarEntrada(checkinId) {
    var x = ((SALA.board || {}).entradas || []).filter(function (e) { return e.id === checkinId; })[0]; if (!x) return;
    window.gPedirTexto({ texto: 'Motivo para cancelar a entrada de ' + x.crianca + ':', erro: semMotivo }).then(function (motivo) {   // PROMPT-1
      if (motivo === null) return;
      rpc('v39_kids_checkin_cancel', { p: { ministerioId: S.min, checkinId: checkinId, motivo: motivo.trim() } })
        .then(function () { toast('Entrada cancelada.'); carregarSala({ id: S.min }, true); }).catch(function (e) { toast(traduz(e), true); });
    });
  }

  /* contagem do Kids no culto (lida pelo app.js) */
  function carregarCultos() {
    if (SALA.cultosPedido || !(window.G2_MIN && window.G2_MIN._u)) return;
    SALA.cultosPedido = true;
    rpc('v39_kids_culto_counts', { p_culto_ids: null }).then(function (r) {
      var antes = JSON.stringify(SALA.cultos || {}); SALA.cultos = r || {}; SALA.cultosEm = Date.now();
      if (JSON.stringify(SALA.cultos) !== antes && window.__gc && window.__gc.render) window.__gc.render();
    }).catch(function () { SALA.cultos = SALA.cultos || {}; })
      .then(function () { setTimeout(function () { SALA.cultosPedido = false; }, 60000); });
  }
  K.cultoKids = function (id) {
    if (!SALA.cultos || Date.now() - SALA.cultosEm > 60000) carregarCultos();
    return (SALA.cultos && SALA.cultos[id]) || null;
  };
  K.pendentesCulto = function (id) {
    if (!(window.G2_MIN && window.G2_MIN._u)) return Promise.resolve(null);
    return rpc('v39_kids_culto_counts', { p_culto_ids: [id] }).then(function (r) { return (r && r[id]) || null; }).catch(function () { return null; });
  };

  /* ───────── eventos (só o que tem data-k) ───────── */
  var ACOES = {
    novaFamilia: function () { formFamilia(null, U().minAtual()); },
    editarFamilia: function (v) { formFamilia(familia(v), U().minAtual()); },
    salvarFamilia: salvarFamilia,
    abrir: function (v) { S.aberta = v; pintar(); window.scrollTo(0, 0); },
    voltar: function () { S.aberta = null; pintar(); },
    addMembro: function (v) { formMembro(v, null); },
    editarMembro: function (v) { var p = membro(familia(S.aberta), v); if (p) formMembro(p.papel, p); },
    escolherPessoa: function (v, t) {
      S.form.pessoaId = v;
      var sel = $('km-sel'); if (sel) sel.innerHTML = 'Selecionado: <b>' + esc(t.getAttribute('data-nome')) + '</b> (cadastro existente; os campos abaixo só completam o que faltar)';
      var r = $('km-res'); if (r) r.innerHTML = '';
      var n = $('km-nome'); if (n) { n.value = t.getAttribute('data-nome'); n.disabled = true; }
    },
    salvarMembro: salvarMembro,
    dupEsta: function (v) { decidirDuplicado({ id: v }); },
    dupOutra: function () { decidirDuplicado({ nova: true }); },
    encerrarMembro: encerrarMembro,
    autorizacao: formAutorizacao,
    autorizar: function () { gravarAutorizacao('granted'); },
    revogar: function () { gravarAutorizacao('revoked'); },
    ficha: abrirFicha,
    salvarFicha: salvarFicha,
    foto: pedirFoto,
    concluir: function (v, t) { formConcluir(v, t.getAttribute('data-f')); },
    confirmarConcluir: concluir,
    entrada: function () { if (S.lista === null) carregar({ id: S.min }, false); formEntrada(''); },
    escolherCrianca: escolherCrianca,
    acoesCrianca: acoesCrianca, acoesPessoa: acoesPessoa, resolver: resolver, semCodigo: semCodigo, tecla: digitar,
    fecharResolver: function () { S.resolver = null; fechar(); },
    cancelarEntradaMenu: function (v) { fechar(); cancelarEntrada(v); },
    confirmarEntrada: confirmarEntrada,
    imprimir: imprimir,
    retirarCodigo: formRetirarCodigo,
    buscarCodigo: buscarCodigo,
    retirarFoto: formRetirarFoto,
    confirmarRetirada: confirmarRetirada,
    cancelarEntrada: cancelarEntrada,
    mensagem: formMensagem, msgPronta: msgPronta, enviarMensagem: enviarMensagem, mensagemManual: mensagemManual,
    atualizarSala: function () { fechar(); carregarSala({ id: S.min }, true); },
    excluirEvento: function () { fechar(); if (!SALA.ev || !U() || !window.G2_MIN || !G2_MIN.excluirEventoDireto) return; G2_MIN.excluirEventoDireto(S.min, SALA.ev, function () { SALA.ev = null; SALA.board = null; pintar(); }); },
    novaCrianca: function () { if (S.lista === null) carregar({ id: S.min }, false); formNovaCrianca(null); },
    abrirCrianca: function (v) { S.crianca = v; S.links = {}; if (window.g2Sub) g2Sub.abrir('crianca', function () { if (!S.crianca) return false; S.crianca = null; S.aberta = null; pintar(); }); pintar(); window.scrollTo(0, 0); },
    voltarCriancas: function () { if (window.g2Sub && g2Sub.voltar('crianca')) return; S.crianca = null; S.aberta = null; pintar(); },
    escolherBase: function (v, t) { marcarEscolhido(t.getAttribute('data-campo'), v, t.getAttribute('data-nome')); },
    salvarNovaCrianca: salvarNovaCrianca,
    addVinculo: function (v) { formVinculoKids(v); },
    salvarVinculoKids: salvarVinculoKids,
    cadastrarVisitante: irCadastroVisitante,
    camCapturar: capturar, camTrocar: function () { CAM.frente = !CAM.frente; ligarCamera(); }, camGaleria: galeria,
    camFechar: function () { pararCamera(); CAM.pronto = null; fechar(); },
    novaSala: function () { formSala(null); },
    editarSala: function (v) { var r = (SALAS.lista || []).filter(function (x) { return x.id === v; })[0]; if (r) formSala(r); },
    salvarSala: salvarSala,
    abaSalas: function (v) { SALAS.aba = v; pintar(); },
    salasEvento: function () { SALA.volta = null; carregarSalasEvento().then(formSalasEvento); },
    editarSalaEvento: function (v) { var r = (SALA.salas || []).filter(function (x) { return x.id === v; })[0]; if (r) formSalaEvento(r); },
    novaSalaEvento: function () { formSalaEvento(null); },
    salvarSalaEvento: salvarSalaEvento,
    voltarSalasEvento: voltarSalas,
    professoresSala: formProfessores,
    whatsEscala: whatsEscala,
    salvarProfessores: salvarProfessores,
    trocarSala: trocarSala,
    confirmarTrocaSala: confirmarTrocaSala,
    addVinculoPessoa: formVinculoPessoa,
    escolherLocal: function (v, t) { S.formVin.vinId = v; var s = $('kvp-sel'); if (s) s.innerHTML = 'Escolhido: <b>' + esc(t.getAttribute('data-nome')) + '</b>'; var r = $('kvp-res'); if (r) r.innerHTML = ''; },
    salvarVinculoPessoa: salvarVinculoPessoa,
    desvincular: desvincular,
    qrAbrir: qrAbrir, qrGerar: qrGerar, qrWhats: qrWhats, qrCancelar: qrCancelar, qrConferir: qrConferir, qrAprovar: qrAprovar, qrRecusar: qrRecusar
  };
  document.addEventListener('click', function (ev) {
    var t = ev.target.closest('[data-k]'); if (!t) return;
    var a = t.getAttribute('data-k'); if (!ACOES[a]) return;
    if (!t.closest('#g2min') && !t.closest('#modal')) return;
    ev.preventDefault(); ev.stopPropagation();
    try { ACOES[a](t.getAttribute('data-v'), t); } catch (e) { console.warn('[2Gather] kids', e); toast('Não foi possível concluir.', true); }
  });
  document.addEventListener('input', function (ev) {
    var t = ev.target; if (!t || !t.getAttribute) return;
    if (t.getAttribute('data-k-codigo')) return codigoMudou(t);
    if (t.getAttribute('data-k-sala')) { SALAS.q = t.value; Array.prototype.forEach.call(document.querySelectorAll('[data-sala-nome]'), function (el) { el.hidden = el.getAttribute('data-sala-nome').indexOf(t.value.toLowerCase()) < 0; }); return; }
    if (t.getAttribute('data-k-busca')) { S.q = t.value; var pos = t.selectionStart; pintar(); var n = document.querySelector('[data-k-busca]'); if (n) { n.focus(); try { n.setSelectionRange(pos, pos); } catch (e) { /* segue */ } } }
    else if (t.getAttribute('data-k-pessoa')) buscarPessoa(t.value);
    else if (t.getAttribute('data-k-base')) buscarBase(t.getAttribute('data-k-base'), t.value);
    else if (t.getAttribute('data-k-data')) t.value = mascaraData(t.value);
    else if (t.getAttribute('data-k-local')) buscarLocal(t.value);
    else if (t.getAttribute('data-k-filtro')) { var fq = t.value.trim().toLowerCase(); [].forEach.call(document.querySelectorAll('.kp-row'), function (rw) { rw.style.display = !fq || rw.getAttribute('data-nome').indexOf(fq) >= 0 ? '' : 'none'; }); }
    else if (t.getAttribute('data-k-entrada')) { var q = t.value.trim().toLowerCase(), el = $('ke-lista');
      if (el) el.innerHTML = listaEntrada(criancasElegiveis().filter(function (x) { return !q || (x.p.nomeCompleto || x.p.nome).toLowerCase().indexOf(q) >= 0 || x.f.nome.toLowerCase().indexOf(q) >= 0; })); }
  });
  document.addEventListener('change', function (ev) {
    if (ev.target && ev.target.name === 'ke-q') return travar();
    var t = ev.target; if (t && t.classList && t.classList.contains('kp-sel')) { var c = $('kp-cont'); if (c) c.textContent = document.querySelectorAll('.kp-sel:checked').length + ' escalado(s) nesta sala'; return; }
    if (t && t.getAttribute && t.getAttribute('data-bt')) return rotuloRetirada(t);
    if (!t || !t.getAttribute || !t.getAttribute('data-k-evento')) return;
    SALA.ev = t.value; SALA.board = null; pintar();
  });

  /* KIDS-20: estilo próprio das telas simples (só tokens) */
  (function () {
    var st = document.createElement('style');
    st.textContent = '.kd-duo{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin:12px 0}.kd-big{min-height:104px;border:0;border-radius:var(--g-r-lg);cursor:pointer;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;font:800 20px var(--g-font-display)}' +
      '.kd-in{background:var(--g-coral);color:#1B1F3B}.kd-out{background:#1B1F3B;color:#FFFFFF}.kd-big:only-child{grid-column:1/-1}' +   /* ds-exception: mesmos pares de .g-btn--primary e --secondary */
      '.kd-sec{display:flex;justify-content:space-between;gap:8px;align-items:baseline;margin:16px 0 4px;font:700 16px var(--g-font-display);color:var(--g-ink)}.kd-sec small{font:500 13px var(--g-font-ui);color:var(--g-muted)}' +
      '.kd-row{display:flex;gap:12px;align-items:center;width:100%;min-height:64px;padding:10px 0;border:0;border-bottom:1px solid var(--g-line);background:none;text-align:left;color:var(--g-graphite);font:14px var(--g-font-ui)}button.kd-row{cursor:pointer}.kd-row .info{flex:1;min-width:0}.kd-row .chev{color:var(--g-muted);font-size:20px}' +
      '.kd-act{display:block;width:100%;min-height:52px;border:0;border-bottom:1px solid var(--g-line);background:none;text-align:left;font:600 16px var(--g-font-ui);color:var(--g-ink);cursor:pointer}.kd-act--d{color:var(--g-danger-ink)}' +
      '.kd-topo{display:flex;gap:8px;align-items:center;margin-top:4px}.kd-topo select{flex:1;min-width:0;margin:0}' +
      '.kd-cards{display:grid;gap:8px;margin:12px 0}.kd-card{display:flex;justify-content:space-between;align-items:center;gap:12px;width:100%;min-height:64px;padding:12px 16px;border:1px solid var(--g-line);border-radius:var(--g-r-lg);background:var(--g-surface);text-align:left;cursor:pointer;font:14px var(--g-font-ui);color:var(--g-muted)}' +
      '.kd-card b{display:block;font:700 16px var(--g-font-ui);color:var(--g-ink)}.kd-card .sb{display:block}.kd-card .chev{font-size:20px}' +
      '.kd-lista{padding:2px 16px;margin:6px 0 0}.kd-lista .kd-row:last-child{border-bottom:0}.kd-faces label.kd-face{display:flex;flex-direction:column;align-items:center}.kd-faces .kd-face b,.kd-faces .kd-face .sb{display:block}.kd-wpp{width:100%;height:auto;white-space:normal;padding-top:10px;padding-bottom:10px;line-height:1.3}.kd-wpp span{display:block;width:100%;text-align:center}.kd-wpp small{display:block;text-align:center;font-weight:500}.kd-rec{flex:0 0 44px;width:44px;min-height:44px;padding:0}.kd-add{margin-top:10px}.kd-menu{margin-top:10px}.mn-volta{display:flex;align-items:center;gap:12px;margin:12px 0;font:800 18px var(--g-font-display);color:var(--g-ink)}' +
      '.kd-faces{display:grid;grid-template-columns:1fr 1fr;gap:10px}.kd-face{position:relative;display:flex;flex-direction:column;align-items:center;gap:6px;text-align:center;padding:14px 8px;border:2px solid var(--g-line);border-radius:var(--g-r-lg);cursor:pointer;margin:0}' +
      '.kd-face input{position:absolute;opacity:0;width:1px;height:1px}.kd-face:has(input:checked){border-color:var(--g-coral);background:var(--g-coral-soft)}.kd-face:has(input:focus-visible){box-shadow:var(--g-focus)}.kd-face:has(input:disabled){opacity:.5;cursor:default}' +
      '.kd-code{font:800 34px var(--g-font-display);letter-spacing:14px;text-align:center}.kd-keys{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:10px}.kd-keys button{min-height:56px;border:0;border-radius:var(--g-r-md);background:var(--g-cloud);color:var(--g-ink);font:700 22px var(--g-font-display);cursor:pointer}';
    (document.head || document.documentElement).appendChild(st);
  })();
  /* KIDS-24: quem lidera vê "Excluir" na tela Hoje; para os demais continua na aba Mais (o banco confere a permissão) */
  K.menuItens = function (m) {   // KIDS-31: Ajuda (tutorial em app/ajuda/) na aba Mais
    var ajuda = m && m.tipo === 'kids' ? '<div class="gap"></div><a class="g-btn g-btn--outline" href="ajuda/kids/index.html" style="width:100%">Ajuda: tutorial do Kids</a>' : '';
    return ajuda + (lider(m) ? '' : botaoExcluir());
  };
  K.tela = telaCriancas;   // KIDS-5: lista por criança (a tela por família saiu)
  K.telaSala = telaSala;
  K.telaSalas = telaSalas;
  K.resetar = function () { S.min = null; S.lista = null; S.aberta = null; };
  K._t = { traduz: traduz, tela: tela, fone: fone };
})();
