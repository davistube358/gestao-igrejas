/* 2Gather v39 · Pedidos de acesso (aprovar novos usuários) · USUARIOS-10
   USUARIOS-36 (CAD_LIDER_1, Diogo 08/12/2026): Liberar acesso ganha "Líder deste GC" (vem do que a pessoa marcou no cadastro; pedido antigo
     segue a regra de antes: nível Líder). Libera por v39_access_approve_v4 (sem ela no banco, _v3/_v2 como antes). Líder do GC exige nível
     que lidera (o banco recusa: GC_LEADER_LEVEL). Na lista de cadastros, o GC mostra "(líder)" quando a pessoa pediu a liderança.
   USUARIOS-32 (USU_GESTAO_1): cadastro aguardando liberação ganha "Trocar e-mail" e "Reenviar confirmação" (Edge auth, quem aprova);
     ficha do usuário ganha "Corrigir usuário ou e-mail" (Edge corrigirUsuario) e "Excluir usuário" (só master; revoga, nada é apagado).
     Reativar: conta suspensa na conta toda (user_accounts) usa reactivate_user_account_global; antes o botão chamava a reativação
     por igreja e o banco recusava (ACCESS_NOT_SUSPENDED). Suspenso nas duas: reativa a conta e depois o acesso da igreja.
   USUARIOS-31 (CAD-COMPLETAR-1): aviso "Complete seus dados" no Início para a própria pessoa quando faltam nascimento, sexo, WhatsApp ou
     endereço; "Completar agora" abre Meus dados e "Agora não" esconde por 3 dias neste aparelho. Só leitura (v39_get_my_profile); CPF fica fora (opcional).
   USUARIOS-30 (MURAL-TODOS-1): "Avisos e mural" aparece como PARA TODOS em Módulos e níveis e na ficha (o banco já libera o mural a qualquer
     usuário ativo da igreja: ver, publicar recado e pedido de oração, Vou orar, Curti/Amei; private.v39_mural_me). Sai o "próxima etapa";
     o liga/desliga por nível fica travado. As regras restritas continuam como estão: apagar mensagem só o autor, o pastor ou o master;
     as funções de gestão da comunicação (gerenciar avisos, mural e pedidos de oração, mensagens externas, integrações, auditoria) seguem
     só com quem já as tem e continuam na ficha com Padrão / Liberado / Bloqueado.
   USUARIOS-29 (ACESSOS-CONTRASTE-1): Módulos e níveis com contraste: selecionado/ligado em tinta escura (--g-ink) e texto claro; desligado com fundo claro,
     texto escuro e borda; interruptor desligado com trilho claro, contorno e bolinha cinza. A cor --pr não existia (o selecionado ficava sem fundo, texto branco).
   USUARIOS-28 (PERFIS_FIM_B): a tela "Níveis e perfis" sai (o atalho leva a Módulos e níveis) e com ela o "+ Novo perfil".
     Na liberação, os perfis deixam de ser marcados: o acesso vem do nível, da equipe dos ministérios e do GC; o que o cadastro
     antigo pediu aparece só como informação. Na ficha, Líder de GC não é mais somado à mão (vem do vínculo com o GC).
   USUARIOS-27 (INST_PERM_1): Voluntário Instituto e Professor do Instituto entram como módulos adicionais (Módulos e níveis › Módulos adicionais e ficha);
     grupos Mercado solidário e Estoque solidário com nome.
   USUARIOS-26 (PERFIS_FIM_A): Financeiro, Pessoas, Eventos e Usuários em Módulos e níveis; o módulo do banco 'financial' aparece como Financeiro.
   USUARIOS-25 (CPF-3): CPF opcional na própria tela Liberar acesso (em branco vai nulo; preenchido é conferido). Antes o CPF em branco
     caía num atalho do app_v39_cpf_opcional.js que liberava por approve_access_request e pulava ministérios e perfis marcados.
   USUARIOS-24 (CADASTRO_2): "O que aparece na tela Solicitar acesso" sai da ficha do perfil em Níveis e perfis e vai para Cadastro de novos
     usuários, no modelo novo: a pessoa escolhe o NÍVEL (que puxa os módulos de Módulos e níveis) e marca os MINISTÉRIOS em que serve (a equipe
     puxa as funções do ministério). Por isso a tela nova mostra só os níveis (mostrar, nome, explicação, ordem, pede GC; v39_profile_signup_set).
     Perfis de função e visões antigas não aparecem no Solicitar acesso de hoje (CAD_MIN_1) e não entram aqui. Na ficha do perfil fica só a
     situação e o atalho (só nos níveis). Secretaria, Tesouraria e Profissional de saúde saem da lista de Níveis e perfis (estão em Módulos e níveis ›
     Módulos adicionais e, para o cadastro, em Cadastro de novos usuários).
   USUARIOS-23 (ADIC_1): Módulos e níveis › Módulos adicionais (Secretaria, Tesouraria, Profissional de saúde): o que cada um libera NESTA igreja,
     função por função (v39_addon_functions_get/set; só o master altera, com motivo). Na tela antiga (Níveis e perfis) esses 3 ficam só para
     leitura, com o atalho para a tela nova (o banco recusa mudar por lá: ADDON_MOVED).
   USUARIOS-22 (ACESSO_MOD_2): Cultos e eventos, Pessoas, Agenda pastoral e Treinamentos prontos em Módulos e níveis: liga/desliga por nível e as
     funções de cada módulo por nível (v39_level_functions_get/set); Usuários e Configurações aparecem travados (só o Pastor). A Secretaria
     aparece só para leitura (módulo adicional; muda na ADIC_1). Na ficha, Agenda pastoral passa a ter a parte 'pastoral'.
   USUARIOS-21 (MIN_PERM_1): Ministérios e Kids prontos: em Módulos e níveis, as funções Voluntário × Líder de cada um (v39_min_role_defaults_get/set);
     na ficha, as exceções da pessoa em cada equipe (Padrão / Liberado / Bloqueado, só naquele ministério; v39_min_member_access_get/set).
   USUARIOS-20: janelas de acesso com o conteúdo dois níveis abaixo da folha: o pop-up (app_v39_popups.js) reconhece a folha inteira como caixa; o X fica no topo e a aba Níveis volta a receber o clique (antes o cartão GC aberto, mais alto que a folha, virava a "caixa").
   USUARIOS-19: cartão GC da ficha com ✓ quando o master liberou "Ver o GC" num GC; aba Níveis protegida (mostra o erro e recarrega).
   USUARIOS-18 (ACESSO-TELA-1): ficha do usuário por módulo (nível, vínculo e adicionais); tocando no módulo aparecem as funções (GC por função e por GC; demais pelas partes do módulo); dar ou tirar módulo adicional; partes sem módulo novo em "Outros".
   USUARIOS-17 (ACESSO-TELA-1): tela "Módulos e níveis" (Configuração › Perfis e acessos): aba Módulos (quem tem + funções do GC) e aba Níveis (módulos ligados por nível).
   USUARIOS-16: nomes e explicação curta de todos os módulos na ficha; no "No GC", quem está no nível Voluntário aparece como "não pode" até liberar "Ver o GC".
   USUARIOS-15 (ACESSO_MOD_1): no bloco "No GC" da ficha, o master libera "Ver o GC" para quem está no nível Voluntário (o GC não vem do nível).
   USUARIOS-14 (GC-ACESSOS-2 / GC_PERM_1C): acessos do GC só nas telas de Configurações (sem janelas próprias):
     - Perfis › Líder de GC e Perfis › Discípulo: bloco "No GC da pessoa" (padrão do módulo GC para a liderança e para o
       participante; só o master altera, com motivo). RPCs v39_gc_role_defaults_get/set.
     - Usuários › ficha: bloco "No GC" (por GC em que a pessoa participa: Padrão do GC / Liberado / Bloqueado, só naquele GC).
       RPCs v39_gc_member_access_get/set. A janela "Acessos dos participantes" do GC e o cartão "Padrão do módulo GC" saíram.
   USUARIOS-13 (GC-PERM-1B): textos do "Acesso pelo vínculo" do Discípulo, do Voluntário e da área de GC seguem o GC_PERM_1 (padrão do módulo GC, Acessos dos participantes, perfil base Voluntário).
   USUARIOS-10: tela Perfis mostra "Acesso pelo vínculo" (o que nível e perfil liberam por liderar GC, setor ou equipe; só informação).
   USUARIOS-9 (PERFIS_2): nível + perfis com ministério. Tudo detectado pelo banco; sem o PERFIS_2, as telas ficam como no USUARIOS-8.
     - Ficha do usuário: "Nível" (Voluntário, Discípulo, Líder, Supervisor, Pastor) no lugar de "Jornada"; bloco "Perfis" com os perfis
       somados ("Músico · Kids"), somar com ministério quando o perfil pede (v39_user_profile_set) e tirar com motivo (encerra, não apaga).
     - Perfis: grupos Níveis / Perfis (escopo: igreja toda, por ministério, igreja ou ministério, pelo GC) e, se houver, as visões antigas.
       "+ Novo perfil" (v39_profile_custom_save) no lugar de "+ Nova visão"; perfil criado pela igreja renomeia, troca o escopo e inativa.
     - Liberação: nível pedido + perfis pedidos no cadastro (v39_access_request_profiles), cada um pode ser desmarcado; aprova por
       v39_access_approve_v2 (nível + perfis; perfil com ministério coloca a pessoa na equipe).
   USUARIOS-8 (29/11): perfil e acesso num lugar só, em Configurações: cartão "Perfis e acessos" (master) com
     Cadastros aguardando liberação · Usuários · Perfis e funções · Cadastro de novos usuários (CAD_IGREJA_1, antes em
     Configurações da igreja). O cartão "Perfis por ministério e função" de Configurações da igreja saiu de lá (mesma tela, agora aqui).
   USUARIOS-7 (JORNADA_1): ficha do usuário separa a jornada (perfil principal) das funções e ministérios.
     Bloco "Funções e ministérios": somar/tirar função com motivo (v39_user_function_set), automáticas da equipe e da liderança de GC
     (v39_user_functions). Sem o JORNADA_1 no banco, o bloco não aparece e a ficha fica como antes.
   USUARIOS-6 (PERFIS_1): visões por ministério e por função.
     - Perfis: lista vem de v39_profiles_admin (perfis do sistema + visões de ministério/função da igreja); sem a RPC, a lista antiga.
       Botão "+ Nova visão de ministério ou função" (v39_profile_ministry_save). Em cada perfil: bloco "No cadastro" (aparece, nome,
       explicação, ordem e se pede GC: v39_profile_signup_set); visão de equipe também renomeia e inativa/reativa (v39_profile_set_active).
     - A visão vale para quem está na equipe do ministério (ou tem a função na equipe): não há atribuição manual.
     - Liberação: mostra "Serve em: ..." quando a pessoa informou no cadastro; marcado, aprova por v39_access_approve
       (coloca na equipe e na função). Desmarcado ou sem informação: approve_access_request, como antes.
     - Usuário: módulos liberados pela equipe aparecem como "com acesso · pela equipe"; lista das visões que a pessoa tem pela equipe.
   USUARIOS-5: ao liberar quem NÃO participa de GC pelo cargo (Profissional de saúde, Voluntário do Instituto, Voluntário Lar de Vida, Secretaria, Tesouraria), a tela
     já vem com "Sem GC" e o GC fica bloqueado, com aviso. Antes o GC escolhido no cadastro vinha selecionado e a pessoa entrava num GC sem querer (caso do "Teste Médico").
     Se a função mudar na tela de liberação, o GC acompanha: trocou para Líder/Discípulo, o GC pedido no cadastro volta.
   USUARIOS-1 (base)
   Carregar DEPOIS do app.js (e do app_v39_cadastro_acesso.js).
   1) Master/pastor (quem tem a permissão de aprovar no banco) vê os cadastros aguardando
      liberação nas abas Avisos e Pessoas, com aviso no topo e contador.
   2) Aprovar (com CPF, perfil e GC), pedir correção ou recusar, usando as funções oficiais:
      list_access_requests, approve_access_request, request_access_correction, reject_access_request.
   3) Novo usuário que tenta entrar antes da liberação recebe a mensagem
      "cadastro aguardando aprovação" (ou "confirme seu e-mail", quando for o caso).
   Não altera o app.js. */
(function () {
  'use strict';
  // USUARIOS-43 (PERFIS_SEG_1): nível Pastor e os acessos sensíveis só o Master dá ou tira; a tela não oferece o que o banco recusa.
  var SENSIVEIS = ['treasury', 'health_professional', 'secretary', 'atend_manager'];
  function soMaster(code) { return !ehMaster() && SENSIVEIS.indexOf(code) >= 0; }
  var VERSAO = 'USUARIOS-51';   // USUARIOS-51 (AJUSTES-IGREJA-1: aba Funções mostra o que a igreja ajustou). Antes: USUARIOS-50 (PERFIS-SEMEF-1: marca "ainda sem efeito" na tela de Perfis). Antes: USUARIOS-49 (FUNC-AVISO-1: aviso de padrão na aba Funções). Antes: USUARIOS-48 (CAT-FUNC-1: aba Funções lê o cadastro do banco; acesso financeiro do Pastor na ficha). Antes:   // USUARIOS-47 (FUNCOES-ABA-1: regras novas na aba Funções). Antes: USUARIOS-46 (SENHA-BANCO-1: desbloquear conta). Antes: USUARIOS-44 (MODULOS-CLARO-1): aba Funções e textos claros. Antes: USUARIOS-43 (PERFIS_SEG_1). Antes: USUARIOS-42 (CONTA-EXCLUIR-1): Meus dados ganha Excluir minha conta e, para Master/Pastor, Assinatura do 2Gather. Antes: USUARIOS-41 (LOGIN-GOOGLE-3): Próximos passos conforme o cadastro (Google ou senha) e aviso de cadastro aguardando na tela de login. Antes: USUARIOS-40 · SENHA-TEMP-1: ficha do usuário com Enviar senha temporária (e-mail e WhatsApp). Antes: USUARIOS-39 · USUARIOS-39 (ATEND_PERM_2): Módulos e níveis trava os níveis do Atendimento e aponta para os adicionais. Antes: USUARIOS-38 (ATEND_PERM_1): cartão Atendimento da ficha mostra o adicional Atendente/Gestor. Antes: USUARIOS-37 · CONF-EMAIL-1 (master confirma na mão o e-mail do cadastro aguardando, com motivo; CONF_EMAIL_1). Antes: USUARIOS-36 · CAD-LIDER-1. Antes: USUARIOS-35 · LOG-1C (pergunta a permissão antes de listar os pedidos). Antes: USUARIOS-34 · CONFIG-3 (cartão Perfis e acessos e botão Meus dados desenhados pelo app.js junto com a tela; a tela não pisca mais). Antes: USUARIOS-33 · PROMPT-1 (motivos pela janela própria gPedirTexto). Antes: USUARIOS-32 · USU_GESTAO_1. Antes: USUARIOS-31 (CAD-COMPLETAR-1). Antes: USUARIOS-30 (MURAL-TODOS-1). Antes: USUARIOS-29 (ACESSOS-CONTRASTE-1)
  var ABAS_AVISO = ['avisos', 'alertas', 'mural', 'pessoas', 'membros', 'usuarios', 'equipe', 'inicio', 'painel'];
  var pendentes = [], nomes = {}, perfis = [], podeAprovar = null, carregando = false, ultimaCarga = 0;
  var perfisPedidos = {}, temP2 = false;
  var emailOk = null;
  var minPedidos = {};   // CAD-MIN-1: {pedido: [{ministerioId, nome, lider, perfis:[{code,name,ministerioId}]}]}   // EMAIL-1: {pedido: e-mail confirmado?} (null = banco sem EMAIL_CADASTRO_1)   // USUARIOS-9: perfis pedidos no cadastro (PERFIS_2)
  var ESCOPO_TXT = { church: 'igreja toda', ministry: 'por ministério', both: 'igreja ou ministério', gc: 'pelo GC que lidera ou supervisiona' };
  function semFuncao(e) { return /PGRST202|find the function|does not exist|Could not find/i.test(String(e && (e.message || e.details || e.code))); }

  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || null; }
  function cfg() { var g = G(); return (g && g.cfg()) || {}; }
  function igrejaId() { var c = cfg(); return c.usuario && c.usuario.igrejaId; }
  function logado() { var c = cfg(); return c.token === 'supabase-v39' && !!igrejaId(); }
  function soDig(s) { return String(s || '').replace(/\D/g, ''); }
  function dataBr(s) { if (!s) return ''; var d = new Date(s); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR') + ' ' + d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }); }
  function toast(msg, ms, erro) { var gm = window.__gc; if (gm && gm.gMsg) return gm.gMsg(msg, erro);   // MSG-TELAS-1
    var t = $('toast'); if (!t) { alert(msg); return; } t.textContent = msg; t.style.display = 'block'; clearTimeout(toast._t); toast._t = setTimeout(function () { t.style.display = 'none'; }, ms || 4000); }

  function cpfValido(c) {
    c = soDig(c); if (c.length !== 11 || /^(\d)\1+$/.test(c)) return false;
    for (var t = 9; t < 11; t++) { var s = 0; for (var i = 0; i < t; i++) s += +c[i] * (t + 1 - i); if (((s * 10) % 11) % 10 !== +c[t]) return false; }
    return true;
  }

  var MSG = {
    ACCESS_ACCOUNT_CPF_REQUIRED: 'Informe um CPF válido para liberar o acesso.',
    PERSON_CPF_MISMATCH: 'Esta pessoa já tem outro CPF cadastrado. Confira o número.',
    ACCESS_REQUEST_NOT_PENDING: 'Este pedido já foi decidido por outra pessoa. A lista foi atualizada.',
    EMAIL_NOT_CONFIRMED: 'A pessoa ainda não confirmou o e-mail do cadastro. Peça para ela abrir o e-mail que o 2Gather enviou e tocar no link; depois libere.',
    ACCESS_REQUEST_INCOMPLETE: 'Este pedido está incompleto (sem usuário de acesso). Peça para a pessoa se cadastrar de novo.',
    PROFILE_NOT_AVAILABLE: 'O perfil escolhido não está disponível.',
    PROFILE_LOCKED: 'O perfil Master não pode ser alterado.',
    PERSON_INVALID_FIELD: 'Algum campo está com valor inválido. Confira a data de nascimento e o CEP.',
    PERSON_CONFIRMATION_REQUIRED: 'Não foi possível confirmar a pessoa deste pedido.',
    PERSON_NOT_IN_CHURCH: 'A pessoa não está vinculada a esta igreja.',
    GC_SCOPE_INVALID: 'O GC escolhido não pertence a esta igreja.',
    REASON_REQUIRED: 'Informe o motivo.',
    PERMISSION_DENIED: 'Você não tem permissão para liberar acessos.',
    'Somente Master': 'Esta alteração é restrita ao perfil Master.',
    SELF_CHANGE_DENIED: 'Não é possível alterar o seu próprio acesso.',
    USER_NOT_IN_CHURCH: 'Este usuário não tem acesso a esta igreja.',
    OVERRIDE_INVALID: 'O banco recusou esta alteração de módulo. Avise o administrador do sistema.',
    PROFILE_PERMISSION_NOT_ALLOWED: 'Permissões de administração (usuários, segurança, senhas e auditoria) não podem ir para uma visão de ministério ou função.',
    SIGNUP_DEFAULT_REQUIRED: 'Discípulo é a opção padrão e fica sempre no cadastro.',
    MIN_INACTIVE: 'O ministério não está ativo. Ative o ministério ou desmarque "colocar na equipe".',
    MIN_CLOSED: 'Este ministério está encerrado.',
    MIN_FUNCTION_INVALID: 'A função escolhida está inativa ou não é deste ministério.',
    MINISTRY_NOT_FOUND: 'Ministério não encontrado nesta igreja.',
    NAME_TOO_LONG: 'O nome pode ter até 80 caracteres.',
    TEXT_TOO_LONG: 'A explicação pode ter até 200 caracteres.',
    'Somente Master altera': 'Somente um Master altera o acesso de outro Master.',
    MINISTRY_REQUIRED: 'Escolha o ministério deste perfil.',
    MINISTRY_NOT_ALLOWED: 'Este perfil vale para a igreja toda: não escolha ministério.',
    FUNCTION_UNCHANGED: 'Nada mudou: a pessoa já tem (ou já não tem) este perfil.',
    FUNCTION_NOT_AVAILABLE: 'Este perfil não está disponível. O nível se troca no campo "Nível".',
    SELF_ACTION_FORBIDDEN: 'Não é possível alterar os seus próprios perfis.',
    MASTER_ONLY: 'Somente o Master altera os perfis de Master ou Pastor.',
    SENSITIVE_MASTER_ONLY: 'Somente o Master dá ou tira Tesouraria, Secretaria, Profissional de saúde e Gestor do Atendimento.',
    PROFILE_CHANGE_RESTRICTED: 'Somente o Master dá o nível Pastor ou altera um Pastor.',
    PROFILE_NAME_REQUIRED: 'Informe o nome do perfil.',
    PROFILE_CONFLICT: 'Já existe um perfil com este nome.',
    USER_ACCESS_NOT_FOUND: 'Este usuário não tem acesso a esta igreja.',
    PERMISSION_NOT_DELEGABLE: 'Esta função do GC não pode ser liberada por pessoa.',   // USUARIOS-14 (GC_PERM_1C)
    PERSON_NOT_IN_GC: 'Esta pessoa não participa deste GC.',
    PERSON_IS_LEADER: 'A liderança do GC segue o padrão da liderança (Perfis › Líder de GC).',
    GC_LEADER_LEVEL: 'Para ser líder do GC, o nível precisa ser Líder, Supervisor ou Pastor. Troque o nível ou desmarque "Líder deste GC".',   // USUARIOS-36
    CRITICAL_PERMISSION: 'Criar, encerrar e excluir GC não se liberam por aqui.',
    ADDON_MOVED: 'Secretaria, Tesouraria e Profissional de saúde agora se ajustam em Módulos e níveis › Módulos adicionais.',   // USUARIOS-23 (ADIC_1)
    ADDON_INVALID: 'Módulo adicional inválido.',
    FUNCTION_LOCKED: 'Função crítica: só o Pastor.',
    ACCOUNT_NOT_SUSPENDED: 'A conta não está suspensa. Atualize a lista.',   // USUARIOS-32
    ACCESS_NOT_SUSPENDED: 'O acesso desta igreja não está suspenso. Atualize a lista.',
    ACCESS_NOT_REACTIVABLE: 'Este acesso não pode ser reativado (nunca foi liberado). Peça um novo cadastro.'
  };
  function traduz(e) {
    var t = String((e && (e.details || e.message || e.code)) || e || '');
    for (var k in MSG) if (t.indexOf(k) >= 0) return MSG[k];
    if (/autoriza|permiss/i.test(t)) return MSG.PERMISSION_DENIED;
    if (/duplicate|unique/i.test(t)) return 'Este usuário ou CPF já está em uso por outra conta.';
    return 'Não foi possível concluir. Tente novamente.';
  }

  function app() {
    var V = window.G2_V39 || {};
    var pronto = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pronto.then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client.schema('app'); });
  }
  function rpc(nome, args) {
    return app().then(function (b) { return (b.__rpcOriginal || b.rpc).call(b, nome, args || {}); })
      .then(function (r) { if (r.error) throw r.error; return r.data; });
  }
  function lista(x) { return Array.isArray(x) ? x : (x && Array.isArray(x.items) ? x.items : []); }
  /* USUARIOS-32 (USU_GESTAO_1): ação protegida da Edge "auth" com a sessão de quem está logado; a Edge e o banco conferem a permissão. */
  function edgeAuth(acao, dados) {
    var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), key = C.supabaseAnonKey || '';
    var V = window.G2_V39 || {};
    if (!base || !key) return Promise.reject(new Error('Configuração do servidor indisponível. Atualize a página.'));
    return app().then(function () { return V.client.auth.getSession(); }).then(function (r) {
      var tk = r && r.data && r.data.session && r.data.session.access_token; if (!tk) throw new Error('Sessão expirada. Entre novamente.');
      var corpo = {}; for (var k in (dados || {})) corpo[k] = dados[k]; corpo.acao = acao;
      return fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
        headers: { 'Content-Type': 'application/json', apikey: key, Authorization: 'Bearer ' + tk }, body: JSON.stringify(corpo) });
    }).then(function (res) {
      return res.text().then(function (t) {
        var j = {}; try { j = t ? JSON.parse(t) : {}; } catch (_) {}
        if (!res.ok && res.status !== 207 || j.ok === false) throw new Error(j.erro || 'Não foi possível concluir agora. Tente novamente.');
        return j;
      });
    });
  }
  function validaEmail(e) { return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(e || '').trim()); }

  function nomePerfil(p) {
    var m = { master: 'Master', pastor: 'Pastor', supervisor: 'Supervisor', leader: 'Líder', disciple: 'Discípulo', secretary: 'Secretaria',
              treasury: 'Tesouraria', volunteer: 'Voluntário', life_home_volunteer: 'Voluntário Lar de Vida',
              institute_volunteer: 'Voluntário Instituto', institute_teacher: 'Professor do Instituto', health_professional: 'Profissional de saúde', volunteer_level: 'Voluntário' };
    return p ? (p.name || m[p.code] || p.code) : '';
  }
  /* cargos que não são de GC: a aprovação não atribui GC (a pessoa pode ser colocada num GC depois, à mão, se for membro). */
  var SEM_GC = ['health_professional', 'institute_volunteer', 'institute_teacher', 'life_home_volunteer', 'secretary', 'treasury'];
  function semGcPorCargo(codigo) { return SEM_GC.indexOf(String(codigo || '')) >= 0; }
  /* USUARIOS-9: com o PERFIS_2 a lista vem na ordem dos níveis (ordem); sem ela, por nome, como antes */
  function ordemPerfil(a, b) { var x = +(a.ordem || 99), y = +(b.ordem || 99); return x - y || nomePerfil(a).localeCompare(nomePerfil(b), 'pt-BR'); }
  function perfilPorId(id) { for (var i = 0; i < perfis.length; i++) if (perfis[i].id === id) return perfis[i]; return null; }
  function gcNome(id) { var g = G(), d = g && g.db(); var l = (d && d.gcs) || []; for (var i = 0; i < l.length; i++) if (l[i].id === id) return l[i].nome; return ''; }

  /* ── carga dos pedidos ── */
  function carregar(forcar) {
    if (!logado() || carregando) return Promise.resolve();
    if (!forcar && Date.now() - ultimaCarga < 60000) return Promise.resolve();
    carregando = true;
    /* LOG-1C: antes de pedir a lista, pergunta ao banco se a pessoa pode ver os pedidos (mesma regra da list_access_requests).
       Sem a permissão não chama a lista, que só voltava "permissão negada" e sujava o registro de erros. Se a pergunta falhar,
       segue como antes (tenta a lista). */
    var ig = igrejaId();
    var pre = podeAprovar === null
      ? rpc('has_permission', { p_permission_code: 'access.request.view', p_church_id: ig, p_scope_type: 'church', p_scope_id: ig })
          .then(function (r) { return r !== false; }, function () { return true; })
      : Promise.resolve(true);
    return pre.then(function (pode) {
        if (!pode) { podeAprovar = false; pendentes = []; return null; }
        return rpc('list_access_requests', { p_church_id: ig, p_status: null, p_limit: 100, p_offset: 0 }).then(trataLista);
      })
      .catch(function (e) { if (/autoriza|permiss|PERMISSION/i.test(String(e && (e.message || e.details)))) podeAprovar = false; else console.warn('[2Gather][acessos]', e); })
      .then(function () { carregando = false; ultimaCarga = Date.now(); pintar(); });
  }
  function trataLista(l) {
    podeAprovar = true;
    pendentes = lista(l).filter(function (r) { return ['pending', 'under_review', 'correction_requested'].indexOf(r.status) >= 0; });
    var ids = pendentes.map(function (r) { return r.person_id; }).filter(Boolean);
    var p1 = ids.length ? rpc('v39_access_request_names', { p_church_id: igrejaId() })
      .then(function (m) { for (var k in (m || {})) if (m[k]) nomes[k] = m[k]; })
      .catch(function () { return app().then(function (b) { return b.from('people').select('id,full_name,preferred_name').in('id', ids); })
        .then(function (r) { (r.data || []).forEach(function (p) { nomes[p.id] = p.full_name || p.preferred_name; }); }).catch(function () {}); }) : Promise.resolve();
    var p2 = perfis.length ? Promise.resolve() : rpc('v39_list_access_profiles', {})
      .then(function (l) { perfis = lista(l).filter(function (p) { return p.code !== 'master'; }); })
      .catch(function (e) { console.warn('[2Gather][acessos] perfis: rode v39_acesso_apoio.sql', e); });
    var p3 = rpc('v39_access_request_profiles', { p_church_id: igrejaId() })   // USUARIOS-9 (PERFIS_2)
      .then(function (m) { perfisPedidos = m || {}; temP2 = true; })
      .catch(function (e) { perfisPedidos = {}; temP2 = !semFuncao(e); });
    var p4 = rpc('v39_access_requests_email_status', { p_church_id: igrejaId() })   // EMAIL-1
      .then(function (m) { emailOk = m || {}; }).catch(function () { emailOk = null; });
    var p5 = rpc('v39_access_request_ministries', { p_church_id: igrejaId() })   // CAD-MIN-1
      .then(function (m) { minPedidos = m || {}; }).catch(function () { minPedidos = {}; });
    return Promise.all([p1, p2, p3, p4, p5]);
  }

  /* ── aviso nas abas Avisos e Pessoas ── */
  function pintar() {
    var main = $('main'), velho = $('g2-acessos');
    if (velho) velho.remove();
    if (!main || !podeAprovar || !pendentes.length) return;
    var aba = String(cfg().aba || '').toLowerCase();
    if (ABAS_AVISO.indexOf(aba) < 0) return;
    var n = pendentes.length;
    var card = document.createElement('div');
    card.id = 'g2-acessos'; card.className = 'g-alert g-alert--warning g-alert--action';   // DS-1: alerta do kit
    card.setAttribute('role', 'button'); card.tabIndex = 0;
    card.innerHTML = '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>' +
      '<div class="g-alert__body"><div class="g-alert__title">' + n + (n === 1 ? ' cadastro aguardando liberação' : ' cadastros aguardando liberação') + '</div>' +
      '<div class="g-sm">Toque para ver e liberar o acesso.</div></div><span class="g-count g-count--warning">' + n + '</span>';
    card.addEventListener('click', abrirLista);
    main.insertBefore(card, main.firstChild);
  }

  /* ── janelas próprias (não interferem no modal do app) ── */
  var CHEV = '<span class="g-list__chev" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="m9 6 6 6-6 6"/></svg></span>';   // DS-1: seta das listas
  function ico(d) { return '<span class="g-list__icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' + d + '</svg></span>'; }
  function janela(html) {   // DS-1: modal do Design Kit (.g-overlay/.g-modal); folha de baixo no celular
    fecharJanela();
    var o = document.createElement('div'); o.id = 'g2-acessos-modal'; o.className = 'g-overlay g-overlay--sheet';
    o.setAttribute('role', 'dialog'); o.setAttribute('aria-modal', 'true'); o.style.zIndex = '10000';
    o.innerHTML = '<div class="g-modal"><div class="g-modal__body"><div>' + html + '</div></div></div>';   // USUARIOS-20: conteúdo 2 níveis abaixo; o app_v39_popups.js reconhece a janela inteira como caixa (X no topo, cliques liberados)
    o.addEventListener('click', function (ev) { if (ev.target === o) fecharJanela(); });
    document.body.appendChild(o);
    return o;
  }
  function fecharJanela() { var o = $('g2-acessos-modal'); if (o) o.remove(); }

  /* EMAIL-1: pede à Edge para enviar a fila de e-mails (ex.: acesso liberado). Não bloqueia nada; falha só vai ao console. */
  function despacharEmails() {
    var C = window.V39_CONFIG || window.APP_CONFIG || {}, base = String(C.supabaseUrl || '').replace(/\/$/, ''), key = C.supabaseAnonKey || '';
    if (!base || !key) return;
    fetch(base + '/functions/v1/auth', { method: 'POST', mode: 'cors', cache: 'no-store', credentials: 'omit',
      headers: { 'Content-Type': 'application/json', apikey: key, Authorization: 'Bearer ' + key }, body: JSON.stringify({ acao: 'despacharEmails' }) })
      .then(function (r) { return r.json(); }).then(function (j) { if (j && j.configurado === false) console.info('[2Gather][e-mail] envio de e-mails não configurado na Edge (RESEND_API_KEY/MAIL_FROM)'); })
      .catch(function (e) { console.warn('[2Gather][e-mail]', e); });
  }
  function abrirLista() {
    var h = '<h2 class="g-h2" style="margin:0 0 4px">Cadastros aguardando liberação</h2>' +
      '<div class="g-sm g-muted" style="margin-bottom:16px">Confira os dados antes de liberar. Para liberar é preciso informar o CPF da pessoa.</div>';
    if (!pendentes.length) h += '<div class="g-card"><div class="g-empty">Nenhum cadastro aguardando.</div></div>';
    pendentes.forEach(function (r, i) {
      var p = perfilPorId(r.requested_profile_id);
      h += '<div class="g-card" style="margin-bottom:12px"><h3 class="g-h3" style="margin:0">' + esc(nomes[r.person_id] || r.requested_username || 'Sem nome') + '</h3>' +
        '<div class="g-card__body">Usuário: <b>' + esc(r.requested_username || '—') + '</b><br>' +
        'E-mail: ' + esc(r.email || '—') + '<br>' + (temP2 ? 'Nível pedido: ' + esc(nomePerfil(p) || (r.requested_profile_id ? 'não informado (cadastro antigo)' : 'não informado')) +
          ((perfisPedidos[r.id] || []).length ? '<br>Perfis pedidos: <b>' + (perfisPedidos[r.id] || []).map(function (x) { return esc(nomeItem(x)); }).join(', ') + '</b>' : '')
          : 'Função pedida: ' + esc(nomePerfil(p) || '—')) +
        (r.requested_extra_profile_name ? '<br>Serve em: <b>' + esc(r.requested_extra_profile_name) + '</b>' : '') +
        ((minPedidos[r.id] || []).length ? '<br>Ministérios: <b>' + (minPedidos[r.id] || []).map(function (m) { return esc(m.nome) + (m.lider ? ' (líder)' : ''); }).join(', ') + '</b>' : '') +
        (r.requested_gc_id ? '<br>GC: ' + esc(gcNome(r.requested_gc_id) || '—') + (r.requested_gc_as_leader === true ? ' <b>(líder)</b>' : '') : '') +   // USUARIOS-36
        (r.request_notes ? '<br>Observação: ' + esc(r.request_notes) : '') +
        '<br>Enviado em ' + esc(dataBr(r.requested_at || r.created_at)) +
        (emailOk && emailOk[r.id] === false ? '<br><b style="color:var(--g-warning-ink)">Aguardando a pessoa confirmar o e-mail.</b> Só dá para liberar depois disso.' :
          (emailOk && emailOk[r.id] === true ? '<br><span style="color:var(--g-success-ink)">E-mail confirmado ✓</span>' : '')) +
        (r.status === 'correction_requested' ? '<br><b style="color:var(--g-warning-ink)">Correção pedida:</b> ' + esc(r.decision_reason || '') : '') + '</div>' +
        '<div class="g-actions">' +
        '<button type="button" class="g-btn g-btn--primary g-btn--sm" data-g2acao="liberar" data-i="' + i + '"' + (emailOk && emailOk[r.id] === false ? ' disabled title="Aguardando a confirmação do e-mail"' : '') + '>Liberar acesso</button>' +
        (r.status !== 'correction_requested' ? '<button class="g-btn g-btn--outline g-btn--sm" data-g2acao="corrigir" data-i="' + i + '">Pedir correção</button>' : '') +
        '<button class="g-btn g-btn--danger g-btn--sm" data-g2acao="recusar" data-i="' + i + '">Recusar</button></div>' +
        // USUARIOS-32: e-mail digitado errado ou confirmação que não chegou
        '<div class="g-actions" style="margin-top:6px"><button class="g-btn g-btn--outline g-btn--sm" data-g2acao="email" data-i="' + i + '">Trocar e-mail</button>' +
        (emailOk && emailOk[r.id] === false ? '<button class="g-btn g-btn--outline g-btn--sm" data-g2acao="reenviar" data-i="' + i + '">Reenviar confirmação</button>' : '') +
        // CONF-EMAIL-1: só o master; o banco e a Edge conferem de novo
        (emailOk && emailOk[r.id] === false && ehMaster() ? '<button class="g-btn g-btn--outline g-btn--sm" data-g2acao="confirmarEmail" data-i="' + i + '">Confirmar e-mail na mão</button>' : '') + '</div></div>';
    });
    h += '<button class="g-btn g-btn--outline" data-g2acao="fechar" style="width:100%;margin-top:6px">Fechar</button>';
    var o = janela(h);
    o.addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-g2acao]'); if (!b) return;
      var a = b.getAttribute('data-g2acao'), r = pendentes[+b.getAttribute('data-i')];
      if (a === 'fechar') return ehMaster() ? abrirHub() : fecharJanela();
      if (a === 'liberar') return abrirLiberar(r);
      if (a === 'corrigir' || a === 'recusar') return decidir(r, a);
      if (a === 'email') return trocarEmailPedido(r);
      if (a === 'reenviar') return reenviarPedido(r, b);
      if (a === 'confirmarEmail') return confirmarEmailPedido(r);
    });
  }
  /* CONF-EMAIL-1 (CONF_EMAIL_1): o master confirma na mão o e-mail de quem não recebe ou não abre a confirmação.
     Pede o motivo (mínimo 10 caracteres); o e-mail mostrado vai junto e o banco recusa se o pedido tiver outro.
     Fica no histórico do pedido e na auditoria. O acesso continua sendo liberado pelo botão Liberar acesso. */
  function confirmarEmailPedido(r) {
    var quem = nomes[r.person_id] || r.requested_username || 'a pessoa';
    gPedirTexto({ texto: 'Confirmar na mão o e-mail de ' + quem + ':\n' + (r.email || '—') + '\n\nUse só depois de conferir com a pessoa que este e-mail é dela e está escrito certo ' +
        '(o "Esqueci a senha" e os avisos vão para ele). Se estiver errado, use "Trocar e-mail".\n\nMotivo (ex.: conferido pessoalmente no culto):', valor: '',
      erro: function (v) { return String(v || '').trim().length < 10 ? 'Informe o motivo (mínimo de 10 caracteres).' : ''; } }).then(function (motivo) {
      if (motivo === null) return; motivo = String(motivo).trim();
      toast('Confirmando o e-mail...', 8000);
      edgeAuth('pedidoConfirmarEmail', { pedidoId: r.id, email: r.email || '', motivo: motivo }).then(function (j) {
        toast(j.jaConfirmado ? 'Este e-mail já estava confirmado. Pode liberar.' :
          (j.registrado === false ? 'E-mail confirmado ✓ (o registro no histórico falhou; avise o suporte). Agora é só liberar o acesso.' : 'E-mail confirmado ✓ Agora é só liberar o acesso.'), 6000);
        return carregar(true);
      }).then(function () { if ($('g2-acessos-modal')) abrirLista(); })
        .catch(function (e) { toast((e && e.message) || 'Não foi possível confirmar o e-mail agora.', 6000, true); });
    });
  }
  /* USUARIOS-32 (USU_GESTAO_1): troca o e-mail do cadastro aguardando (o novo volta a "não confirmado" e recebe a confirmação) */
  function trocarEmailPedido(r) {
    gPedirTexto({ texto: 'E-mail correto de ' + (nomes[r.person_id] || r.requested_username || 'a pessoa') + ':\n(atual: ' + (r.email || '—') + ')\n\nA confirmação será enviada para o novo e-mail.', valor: r.email || '',   // PROMPT-1
      erro: function (v) { v = String(v).trim().toLowerCase(); return !validaEmail(v) ? 'Informe um e-mail válido.' : (v === String(r.email || '').toLowerCase() ? 'O e-mail é o mesmo.' : ''); } }).then(function (novo) {
      if (novo === null) return; novo = String(novo).trim().toLowerCase();
      toast('Trocando o e-mail...', 8000);
      edgeAuth('pedidoEmail', { pedidoId: r.id, email: novo }).then(function (j) {
        toast(j.emailEnviado === false ? 'E-mail trocado ✓ A confirmação não saiu agora: use "Reenviar confirmação" em 1 minuto.' : 'E-mail trocado ✓ Confirmação enviada para ' + novo + '.', 6000);
        return carregar(true);
      }).then(function () { if ($('g2-acessos-modal')) abrirLista(); })
        .catch(function (e) { toast((e && e.message) || 'Não foi possível trocar o e-mail.', 6000, true); });
    });
  }
  function reenviarPedido(r, btn) {
    if (btn) { btn.disabled = true; btn.textContent = 'Enviando...'; }
    edgeAuth('pedidoReenviar', { pedidoId: r.id }).then(function (j) {
      if (j.jaConfirmado) { toast('Este e-mail já foi confirmado. Pode liberar.', 5000); return carregar(true).then(function () { if ($('g2-acessos-modal')) abrirLista(); }); }
      toast('Confirmação reenviada para ' + (r.email || 'o e-mail do cadastro') + ' ✓ Peça para a pessoa olhar também o spam.', 6000);
    }).catch(function (e) { toast((e && e.message) || 'Não foi possível reenviar agora.', 6000, true); })
      .then(function () { if (btn) { btn.disabled = false; btn.textContent = 'Reenviar confirmação'; } });
  }

  function nomeItem(x) { return (x.name || x.code) + (x.ministerioNome ? ' · ' + x.ministerioNome : ''); }
  /* USUARIOS-9 (PERFIS_2): liberação com nível + perfis pedidos no cadastro */
  function abrirLiberarP2(r) {
    var gcs = ((G() && G().db().gcs) || []).filter(function (g) { return !g.deleted && g.status !== 'Inativo'; });
    var itens = (perfisPedidos[r.id] || []).slice();
    var mins = (minPedidos[r.id] || []).slice();   // CAD-MIN-1: perfis padrão dos ministérios pedidos, já marcados
    if (mins.length) {
      var vistos = {}; itens.forEach(function (x) { vistos[x.code + '|' + (x.ministerioId || '')] = 1; });
      var nomeMin = {}; mins.forEach(function (m) { nomeMin[m.ministerioId] = m.nome; });
      mins.forEach(function (m) { (m.perfis || []).forEach(function (p) {
        var k = p.code + '|' + (p.ministerioId || ''); if (vistos[k]) return; vistos[k] = 1;
        itens.push({ code: p.code, name: p.name, ministerioId: p.ministerioId || null, ministerioNome: p.ministerioId ? nomeMin[p.ministerioId] : '' });
      }); });
    }
    var pedido = perfilPorId(r.requested_profile_id);   // nível pedido (pedido antigo com perfil no lugar do nível: vem em itens, comoPrincipal)
    var niveis = perfis.filter(function (p) { return ehMaster() || p.code !== 'pastor'; });   // USUARIOS-43
    var pediuPastor = !ehMaster() && !!pedido && pedido.code === 'pastor';
    var ini = pedido && !pediuPastor ? pedido.id : '';
    if (!ini) { var pv = perfis.filter(function (p) { return p.code === 'volunteer_level'; })[0] || perfis.filter(function (p) { return p.code === 'disciple'; })[0]; ini = pv ? pv.id : ''; }
    var semGcIni = itens.some(function (x) { return x.comoPrincipal && semGcPorCargo(x.code); });
    var optsNivel = niveis.map(function (p) { return '<option value="' + esc(p.id) + '"' + (p.id === ini ? ' selected' : '') + '>' + esc(nomePerfil(p)) + '</option>'; }).join('');
    var optsGc = '<option value="">Sem GC</option>' + gcs.map(function (g) { return '<option value="' + esc(g.id) + '"' + (!semGcIni && g.id === r.requested_gc_id ? ' selected' : '') + '>' + esc(g.nome) + '</option>'; }).join('');
    // USUARIOS-36 (CAD_LIDER_1): pedido novo traz true/false; pedido antigo (nulo) segue a regra de antes (nível Líder)
    var gcLiderIni = r.requested_gc_as_leader === true || (r.requested_gc_as_leader == null && !!pedido && pedido.code === 'leader');
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Liberar acesso</h2>' +
      '<div style="font-size:13px;color:var(--g-muted);margin-bottom:10px">' + esc(nomes[r.person_id] || r.requested_username) + ' · usuário <b>' + esc(r.requested_username) + '</b></div>' +
      '<label>CPF (opcional)</label><input id="g2a-cpf" inputmode="numeric" maxlength="14" placeholder="000.000.000-00" autocomplete="off">' +
      '<label>Nível na igreja *</label><select id="g2a-perfil">' + optsNivel + '</select>' +
      (pediuPastor ? '<div class="g-sm g-muted" style="margin-top:4px">Pediu o nível Pastor: só o Master libera. Escolha outro nível ou deixe para o Master.</div>' : '') +
      '<div style="font-size:11.5px;color:var(--g-muted);margin:4px 0 2px">' + (pedido ? 'Pedido no cadastro: <b>' + esc(nomePerfil(pedido)) + '</b>. Mantenha ou troque.' : 'O cadastro não trouxe um nível: confira.') + '</div>' +
      '<label>GC</label><select id="g2a-gc">' + optsGc + '</select>' +
      // USUARIOS-36 (CAD_LIDER_1): líder ou participante do GC, como a pessoa marcou no cadastro
      '<label id="g2a-gclider-box" style="display:none;gap:8px;align-items:center;margin:8px 0 0;font-weight:500;font-size:13px;cursor:pointer;color:var(--g-muted)">' +
        '<input type="checkbox" id="g2a-gclider"' + (gcLiderIni ? ' checked' : '') + ' style="width:18px;height:18px;margin:0">Líder deste GC</label>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin:4px 0 2px">' + (semGcIni ? '<b style="color:var(--g-warning-ink)">Pediu um perfil que não entra em GC:</b> o GC pedido foi deixado de fora (' + esc(gcNome(r.requested_gc_id) || 'nenhum') + ').' :
        (r.requested_gc_as_leader === true ? 'No cadastro a pessoa disse que é <b>líder deste GC</b>. ' : r.requested_gc_as_leader === false ? 'No cadastro a pessoa disse que <b>participa</b> deste GC. ' : '') +
        'Líder do GC precisa do nível Líder, Supervisor ou Pastor; se o GC já tiver líder, a pessoa entra como participante.') + '</div>' +
      (mins.length ? '<div style="font-weight:700;margin:14px 0 4px">Ministérios</div>' +
        '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Informados no cadastro. A pessoa entra na equipe de cada ministério marcado (líder entra como coordenador).</div>' +
        mins.map(function (m, i) {
          return '<div style="padding:8px 0;border-top:1px solid var(--g-line)"><label style="display:flex;gap:10px;align-items:center;font-weight:600;cursor:pointer;margin:0">' +
            '<input type="checkbox" data-min="' + i + '" checked style="width:20px;height:20px;flex:0 0 20px;margin:0"><span style="flex:1;font-size:14px">' + esc(m.nome) + '</span></label>' +
            '<label style="display:flex;gap:8px;align-items:center;margin:6px 0 0 30px;font-weight:500;font-size:13px;cursor:pointer;color:var(--g-muted)"><input type="checkbox" data-minlider="' + i + '"' + (m.lider ? ' checked' : '') + ' style="width:18px;height:18px;margin:0">Líder deste ministério</label></div>';
        }).join('') : '') +
      /* USUARIOS-28 (PERFIS_FIM_B): perfis não são mais somados na liberação; o pedido do cadastro antigo fica só como informação */
      (itens.length ? '<div style="font-weight:700;margin:14px 0 4px">Pedido no cadastro</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Só informação: o acesso vem do nível, da equipe dos ministérios e do GC.</div>' +
        itens.map(function (x) {
          return '<div style="padding:6px 0;border-top:1px solid var(--g-line);font-size:13.5px">' + esc(nomeItem(x)) +
            (x.comoPrincipal ? '<br><span style="font-size:11.5px;color:var(--g-muted)">pedido como função no cadastro antigo</span>' : '') + '</div>';
        }).join('') : '') +
      '<div style="font-size:12px;color:var(--g-muted);margin-top:12px">Módulo adicional (Secretaria, Tesouraria, Profissional de saúde, Voluntário Instituto, Professor do Instituto) o master dá na ficha do usuário depois de liberar (Configurações › Perfis e acessos › Usuários).</div>' +
      '<div id="g2a-erro" style="display:none;color:var(--g-danger);background:var(--g-cloud);border-radius:8px;padding:8px;margin-top:8px;font-size:13px"></div>' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2a-ok" style="width:100%">Liberar acesso</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2a-voltar" style="width:100%">Voltar</button>');
    var cpf = o.querySelector('#g2a-cpf');
    cpf.addEventListener('input', function () {
      var d = soDig(cpf.value).slice(0, 11);
      cpf.value = d.replace(/^(\d{3})(\d)/, '$1.$2').replace(/^(\d{3})\.(\d{3})(\d)/, '$1.$2.$3').replace(/\.(\d{3})(\d{1,2})$/, '.$1-$2');
    });
    o.querySelector('#g2a-voltar').addEventListener('click', abrirLista);
    var gcSelP2 = o.querySelector('#g2a-gc'), gcLidBox = o.querySelector('#g2a-gclider-box');   // USUARIOS-36
    function ajustarGcLiderP2() { gcLidBox.style.display = gcSelP2.value ? 'flex' : 'none'; }
    gcSelP2.addEventListener('change', ajustarGcLiderP2); ajustarGcLiderP2();
    o.querySelector('#g2a-ok').addEventListener('click', function () {
      var erro = o.querySelector('#g2a-erro');
      function falha(m) { erro.textContent = m; erro.style.display = 'block'; }
      if (soDig(cpf.value) && !cpfValido(cpf.value)) return falha('CPF inválido. Confira os números ou deixe em branco.');   // CPF-3: opcional
      var nivel = o.querySelector('#g2a-perfil').value; if (!nivel) return falha('Escolha o nível da pessoa.');
      var escolhidos = [];   // USUARIOS-28 (PERFIS_FIM_B): o banco não soma mais perfis na liberação
      var minsEsc = [];   // CAD-MIN-1
      o.querySelectorAll('input[data-min]').forEach(function (c) { if (!c.checked) return; var i = +c.getAttribute('data-min'), ld = o.querySelector('input[data-minlider="' + i + '"]');
        minsEsc.push({ ministerioId: mins[i].ministerioId, lider: !!(ld && ld.checked) }); });
      var btn = this; btn.disabled = true; btn.textContent = 'Liberando...';
      var argsV2 = { p_request_id: r.id, p_confirmed_person_id: r.person_id, p_cpf: soDig(cpf.value) || null, p_profile_id: nivel,
          p_gc_id: o.querySelector('#g2a-gc').value || null, p_church_person_status: 'member', p_reason: 'Liberado pelo app', p_perfis: escolhidos };
      var gcLid = argsV2.p_gc_id ? !!o.querySelector('#g2a-gclider').checked : null;   // USUARIOS-36 (CAD_LIDER_1)
      function antigo() {   // banco sem CAD_LIDER_1: como antes
        return mins.length ? rpc('v39_access_approve_v3', Object.assign({ p_ministerios: minsEsc }, argsV2)).catch(function (e) {
          if (semFuncao(e)) return rpc('v39_access_approve_v2', argsV2); throw e; }) : rpc('v39_access_approve_v2', argsV2);
      }
      rpc('v39_access_approve_v4', Object.assign({ p_ministerios: minsEsc, p_gc_lider: gcLid }, argsV2)).catch(function (e) { if (semFuncao(e)) return antigo(); throw e; })
        .then(function (res) {
          var vaga = !!(res && (res.leader_slot_taken === true || res.leader_slot_taken === 'true'));
          fecharJanela(); toast('Acesso liberado ✓ ' + (nomes[r.person_id] || r.requested_username) + ' já pode entrar com o usuário ' + r.requested_username + '.' +
            (escolhidos.length ? ' Perfis: ' + escolhidos.length + '.' : '') +
            (gcLid && vaga ? ' O GC já tinha líder: a pessoa entrou como participante.' : ''), 7000);
          carregar(true); var g = G(); if (g && g.sincronizar) g.sincronizar(false);
          despacharEmails();   // EMAIL-1: e-mail de acesso liberado
        })
        .catch(function (e) { console.warn('[2Gather][acessos] aprovar', e); falha(traduz(e)); if (/NOT_PENDING/.test(String(e && (e.details || e.message)))) carregar(true); })
        .then(function () { btn.disabled = false; btn.textContent = 'Liberar acesso'; });
    });
  }

  function abrirLiberar(r) {
    if (temP2) return abrirLiberarP2(r);
    var gcs =((G() && G().db().gcs) || []).filter(function (g) { return !g.deleted && g.status !== 'Inativo'; });
    var optsPerfil = perfis.filter(function (p) { return ehMaster() || p.code !== 'pastor'; }).sort(ordemPerfil)
      .map(function (p) { return '<option value="' + esc(p.id) + '"' + (p.id === r.requested_profile_id ? ' selected' : '') + '>' + esc(nomePerfil(p)) + '</option>'; }).join('');
    if (!optsPerfil && r.requested_profile_id) optsPerfil = '<option value="' + esc(r.requested_profile_id) + '">Função pedida (lista de perfis indisponível)</option>';
    var perfIni = perfilPorId(r.requested_profile_id), bloqIni = !!(perfIni && semGcPorCargo(perfIni.code));
    var optsGc = '<option value="">Sem GC</option>' + gcs.map(function (g) { return '<option value="' + esc(g.id) + '"' + (!bloqIni && g.id === r.requested_gc_id ? ' selected' : '') + '>' + esc(g.nome) + '</option>'; }).join('');
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Liberar acesso</h2>' +
      '<div style="font-size:13px;color:var(--g-muted);margin-bottom:10px">' + esc(nomes[r.person_id] || r.requested_username) + ' · usuário <b>' + esc(r.requested_username) + '</b></div>' +
      '<label>CPF (opcional)</label><input id="g2a-cpf" inputmode="numeric" maxlength="14" placeholder="000.000.000-00" autocomplete="off">' +
      '<div style="background:var(--bg);border-radius:10px;padding:9px 11px;margin:10px 0 2px;font-size:13px">Função pedida no cadastro: <b>' +
        esc(nomePerfil(perfilPorId(r.requested_profile_id)) || 'não informada') + '</b><br><span style="color:var(--g-muted);font-size:12px">Já vem selecionada abaixo. Mantenha ou escolha outro perfil.</span></div>' +
      '<label>Perfil de acesso *</label><select id="g2a-perfil">' + optsPerfil + '</select>' +
      '<label>GC</label><select id="g2a-gc"' + (bloqIni ? ' disabled' : '') + '>' + optsGc + '</select>' +
      '<div id="g2a-gcdica" style="font-size:11.5px;color:var(--g-muted);margin:6px 0 2px"></div>' +
      (r.requested_extra_profile_id ? '<label style="display:flex;gap:10px;align-items:flex-start;margin:12px 0 2px;font-weight:600;cursor:pointer">' +
        '<input type="checkbox" id="g2a-extra" checked style="width:auto;margin-top:3px"><span style="flex:1;font-size:13.5px">Colocar na equipe: <b>' + esc(r.requested_extra_profile_name || 'ministério informado') + '</b>' +
        '<br><span style="font-size:12px;color:var(--g-muted);font-weight:500">A pessoa entra na equipe do ministério (e na função) e recebe o que você liberou para essa visão.</span></span></label>' : '') +
      '<div id="g2a-erro" style="display:none;color:var(--g-danger);background:var(--g-cloud);border-radius:8px;padding:8px;margin-top:8px;font-size:13px"></div>' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2a-ok" style="width:100%">Liberar acesso</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2a-voltar" style="width:100%">Voltar</button>');
    var gcSel = o.querySelector('#g2a-gc'), gcDica = o.querySelector('#g2a-gcdica'), perfSel = o.querySelector('#g2a-perfil');
    function ajustarGc() {
      var p = perfilPorId(perfSel.value), bloq = !!(p && semGcPorCargo(p.code));
      if (bloq) { gcSel.value = ''; gcSel.disabled = true; gcDica.innerHTML = '<b style="color:var(--g-warning-ink)">' + esc(nomePerfil(p)) + ' não entra em GC.</b> O GC pedido no cadastro foi ignorado.' + (r.requested_gc_id ? ' (GC pedido: ' + esc(gcNome(r.requested_gc_id) || '—') + ')' : ''); }
      else { if (gcSel.disabled) gcSel.value = r.requested_gc_id || ''; gcSel.disabled = false; gcDica.textContent = 'Se o perfil for Líder e o GC estiver sem líder, a pessoa já entra como líder do GC.'; }
    }
    perfSel.addEventListener('change', ajustarGc); ajustarGc();
    var cpf = o.querySelector('#g2a-cpf');
    cpf.addEventListener('input', function () {
      var d = soDig(cpf.value).slice(0, 11);
      cpf.value = d.replace(/^(\d{3})(\d)/, '$1.$2').replace(/^(\d{3})\.(\d{3})(\d)/, '$1.$2.$3').replace(/\.(\d{3})(\d{1,2})$/, '.$1-$2');
    });
    o.querySelector('#g2a-voltar').addEventListener('click', abrirLista);
    o.querySelector('#g2a-ok').addEventListener('click', function () {
      var erro = o.querySelector('#g2a-erro');
      function falha(m) { erro.textContent = m; erro.style.display = 'block'; }
      if (soDig(cpf.value) && !cpfValido(cpf.value)) return falha('CPF inválido. Confira os números ou deixe em branco.');   // CPF-3: opcional
      var perfil = o.querySelector('#g2a-perfil').value; if (!perfil) return falha('Escolha o perfil de acesso.');
      var btn = this; btn.disabled = true; btn.textContent = 'Liberando...';
      var args = { p_request_id: r.id, p_confirmed_person_id: r.person_id, p_cpf: soDig(cpf.value) || null,
          p_profile_id: perfil, p_gc_id: (semGcPorCargo((perfilPorId(perfil) || {}).code) ? null : (o.querySelector('#g2a-gc').value || null)), p_church_person_status: 'member', p_reason: 'Liberado pelo app' };
      var ex = o.querySelector('#g2a-extra'), comEquipe = !!(ex && ex.checked && r.requested_extra_profile_id);
      if (comEquipe) args.p_extra_profile_id = r.requested_extra_profile_id;
      rpc(comEquipe ? 'v39_access_approve' : 'approve_access_request', args)
        .then(function () {
          fecharJanela(); toast('Acesso liberado ✓ ' + (nomes[r.person_id] || r.requested_username) + ' já pode entrar com o usuário ' + r.requested_username + '.' +
            (comEquipe ? ' Entrou na equipe: ' + (r.requested_extra_profile_name || 'ministério') + '.' : ''), 6000);
          carregar(true); var g = G(); if (g && g.sincronizar) g.sincronizar(false);
          despacharEmails();   // EMAIL-1: e-mail de acesso liberado
        })
        .catch(function (e) { console.warn('[2Gather][acessos] aprovar', e); falha(traduz(e)); if (/NOT_PENDING/.test(String(e && (e.details || e.message)))) carregar(true); })
        .then(function () { btn.disabled = false; btn.textContent = 'Liberar acesso'; });
    });
  }

  /* PROMPT-1: janela própria (app.js, gPedirTexto) no lugar da caixa nativa, que o app instalado no Android recusa ("...is not supported", log de 04/12/2026) */
  function gPedirTexto(o) { return window.gPedirTexto(o); }
  function MOTIVO3(v) { return String(v).trim().length < 3 ? 'Informe o motivo com pelo menos 3 caracteres.' : ''; }
  function decidir(r, tipo) {
    var corrigir = tipo === 'corrigir';
    gPedirTexto({ texto: corrigir ? 'O que a pessoa precisa corrigir?' : 'Motivo da recusa (a pessoa não terá acesso):', valor: '', erro: MOTIVO3 }).then(function (motivo) {   // PROMPT-1
      if (motivo === null) return;
      motivo = String(motivo).trim();
      rpc(corrigir ? 'request_access_correction' : 'reject_access_request', { p_access_request_id: r.id, p_reason: motivo })
        .then(function () { toast(corrigir ? 'Correção pedida ✓' : 'Cadastro recusado.'); return carregar(true); })
        .then(function () { if ($('g2-acessos-modal')) abrirLista(); })
        .catch(function (e) { toast(traduz(e), 5000, true); });
    });
  }


  /* ═══════════ USUÁRIOS E ACESSOS (usuários ativos) ═══════════ */
  var MODULOS = { gc: 'GCs', gcs: 'GCs', people: 'Pessoas', pessoas: 'Pessoas', events: 'Cultos e eventos', worship: 'Cultos', agenda: 'Agenda',
    finance: 'Financeiro', financeiro: 'Financeiro', financial: 'Financeiro', planning: 'Planejamento Estratégico',   // USUARIOS-26: código do banco
    institute: 'Instituto', instituto: 'Instituto', life_home: 'Lar de Vida', lar: 'Lar de Vida',
    access: 'Usuários e acessos', users: 'Usuários e acessos', reports: 'Relatórios', relatorios: 'Relatórios', announcements: 'Avisos e mural',
    mural: 'Mural', messages: 'Mensagens', config: 'Configurações da igreja', church: 'Configurações da igreja', courses: 'Treinamentos/Reuniões',
    training: 'Treinamentos/Reuniões', market: 'Mercado solidário', solidarity_market: 'Mercado solidário', solidarity_inventory: 'Estoque solidário', pharmacy: 'Farmácia solidária', clinical: 'Prontuário', health: 'Saúde',
    audit: 'Auditoria', lgpd: 'LGPD / Privacidade',
    // USUARIOS-16: nomes em português para todos os módulos do banco
    auth: 'Login dos usuários', communication: 'Avisos, mural e oração', files: 'Arquivos e documentos', general_meetings: 'Treinamentos e reuniões',
    privacy: 'LGPD / Privacidade', security: 'Perfis e permissões', solidarity_inventory: 'Estoque solidário', solidarity_market: 'Mercado solidário', ministries: 'Ministérios' };
  var MOD_DESC = {   // USUARIOS-16: o que cada módulo libera, em uma frase
    access: 'Liberar cadastros novos e ver a lista de usuários.', audit: 'Ver o registro de quem fez o quê e quem abriu dados sensíveis.',
    auth: 'Corrigir usuário e e-mail de login e redefinir a senha de alguém.', communication: 'Ver e publicar avisos, mural e pedidos de oração; mensagens.',
    events: 'Criar e editar eventos e cuidar dos participantes.', files: 'Ver, enviar, baixar e arquivar arquivos e documentos da igreja.',
    financial: 'Lançamentos, despesas, contas e relatórios financeiros.', gcs: 'Ver a aba GCs. O que a pessoa faz no GC fica em "No GC", abaixo.',
    general_meetings: 'Criar treinamentos e reuniões e fazer a chamada.', institute: 'Agendas, cursos e atendimentos do Instituto.',
    life_home: 'Visitas do Lar de Vida.', ministries: 'Equipes, escalas e eventos dos ministérios.', people: 'Ver a lista e o cadastro das pessoas.',
    pharmacy: 'Receitas e entregas da Farmácia solidária (dados de saúde).', privacy: 'Pedidos do titular e regras de privacidade (LGPD).',
    reports: 'Gerar, exportar e compartilhar relatórios.', security: 'Ver o próprio acesso; alterar perfis e permissões de outros.',
    solidarity_inventory: 'Produtos, lotes e movimentos do estoque solidário.', solidarity_market: 'Entregas e estoque do Mercado solidário.',
    worship: 'Criar cultos, escala, presenças e valores do culto.' };
  function nomeModulo(c) { return MODULOS[c] || MODULOS[String(c).split('.')[0]] || String(c).replace(/_/g, ' ').replace(/^\w/, function (x) { return x.toUpperCase(); }); }
  var usuarios = [], podeGerir = null;
  function uId(x) { return x.user_account_id || x.id; }
  function uNome(x) { return x.full_name || x.person_name || x.nome || x.name || x.username || '—'; }
  function uPerfil(x) { return x.profile_code || x.primary_profile_code || (Array.isArray(x.profiles) && x.profiles[0] && (x.profiles[0].code || x.profiles[0])) || x.profile || ''; }
  function uStatus(x) { return String(x.status || x.account_status || x.access_status || 'active'); }
  /* USUARIOS-32: onde está a suspensão — conta toda (user_accounts) e/ou acesso desta igreja (church_user_access) */
  function uSusp(x) {
    var conta = /susp/i.test(String(x.account_status || '')), igreja = /susp/i.test(String(x.access_status || ''));
    if (!conta && !igreja && /susp|inativ|block/i.test(uStatus(x))) igreja = true;   // formato antigo da lista
    return { conta: conta, igreja: igreja, algum: conta || igreja };
  }
  function nomeCodigo(c) { for (var i = 0; i < perfis.length; i++) if (perfis[i].code === c) return nomePerfil(perfis[i]); return nomePerfil({ code: c }); }
  function carregarUsuarios(busca) {
    var pp = perfis.length ? Promise.resolve() : rpc('v39_list_access_profiles', {}).then(function (l) { perfis = lista(l).filter(function (p) { return p.code !== 'master'; }); }).catch(function () {});
    return pp.then(function () { return rpc('list_active_users', { p_church_id: igrejaId(), p_search: busca || null, p_profile_code: null, p_gc_id: null, p_limit: 200, p_offset: 0 }); })
      .then(function (l) { podeGerir = true; usuarios = lista(l); return usuarios; })
      .catch(function (e) { if (/autoriza|permiss|PERMISSION/i.test(String(e && (e.message || e.details)))) podeGerir = false; throw e; });
  }
  function abrirUsuarios() {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Usuários e acessos</h2><div class="g-sm g-muted" style="margin-bottom:16px">Toque em um usuário para mudar o perfil, liberar ou bloquear módulos, suspender ou reativar.</div>' +
      (pendentes.length ? '<button type="button" class="g-btn g-btn--primary" id="g2u-ped" style="width:100%;margin-bottom:12px">' + pendentes.length + ' cadastro(s) aguardando liberação</button>' : '') +
      '<label class="g-search"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg><input id="g2u-busca" class="g-input" aria-label="Buscar usuário" placeholder="Buscar por nome ou usuário..." autocomplete="off"></label><div id="g2u-lista" style="margin-top:10px"><div class="g-empty">Carregando...</div></div>' +
      '<button class="g-btn g-btn--outline" id="g2u-fechar" style="width:100%;margin-top:8px">Fechar</button>');
    if (o.querySelector('#g2u-ped')) o.querySelector('#g2u-ped').addEventListener('click', abrirLista);
    o.querySelector('#g2u-fechar').addEventListener('click', abrirHub);
    var alvo = o.querySelector('#g2u-lista'), tm = null;
    function pintarLista(l) {
      if (!l.length) { alvo.innerHTML = '<div class="g-empty">Nenhum usuário encontrado.</div>'; return; }
      alvo.innerHTML = '<div class="g-list">' + l.map(function (x, i) {
        var susp = uSusp(x).algum;
        var nm = uNome(x), iniciais = String(nm).trim().split(/\s+/).map(function (w) { return w[0] || ''; }).slice(0, 2).join('').toUpperCase();
        return '<button type="button" class="g-list__item' + (susp ? ' is-muted' : '') + '" data-u="' + i + '"><span class="g-avatar" aria-hidden="true">' + esc(iniciais) + '</span>' +
          '<span class="g-list__body"><span class="g-list__title" style="display:block">' + esc(nm) + '</span><span class="g-list__meta">@' + esc(x.username || '') +
          ' · ' + esc(nomeCodigo(uPerfil(x)) || 'sem perfil') + '</span></span>' + (susp ? '<span class="g-badge g-badge--danger">suspenso</span>' : '') + CHEV + '</button>';
      }).join('') + '</div>';
    }
    function buscar() {
      alvo.innerHTML = '<div class="g-empty">Carregando...</div>';
      carregarUsuarios(o.querySelector('#g2u-busca').value.trim()).then(pintarLista)
        .catch(function (e) { alvo.innerHTML = '<div class="g-empty">' + esc(traduz(e)) + '</div>'; });
    }
    o.querySelector('#g2u-busca').addEventListener('input', function () { clearTimeout(tm); tm = setTimeout(buscar, 400); });
    alvo.addEventListener('click', function (ev) { var c = ev.target.closest('[data-u]'); if (c) abrirUsuario(usuarios[+c.getAttribute('data-u')]); });
    buscar();
  }
  /* USUARIOS-32 (USU_GESTAO_1): corrigir usuário de acesso e e-mail (Edge identidadeUsuario + corrigirUsuario; master corrige master) */
  function abrirCorrigirLogin(x) {
    var id = uId(x);
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Corrigir usuário ou e-mail</h2><div class="g-sm g-muted" style="margin-bottom:12px">' + esc(uNome(x)) + '</div>' +
      '<div id="g2c-corpo"><div class="g-empty">Carregando...</div></div>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2c-voltar" style="width:100%">Voltar</button>');
    o.querySelector('#g2c-voltar').addEventListener('click', function () { abrirUsuario(x); });
    edgeAuth('identidadeUsuario', { user_account_id: id }).then(function (j) {
      var c = o.querySelector('#g2c-corpo'); if (!c) return;
      c.innerHTML = '<label for="g2c-user">Usuário de acesso</label><input id="g2c-user" class="g-input" autocapitalize="none" autocorrect="off" spellcheck="false" value="' + esc(j.usuario) + '">' +
        '<label for="g2c-mail">E-mail</label><input id="g2c-mail" class="g-input" type="email" autocapitalize="none" value="' + esc(j.email) + '">' +
        '<div class="g-sm g-muted" style="margin:8px 0 12px;line-height:1.5">O e-mail é usado para recuperar a senha. Trocando aqui, ele já vale (a pessoa não precisa confirmar). ' +
        'Trocando o usuário, a pessoa sai dos aparelhos e entra com o usuário novo e a mesma senha. O nome e o telefone se corrigem no cadastro da pessoa (Pessoas).</div>' +
        '<button class="g-btn g-btn--primary" id="g2c-salvar" style="width:100%">Salvar</button>';
      c.querySelector('#g2c-salvar').addEventListener('click', function () {
        var u = c.querySelector('#g2c-user').value.trim().toLowerCase(), m = c.querySelector('#g2c-mail').value.trim().toLowerCase(), btn = this;
        if (!/^[a-z0-9._-]{3,30}$/.test(u)) return toast('Usuário: 3 a 30 caracteres, sem espaços ou acentos.');
        if (!validaEmail(m)) return toast('Informe um e-mail válido.');
        if (u === j.usuario && m === String(j.email || '').toLowerCase()) return toast('Nada mudou.');
        btn.disabled = true; btn.textContent = 'Salvando...';
        edgeAuth('corrigirUsuario', { user_account_id: id, usuario: u, email: m }).then(function (r) {
          toast(r.trocouLogin ? 'Corrigido ✓ Informe à pessoa o novo usuário: ' + u + ' (a senha continua a mesma).' : 'Corrigido ✓', 7000);
          x.username = u; abrirUsuario(x);
        }).catch(function (e) { toast((e && e.message) || 'Não foi possível corrigir.', 6000, true); btn.disabled = false; btn.textContent = 'Salvar'; });
      });
    }).catch(function (e) { var c = o.querySelector('#g2c-corpo'); if (c) c.innerHTML = '<div class="g-empty">' + esc((e && e.message) || 'Sem permissão.') + '</div>'; });
  }
  /* USUARIOS-32 (USU_GESTAO_1): excluir usuário (cadastro feito errado). Só master. Revoga a conta e libera usuário e e-mail para um novo cadastro;
     a pessoa (cadastro, GC, presenças, histórico) continua. Pede motivo e a confirmação digitando o usuário. */
  function abrirExcluirUsuario(x) {
    var id = uId(x), us = String(x.username || '');
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Excluir usuário</h2><div class="g-sm g-muted" style="margin-bottom:12px">' + esc(uNome(x)) + ' · @' + esc(us) + '</div>' +
      '<div class="g-alert g-alert--warning" style="margin-bottom:12px;line-height:1.5">A pessoa perde o acesso ao app na hora, em todas as igrejas, e sai dos aparelhos. ' +
      'O usuário e o e-mail ficam livres para um novo cadastro. <b>Não dá para desfazer</b> (para só bloquear, use "Suspender acesso"). ' +
      'O cadastro da pessoa, o GC, as presenças e o histórico continuam.</div>' +
      '<label for="g2x-mot">Motivo *</label><textarea id="g2x-mot" class="g-input" rows="3" placeholder="Ex.: cadastro feito com dados errados (mínimo de 10 caracteres)"></textarea>' +
      '<label for="g2x-conf">Para confirmar, digite o usuário: <b>' + esc(us) + '</b></label><input id="g2x-conf" class="g-input" autocapitalize="none" autocorrect="off" spellcheck="false">' +
      '<div style="height:12px"></div><button class="g-btn g-btn--danger" id="g2x-ok" style="width:100%">Excluir usuário</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2x-voltar" style="width:100%">Voltar</button>');
    o.querySelector('#g2x-voltar').addEventListener('click', function () { abrirUsuario(x); });
    o.querySelector('#g2x-ok').addEventListener('click', function () {
      var mot = o.querySelector('#g2x-mot').value.trim(), conf = o.querySelector('#g2x-conf').value.trim().toLowerCase(), btn = this;
      if (mot.length < 10) return toast('Informe o motivo (mínimo de 10 caracteres).');
      if (!us || conf !== us.toLowerCase()) return toast('Digite o usuário exatamente como aparece para confirmar.');
      btn.disabled = true; btn.textContent = 'Excluindo...';
      edgeAuth('excluirUsuario', { user_account_id: id, motivo: mot }).then(function (j) {
        toast(j.aviso || 'Usuário excluído. O usuário e o e-mail estão livres para um novo cadastro.', 7000);
        abrirUsuarios();
      }).catch(function (e) { toast((e && e.message) || 'Não foi possível excluir.', 6000, true); btn.disabled = false; btn.textContent = 'Excluir usuário'; });
    });
  }
  /* SENHA-TEMP-1: senha temporária em um toque. A Edge "auth" (redefinirSenha) gera a senha, marca a troca obrigatória,
     derruba as sessões da pessoa e, se pedido, manda por e-mail. A senha aparece aqui uma vez, para enviar por WhatsApp ou copiar;
     no primeiro acesso o app obriga a criar a senha nova (verificarSenhaTemp). Permissão: auth.user.reset_password (o banco confere;
     master só pelo master). */
  function foneDaPessoa(x) {
    try {
      var g = G(), ps = g && g.db && g.db() && g.db().pessoas || [], p = null;
      for (var i = 0; i < ps.length && x.person_id; i++) if (ps[i] && ps[i].id === x.person_id) { p = ps[i]; break; }
      return String((p && p.fone) || '').replace(/\D/g, '');
    }
    catch (_) { return ''; }
  }
  function abrirSenhaTemp(x) {
    var id = uId(x), us = String(x.username || '');
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Enviar senha temporária</h2><div class="g-sm g-muted" style="margin-bottom:12px">' + esc(uNome(x)) + ' · @' + esc(us) + '</div>' +
      '<div class="g-alert g-alert--warning" style="margin-bottom:12px;line-height:1.5">O app cria uma senha nova e a senha atual da pessoa deixa de valer. ' +
      'Ela sai dos aparelhos e, no primeiro acesso, o app pede para criar uma senha dela.</div>' +
      '<label style="display:flex;gap:8px;align-items:center;font-weight:400"><input type="checkbox" id="g2s-mail" checked style="width:auto"> Enviar também para o e-mail de login</label>' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2s-ok" style="width:100%">Gerar senha temporária</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2s-voltar" style="width:100%">Voltar</button>');
    o.querySelector('#g2s-voltar').addEventListener('click', function () { abrirUsuario(x); });
    o.querySelector('#g2s-ok').addEventListener('click', function () {
      var btn = this, mail = o.querySelector('#g2s-mail').checked;
      btn.disabled = true; btn.textContent = 'Gerando...';
      edgeAuth('redefinirSenha', { user_account_id: id, enviarEmail: mail }).then(function (j) {
        x.must_change_password = true;
        mostrarSenhaTemp(x, j, mail);
      }).catch(function (e) { var msg = (e && e.message) || 'Não foi possível gerar a senha.';
        if (!ehMaster() && /outro master/i.test(msg)) msg = 'Somente o Master redefine a senha de Pastor ou de quem tem acesso sensível (Tesouraria, Secretaria, Saúde, Gestor do Atendimento).';
        toast(msg, 6000, true); btn.disabled = false; btn.textContent = 'Gerar senha temporária'; });
    });
  }
  function mostrarSenhaTemp(x, j, pediuMail) {
    var senha = String(j.senha_temporaria || ''), us = String(j.usuario || x.username || ''), f = foneDaPessoa(x);
    var link = String((window.V39_CONFIG && window.V39_CONFIG.appUrl) || location.origin + location.pathname.replace(/[^/]*$/, ''));
    var txt = 'Olá, ' + String(uNome(x)).split(/\s+/)[0] + '! Seu acesso ao 2Gather:\nUsuário para entrar: ' + us + '\nSenha temporária: ' + senha +
      '\n\nNo primeiro acesso o app pede para você criar uma senha nova.\n' + link;
    var wa = 'https://wa.me/' + (f.length >= 10 ? (f.length <= 11 ? '55' : '') + f : '') + '?text=' + encodeURIComponent(txt);
    var aviso = !pediuMail ? '' : j.emailEnviado ? '<div class="g-alert g-alert--success" style="margin-bottom:12px">Enviada para o e-mail ' + esc(j.email) + '.</div>'
      : '<div class="g-alert g-alert--warning" style="margin-bottom:12px">' + (j.email === '' ? 'Esta pessoa não tem e-mail válido.' : 'Não foi possível enviar o e-mail agora.') + ' Envie pelo WhatsApp.</div>';
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Senha temporária criada ✓</h2><div class="g-sm g-muted" style="margin-bottom:12px">' + esc(uNome(x)) + '</div>' + aviso +
      '<div class="g-card" style="padding:14px;margin-bottom:12px;text-align:center"><div class="g-sm g-muted">Usuário</div><div style="font-weight:700;margin-bottom:8px">' + esc(us) + '</div>' +
      '<div class="g-sm g-muted">Senha temporária</div><div id="g2s-senha" style="font-family:monospace;font-size:22px;font-weight:700;letter-spacing:.08em;user-select:all">' + esc(senha) + '</div></div>' +
      '<div class="g-sm g-muted" style="margin-bottom:12px;line-height:1.5">A senha aparece só agora. Se perder, gere outra.</div>' +
      '<a class="g-btn g-btn--primary" id="g2s-wa" style="width:100%;text-decoration:none;display:flex;align-items:center;justify-content:center" target="_blank" rel="noopener" href="' + esc(wa) + '">Enviar pelo WhatsApp' + (f.length >= 10 ? '' : ' (escolher contato)') + '</a>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2s-copiar" style="width:100%">Copiar mensagem</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2s-fim" style="width:100%">Concluir</button>');
    o.querySelector('#g2s-copiar').addEventListener('click', function () {
      var ok = function () { toast('Mensagem copiada ✓'); };
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(txt).then(ok, function () { toast('Não foi possível copiar. Selecione a senha e copie.'); });
      else toast('Selecione a senha e copie.');
    });
    o.querySelector('#g2s-fim').addEventListener('click', function () { abrirUsuario(x); });
  }
  function abrirUsuario(x) {
    var id = uId(x), sp = uSusp(x), susp = sp.algum, perfilAtual = uPerfil(x);
    if (!CAT) catCarregar();   // USUARIOS-48: marca "ainda sem efeito" nas funções da ficha
    var opts = perfis.filter(function (p) { return ehMaster() || p.code !== 'pastor' || perfilAtual === 'pastor'; }).sort(ordemPerfil)
      .map(function (p) { return '<option value="' + esc(p.code) + '"' + (p.code === perfilAtual ? ' selected' : '') + '>' + esc(nomePerfil(p)) + '</option>'; }).join('');
    if (perfilAtual === 'master') opts = '<option value="master" selected>Master</option>' + opts;
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">' + esc(uNome(x)) + '</h2><div class="g-sm g-muted" style="margin-bottom:16px">@' + esc(x.username || '') + (x.email ? ' · ' + esc(x.email) : '') + '</div>' +
      '<label id="g2u-rot" for="g2u-perfil">Jornada (perfil principal)</label><div style="display:flex;gap:8px"><select id="g2u-perfil" style="flex:1">' + opts + '</select><button class="g-btn g-btn--primary g-btn--sm" id="g2u-salvarp">Salvar</button></div>' +
      '<div id="g2u-fun"></div>' +
      '<div id="g2u-pres"></div>' +   // USUARIOS-48 (CAT-FUNC-1): acesso financeiro e exclusões do Pastor (só Master)
      '<div id="g2u-exc"></div>' +   // LV-EXCECAO-1: funções de exceção (só Master)   // USUARIOS-7 (JORNADA_1): funções e ministérios somados à jornada
      '<div style="font-weight:700;margin:16px 0 4px">Módulos da pessoa</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Toque no módulo para ver as funções. "Padrão" segue o nível e os perfis; "Liberado" ou "Bloqueado" valem só para esta pessoa.</div>' +
      '<div id="g2u-mods"><div class="g-empty">Carregando...</div></div>' +
      '<div id="g2u-gc"></div>' +   // USUARIOS-14: exceções no GC (por GC em que a pessoa participa)
      (sp.conta ? '<div class="g-alert g-alert--warning" style="margin-top:12px">Conta suspensa em todas as igrejas' + (x.suspension_reason ? ': ' + esc(x.suspension_reason) : '') + '.</div>' : '') +
      '<div style="height:12px"></div><button class="g-btn ' + (susp ? 'g-btn--primary' : 'g-btn--danger') + '" id="g2u-susp" style="width:100%">' + (susp ? 'Reativar acesso' : 'Suspender acesso') + '</button>' +
      // USUARIOS-32 (USU_GESTAO_1): login e e-mail; excluir só master
      '<div id="g2u-travada"></div>' +   // SENHA-BANCO-1: conta bloqueada por senha errada (so o Master ve)
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2u-senha" style="width:100%">Enviar senha temporária</button>' +   // SENHA-TEMP-1
      (x.must_change_password ? '<div class="g-sm g-muted" style="margin-top:4px">Já tem uma senha temporária: a pessoa ainda não criou a senha nova.</div>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2u-login" style="width:100%">Corrigir usuário ou e-mail</button>' +
      (ehMaster() ? '<div class="gap"></div><button class="g-btn g-btn--danger" id="g2u-excluir" style="width:100%">Excluir usuário</button>' : '') +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2u-voltar" style="width:100%">Voltar</button>');
    o.querySelector('#g2u-voltar').addEventListener('click', abrirUsuarios);
    function carregarPres() {
      var area = o.querySelector('#g2u-pres'); if (!area || !ehMaster()) return;
      rpc('v39_pastor_marca_get', { p_church_id: igrejaId(), p_user_account_id: id }).then(function (r) {
        if (!r || !r.ehPastor) { area.innerHTML = ''; return; }
        var tem = !!r.marcado;
        area.innerHTML = '<div style="font-weight:700;margin:16px 0 4px">Acesso financeiro e exclusões</div>' +
          '<div style="font-size:12px;color:var(--g-muted);margin-bottom:8px;line-height:1.45">Financeiro, dízimos e ofertas, reabrir registro encerrado, assinatura do 2Gather e excluir agenda do Gabinete. ' +
          (tem ? 'Esta pessoa tem este acesso.' : 'Esta pessoa não tem este acesso.') + '</div>' +
          '<button type="button" class="g-btn ' + (tem ? 'g-btn--danger' : 'g-btn--outline') + '" id="g2u-presb" style="width:100%">' + (tem ? 'Tirar este acesso' : 'Dar este acesso') + '</button>';
        area.querySelector('#g2u-presb').addEventListener('click', function () {
          gPedirTexto({ texto: tem ? 'Motivo para tirar o acesso financeiro e exclusões:' : 'Motivo para dar o acesso financeiro e exclusões:', valor: '', erro: MOTIVO3 }).then(function (m) { if (m === null) return; m = m.trim();
            rpc('v39_pastor_marca_set', { p_church_id: igrejaId(), p_user_account_id: id, p_ligar: !tem, p_reason: m })
              .then(function () { toast((tem ? 'Acesso retirado' : 'Acesso dado') + ' ✓. Vale no próximo acesso da pessoa.', 5000); carregarPres(); carregarMods(); })
              .catch(function (e) { toast(traduz(e), 5000, true); });
          });
        });
      }, function () { area.innerHTML = ''; });   // banco sem a função
    }
    carregarPres();
    o.querySelector('#g2u-salvarp').addEventListener('click', function () {
      var novo = o.querySelector('#g2u-perfil').value; if (novo === perfilAtual) return toast('O perfil já é este.');
      gPedirTexto({ texto: 'Motivo da troca de perfil:', valor: '', erro: MOTIVO3 }).then(function (m) { if (m === null) return; m = m.trim();   // PROMPT-1
        rpc('change_user_profile', { p_user_account_id: id, p_church_id: igrejaId(), p_profile_code: novo, p_reason: m })
          .then(function () { toast('Perfil alterado para ' + nomeCodigo(novo) + ' ✓. Vale no próximo acesso da pessoa.', 5000); x.profile_code = novo; perfilAtual = novo; carregarMods(); carregarFun(); carregarPres(); })
          .catch(function (e) { toast(traduz(e), 5000, true); });
      });
    });
    /* BLOQ-FUNCOES-1: antes de suspender ou bloquear, mostra o que a pessoa vai deixar de fazer. Sem a função no banco, segue direto. */
    function confirmarPerdas(modulo, sim, nao) {
      rpc('v39_block_preview', { p_church_id: igrejaId(), p_user_account_id: id, p_module_code: modulo }).then(function (r) {
        var f = (r && r.funcoes) || []; if (!f.length) return sim();
        var sai = f.filter(function (z) { return z.acao !== 'trocar'; }).map(function (z) { return z.texto; });
        var troca = f.filter(function (z) { return z.acao === 'trocar'; }).map(function (z) { return z.texto; });
        var txt = (sai.length ? 'Deixa de ter: ' + sai.join(' • ') + '. ' : '') + (troca.length ? 'Precisa de outro responsável: ' + troca.join(' • ') + '. ' : '') +
          'Desfazer o bloqueio não devolve essas funções. A participação no GC continua.';
        gConfirmar('O que muda para a pessoa', txt, 'Continuar', sim, nao);
      }, function () { sim(); });
    }
    o.querySelector('#g2u-susp').addEventListener('click', function () {
      gPedirTexto({ texto: susp ? 'Motivo da reativação:' : 'Motivo da suspensão (a pessoa perde o acesso):', valor: '', erro: MOTIVO3 }).then(function (m) { if (m === null) return; m = m.trim();   // PROMPT-1
        var seguir = function () {
          var feito = !susp ? rpc('suspend_user_account', { p_user_account_id: id, p_church_id: igrejaId(), p_reason: m })
            : (sp.conta ? rpc('reactivate_user_account_global', { p_user_account_id: id, p_reason: m }) : Promise.resolve())   // USUARIOS-32
                .then(function () { if (sp.igreja) return rpc('reactivate_user_account', { p_user_account_id: id, p_church_id: igrejaId(), p_reason: m }); });
          feito.then(function () { toast(susp ? 'Acesso reativado ✓' : 'Acesso suspenso.'); abrirUsuarios(); })
            .catch(function (e) { toast(traduz(e), 5000, true); if (susp && sp.conta) abrirUsuarios(); });
        };
        if (susp) seguir(); else confirmarPerdas(null, seguir);
      });
    });
    o.querySelector('#g2u-senha').addEventListener('click', function () { abrirSenhaTemp(x); });   // SENHA-TEMP-1
    if (ehMaster()) rpc('v39_user_lock_get', { p_church_id: igrejaId(), p_user_account_id: id }).then(function (travada) {
      var area = o.querySelector('#g2u-travada'); if (travada !== true || !area) return;
      area.innerHTML = '<div class="g-alert g-alert--warning" style="margin-top:12px">Conta bloqueada por muitas senhas erradas.</div><div class="gap"></div><button class="g-btn g-btn--primary" id="g2u-liberar" style="width:100%">Desbloquear conta</button>';
      area.querySelector('#g2u-liberar').addEventListener('click', function () {
        rpc('v39_user_unlock', { p_church_id: igrejaId(), p_user_account_id: id })
          .then(function () { area.innerHTML = ''; toast('Conta desbloqueada ✓'); })
          .catch(function (e) { toast(traduz(e), 5000, true); });
      });
    }).catch(function () { /* sem a funcao no banco: nada aparece */ });
    o.querySelector('#g2u-login').addEventListener('click', function () { abrirCorrigirLogin(x); });
    if (o.querySelector('#g2u-excluir')) o.querySelector('#g2u-excluir').addEventListener('click', function () { abrirExcluirUsuario(x); });
    var box = o.querySelector('#g2u-mods');
    /* USUARIOS-18 (ACESSO-TELA-1): ficha por módulo. Mostra os módulos do novo modelo (nível, vínculo e adicionais) com o que a pessoa tem
       e de onde vem; tocando no módulo aparecem as funções dele: no GC, cada função (Padrão do GC / Liberado / Bloqueado, por GC);
       nos outros, as partes do módulo (Padrão do perfil / Liberado / Bloqueado), as mesmas de antes. Nenhuma opção de antes saiu:
       parte que não cabe em nenhum módulo novo aparece em "Outros". Sem o ACESSO_MOD_1 (ou sem permissão de leitura), a lista de antes. */
    var abertoMod = '', FICHA_PARTES = { avisos: ['communication'], cultos: ['worship', 'events'], pessoas: ['people'], gcs: ['gcs'], life_home: ['life_home'],
      ministries: ['ministries'], kids: [], institute: ['institute', 'solidarity_market', 'solidarity_inventory', 'pharmacy'], training: ['general_meetings'],
      pastoral: ['pastoral'], financial: ['financial', 'reports'], access: ['access', 'security', 'auth', 'audit'], config: ['privacy', 'files'] };
    var SEM_EFEITO = { communication: 1, reports: 1, security: 1 };   // MODULOS-CLARO-1: nenhuma regra do banco consulta estas permissões
    function linhaParte(m) {
      var ex = m.excecao === 'allow' ? 'liberar' : m.excecao === 'deny' ? 'bloquear' : 'perfil';
      var efetivo = ex === 'liberar' || (ex === 'perfil' && (m.doPerfil || m.doMinisterio));
      var origem = ex === 'liberar' ? 'liberado só para esta pessoa' : ex === 'bloquear' ? 'bloqueado só para esta pessoa' : (!m.doPerfil && m.doMinisterio) ? 'pela equipe' : m.doPerfil ? 'pelo perfil' : 'não vem do perfil';
      return '<div style="display:flex;align-items:center;gap:8px;padding:9px 0;border-top:1px solid var(--g-line)">' +
        '<span style="width:9px;height:9px;border-radius:50%;flex:0 0 9px;background:' + (efetivo ? 'var(--g-success)' : 'var(--g-line-strong)') + '"></span>' +
        '<div style="flex:1;min-width:0;font-size:13.5px">' + esc(nomeModulo(m.modulo)) + (MOD_DESC[m.modulo] ? '<div style="font-size:11.5px;color:var(--g-muted)">' + esc(MOD_DESC[m.modulo]) + '</div>' : '') +
        (SEM_EFEITO[m.modulo] ? '<div style="font-size:11.5px;color:var(--g-warning-ink)">Sem efeito hoje: marcar aqui não muda nada no app.</div></div>'
          : '<div style="font-size:11.5px;color:' + (efetivo ? 'var(--g-success)' : 'var(--g-muted)') + '">' + (efetivo ? 'pode' : 'não pode') + ' · ' + origem + '</div></div>') +
        '<select' + (SEM_EFEITO[m.modulo] && ex === 'perfil' ? ' disabled' : '') + ' data-mod="' + esc(m.modulo) + '" data-atual="' + ex + '" style="width:auto;max-width:140px;margin:0">' +
        '<option value="perfil"' + (ex === 'perfil' ? ' selected' : '') + '>Padrão</option>' +
        '<option value="liberar"' + (ex === 'liberar' ? ' selected' : '') + '>Liberado</option>' +
        '<option value="bloquear"' + (ex === 'bloquear' ? ' selected' : '') + '>Bloqueado</option></select></div>';
    }
    function cartaoMod(code, nome, tem, origem, corpo) {
      var ab = abertoMod === code;
      return '<div class="g-card" style="margin-bottom:8px;padding:0;overflow:hidden">' +
        '<div data-fm="' + esc(code) + '" data-tem="' + (tem ? '1' : '0') + '" style="display:flex;align-items:center;gap:10px;padding:11px 14px;cursor:pointer">' +
          '<span style="width:30px;height:30px;border-radius:50%;flex:0 0 30px;display:flex;align-items:center;justify-content:center;font-weight:700;background:' + (tem ? 'var(--g-ink)' : 'var(--g-cloud)') + ';color:' + (tem ? 'var(--g-surface)' : 'var(--g-ink)') + '">' + (tem ? '✓' : '–') + '</span>' +
          '<div style="flex:1;min-width:0"><b style="font-size:14.5px">' + esc(nome) + '</b><div style="font-size:12px;color:' + (tem ? 'var(--g-success)' : 'var(--g-muted)') + '">' + esc(origem) + '</div></div>' +
          '<span style="color:var(--g-muted);font-size:18px">' + (ab ? '⌄' : '›') + '</span></div>' +
        (ab ? '<div style="padding:0 14px 12px;border-top:1px solid var(--g-line)">' + corpo + '</div>' : '') + '</div>';
    }
    function carregarMods() {
      Promise.all([
        rpc('v39_user_module_access', { p_church_id: igrejaId(), p_user_account_id: id }),
        rpc('v39_access_modules_get', { p_church_id: igrejaId() }).catch(function () { return null; }),
        rpc('v39_user_functions', { p_church_id: igrejaId(), p_user_account_id: id }).catch(function () { return null; })
      ]).then(function (res) {
        var r = res[0], novo = res[1], fun = res[2] || {};
        var ms = (r && r.modulos) || [], vis = (r && r.ministerios) || [];
        if (!ms.length) { box.innerHTML = '<div class="g-empty">Nenhum módulo cadastrado no banco.</div>'; return; }
        var topo = vis.length ? '<div style="background:var(--bg);border-radius:10px;padding:8px 10px;margin-bottom:8px;font-size:12.5px">Visões pela equipe do ministério: <b>' +
          vis.map(function (v) { return esc(v.name || v.code); }).join(', ') + '</b><br><span style="color:var(--g-muted)">Saem quando a pessoa sai da equipe ou da função.</span></div>' : '';
        if (!novo || !novo.modulos) { box.innerHTML = topo + ms.map(linhaParte).join(''); return; }   // banco sem ACESSO_MOD_1: lista de antes
        var porCod = {}; ms.forEach(function (m) { porCod[m.modulo] = m; });
        var usadas = {}, nivel = perfilAtual, nomeNiv = ((novo.niveis || []).filter(function (n) { return n.code === nivel; })[0] || {}).nome || nomeCodigo(nivel);
        var man = (fun.manuais || []).map(function (f) { return f.code; });
        var eqNomes = (fun.equipe || []).map(function (v) { return v.name || v.code; });
        var h = topo + '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:4px 0 6px">Módulos da igreja</div>';
        (novo.modulos || []).forEach(function (m) {
          if (m.tipo === 'adicional') return;
          var partes = (FICHA_PARTES[m.code] || []).map(function (c) { usadas[c] = true; return porCod[c]; }).filter(Boolean);
          var doNivel = nivel === 'master' || !!(m.niveis || {})[nivel];
          var efet = partes.filter(function (p) { return p.excecao === 'allow' || (p.excecao !== 'deny' && (p.doPerfil || p.doMinisterio)); });
          var bloq = partes.some(function (p) { return p.excecao === 'deny'; }), lib = partes.some(function (p) { return p.excecao === 'allow'; });
          // o que o app faz hoje: módulo pronto segue o nível; os outros seguem as partes (perfil, equipe, exceção) até a etapa deles
          var team = efet.some(function (p) { return !p.doPerfil && p.doMinisterio; }), tem, origem;
          if (m.pronto || !partes.length) {
            tem = doNivel;
            origem = doNivel ? 'tem · pelo nível ' + nomeNiv : (m.code === 'gcs' ? 'não vem do nível · toque para liberar num GC' : 'não tem');
          } else {
            tem = efet.length > 0;
            origem = bloq && !efet.length ? 'bloqueado para esta pessoa' : lib ? 'tem · liberado só para ela' : team ? 'tem · pela equipe' : tem ? 'tem · pelo perfil' : 'não tem';
          }
          if (m.code === 'ministries' || m.code === 'kids') { if (eqNomes.length && !tem) { tem = true; origem = 'tem · pela equipe'; } }
          if (m.code === 'avisos') { tem = true; origem = 'tem · para todos os usuários'; }   // USUARIOS-30 (MURAL-TODOS-1)
          if (m.code === 'atendimento' && !tem) {   // USUARIOS-38 (ATEND_PERM_1): Atendimento vem dos adicionais, não do nível
            var adAt = ['atend_manager', 'atend_attendant'].filter(function (c) { return man.indexOf(c) >= 0; })[0];
            if (adAt) { tem = true; origem = 'tem · pelo adicional ' + (adAt === 'atend_manager' ? 'Gestor do Atendimento' : 'Atendente WhatsApp'); }
          }
          var corpo = '<div style="font-size:12.5px;color:var(--g-muted);margin:10px 0 6px;line-height:1.45">' + esc(m.descricao || '') + '</div>';
          if (m.code === 'gcs') corpo += '<div id="g2u-gcfm"></div>';
          if (m.code === 'ministries' || m.code === 'kids') corpo += '<div id="g2u-minfm"></div>';   // USUARIOS-21
          if (m.code === 'avisos') corpo += muralRegras() + (partes.length ? '<div style="font-size:11.5px;color:var(--g-muted);margin-top:8px">Funções de gestão da comunicação (não mudam o mural):</div>' : '');   // USUARIOS-30
          if (partes.length) corpo += '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:8px 0 2px">' + (m.code === 'gcs' ? 'Aba GCs' : 'Funções') + '</div>' + partes.map(linhaParte).join('');
          else if (m.code !== 'gcs') corpo += '<div style="font-size:12px;color:var(--g-muted)">' + (m.code === 'kids' ? 'Vem da equipe do Kids (aba Ministérios › Kids › Equipe).' : (esc(mnRegra(m.code)))) + '</div>';
          if (m.code === 'ministries' && eqNomes.length) corpo += '<div style="font-size:12px;color:var(--g-muted);margin-top:6px">Equipes: <b>' + esc(eqNomes.join(', ')) + '</b></div>';
          h += cartaoMod(m.code, m.nome, tem, origem, corpo);
        });
        h += '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:14px 0 2px">Módulos adicionais</div>' +
          '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Só para esta pessoa, por necessidade.</div>';
        (novo.modulos || []).forEach(function (m) {
          if (m.tipo !== 'adicional') return;
          var tem = man.indexOf(m.profile_code || m.code) >= 0 || man.indexOf(m.code) >= 0;
          var corpo = '<div style="font-size:12.5px;color:var(--g-muted);margin:10px 0 8px;line-height:1.45">' + esc(m.descricao || '') + '</div>' +
            (soMaster(m.profile_code || m.code) ? '<div class="g-sm g-muted">Só o Master dá ou tira este módulo.</div>'
              : '<button type="button" class="g-btn ' + (tem ? 'g-btn--danger' : 'g-btn--primary') + '" data-fmadd="' + esc(m.code) + '" data-liga="' + (tem ? '0' : '1') + '" data-nome="' + esc(m.nome) + '" style="width:100%">' + (tem ? 'Tirar este módulo' : 'Dar este módulo') + '</button>');
          h += cartaoMod('ad_' + m.code, m.nome, tem, tem ? 'tem · dado a esta pessoa' : 'não tem', corpo);
        });
        var resto = ms.filter(function (m) { return !usadas[m.modulo]; });
        if (resto.length) h += '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:14px 0 2px">Outros</div>' +
          cartaoMod('_outros', 'Outras partes do sistema', resto.some(function (p) { return p.excecao === 'allow' || (p.excecao !== 'deny' && (p.doPerfil || p.doMinisterio)); }), resto.length + ' parte(s)', resto.map(linhaParte).join(''));
        box.innerHTML = h;
        if (abertoMod === 'gcs') blocoUsuarioGC(box.querySelector('#g2u-gcfm'), x.person_id);
        if (abertoMod === 'ministries' || abertoMod === 'kids') blocoUsuarioMin(box.querySelector('#g2u-minfm'), x.person_id, abertoMod);
        marcarGCLiberado();
      }).catch(function (e) { box.innerHTML = '<div class="g-empty">' + esc(/does not exist|PGRST202|find the function/i.test(String(e && (e.message || e.details))) ? 'Rode o v39_usuarios_modulos.sql no Supabase.' : traduz(e)) + '</div>'; });
    }
    /* USUARIOS-19: sem o GC pelo nível, mas com "Ver o GC" liberado pelo master num GC: o cartão GC fica com ✓ e diz em qual GC */
    function marcarGCLiberado() {
      var hd = box.querySelector('[data-fm="gcs"]'); if (!hd || hd.getAttribute('data-tem') === '1' || !x.person_id) return;
      var gcs = ((G() && G().db().gcs) || []).filter(function (g) { return g && !g.deleted && /^[0-9a-f-]{36}$/i.test(String(g.id || '')); });
      Promise.all(gcs.map(function (g) {
        return rpc('v39_gc_member_access_get', { p_growth_group_id: g.id }).then(function (r) { return { g: g, r: r || {} }; }, function () { return null; });
      })).then(function (res) {
        var lib = res.filter(Boolean).filter(function (z) { return (z.r.pessoas || []).some(function (p) { return p.pessoaId === x.person_id && (p.excecoes || {})['gcs.view'] === 'allow'; }); })
          .map(function (z) { return z.g.nome || 'GC'; });
        var h2 = box.querySelector('[data-fm="gcs"]'); if (!lib.length || !h2 || !h2.children[1]) return;
        var bola = h2.children[0], sub = h2.children[1].children[1];
        bola.style.background = 'var(--g-ink)'; bola.style.color = 'var(--g-surface)'; bola.textContent = '✓';
        if (sub) { sub.style.color = 'var(--g-success)'; sub.textContent = 'tem · liberado pelo master: ' + lib.join(', '); }
        h2.setAttribute('data-tem', '1');
      });
    }
    box.addEventListener('click', function (ev) {
      var a = ev.target.closest && ev.target.closest('[data-fm]');
      if (a) { var c = a.getAttribute('data-fm'); abertoMod = abertoMod === c ? '' : c; return carregarMods(); }
      var b = ev.target.closest && ev.target.closest('[data-fmadd]'); if (!b) return;
      mudarFun(b.getAttribute('data-fmadd'), b.getAttribute('data-liga') === '1', null, b.getAttribute('data-nome'));
    });
    box.addEventListener('change', function (ev) {
      var sel = ev.target; if (!sel.getAttribute('data-mod')) return;
      var mod = sel.getAttribute('data-mod'), atual = sel.getAttribute('data-atual');
      gPedirTexto({ texto: 'Motivo da alteração em "' + nomeModulo(mod) + '":', valor: '', erro: MOTIVO3 }).then(function (m) { if (m === null) { sel.value = atual; return; }   // PROMPT-1
        var seguir = function () {
          sel.disabled = true;
          rpc('v39_set_user_module_access', { p_church_id: igrejaId(), p_user_account_id: id, p_module_code: mod, p_mode: sel.value, p_reason: m.trim() })
            .then(function () { toast('Acesso a ' + nomeModulo(mod) + ' atualizado ✓'); carregarMods(); })
            .catch(function (e) { sel.value = atual; sel.disabled = false; toast(traduz(e), 5000, true); });
        };
        if (sel.value === 'bloquear') confirmarPerdas(mod, seguir, function () { sel.value = atual; }); else seguir();
      });
    });
    /* USUARIOS-7 (JORNADA_1): a jornada (perfil principal) diz o nível e o alcance; as funções e ministérios dizem os módulos.
       Manuais: o master soma ou tira, com motivo (tirar encerra, não apaga). Automáticas: vêm da equipe do ministério ou da
       liderança/supervisão de GC, e saem sozinhas quando a pessoa sai. Sem o JORNADA_1 no banco, o bloco não aparece. */
    /* LV-EXCECAO-1: o Master libera líder/co-líder a executar o Lar de Vida no próprio GC (motivo e validade). Só aparece para o Master
       e quando a pessoa lidera algum GC; o banco (app.v39_lv_excecao_get/set) é quem decide. */
    var excBox = o.querySelector('#g2u-exc');
    function dataBr(d) { return String(d || '').split('-').reverse().join('/'); }
    function pintarExc(r) {
      var gcs = (r && r.gcs) || [];
      if (!gcs.length) { excBox.innerHTML = ''; return; }
      excBox.innerHTML = '<div style="font-weight:700;margin:16px 0 4px">Funções de exceção</div>' +
        '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Executar o Lar de Vida no próprio GC, para quando ainda não há pessoas suficientes. Só o Master altera.</div>' +
        gcs.map(function (g, i) {
          var e = g.excecao;
          return '<div class="g-card" style="padding:12px;margin-bottom:8px"><b>' + esc(g.gc) + '</b> <span style="color:var(--g-muted);font-size:12px">· ' + (g.papel === 'leader' ? 'líder' : 'co-líder') + '</span>' +
            (e ? '<div style="margin:6px 0"><span class="g-badge g-badge--warning">' + (e.vencida ? 'Vencida em ' : 'Ativa até ') + dataBr(e.validoAte) + '</span> ' +
                 '<span class="g-badge g-badge--neutral">' + g.casas + ' casa(s)</span></div><div style="font-size:12.5px;color:var(--g-muted)">' + esc(e.motivo) + '</div>' : '') +
            (e && g.aptos > 0 ? '<div class="g-alert g-alert--info" style="margin-top:8px">O GC agora tem ' + g.aptos + ' discípulo(s) apto(s). Avalie encerrar a exceção.</div>' : '') +
            '<label style="margin-top:8px">Vale até</label><input type="date" data-exc-data="' + i + '" value="' + esc(e && !e.vencida ? e.validoAte : '') + '">' +
            '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:8px"><button class="g-btn g-btn--outline g-btn--sm" data-exc-on="' + i + '">' + (e ? 'Renovar' : 'Liberar Lar de Vida') + '</button>' +
            (e ? '<button class="g-btn g-btn--danger-text g-btn--sm" data-exc-off="' + i + '">Encerrar</button>' : '') + '</div></div>';
        }).join('');
      function gravar(i, ligar) {
        var g = gcs[i], data = excBox.querySelector('[data-exc-data="' + i + '"]').value;
        if (ligar && !data) return toast('Informe até quando vale.');
        gPedirTexto({ texto: (ligar ? 'Motivo da exceção' : 'Motivo para encerrar a exceção') + ' (' + g.gc + '):', valor: '', erro: MOTIVO3 }).then(function (m) {
          if (m === null) return;
          rpc('v39_lv_excecao_set', { p_church_id: igrejaId(), p_user_account_id: id, p_gc_id: g.gcId, p_ligar: ligar, p_valido_ate: ligar ? data : null, p_reason: m.trim() })
            .then(function (x) { toast(ligar ? 'Exceção liberada ✓ Vale no próximo acesso da pessoa.' : 'Exceção encerrada ✓ As casas em andamento continuam com a pessoa.', 5000); pintarExc(x); })
            .catch(function (er) { toast((er && er.message) || 'Não foi possível salvar.', 5000, true); });
        });
      }
      excBox.querySelectorAll('[data-exc-on]').forEach(function (b) { b.addEventListener('click', function () { gravar(+b.getAttribute('data-exc-on'), true); }); });
      excBox.querySelectorAll('[data-exc-off]').forEach(function (b) { b.addEventListener('click', function () { gravar(+b.getAttribute('data-exc-off'), false); }); });
    }
    function carregarExc() {
      rpc('v39_lv_excecao_get', { p_church_id: igrejaId(), p_user_account_id: id }).then(pintarExc).catch(function () { excBox.innerHTML = ''; });   // não-Master ou banco sem a função
    }
    var funBox = o.querySelector('#g2u-fun');
    function carregarFun() {
      rpc('v39_user_functions', { p_church_id: igrejaId(), p_user_account_id: id }).then(function (r) {
        if (!r || !r.ok) { funBox.innerHTML = ''; return; }
        if (Array.isArray(r.ministerios)) return pintarPerfisP2(r);   // USUARIOS-9: banco com PERFIS_2
        var man = r.manuais || [], eq = r.equipe || [], tem = {};
        man.forEach(function (f) { tem[f.code] = true; });
        var chip = function (txt, extra) { return '<span style="display:inline-flex;align-items:center;gap:6px;background:var(--bg);border-radius:14px;padding:4px 10px;margin:0 6px 6px 0;font-size:12.5px">' + txt + (extra || '') + '</span>'; };
        var auto = eq.map(function (v) { return chip(esc(v.name || v.code) + ' <span style="color:var(--g-muted)">· pela equipe</span>'); });
        if (r.gcAuto) auto.unshift(chip('GC e Lar de Vida <span style="color:var(--g-muted)">· lidera ou supervisiona GC</span>'));
        var disp = (r.disponiveis || []).filter(function (f) { return !tem[f.code] && f.code !== 'gc_area' && !soMaster(f.code); });   // USUARIOS-28: Líder de GC só pelo vínculo
        funBox.innerHTML = '<div style="font-weight:700;margin:16px 0 4px">Funções e ministérios</div>' +
          '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">A jornada diz o nível (meu GC, meu setor, a igreja). As funções dizem os módulos. ' +
          'Ex.: Líder com "GC e Lar de Vida" lidera o GC dele; Líder só do Kids (pela equipe) não abre o GC.</div>' +
          (man.length ? man.map(function (f) { return chip(esc(f.name || f.code), soMaster(f.code) ? '' : ' <a href="#" data-tirar="' + esc(f.code) + '" style="color:var(--g-danger);text-decoration:none;font-weight:700" title="Tirar">×</a>'); }).join('') : '') +
          auto.join('') +
          (!man.length && !auto.length ? '<div style="font-size:12.5px;color:var(--g-muted);margin-bottom:6px">Nenhuma função. A pessoa fica só com a jornada.</div>' : '') +
          (disp.length ? '<div style="display:flex;gap:8px;margin-top:4px"><select id="g2u-funsel" style="flex:1;margin:0"><option value="">Somar uma função...</option>' +
            disp.map(function (f) { return '<option value="' + esc(f.code) + '">' + esc(f.name || f.code) + (f.code === 'gc_area' ? ' (liderança do GC)' : '') + '</option>'; }).join('') +
            '</select><button class="g-btn g-btn--outline g-btn--sm" id="g2u-funadd">Somar</button></div>' : '');
        var add = funBox.querySelector('#g2u-funadd');
        if (add) add.addEventListener('click', function () {
          var c = funBox.querySelector('#g2u-funsel').value; if (!c) return toast('Escolha a função.');
          mudarFun(c, true);
        });
      }).catch(function () { funBox.innerHTML = ''; });   // banco sem JORNADA_1: tela como antes
    }
    function mudarFun(code, ligar, minId, rotulo) {
      var p2 = minId !== undefined;   // USUARIOS-9: chamada do bloco Perfis (PERFIS_2)
      gPedirTexto({ texto: (ligar ? (p2 ? 'Motivo para somar o perfil' : 'Motivo para somar a função') : (p2 ? 'Motivo para tirar o perfil' : 'Motivo para tirar a função')) +   // PROMPT-1
        (rotulo ? ' "' + rotulo + '"' : '') + ':', valor: '', erro: MOTIVO3 }).then(function (m) { if (m === null) return; m = m.trim();
        (p2 ? rpc('v39_user_profile_set', { p_church_id: igrejaId(), p_user_account_id: id, p_profile_code: code, p_ministry_id: minId || null, p_ligar: ligar, p_reason: m })
            : rpc('v39_user_function_set', { p_church_id: igrejaId(), p_user_account_id: id, p_profile_code: code, p_ligar: ligar, p_reason: m }))
          .then(function () { toast((ligar ? (p2 ? 'Perfil somado' : 'Função somada') : (p2 ? 'Perfil retirado' : 'Função retirada')) + ' ✓. Vale no próximo acesso da pessoa.', 5000); carregarFun(); carregarMods(); })
          .catch(function (e) { toast(traduz(e), 5000, true); });
      });
    }
    /* USUARIOS-9 (PERFIS_2): nível em cima; perfis com ministério aqui. Automáticos: equipe do ministério e liderança de GC. */
    function pintarPerfisP2(r) {
      var rot = o.querySelector('#g2u-rot'); if (rot) rot.textContent = 'Nível na igreja';
      var man = r.manuais || [], eq = r.equipe || [], mins = r.ministerios || [];
      var disp = (r.disponiveis || []).filter(function (f) { return f.code !== 'gc_area' && !soMaster(f.code); });   // USUARIOS-28 (PERFIS_FIM_B): Líder de GC só pelo vínculo com o GC
      var chip = function (txt, extra) { return '<span style="display:inline-flex;align-items:center;gap:6px;background:var(--bg);border-radius:14px;padding:5px 10px;margin:0 6px 6px 0;font-size:12.5px;max-width:100%">' + txt + (extra || '') + '</span>'; };
      var auto = eq.map(function (v) { return chip(esc(v.name || v.code) + ' <span style="color:var(--g-muted)">· pela equipe</span>'); });
      if (r.gcAuto) auto.unshift(chip('Líder de GC <span style="color:var(--g-muted)">· lidera ou supervisiona GC</span>'));
      funBox.innerHTML = '<div style="font-weight:700;margin:16px 0 4px">Perfis</div>' +
        '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">O nível diz até onde a pessoa enxerga (meu GC, meu setor, a igreja). Os perfis dizem o que ela faz. ' +
        'O acesso de cada ministério vem da equipe (aba Ministérios); Líder de GC vem do vínculo com o GC.</div>' +
        man.map(function (f, i) {
          return chip(esc(f.name || f.code) + (f.ministerioNome ? ' <span style="color:var(--g-muted)">· ' + esc(f.ministerioNome) + '</span>' : ''),
            soMaster(f.code) ? '' : ' <a href="#" data-tirarp="' + i + '" style="color:var(--g-danger);text-decoration:none;font-weight:700;padding:0 2px" title="Tirar">×</a>');
        }).join('') + auto.join('') +
        (!man.length && !auto.length ? '<div style="font-size:12.5px;color:var(--g-muted);margin-bottom:6px">Nenhum perfil. A pessoa fica só com o nível.</div>' : '') +
        (disp.length ? '<div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:4px">' +
          '<select id="g2u-funsel" style="flex:1 1 180px;margin:0"><option value="">Somar um perfil...</option>' +
            disp.map(function (f) { return '<option value="' + esc(f.code) + '" data-esc="' + esc(f.escopo || 'church') + '">' + esc(f.name || f.code) +
              (f.escopo && f.escopo !== 'church' ? ' (' + esc(ESCOPO_TXT[f.escopo] || f.escopo) + ')' : '') + '</option>'; }).join('') + '</select>' +
          '<select id="g2u-funmin" style="flex:1 1 150px;margin:0;display:none"></select>' +
          '<button class="g-btn g-btn--outline g-btn--sm" id="g2u-funadd" style="flex:0 0 auto">Somar</button></div>' +
          '<div id="g2u-fundica" style="font-size:11.5px;color:var(--g-muted);margin-top:4px"></div>' : '');
      var sel = funBox.querySelector('#g2u-funsel'), selM = funBox.querySelector('#g2u-funmin'), dica = funBox.querySelector('#g2u-fundica');
      function escopo() { var op = sel && sel.options[sel.selectedIndex]; return op ? op.getAttribute('data-esc') || 'church' : 'church'; }
      function ajustar() {
        if (!sel) return; var e = escopo(), com = sel.value && (e === 'ministry' || e === 'both');
        selM.style.display = com ? '' : 'none';
        selM.innerHTML = '<option value="">' + (e === 'both' ? 'Igreja toda' : 'Escolha o ministério...') + '</option>' +
          mins.map(function (m) { return '<option value="' + esc(m.id) + '">' + esc(m.nome) + '</option>'; }).join('');
        dica.textContent = !sel.value ? '' : e === 'gc' ? 'Abre a liderança do GC e do Lar de Vida. Quem lidera ou supervisiona GC já tem automaticamente.'
          : e === 'ministry' ? (mins.length ? 'Escolha em qual ministério a pessoa serve com este perfil.' : 'Cadastre um ministério antes (aba Ministérios).')
          : e === 'both' ? 'Pode valer na igreja toda ou só num ministério.' : 'Vale para a igreja toda.';
      }
      if (sel) { sel.addEventListener('change', ajustar); ajustar(); }
      var add = funBox.querySelector('#g2u-funadd');
      if (add) add.addEventListener('click', function () {
        var c = sel.value; if (!c) return toast('Escolha o perfil.');
        var e = escopo(), mid = (e === 'ministry' || e === 'both') ? selM.value : '';
        if (e === 'ministry' && !mid) return toast('Escolha o ministério.');
        var nm = sel.options[sel.selectedIndex].textContent.replace(/ \(.*\)$/, '') + (mid ? ' · ' + selM.options[selM.selectedIndex].textContent : '');
        mudarFun(c, true, mid || null, nm);
      });
      funBox.__man = man;
    }
    funBox.addEventListener('click', function (ev) {
      var p = ev.target.closest('[data-tirarp]');
      if (p) { ev.preventDefault(); var f = (funBox.__man || [])[+p.getAttribute('data-tirarp')]; if (f) mudarFun(f.code, false, f.ministerioId || null, (f.name || f.code) + (f.ministerioNome ? ' · ' + f.ministerioNome : '')); return; }
      var a = ev.target.closest('[data-tirar]'); if (!a) return; ev.preventDefault(); mudarFun(a.getAttribute('data-tirar'), false);
    });
    carregarMods();
    carregarFun();
    carregarExc();
    // USUARIOS-18: o No GC fica dentro do módulo GC da ficha (carregarMods)
  }

  function ehMaster() { var u = cfg().usuario || {}; return String(u.papel || '').toLowerCase() === 'master'; }

  /* ═══════════ HUB "Usuários e acessos" (somente Master) ═══════════ */
  function abrirHub() {
    if (!ehMaster()) return fecharJanela();
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Usuários e acessos</h2><div style="font-size:12.5px;color:var(--g-muted);margin-bottom:12px">Manutenção restrita ao perfil Master.</div>' +
      '<button class="btn ' + (pendentes.length ? 'pr' : 'gh') + '" data-h="ped" style="width:100%">Cadastros aguardando liberação' + (pendentes.length ? ' · ' + pendentes.length : '') + '</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-h="mod" style="width:100%">Módulos e níveis</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-h="usu" style="width:100%">Usuários · perfil, módulos, suspensão</button><div class="gap"></div>' +
      '<button class="g-btn g-btn--outline" data-h="sair" style="width:100%">Fechar</button>');
    o.addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-h]'); if (!b) return;
      var h = b.getAttribute('data-h');
      if (h === 'ped') carregar(true).then(abrirLista); else if (h === 'usu') abrirUsuarios(); else if (h === 'per') abrirPerfis(); else if (h === 'mod') abrirModulosNiveis(); else fecharJanela();
    });
  }

  /* ═══════════ PERFIS: painel por função e módulo ═══════════ */
  /* USUARIOS-6: com o PERFIS_1 no banco, a lista vem de v39_profiles_admin (sistema + visões de ministério/função). */
  var admPerfis = null;
  /* USUARIOS-9: "visão de equipe" é só a do PERFIS_1 (kind ministry/function). Perfil criado pela igreja (kind church) é perfil. */
  function ehVisao(p) { return !!(p && p.tipo && p.tipo !== 'system' && p.tipo !== 'church'); }
  /* USUARIOS-10: o que o nível ou perfil libera pelo vínculo (liderar ou supervisionar GC, setor, equipe do ministério) ou pelo
     nome, além das permissões marcadas. Só informação: não muda acesso. Permissão marcada vale para a igreja toda; o vínculo, só
     para o GC, setor ou ministério da pessoa. */
  var MIN_EQ = 'É dado junto com o ministério e coloca a pessoa na equipe. O que ela vê no ministério vem da equipe: escala, eventos e o que o ministério libera.';
  var VINCULO = {
    volunteer_level: 'Todo usuário tem também o perfil base Voluntário. O resto vem dos perfis (Recepção, Músico, Professor...) e da equipe do ministério.',
    disciple: 'No GC em que participa, segue o bloco "No GC da pessoa" abaixo: por padrão vê o GC e os encontros, faz a chamada e edita o encontro no horário dele. Não abre encontro, não muda a situação das pessoas, não altera nem exclui o GC e não vê dízimos, a não ser que seja liberado para ele na ficha (Usuários › "No GC"). Pelo nível: lista de pessoas da igreja.',
    leader: 'Pelo nível: lista de pessoas da igreja. Quem lidera um GC recebe também o perfil Líder de GC (encontros, chamada, membros e Lar de Vida do GC dele).',
    supervisor: 'GCs do setor que supervisiona: vê e acompanha os GCs, coloca a pessoa no GC e cuida da fila do encaminhamento (liberar, devolver, reencaminhar). Pelo nível: lista de pessoas da igreja.',
    pastor: 'Além das permissões marcadas, o nível Pastor libera pelo nome as regras de liderança da igreja toda: GCs e setores, fila do encaminhamento, Lar de Vida e aprovação de acessos.',
    gc_area: 'Entra sozinho para quem lidera ou supervisiona um GC. No GC segue o bloco "No GC da pessoa" abaixo (liderança): encontros, chamada, valores, situação das pessoas e dados do GC; libera a casa no Lar de Vida das pessoas do GC. GCs do setor que supervisiona: o mesmo, mais a fila do encaminhamento e encerrar ou reativar o GC. Criar GC: supervisor, pastor e master; encerrar ou reativar: supervisor do setor, pastor e master; excluir: só o master.',
    ministry_leader: 'Líder do ministério na equipe: monta a equipe, as funções, os eventos e a escala, e dá os perfis da equipe. ' + MIN_EQ,
    musician: MIN_EQ, teacher: MIN_EQ, media: MIN_EQ, intercession: MIN_EQ,
    volunteer: 'Pelo nome: ver cultos, presença no culto e consentimento no cadastro. Na equipe de um ministério, o que vê vem do ministério.',
    secretary: 'Pelo nome: cultos e eventos (criar e presença), consentimentos, jornada, treinamentos, alterar cadastro de pessoas e pedir despesa.',
    treasury: 'Pelo nome: operar a tesouraria, pedir despesas e acompanhar o fluxo financeiro.'
  };
  function cartaoPerfil(p, i) {
    var cad = p.cadastro, equipe = ehVisao(p), vin = !equipe && VINCULO[p.code], np = +(p.permissoes || 0);
    var sub = p.code === 'master' ? 'acesso total · não editável'
      : (equipe ? (p.funcao ? 'Função ' + esc(p.funcao) + ' · ' : 'Toda a equipe · ') + esc(p.ministerio || '') + ' · ' : '') +
        (p.grupo === 'funcao' && p.escopo ? esc(ESCOPO_TXT[p.escopo] || p.escopo) + (p.tipo === 'church' ? ' · criado pela igreja' : '') + ' · ' : '') +
        (p.pessoas || 0) + ' pessoa(s) · ' + (vin && !np ? '<b style="color:var(--pri)">acesso pelo vínculo</b>' : np + ' permissão(ões)' + (vin ? ' · <b style="color:var(--pri)">+ vínculo</b>' : '')) + (cad && cad.mostrar ? ' · <b style="color:var(--g-success-ink)">no cadastro</b>' : '') +
        (p.ativo === false ? ' · <b style="color:var(--g-danger)">inativo</b>' : '');
    return '<button type="button" class="g-list__item' + (p.ativo === false ? ' is-muted' : '') + '" data-p="' + i + '" style="margin-bottom:8px"><span class="g-list__body"><span class="g-list__title" style="display:block;font-weight:600">' + esc(nomePerfil(p)) + '</span>' +
      '<span class="g-list__meta">' + sub + '</span></span>' + CHEV + '</button>';
  }
  function abrirPerfis() {
    /* USUARIOS-28 (PERFIS_FIM_B): a tela Níveis e perfis saiu; o banco recusa alterar perfil por ela. Níveis e adicionais: Módulos e níveis */
    toast('A tela Níveis e perfis saiu: níveis e módulos adicionais ficam em Módulos e níveis.', 4500);
    return abrirModulosNiveis();
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Perfis</h2><div style="font-size:12.5px;color:var(--g-muted);margin-bottom:10px">Escolha a função para ver e ajustar o que ela pode fazer em cada módulo. A alteração vale para todas as pessoas com esse perfil.</div>' +
      '<div id="g2p-lista"><div class="g-empty">Carregando...</div></div><button class="g-btn g-btn--outline" id="g2p-voltar" style="width:100%;margin-top:8px">Voltar</button>');
    o.querySelector('#g2p-voltar').addEventListener('click', abrirHub);
    var alvo = o.querySelector('#g2p-lista');
    rpc('v39_profiles_admin', { p_church_id: igrejaId() }).then(function (adm) {
      admPerfis = adm || { perfis: [], ministerios: [] };
      var ps = admPerfis.perfis || [], sis = [], eq = [];
      if (ps.some(function (p) { return p.grupo; })) {   // USUARIOS-9: banco com PERFIS_2
        var niv = [], prf = [];
        ps.forEach(function (p, i) {
          if (!ehVisao(p) && p.tipo !== 'church' && ADIC_CODES.indexOf(p.code) >= 0) return;   // USUARIOS-24: estão em Módulos e níveis › Módulos adicionais
          (ehVisao(p) ? eq : (p.grupo === 'jornada' || p.code === 'master') ? niv : prf).push(cartaoPerfil(p, i));
        });
        alvo.innerHTML = '<div style="font-weight:700;margin:4px 0 2px">Níveis</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Um por pessoa: até onde ela enxerga na igreja (Voluntário → Discípulo → Líder → Supervisor → Pastor).</div>' +
          (niv.join('') || '<div class="g-empty">Nenhum nível.</div>') +
          '<div style="font-weight:700;margin:14px 0 2px">Perfis</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">O que a pessoa faz. Pode ter vários. Perfil de ministério (Músico, Professor...) é dado junto com o ministério, na ficha do usuário ou na liberação, e coloca a pessoa na equipe. Secretaria, Tesouraria e Profissional de saúde ficam em Módulos e níveis › Módulos adicionais.</div>' +
          (prf.join('') || '<div class="g-empty">Nenhum perfil.</div>') +
          (eq.length ? '<div style="font-weight:700;margin:16px 0 2px">Visões antigas por ministério</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Do modelo anterior (vale para a equipe do ministério). As sem permissão foram inativadas; use perfil + ministério.</div>' + eq.join('') : '');
        alvo.addEventListener('click', function (ev) { var c = ev.target.closest('[data-p]'); if (c) abrirPerfil(ps[+c.getAttribute('data-p')]); });
        return;
      }
      ps.forEach(function (p, i) { (p.tipo && p.tipo !== 'system' ? eq : sis).push(cartaoPerfil(p, i)); });
      alvo.innerHTML = '<div style="font-weight:700;margin:4px 0 6px">Perfis do sistema</div>' + (sis.join('') || '<div class="g-empty">Nenhum perfil.</div>') +
        '<div style="font-weight:700;margin:14px 0 2px">Ministérios e funções</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">A visão vale para quem está na equipe do ministério (ou tem a função na equipe). Quem coloca na equipe é o líder do ministério; o que a equipe vê, você define aqui.</div>' +
        (eq.join('') || '<div class="g-empty">Nenhuma visão criada.</div>') +
        '<button class="g-btn g-btn--primary" id="g2p-nova" style="width:100%;margin-top:4px">+ Nova visão de ministério ou função</button>';
      alvo.querySelector('#g2p-nova').addEventListener('click', abrirNovaVisao);
      alvo.addEventListener('click', function (ev) { var c = ev.target.closest('[data-p]'); if (c) abrirPerfil(ps[+c.getAttribute('data-p')]); });
    }).catch(function (e) {
      if (!/PGRST202|find the function|does not exist/i.test(String(e && (e.message || e.details || e.code)))) { alvo.innerHTML = '<div class="g-empty">' + esc(traduz(e)) + '</div>'; return; }
      admPerfis = null; perfisAntigo(alvo);   // banco sem PERFIS_1: lista de antes
    });
  }
  function perfisAntigo(alvo) {
    rpc('v39_list_access_profiles', {}).then(function (l) {
      var ps = lista(l);
      alvo.innerHTML = ps.map(function (p, i) {
        return '<div class="g-card" data-p="' + i + '" style="margin-bottom:8px;cursor:pointer;display:flex;align-items:center;gap:10px"><div style="flex:1"><b>' + esc(nomePerfil(p)) + '</b>' +
          (p.code === 'master' ? '<div style="font-size:12px;color:var(--g-muted)">acesso total · não editável</div>' : '') + '</div><div style="color:var(--g-muted)">›</div></div>';
      }).join('') || '<div class="g-empty">Nenhum perfil encontrado.</div>';
      alvo.addEventListener('click', function (ev) { var c = ev.target.closest('[data-p]'); if (c) abrirPerfil(ps[+c.getAttribute('data-p')]); });
    }).catch(function (e) { alvo.innerHTML = '<div class="g-empty">' + esc(traduz(e)) + '</div>'; });
  }
  /* ── USUARIOS-14 (GC_PERM_1C): módulo GC dentro das telas de Configurações ──
     O banco decide tudo (private.v39_gc_pode). Aqui só mostra e grava, sempre com motivo. */
  var GC_PAPEL = { gc_area: 'lideranca', disciple: 'participante' };
  var GC_ORDEM = ['gcs.view', 'gcs.meetings.view', 'gcs.attendance.manage', 'gcs.meetings.update', 'gcs.assignments.manage', 'gcs.meetings.create',
    'gcs.manage_memberships', 'gcs.financial.report', 'gcs.update', 'gcs.create', 'gcs.status', 'gcs.delete'];
  function ordemGC(a, b) { return GC_ORDEM.indexOf(a.code) - GC_ORDEM.indexOf(b.code); }
  function pedirMotivo(txt) {   // PROMPT-1: devolve Promise<string|null> (null = cancelou)
    return gPedirTexto({ texto: txt + '\n\nMotivo (obrigatório):', valor: '', erro: MOTIVO3 }).then(function (m) { return m === null ? null : m.trim(); });
  }
  function recarregarAcessoGC() {   // o app relê as permissões do GC (app.js: ACESSO_GC / carregarAcessoGC)
    try { if (typeof ACESSO_GC === 'object' && typeof carregarAcessoGC === 'function') Object.keys(ACESSO_GC).forEach(function (k) { carregarAcessoGC(k, true); }); } catch (e) {}
  }
  /* Perfis › Líder de GC (liderança) e Perfis › Discípulo (participante): padrão do módulo GC, para todos os GCs da igreja. */
  function blocoPadraoGC(alvo, papel, codePerfil) {
    if (!alvo) return;
    var lid = papel === 'lideranca';
    alvo.innerHTML = '<div class="g-card" style="margin-bottom:10px"><div class="g-empty">Carregando o GC...</div></div>';
    rpc('v39_gc_role_defaults_get', { p_church_id: igrejaId() }).then(function (l) {
      l = lista(l).sort(ordemGC);
      alvo.innerHTML = '<details class="g-card" open style="margin-bottom:10px;padding:10px 12px;border-left:4px solid var(--g-success)"><summary style="cursor:pointer;font-weight:700">No GC da pessoa</summary>' +
        '<div style="font-size:12px;color:var(--g-muted);margin:6px 0 4px;line-height:1.5">' +
        (lid ? 'Vale para quem lidera um GC (líder e co-líder) e para o supervisor do setor, só nos GCs deles.'
             : 'Vale para todo participante de GC (Discípulo ou Voluntário), só no GC em que participa.') +
        ' A mudança vale para todos os GCs da igreja. Para uma pessoa só, use a ficha dela: Usuários › "No GC".</div>' +
        l.map(function (p) {
          var trava = p.critica || p.code === 'gcs.assignments.manage';
          var obs = p.code === 'gcs.assignments.manage' ? 'Segue "Editar o encontro".' : p.critica ? 'Não se libera por aqui.' : '';
          return '<label style="display:flex;gap:10px;align-items:flex-start;padding:7px 0;border-top:1px solid var(--g-line);font-weight:500;cursor:' + (trava ? 'default' : 'pointer') + '">' +
            '<input type="checkbox" data-gcd="' + esc(p.code) + '"' + (p[papel] ? ' checked' : '') + (trava ? ' disabled' : '') + ' style="width:auto;margin-top:3px">' +
            '<span style="flex:1;font-size:13.5px">' + esc(p.nome) + mnSemEf(p.code) + (p.ajustado ? ' <span style="font-size:11px;color:var(--g-warning-ink);font-weight:700">· ajustado nesta igreja</span>' : '') +
            '<br><span style="font-size:12px;color:var(--g-muted)">' + esc(p.descricao || '') + (obs ? ' ' + obs : '') + '</span></span></label>';
        }).join('') +
        '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px;line-height:1.5">Master pode tudo em todos os GCs. Pastor também, menos excluir o GC.</div></details>';
      alvo.querySelector('details').addEventListener('change', function (ev) {
        var c = ev.target.closest && ev.target.closest('input[data-gcd]'); if (!c) return;
        var code = c.getAttribute('data-gcd'), p = l.filter(function (x) { return x.code === code; })[0] || {};
        return pedirMotivo((c.checked ? 'Ligar' : 'Desligar') + ' "' + (p.nome || code) + '" para ' + (lid ? 'a liderança' : 'os participantes') + ' de todos os GCs.').then(function (m) {   // PROMPT-1
          if (!m) { c.checked = !c.checked; return; }
          c.disabled = true;
          rpc('v39_gc_role_defaults_set', { p_church_id: igrejaId(), p_role: papel, p_permission_code: code, p_allowed: c.checked, p_reason: m })
            .then(function () { toast('Padrão do GC atualizado ✓'); recarregarAcessoGC(); blocoPadraoGC(alvo, papel, codePerfil); })
            .catch(function (e) { c.checked = !c.checked; c.disabled = false; toast(traduz(e), 5000, true); });
        });
      });
    }).catch(function (e) { alvo.innerHTML = '<div class="g-card" style="margin-bottom:10px;font-size:12.5px;color:var(--g-muted)">No GC da pessoa: ' + esc(traduz(e)) + '</div>'; });
  }
  /* Usuários › ficha: o que a pessoa faz em cada GC em que participa (exceção só dela, só naquele GC). */
  var OP_GC = { padrao: 'Padrão do GC', liberar: 'Liberado', bloquear: 'Bloqueado' };
  function blocoUsuarioGC(alvo, pessoaId) {
    if (!alvo) return;
    var cab = '<div style="font-weight:700;margin:16px 0 4px">No GC</div><div style="font-size:12px;color:var(--g-muted);margin-bottom:6px;line-height:1.5">O que esta pessoa faz no GC em que participa. ' +
      '"Padrão do GC" segue Perfis › Discípulo. "Liberado" ou "Bloqueado" valem só para ela e só naquele GC. A liderança do GC segue Perfis › Líder de GC.</div>';
    var gcs = ((G() && G().db().gcs) || []).filter(function (g) { return g && !g.deleted && /^[0-9a-f-]{36}$/i.test(String(g.id || '')); });
    if (!pessoaId || !gcs.length) { alvo.innerHTML = ''; return; }
    alvo.innerHTML = cab + '<div class="g-empty">Carregando...</div>';
    Promise.all(gcs.map(function (g) {
      return rpc('v39_gc_member_access_get', { p_growth_group_id: g.id }).then(function (r) { return { g: g, r: r || {} }; }, function () { return null; });
    })).then(function (res) {
      var meus = res.filter(Boolean).map(function (z) {
        var ps = (z.r.pessoas || []).filter(function (p) { return p.pessoaId === pessoaId; })[0];
        // ACESSO_MOD_1: sem o GC no nivel (Voluntario), o master libera 'Ver o GC' por pessoa
        return { g: z.g, perms: (z.r.permissoes || []).filter(function (p) { return p.delegavel || (p.code === 'gcs.view' && ps && ps.gcPeloNivel === false); }), ps: ps };
      }).filter(function (z) { return z.ps; });
      if (!meus.length) { alvo.innerHTML = cab + '<div class="g-empty" style="padding:8px">Não participa de GC como participante.</div>'; return; }
      alvo.innerHTML = cab + meus.map(function (z) {
        return '<div class="g-card" style="margin-bottom:8px;padding:10px 12px"><b>' + esc(z.g.nome || 'GC') + '</b>' +
          (!z.ps.temAcesso ? '<div style="font-size:12px;color:var(--g-muted);margin-top:2px">Sem acesso ativo ao app nesta igreja.</div>' :
          ((z.ps.gcPeloNivel === false && (z.ps.excecoes || {})['gcs.view'] !== 'allow') ? '<div style="font-size:12px;color:var(--g-warning-ink);margin-top:4px">O nível Voluntário não tem o GC: a pessoa não vê este GC. Para liberar, escolha "Liberado" em "Ver o GC".</div>' : '') +
          z.perms.map(function (p) {
            var ex = (z.ps.excecoes || {})[p.code], atual = ex === 'allow' ? 'liberar' : ex === 'deny' ? 'bloquear' : 'padrao';
            var semGC = z.ps.gcPeloNivel === false && (z.ps.excecoes || {})['gcs.view'] !== 'allow';   // USUARIOS-16 (ACESSO_MOD_1)
            var padraoPode = !!p.padrao && !(semGC && p.code !== 'gcs.view') && !(z.ps.gcPeloNivel === false && p.code === 'gcs.view');
            var pode = atual === 'liberar' ? !(semGC && p.code !== 'gcs.view') : atual === 'bloquear' ? false : padraoPode;
            return '<div style="display:flex;align-items:center;gap:8px;padding:8px 0;border-top:1px solid var(--g-line)">' +
              '<span style="width:9px;height:9px;border-radius:50%;flex:0 0 9px;background:' + (pode ? 'var(--g-success)' : 'var(--g-line-strong)') + '"></span>' +
              '<div style="flex:1;min-width:0;font-size:13.5px">' + esc(p.nome) + mnSemEf(p.code) + '<div style="font-size:11.5px;color:var(--g-muted)">' + esc(p.descricao || '') + '</div>' +
              '<div style="font-size:11.5px;color:' + (pode ? 'var(--g-success)' : 'var(--g-muted)') + '">' + (pode ? 'pode' : 'não pode') + (atual === 'padrao' ? (z.ps.gcPeloNivel === false && !padraoPode && p.padrao ? ' · o nível Voluntário não tem o GC' : ' · padrão do GC') : ' · só para esta pessoa') + '</div></div>' +
              '<select data-gcu="' + esc(z.g.id) + '|' + esc(p.code) + '" data-atual="' + atual + '" style="width:auto;max-width:150px;margin:0">' +
              Object.keys(OP_GC).map(function (k) { return '<option value="' + k + '"' + (k === atual ? ' selected' : '') + '>' + OP_GC[k] + (k === 'padrao' ? ' (' + (padraoPode ? 'pode' : 'não pode') + ')' : '') + '</option>'; }).join('') +
              '</select></div>';
          }).join('')) + '</div>';
      }).join('');
      alvo.onchange = function (ev) {
        var s = ev.target.closest && ev.target.closest('select[data-gcu]'); if (!s) return;
        var par = s.getAttribute('data-gcu').split('|'), z = meus.filter(function (y) { return y.g.id === par[0]; })[0] || {};
        var p = (z.perms || []).filter(function (y) { return y.code === par[1]; })[0] || {};
        return pedirMotivo((s.value === 'padrao' ? 'Voltar ao padrão' : OP_GC[s.value]) + ': "' + (p.nome || par[1]) + '" no GC ' + ((z.g && z.g.nome) || '') + '.').then(function (m) {   // PROMPT-1
          if (!m) { s.value = s.getAttribute('data-atual'); return; }
          s.disabled = true;
          rpc('v39_gc_member_access_set', { p_growth_group_id: par[0], p_person_id: pessoaId, p_permission_code: par[1], p_mode: s.value, p_reason: m })
            .then(function () { toast('Acesso no GC atualizado ✓'); blocoUsuarioGC(alvo, pessoaId); })
            .catch(function (e) { s.value = s.getAttribute('data-atual'); s.disabled = false; toast(traduz(e), 5000, true); });
        });
      };
    });
  }
  /* USUARIOS-21 (MIN_PERM_1): Usuários › ficha: o que a pessoa faz em cada equipe em que está (exceção só dela, só naquele ministério).
     Sem o MIN_PERM_1 no banco, o bloco não aparece. */
  var OP_MIN = { padrao: 'Padrão da equipe', liberar: 'Liberado', bloquear: 'Bloqueado' };
  function blocoUsuarioMin(alvo, pessoaId, mod) {
    if (!alvo || !pessoaId) return;
    var cab = '<div style="font-weight:700;margin:12px 0 4px">' + (mod === 'kids' ? 'Na equipe do Kids' : 'Nas equipes dos ministérios') + '</div>' +
      '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px;line-height:1.5">"Padrão da equipe" segue Módulos e níveis › ' + (mod === 'kids' ? 'Kids' : 'Ministérios') + ' (voluntário ou líder). "Liberado" ou "Bloqueado" valem só para esta pessoa e só naquele ministério.</div>';
    alvo.innerHTML = cab + '<div class="g-empty">Carregando...</div>';
    rpc('v39_min_list', { p_church_id: igrejaId() }).then(function (l) {
      var mins = lista(l).filter(function (m) { return m && m.id && m.status !== 'closed' && (mod !== 'kids' || m.tipo === 'kids'); });
      return Promise.all(mins.map(function (m) {
        return rpc('v39_min_member_access_get', { p_church_id: igrejaId(), p_ministry_id: m.id }).then(function (r) { return { m: m, r: r || {} }; }, function (e) { return { m: m, erro: e }; });
      }));
    }).then(function (res) {
      if (res.length && res.every(function (z) { return z.erro && /PGRST202|find the function|does not exist/i.test(String(z.erro.message || z.erro.details || z.erro)); })) { alvo.innerHTML = ''; return; }
      var meus = res.filter(function (z) { return !z.erro; }).map(function (z) {
        return { m: z.m, ps: (z.r.pessoas || []).filter(function (p) { return p.pessoaId === pessoaId; })[0], fs: (z.r.funcoes || []).filter(function (f) { return f.modulo === mod; }) };
      }).filter(function (z) { return z.ps; });
      if (!meus.length) { alvo.innerHTML = cab + '<div class="g-empty" style="padding:8px">' + (mod === 'kids' ? 'Não está na equipe do Kids.' : 'Não está em nenhuma equipe de ministério.') + '</div>'; return; }
      alvo.innerHTML = cab + meus.map(function (z) {
        return '<div class="g-card" style="margin-bottom:8px;padding:10px 12px"><b>' + esc(z.m.nome || 'Ministério') + '</b> <span style="font-size:12px;color:var(--g-muted)">· ' + (z.ps.papel === 'lider' ? 'líder' : 'voluntário') + '</span>' +
          (!z.ps.temAcesso ? '<div style="font-size:12px;color:var(--g-muted);margin-top:2px">Sem acesso ativo ao app nesta igreja.</div>' :
          z.fs.map(function (p) {
            var ex = (z.ps.excecoes || {})[p.code], atual = ex === 'allow' ? 'liberar' : ex === 'deny' ? 'bloquear' : 'padrao';
            var padraoPode = !!p[z.ps.papel], pode = atual === 'liberar' ? true : atual === 'bloquear' ? false : padraoPode;
            return '<div style="display:flex;align-items:center;gap:8px;padding:8px 0;border-top:1px solid var(--g-line)">' +
              '<span style="width:9px;height:9px;border-radius:50%;flex:0 0 9px;background:' + (pode ? 'var(--g-success)' : 'var(--g-line-strong)') + '"></span>' +
              '<div style="flex:1;min-width:0;font-size:13.5px">' + esc(nomeMin(p)) + '<div style="font-size:11.5px;color:' + (pode ? 'var(--g-success)' : 'var(--g-muted)') + '">' + (pode ? 'pode' : 'não pode') + (atual === 'padrao' ? ' · padrão da equipe' : ' · só para esta pessoa') + '</div></div>' +
              '<select data-minu="' + esc(z.m.id) + '|' + esc(p.code) + '" data-atual="' + atual + '" style="width:auto;max-width:150px;margin:0">' +
              Object.keys(OP_MIN).map(function (k) { return '<option value="' + k + '"' + (k === atual ? ' selected' : '') + '>' + OP_MIN[k] + (k === 'padrao' ? ' (' + (padraoPode ? 'pode' : 'não pode') + ')' : '') + '</option>'; }).join('') +
              '</select></div>';
          }).join('')) + '</div>';
      }).join('');
      alvo.onchange = function (ev) {
        var s = ev.target.closest && ev.target.closest('select[data-minu]'); if (!s) return;
        var par = s.getAttribute('data-minu').split('|'), z = meus.filter(function (y) { return y.m.id === par[0]; })[0] || {};
        var p = (z.fs || []).filter(function (y) { return y.code === par[1]; })[0] || {};
        return pedirMotivo((s.value === 'padrao' ? 'Voltar ao padrão' : OP_MIN[s.value]) + ': "' + nomeMin(p) + '" no ministério ' + ((z.m && z.m.nome) || '') + '.').then(function (mo) {   // PROMPT-1
          if (!mo) { s.value = s.getAttribute('data-atual'); return; }
          s.disabled = true;
          rpc('v39_min_member_access_set', { p_church_id: igrejaId(), p_ministry_id: par[0], p_person_id: pessoaId, p_permission_code: par[1], p_mode: s.value, p_reason: mo })
            .then(function () { toast('Acesso no ministério atualizado ✓'); blocoUsuarioMin(alvo, pessoaId, mod); })
            .catch(function (e) { s.value = s.getAttribute('data-atual'); s.disabled = false; toast(traduz(e), 5000, true); });
        });
      };
    }).catch(function (e) { alvo.innerHTML = cab + '<div class="g-empty" style="padding:8px">' + esc(traduz(e)) + '</div>'; });
  }
  function abrirPerfil(perf) {
    var equipe = ehVisao(perf), comAdm = !!admPerfis && perf.code !== 'master';
    var proprio = perf.tipo === 'church', ehPerfP2 = perf.grupo === 'funcao';   // USUARIOS-9 (PERFIS_2)
    var cad = perf.cadastro || {};
    var blocoCad = !comAdm || perf.grupo !== 'jornada' ? '' :   // USUARIOS-24 (CADASTRO_2): o ajuste mudou para Cadastro de novos usuários
      '<div class="g-card" style="margin-bottom:10px;padding:10px 12px;display:flex;align-items:center;gap:10px"><div style="flex:1"><b>No cadastro</b> ' +
        '<span style="font-size:12px;color:' + (cad.mostrar ? 'var(--g-success)' : 'var(--g-muted)') + '">· ' + (cad.mostrar ? 'aparece como "' + esc(cad.rotulo || nomePerfil(perf)) + '"' : 'não aparece') + '</span>' +
        '<div style="font-size:11.5px;color:var(--g-muted)">Ajuste em Cadastro de novos usuários.</div></div>' +
        '<button type="button" class="g-btn g-btn--outline g-btn--sm" id="g2c-ir" style="width:auto">Abrir ›</button></div>';
    var blocoEq = !(comAdm && (equipe || proprio)) ? '' :
      '<details class="g-card" style="margin-bottom:10px;padding:10px 12px"><summary style="cursor:pointer;font-weight:700">' + (proprio ? 'Nome, alcance e situação' : 'Nome e situação') + '</summary>' +
        (proprio ? '<label>Alcance</label><select id="g2e-esc">' + ['church', 'ministry', 'both'].map(function (k) { return '<option value="' + k + '"' + (perf.escopo === k ? ' selected' : '') + '>' + ESCOPO_TXT[k] + '</option>'; }).join('') + '</select>' : '') +
        '<label>' + (proprio ? 'Nome do perfil' : 'Nome da visão') + '</label><input id="g2e-nome" maxlength="80" value="' + esc(perf.name || '') + '">' +
        '<label>Descrição (opcional)</label><input id="g2e-desc" maxlength="300" value="' + esc(perf.descricao || '') + '">' +
        '<div style="display:flex;gap:8px;margin-top:10px"><button class="g-btn g-btn--primary g-btn--sm" id="g2e-salvar" style="flex:1">Salvar nome</button>' +
        '<button class="g-btn ' + (perf.ativo === false ? 'g-btn--primary' : 'g-btn--danger') + ' g-btn--sm" id="g2e-ativo" style="flex:1">' + (perf.ativo === false ? 'Reativar' : 'Inativar') + '</button></div></details>';
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">' + esc(nomePerfil(perf)) + '</h2><div id="g2p-info" style="font-size:12.5px;color:var(--g-muted);margin-bottom:10px"></div>' +
      (equipe ? '<div style="background:var(--g-warning-soft);border-left:4px solid var(--g-warning);border-radius:8px;padding:8px 10px;margin-bottom:10px;font-size:12.5px">Vale para ' +
        (perf.funcao ? 'quem tem a função <b>' + esc(perf.funcao) + '</b>' : 'toda a equipe') + ' no ministério <b>' + esc(perf.ministerio || '') + '</b>' +
        (perf.funcao ? '' : ' (e para o líder e o auxiliar do ministério)') + '. Administração (usuários, segurança, senhas e auditoria) não pode ser dada aqui.</div>' : '') +
      (ehPerfP2 && (perf.escopo === 'ministry' || perf.escopo === 'both') ? '<div style="background:var(--bg);border-radius:8px;padding:8px 10px;margin-bottom:10px;font-size:12.5px">Perfil ' +
        (perf.escopo === 'ministry' ? 'de ministério: é dado junto com o ministério e coloca a pessoa na equipe.' : 'que vale na igreja toda ou num ministério.') +
        ' O que a equipe do ministério vê continua vindo do ministério; o que você marcar aqui vale para quem tem o perfil.</div>' : '') +
      (!equipe && VINCULO[perf.code] ? '<div style="background:var(--g-cloud);border-left:4px solid var(--pri);border-radius:8px;padding:8px 10px;margin-bottom:10px;font-size:12.5px">' +
        '<b>Acesso pelo vínculo</b><br>' + esc(VINCULO[perf.code]) +
        '<div style="color:var(--g-muted);margin-top:4px">Isso já funciona sem marcar nada abaixo. As permissões marcadas abaixo valem para a igreja toda (todos os GCs e ministérios); por isso o acesso de liderança fica no vínculo.</div></div>' : '') +
      blocoEq + blocoCad +
      '<div id="g2p-gc"></div>' +   // USUARIOS-14: padrão do módulo GC (Líder de GC e Discípulo)
      '<div id="g2p-mods"><div class="g-empty">Carregando...</div></div>' +
      '<div style="position:sticky;bottom:0;background:var(--bg);padding-top:8px"><button class="g-btn g-btn--primary" id="g2p-salvar" style="width:100%;display:none">Salvar alterações</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2p-voltar" style="width:100%">Voltar</button></div>');
    o.querySelector('#g2p-voltar').addEventListener('click', abrirPerfis);
    var box = o.querySelector('#g2p-mods'), salvar = o.querySelector('#g2p-salvar'), orig = {}, travado = false;
    function mudancas() { var l = []; box.querySelectorAll('input[data-perm]').forEach(function (c) { var k = c.getAttribute('data-perm'); if (c.checked !== orig[k]) l.push({ code: k, liberada: c.checked }); }); return l; }
    function atualizar() {
      box.querySelectorAll('[data-modbox]').forEach(function (g) {
        var cs = g.querySelectorAll('input[data-perm]'), n = 0; cs.forEach(function (c) { if (c.checked) n++; });
        var t = g.querySelector('[data-cont]'); t.textContent = n + '/' + cs.length;
        t.style.background = n === 0 ? 'var(--g-muted)' : n === cs.length ? 'var(--g-success)' : 'var(--g-warning-ink)'; t.style.color = n === 0 ? 'var(--g-muted)' : 'var(--g-on-ink)';
      });
      var m = mudancas().length; salvar.style.display = m && !travado ? '' : 'none'; salvar.textContent = 'Salvar ' + m + ' alteração(ões)';
    }
    function carregarPerfil() {
      // USUARIOS-23 (ADIC_1): Secretaria, Tesouraria e Profissional de saúde se ajustam por igreja em Módulos e níveis; aqui ficam só para leitura
      var pAdic = ADIC_CODES.indexOf(perf.code) >= 0 && perf.tipo !== 'church'
        ? rpc('v39_addon_functions_get', { p_church_id: igrejaId(), p_code: perf.code }).then(function (r) { return r && Array.isArray(r.funcoes) ? r : null; }, function () { return null; })
        : Promise.resolve(null);
      Promise.all([rpc('v39_profile_permissions', { p_church_id: igrejaId(), p_profile_code: perf.code }), pAdic, CAT ? null : catCarregar()]).then(function (xs) {
        var r = xs[0], ad = xs[1];
        if (ad) {
          var porCod = {}; (ad.funcoes || []).forEach(function (f) { porCod[f.code] = f; });
          (r.permissoes || []).forEach(function (x) { if (porCod[x.code]) x.liberada = !!porCod[x.code].liberada; });
          var av = o.querySelector('#g2p-adic');
          if (!av) {
            av = document.createElement('div'); av.id = 'g2p-adic';
            av.style.cssText = 'background:var(--g-cloud);border-left:4px solid var(--pri);border-radius:8px;padding:8px 10px;margin-bottom:10px;font-size:12.5px';
            av.innerHTML = '<b>Módulo adicional</b><br>O que este módulo libera agora se ajusta por igreja em <b>Módulos e níveis › Módulos adicionais</b>. Aqui fica só para consulta (já com os ajustes desta igreja).' +
              '<button type="button" class="g-btn g-btn--primary g-btn--sm" id="g2p-irmn" style="width:100%;margin-top:8px">Abrir em Módulos e níveis ›</button>';
            box.parentNode.insertBefore(av, box);
            av.querySelector('#g2p-irmn').addEventListener('click', function () { MN.aba = 'mod'; MN.aberto = perf.code; MN.adic = {}; abrirModulosNiveis(); });
          }
        }
        travado = !!r.bloqueado || !!ad; orig = {};
        o.querySelector('#g2p-info').textContent = (r.usuarios || 0) + (equipe ? ' pessoa(s) da equipe com esta visão' : ' pessoa(s) com este perfil nesta igreja') + (r.bloqueado ? ' · o perfil Master tem acesso total e não pode ser alterado' : ad ? ' · só consulta' : '');
        var grupos = {}; (r.permissoes || []).forEach(function (x) { (grupos[x.modulo] = grupos[x.modulo] || []).push(x); orig[x.code] = !!x.liberada; });
        box.innerHTML = Object.keys(grupos).sort(function (a, b) { return nomeModulo(a).localeCompare(nomeModulo(b), 'pt-BR'); }).map(function (m) {
          return '<details data-modbox class="g-card" style="margin-bottom:8px;padding:10px 12px"><summary style="display:flex;align-items:center;gap:10px;cursor:pointer;list-style:none">' +
            '<b style="flex:1">' + esc(nomeModulo(m)) + '</b><span data-cont style="border-radius:999px;padding:2px 9px;font-size:12px;font-weight:700"></span>' +
            (travado ? '' : '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-tudo="' + esc(m) + '" style="width:auto">Tudo / nada</button>') + '</summary>' +
            (m === 'gcs' && !travado ? '<div style="font-size:12px;color:var(--g-warning-ink);background:var(--g-warning-soft);border-radius:8px;padding:6px 8px;margin:6px 0">Marcar aqui só mostra a aba GCs no menu. ' +
              'O que a pessoa faz dentro do GC dela vem de Perfis › Líder de GC e Perfis › Discípulo (bloco "No GC da pessoa").</div>' : '') +   // USUARIOS-14
            grupos[m].map(function (x) {
              return '<label style="display:flex;gap:10px;align-items:flex-start;padding:7px 0;border-top:1px solid var(--g-line);font-weight:500;cursor:pointer">' +
                '<input type="checkbox" data-perm="' + esc(x.code) + '"' + (x.liberada ? ' checked' : '') + (travado ? ' disabled' : '') + ' style="width:auto;margin-top:3px">' +
                '<span style="flex:1;font-size:13.5px">' + esc(x.nome) + mnSemEf(x.code) + (x.descricao ? '<br><span style="font-size:12px;color:var(--g-muted)">' + esc(x.descricao) + '</span>' : '') +
                (/high|alta|sens|crit/i.test(x.sensibilidade) ? ' <span style="font-size:11px;color:var(--g-danger);font-weight:700">· sensível</span>' : '') + '</span></label>';
            }).join('') + '</details>';
        }).join('') || '<div class="g-empty">Nenhuma permissão cadastrada.</div>';
        atualizar();
      }).catch(function (e) { box.innerHTML = '<div class="g-empty">' + esc(/PGRST202|find the function|does not exist/i.test(String(e && (e.message || e.details))) ? 'Rode o v39_perfis_meus_dados.sql no Supabase.' : traduz(e)) + '</div>'; });
    }
    box.addEventListener('change', atualizar);
    box.addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-tudo]'); if (!b) return; ev.preventDefault();
      var cs = b.closest('[data-modbox]').querySelectorAll('input[data-perm]'), todos = true; cs.forEach(function (c) { if (!c.checked) todos = false; });
      cs.forEach(function (c) { c.checked = !todos; }); atualizar();
    });
    salvar.addEventListener('click', function () {
      var l = mudancas(); if (!l.length) return;
      var sens = l.filter(function (x) { return x.liberada; }).length;
      gPedirTexto({ texto: 'Motivo da alteração no perfil ' + nomePerfil(perf) + ' (' + l.length + ' item(ns)' + (sens ? ', ' + sens + ' liberado(s)' : '') + '):', valor: '', erro: MOTIVO3 }).then(function (m) {   // PROMPT-1
        if (m === null) return;
        m = m.trim();
        salvar.disabled = true;
        rpc('v39_set_profile_permissions', { p_church_id: igrejaId(), p_profile_code: perf.code, p_grants: l, p_reason: m })
          .then(function (r) { toast('Perfil ' + nomePerfil(perf) + ' atualizado ✓ (' + (r.liberadas || 0) + ' liberada(s), ' + (r.removidas || 0) + ' removida(s)). Vale no próximo acesso das pessoas.', 6000); carregarPerfil(); })
          .catch(function (e) { toast(traduz(e), 5000, true); }).then(function () { salvar.disabled = false; });
      });
    });
    carregarPerfil();
    if (GC_PAPEL[perf.code]) blocoPadraoGC(o.querySelector('#g2p-gc'), GC_PAPEL[perf.code], perf.code);

    /* USUARIOS-6: cadastro, nome e situação (só com o PERFIS_1 no banco) */
    function reabrir(code) {
      return rpc('v39_profiles_admin', { p_church_id: igrejaId() }).then(function (adm) {
        admPerfis = adm || admPerfis; var p = ((adm && adm.perfis) || []).filter(function (x) { return x.code === code; })[0];
        if (p) abrirPerfil(p); else abrirPerfis();
      });
    }
    var bi = o.querySelector('#g2c-ir');   // USUARIOS-24
    if (bi) bi.addEventListener('click', function () { abrirCadIgreja(perf.code); });
    var be = o.querySelector('#g2e-salvar');
    if (be) be.addEventListener('click', function () {
      var nome = o.querySelector('#g2e-nome').value.trim(); if (!nome) return toast(proprio ? 'Informe o nome do perfil.' : 'Informe o nome da visão.');
      be.disabled = true;
      (proprio ? rpc('v39_profile_custom_save', { p_church_id: igrejaId(), p: { codigo: perf.code, nome: nome, descricao: o.querySelector('#g2e-desc').value.trim(), escopo: o.querySelector('#g2e-esc').value } })
               : rpc('v39_profile_ministry_save', { p_church_id: igrejaId(), p: { codigo: perf.code, nome: nome, descricao: o.querySelector('#g2e-desc').value.trim() } }))
        .then(function () { toast('Nome atualizado ✓'); return reabrir(perf.code); })
        .catch(function (e) { toast(traduz(e), 5000, true); }).then(function () { be.disabled = false; });
    });
    var ba = o.querySelector('#g2e-ativo');
    if (ba) ba.addEventListener('click', function () {
      var ativar = perf.ativo === false;
      var enviar = function (m) {
        ba.disabled = true;
        rpc('v39_profile_set_active', { p_church_id: igrejaId(), p_profile_code: perf.code, p_ativo: ativar, p_motivo: m })
          .then(function () { toast(proprio ? (ativar ? 'Perfil reativado ✓' : 'Perfil inativado.') : (ativar ? 'Visão reativada ✓' : 'Visão inativada.')); return reabrir(perf.code); })
          .catch(function (e) { toast(traduz(e), 5000, true); }).then(function () { ba.disabled = false; });
      };
      if (ativar) return enviar(null);
      gPedirTexto({ texto: proprio ? 'Motivo para inativar o perfil ' + nomePerfil(perf) + ' (quem tem o perfil perde o que ele libera):' : 'Motivo para inativar a visão ' + nomePerfil(perf) + ' (a equipe perde o que foi liberado aqui; a equipe do ministério não muda):', valor: '', erro: MOTIVO3 })   // PROMPT-1
        .then(function (m) { if (m === null) return; enviar(m.trim()); });
    });
  }

  /* USUARIOS-9 (PERFIS_2): novo perfil da igreja. Nasce sem permissões e fora do cadastro; depois marca o que ele libera. */
  function abrirNovoPerfil() {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Novo perfil</h2><div class="g-sm g-muted" style="margin-bottom:16px">O perfil diz o que a pessoa faz (ex.: Fotografia, Cozinha, Diaconia). Ele começa sem nenhuma permissão e fora do cadastro: depois você marca o que ele libera e se aparece na tela Solicitar acesso.</div>' +
      '<label>Nome do perfil *</label><input id="g2np-nome" maxlength="80" placeholder="Ex.: Fotografia">' +
      '<label>Descrição (opcional)</label><input id="g2np-desc" maxlength="300">' +
      '<label>Alcance</label><select id="g2np-esc">' + ['church', 'ministry', 'both'].map(function (k) { return '<option value="' + k + '">' + ESCOPO_TXT[k] + '</option>'; }).join('') + '</select>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-top:4px">"Por ministério": ao dar o perfil, escolhe-se o ministério e a pessoa entra na equipe. "Igreja ou ministério": o ministério é opcional.</div>' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2np-ok" style="width:100%">Criar perfil</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2np-voltar" style="width:100%">Voltar</button>');
    o.querySelector('#g2np-voltar').addEventListener('click', abrirPerfis);
    o.querySelector('#g2np-ok').addEventListener('click', function () {
      var btn = this, nome = o.querySelector('#g2np-nome').value.trim(); if (nome.length < 2) return toast('Informe o nome do perfil.');
      btn.disabled = true;
      rpc('v39_profile_custom_save', { p_church_id: igrejaId(), p: { nome: nome, descricao: o.querySelector('#g2np-desc').value.trim(), escopo: o.querySelector('#g2np-esc').value } })
        .then(function (r) {
          toast('Perfil criado ✓ Agora marque o que ele pode ver e fazer.', 5000);
          return rpc('v39_profiles_admin', { p_church_id: igrejaId() }).then(function (adm2) {
            admPerfis = adm2 || admPerfis; var p = ((adm2 && adm2.perfis) || []).filter(function (x) { return x.code === (r && r.codigo); })[0];
            if (p) abrirPerfil(p); else abrirPerfis();
          });
        })
        .catch(function (e) { toast(traduz(e), 5000, true); btn.disabled = false; });
    });
  }

  /* USUARIOS-6: nova visão. Escolhe o ministério e, se quiser, uma função dele. Nasce sem nenhuma permissão. */
  function abrirNovaVisao() {
    var adm = admPerfis || { ministerios: [] }, mins = adm.ministerios || [];
    if (!mins.length) return toast('Cadastre o ministério antes (aba Ministérios).', 5000);
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Nova visão</h2><div class="g-sm g-muted" style="margin-bottom:16px">A visão vale para quem está na equipe do ministério ou, se escolher uma função, só para quem tem essa função. Ela começa sem nenhuma permissão: depois você marca o que ela pode ver e fazer.</div>' +
      '<label>Ministério *</label><select id="g2n-min">' + mins.map(function (m, i) { return '<option value="' + i + '">' + esc(m.nome) + (m.status !== 'active' ? ' (' + esc(m.status) + ')' : '') + '</option>'; }).join('') + '</select>' +
      '<label>Função</label><select id="g2n-fun"></select>' +
      '<label>Nome da visão</label><input id="g2n-nome" maxlength="80" placeholder="Ex.: Professor do Kids">' +
      '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2n-ok" style="width:100%">Criar visão</button>' +
      '<div class="gap"></div><button class="g-btn g-btn--outline" id="g2n-voltar" style="width:100%">Voltar</button>');
    var selM = o.querySelector('#g2n-min'), selF = o.querySelector('#g2n-fun'), nome = o.querySelector('#g2n-nome');
    function funcoes() {
      var m = mins[+selM.value] || {};
      selF.innerHTML = '<option value="">Toda a equipe do ministério</option>' + (m.funcoes || []).map(function (f) { return '<option value="' + esc(f.id) + '">' + esc(f.nome) + '</option>'; }).join('');
      sugerir();
    }
    function sugerir() {
      var m = mins[+selM.value] || {}, f = selF.options[selF.selectedIndex];
      if (!nome.dataset.mexeu) nome.value = selF.value ? (f.textContent + ' · ' + m.nome) : (m.nome || '');
    }
    nome.addEventListener('input', function () { nome.dataset.mexeu = '1'; });
    selM.addEventListener('change', funcoes); selF.addEventListener('change', sugerir); funcoes();
    o.querySelector('#g2n-voltar').addEventListener('click', abrirPerfis);
    o.querySelector('#g2n-ok').addEventListener('click', function () {
      var btn = this, m = mins[+selM.value]; if (!m) return;
      btn.disabled = true;
      rpc('v39_profile_ministry_save', { p_church_id: igrejaId(), p: { ministerioId: m.id, funcaoId: selF.value || null, nome: nome.value.trim() || null } })
        .then(function (r) {
          toast(r && r.novo ? 'Visão criada ✓ Agora marque o que ela pode ver e fazer.' : 'Esta visão já existia: aberta para você.', 5000);
          return rpc('v39_profiles_admin', { p_church_id: igrejaId() }).then(function (adm2) {
            admPerfis = adm2 || admPerfis; var p = ((adm2 && adm2.perfis) || []).filter(function (x) { return x.code === (r && r.codigo); })[0];
            if (p) abrirPerfil(p); else abrirPerfis();
          });
        })
        .catch(function (e) { toast(traduz(e), 5000, true); btn.disabled = false; });
    });
  }

  /* ═══════════ MEUS DADOS (cada usuário, somente os próprios dados) ═══════════ */
  function formasDeEntrar(antesDe) {
    if (!window.g2FormasDeEntrar || !antesDe) return;
    var d = document.createElement('div'); d.style.marginBottom = '12px';
    antesDe.parentNode.insertBefore(d, antesDe); window.g2FormasDeEntrar(d);
  }
  function abrirMeusDados() {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Meus dados</h2><div class="g-sm g-muted" style="margin-bottom:16px">Altere seus dados pessoais. Função, GC e jornada na igreja são mantidos pela liderança.</div><div id="g2m-form"><div class="g-empty">Carregando...</div></div>');
    var f = o.querySelector('#g2m-form'), atual = {};
    function campo(id, rot, v, extra) { return '<label>' + rot + '</label><input id="g2m-' + id + '" value="' + esc(v || '') + '"' + (extra || '') + '>'; }
    rpc('v39_get_my_profile', {}).then(function (d) {
      atual = d || {};
      f.innerHTML = '<label>Nome completo</label><input value="' + esc(d.nome) + '" disabled style="opacity:.7"><div style="font-size:11.5px;color:var(--g-muted);margin-top:2px">Para corrigir o nome completo, procure a liderança.</div>' +
        campo('apelido', 'Como prefere ser chamado(a)', d.apelido) +
        '<div class="g2"><div>' + campo('nasc', 'Nascimento', d.nasc, ' type="date"') + '</div><div><label>Sexo</label><select id="g2m-sexo"><option value=""></option>' +
          ['Masculino', 'Feminino'].map(function (x) { return '<option' + (d.sexo === x ? ' selected' : '') + '>' + x + '</option>'; }).join('') + '</select></div></div>' +
        campo('fone', 'WhatsApp', d.fone, ' inputmode="tel" placeholder="(16) 99999-9999"') +
        campo('email', 'E-mail de acesso', d.email, ' type="email" autocomplete="email"') +
        '<div style="font-size:11.5px;color:var(--g-muted);margin-top:2px">Ao trocar o e-mail, enviamos um link de confirmação para o novo endereço.</div>' +
        '<div class="g2"><div>' + campo('cep', 'CEP', d.cep, ' inputmode="numeric" maxlength="9" placeholder="00000-000"') + '</div><div>' + campo('numero', 'Número', d.numero) + '</div></div>' +
        campo('endereco', 'Endereço', d.endereco) + campo('complemento', 'Complemento', d.complemento) +
        '<div class="g2"><div>' + campo('bairro', 'Bairro', d.bairro) + '</div><div>' + campo('cidade', 'Cidade', d.cidade) + '</div></div>' +
        '<div style="font-size:12px;color:var(--g-muted);background:var(--bg);border-radius:8px;padding:8px;margin-top:10px">A troca de foto será liberada quando o armazenamento de fotos for migrado para o novo servidor.</div>' +
        '<div id="g2m-erro" style="display:none;color:var(--g-danger);background:var(--g-cloud);border-radius:8px;padding:8px;margin-top:8px;font-size:13px"></div>' +
        '<div style="height:12px"></div><button class="g-btn g-btn--primary" id="g2m-salvar" style="width:100%">Salvar meus dados</button><div class="gap"></div><button class="g-btn g-btn--outline" id="g2m-fechar" style="width:100%">Fechar</button>';
      var cep = o.querySelector('#g2m-cep');
      cep.addEventListener('input', function () {
        var dg = soDig(cep.value).slice(0, 8); cep.value = dg.length > 5 ? dg.slice(0, 5) + '-' + dg.slice(5) : dg;
        if (dg.length === 8) fetch('https://viacep.com.br/ws/' + dg + '/json/').then(function (r) { return r.json(); }).then(function (c) {
          if (!c || c.erro) return;
          if (c.logradouro && !o.querySelector('#g2m-endereco').value) o.querySelector('#g2m-endereco').value = c.logradouro;
          if (c.bairro) o.querySelector('#g2m-bairro').value = c.bairro;
          if (c.localidade) o.querySelector('#g2m-cidade').value = c.localidade + (c.uf ? '/' + c.uf : '');
        }).catch(function () {});
      });
      o.querySelector('#g2m-fechar').addEventListener('click', fecharJanela);
      formasDeEntrar(o.querySelector('#g2m-fechar'));   // PASSKEY-1
      secaoConta(o.querySelector('#g2m-fechar'));   // CONTA-EXCLUIR-1
      o.querySelector('#g2m-salvar').addEventListener('click', function () {
        var v = function (id) { return String(o.querySelector('#g2m-' + id).value || '').trim(); }, erro = o.querySelector('#g2m-erro');
        function falha(m) { erro.textContent = m; erro.style.display = 'block'; }
        var email = v('email').toLowerCase();
        if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return falha('Informe um e-mail válido.');
        if (v('fone') && soDig(v('fone')).length < 10) return falha('Informe o WhatsApp com DDD.');
        var btn = this; btn.disabled = true; btn.textContent = 'Salvando...'; erro.style.display = 'none';
        var dados = { apelido: v('apelido'), nasc: v('nasc'), sexo: v('sexo'), fone: v('fone'), cep: v('cep'), endereco: v('endereco'),
                      numero: v('numero'), complemento: v('complemento'), bairro: v('bairro'), cidade: v('cidade') };
        var trocaEmail = email && email !== String(atual.email || '').toLowerCase();
        rpc('v39_update_my_profile', { p_data: dados }).then(function () {
          cmpLimpar();   // CAD-COMPLETAR-1: o aviso do Início confere de novo o que ainda falta
          if (!trocaEmail) return false;
          var V = window.G2_V39 || {};
          return V.client.auth.updateUser({ email: email }).then(function (r) { if (r && r.error) throw r.error; return true; });
        }).then(function (enviou) {
          fecharJanela();
          toast('Seus dados foram salvos ✓' + (enviou ? ' Confirme o novo e-mail pelo link que enviamos; até lá, continue usando o e-mail atual.' : ''), enviou ? 8000 : 4000);
          var g = G(); if (g && g.sincronizar) g.sincronizar(false);
        }).catch(function (e) {
          var t = String((e && (e.message || e.details)) || '');
          falha(/PERSON_NOT_LINKED/.test(t) ? 'Sua conta não está ligada a um cadastro de pessoa. Procure a liderança.' :
                /already|registered|exists/i.test(t) ? 'Este e-mail já está em uso por outra conta.' :
                /PGRST202|find the function/i.test(t) ? 'Função ainda não instalada no servidor. Avise o administrador.' : traduz(e));
        }).then(function () { btn.disabled = false; btn.textContent = 'Salvar meus dados'; });
      });
    }).catch(function (e) {
      var t = String((e && (e.message || e.details)) || '');
      f.innerHTML = '<div class="g-empty">' + esc(/PERSON_NOT_LINKED/.test(t) ? 'Sua conta não está ligada a um cadastro de pessoa. Procure a liderança.' : /PGRST202|find the function/i.test(t) ? 'Rode o v39_perfis_meus_dados.sql no Supabase.' : traduz(e)) + '</div><button class="g-btn g-btn--outline" style="width:100%;margin-top:8px" onclick="document.getElementById(\'g2-acessos-modal\').remove()">Fechar</button>';
      formasDeEntrar(f.querySelector('button'));   // PASSKEY-1: mesmo sem cadastro de pessoa
      secaoConta(f.querySelector('button'));   // CONTA-EXCLUIR-1
    });
  }

  /* ═══════════ CONTA-EXCLUIR-1: excluir a própria conta e cancelar o 2Gather da igreja (exigência Apple / Google Play) ═══════════ */
  function dataCurta(s) { var d = new Date(s); return isNaN(d) ? '' : d.toLocaleDateString('pt-BR'); }
  function secaoConta(antesDe) {
    if (!antesDe) return;
    var d = document.createElement('div'); d.style.marginBottom = '12px';
    antesDe.parentNode.insertBefore(d, antesDe);
    var igr = igrejaId();
    d.innerHTML = '<div data-ass></div><button class="g-btn g-btn--outline" data-excluir style="width:100%">Excluir minha conta</button>';
    d.querySelector('[data-excluir]').addEventListener('click', abrirExcluirConta);
    if (igr) pintarAssinatura(d.querySelector('[data-ass]'), igr);
  }
  function pintarAssinatura(el, igr) {   // o servidor decide quem vê (Master ou Pastor)
    rpc('v39_church_subscription_status', { p_church_id: igr }).then(function (s) {
      if (!s || !s.permitido) { el.innerHTML = ''; return; }
      el.innerHTML = '<div class="g-card" style="margin-bottom:12px"><h3 class="g-h3" style="margin:0 0 4px">Assinatura do 2Gather</h3>' +
        '<div class="g-sm g-muted" style="margin-bottom:10px">' + (s.agendado
          ? 'Cancelamento agendado. <b>' + esc(s.igreja) + '</b> usa o 2Gather até ' + dataCurta(s.encerraEm) + '.'
          : 'Assinatura ativa de <b>' + esc(s.igreja) + '</b>.') + '</div>' +
        '<button class="g-btn ' + (s.agendado ? 'g-btn--primary' : 'g-btn--outline') + '" data-b style="width:100%">' + (s.agendado ? 'Manter a assinatura' : 'Cancelar assinatura') + '</button></div>';
      el.querySelector('[data-b]').addEventListener('click', function () {
        if (!s.agendado) return abrirCancelarAssinatura(s, igr);
        var b = this; b.disabled = true;
        rpc('v39_church_subscription_resume', { p_church_id: igr }).then(function () { toast('Assinatura mantida ✓'); pintarAssinatura(el, igr); })
          .catch(function (e) { b.disabled = false; toast(traduz(e), 5000, true); });
      });
    }).catch(function () { el.innerHTML = ''; });   // servidor ainda sem o SQL: não mostra
  }
  function erroJanela(o, m) { var e = o.querySelector('[data-erro]'); e.textContent = m; e.style.display = 'block'; }
  var CAIXA_ERRO = '<div data-erro role="alert" style="display:none;color:var(--g-danger);background:var(--g-cloud);border-radius:8px;padding:8px;margin-top:8px;font-size:13px"></div>';
  function abrirCancelarAssinatura(s, igr) {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Cancelar assinatura</h2>' +
      '<p class="g-sm">O 2Gather de <b>' + esc(s.igreja) + '</b> continua funcionando por 30 dias. Depois, a igreja fica inativa e ninguém consegue entrar. Os registros ficam guardados e não são apagados.</p>' +
      '<p class="g-sm g-muted">Até lá, o Master ou o Pastor pode desfazer aqui, em Meus dados.</p>' +
      '<label>Motivo (opcional)</label><textarea data-motivo rows="2" maxlength="500"></textarea>' +
      '<label>Digite CANCELAR para confirmar</label><input data-conf autocomplete="off" autocapitalize="characters">' + CAIXA_ERRO +
      '<div style="height:12px"></div><button class="g-btn g-btn--danger" data-ok style="width:100%">Cancelar assinatura</button><div class="gap"></div><button class="g-btn g-btn--outline" data-nao style="width:100%">Voltar</button>');
    o.querySelector('[data-nao]').addEventListener('click', abrirMeusDados);
    o.querySelector('[data-ok]').addEventListener('click', function () {
      var b = this, c = o.querySelector('[data-conf]').value.trim().toUpperCase();
      if (c !== 'CANCELAR') return erroJanela(o, 'Digite CANCELAR para confirmar.');
      b.disabled = true;
      rpc('v39_church_subscription_cancel', { p_church_id: igr, p_reason: o.querySelector('[data-motivo]').value, p_confirm: c })
        .then(function (r) { toast('Cancelamento agendado para ' + dataCurta(r && r.encerraEm) + '.', 6000); abrirMeusDados(); })
        .catch(function (e) { b.disabled = false; erroJanela(o, traduz(e)); });
    });
  }
  function abrirExcluirConta() {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Excluir minha conta</h2><div data-c><div class="g-empty">Carregando...</div></div>');
    var c = o.querySelector('[data-c]');
    function montar(p) {
      var unico = (p && p.unicoMaster) || [];
      c.innerHTML = '<p class="g-sm">A exclusão é <b>definitiva</b> e não pode ser desfeita:</p>' +
        '<ul class="g-sm" style="padding-left:20px;margin:8px 0"><li>seu login, acessos e avisos no celular são removidos;</li>' +
        '<li>seus dados pessoais (nome, contatos, endereço, nascimento, CPF e foto) são apagados do cadastro;</li>' +
        '<li>registros que a lei manda guardar (financeiros e de saúde) continuam pelo prazo legal' + (p && p.saude ? '. Como há registro de saúde seu, o cadastro fica bloqueado em vez de apagado' : ', sem identificar você') + '.</li></ul>' +
        (unico.length ? '<label style="display:flex;gap:8px;align-items:flex-start"><input type="checkbox" data-igreja style="width:auto;margin-top:3px"><span class="g-sm">Sou o único Master de <b>' + esc(unico.join(', ')) + '</b>. Cancele também a assinatura da igreja (encerra em 30 dias). Para manter a igreja, volte e nomeie outro Master antes.</span></label>' : '') +
        '<label>Digite EXCLUIR para confirmar</label><input data-conf autocomplete="off" autocapitalize="characters">' + CAIXA_ERRO +
        '<div style="height:12px"></div><button class="g-btn g-btn--danger" data-ok style="width:100%">Excluir minha conta</button><div class="gap"></div><button class="g-btn g-btn--outline" data-nao style="width:100%">Voltar</button>';
      c.querySelector('[data-nao]').addEventListener('click', abrirMeusDados);
      c.querySelector('[data-ok]').addEventListener('click', function () {
        var b = this, conf = c.querySelector('[data-conf]').value.trim().toUpperCase(), ig = c.querySelector('[data-igreja]');
        if (ig && !ig.checked) return erroJanela(o, 'Marque o cancelamento da assinatura da igreja ou nomeie outro Master antes.');
        if (conf !== 'EXCLUIR') return erroJanela(o, 'Digite EXCLUIR para confirmar.');
        b.disabled = true; b.textContent = 'Excluindo...';
        edgeAuth('excluirMinhaConta', { confirmacao: conf, cancelarIgreja: !!ig }).then(function () {
          c.innerHTML = '<p class="g-sm">Sua conta foi excluída.</p><button class="g-btn g-btn--primary" data-fim style="width:100%">Concluir</button>';
          var fim = function () { fecharJanela(); if (window.sair) window.sair(false); };
          c.querySelector('[data-fim]').addEventListener('click', fim);
          setTimeout(function () { if (c.isConnected) fim(); }, 8000);
        }).catch(function (e) { b.disabled = false; b.textContent = 'Excluir minha conta'; erroJanela(o, e.message || traduz(e)); });
      });
    }
    rpc('v39_account_deletion_preview', {}).then(montar).catch(function (e) {
      c.innerHTML = '<div class="g-empty">' + esc(/PGRST202|find the function/i.test(String(e && e.message)) ? 'A exclusão de conta ainda não está ativa no servidor.' : traduz(e)) + '</div>';
    });
  }
  /* link da página excluir-conta.html (/app/?excluir=1): depois de entrar, abre direto a exclusão */
  if (/[?&]excluir=1\b/.test(location.search)) {
    var esperaExcluir = setInterval(function () {
      if (cfg().token !== 'supabase-v39' || !logado()) return;
      clearInterval(esperaExcluir); abrirExcluirConta();
      try { history.replaceState(null, '', location.pathname); } catch (e) {}
    }, 1000);
  }

  /* ═══════════ botões na aba Configurações e no menu do usuário ═══════════ */
  function botao(id, cls, html, fn) { var b = document.createElement('button'); b.id = id; b.className = 'g-btn ' + String(cls || '').split(/\s+/).map(function (c) { return { pr: 'g-btn--primary', gh: 'g-btn--outline', dg: 'g-btn--danger', vd: 'g-btn--secondary', sm: 'g-btn--sm' }[c] || c; }).join(' '); b.style.cssText = 'width:100%'; b.innerHTML = html; b.addEventListener('click', fn); return b; }
  function pintarBotaoUsuarios() {
    var main = $('main'); if (!main || !logado()) return;
    var aba = String(cfg().aba || '').toLowerCase(); if (aba !== 'conta' && aba !== 'mais') return;
    var card = main.querySelector('.card, .g-card'); if (!card) return;
    var ref = card.querySelector('[data-a="aba"][data-v="config"]') || card.querySelector('.btn, .g-btn');
    if (!$('g2-btn-meus')) {
      var b1 = botao('g2-btn-meus', 'gh', 'Meus dados', abrirMeusDados), g1 = document.createElement('div'); g1.className = 'gap';
      if (ref) { ref.parentNode.insertBefore(b1, ref); ref.parentNode.insertBefore(g1, ref); } else card.appendChild(b1);
    }
    if (ehMaster()) {
      var antigo = card.querySelector('[data-a="abrirPedidosAcesso"]'); if (antigo) { var g = antigo.nextElementSibling; antigo.remove(); if (g && g.className === 'gap') g.remove(); }
      var velho = $('g2-btn-usuarios'); if (velho) { var gv = velho.previousElementSibling; velho.remove(); if (gv && gv.className === 'gap') gv.remove(); }
      var assinatura = assinaturaPA();
      var pa = $('g2-perfis-acessos');
      if (pa && pa.getAttribute('data-ass') === assinatura) return;
      if (!cadIgr.dados && !cadIgr.carregando) carregarCadIgr();
      var html = cartaoPerfisAcessos(); if (pa) { pa.outerHTML = html; } else card.insertAdjacentHTML('afterend', html);
      pa = $('g2-perfis-acessos'); if (pa) pa.setAttribute('data-ass', assinatura);
    }
  }
  function assinaturaPA() { return pendentes.length + '|' + (temP2 ? 'p2|' : '') + (cadIgr.dados ? (cadIgr.dados.aceita ? 's' : 'n') + (cadIgr.dados.erro || '') : '-'); }
  /* CONFIG-3: o app.js desenha o cartão junto com a tela (antes a tela saía sem ele e era remendada 0,7 s depois, a cada redesenho: piscava).
     O remendo continua como reserva e não refaz o cartão quando a assinatura é a mesma. */
  function htmlContaPA() {
    if (!logado() || !ehMaster()) return '';
    if (!cadIgr.dados && !cadIgr.carregando) carregarCadIgr();
    return cartaoPerfisAcessos().replace('id="g2-perfis-acessos"', 'id="g2-perfis-acessos" data-ass="' + esc(assinaturaPA()) + '"');
  }
  /* USUARIOS-8: cartão único "Perfis e acessos" em Configurações (somente master) */
  var cadIgr = { igreja: '', dados: null, carregando: false };
  function carregarCadIgr() {
    var ig = igrejaId(); if (cadIgr.igreja !== ig) cadIgr = { igreja: ig, dados: null, carregando: false };
    cadIgr.carregando = true;
    return rpc('v39_signup_church_get', { p_church_id: ig }).then(function (r) { cadIgr.dados = r || {}; })
      .catch(function (e) { cadIgr.dados = { erro: /PGRST202|find the function|does not exist/i.test(String(e && (e.message || e.details))) ? 'ausente' : 'falha' }; })
      .then(function () { cadIgr.carregando = false; });
  }
  function linhaPA(acao, titulo, sub, extra) {
    return '<div class="row cl" data-pa="' + acao + '" style="cursor:pointer;min-height:52px"><div class="info"><div class="nm">' + titulo + '</div><div class="sb">' + sub + '</div></div>' +
      (extra || '') + '<span style="color:var(--g-muted);font-size:18px;margin-left:6px">›</span></div>';
  }
  function cartaoPerfisAcessos() {
    var n = pendentes.length, d = cadIgr.dados;
    var cad = !d ? 'carregando…' : d.erro ? (d.erro === 'ausente' ? 'indisponível neste banco' : 'não foi possível carregar') : d.aceita ? 'esta igreja aparece no Solicitar acesso' : 'esta igreja não aparece no Solicitar acesso';
    return '<div class="g-card" id="g2-perfis-acessos"><h3 style="margin:0 0 2px">Perfis e acessos</h3>' +
      '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.45;margin-bottom:4px">Tudo de perfil e acesso fica aqui: quem entra, o nível e os módulos de cada pessoa, o que cada nível e módulo libera e o cadastro de novos usuários.</div>' +
      linhaPA('ped', 'Cadastros aguardando liberação', n ? n + ' aguardando' : 'nenhum aguardando', n ? '<span class="g-badge g-badge--danger">' + n + '</span>' : '') +
      linhaPA('mod', 'Módulos e níveis', 'o que cada nível recebe e as funções de cada módulo', '<span class="g-badge g-badge--success">novo</span>') +
      linhaPA('usu', 'Usuários', temP2 ? 'nível, perfis com ministério, módulos, suspensão' : 'jornada, funções e ministérios, módulos, suspensão') +
      (d && d.erro === 'ausente' ? '' : linhaPA('cad', 'Cadastro de novos usuários', cad, d && !d.erro ? '<span class="pill ' + (d.aceita ? 'p-verde' : 'p-cinza') + '">' + (d.aceita ? 'liberado' : 'fechado') + '</span>' : '')) +
      '</div>';
  }
  /* ═══════════ ACESSO-TELA-1 (ACESSO_MOD_1): Módulos e níveis ═══════════
     Duas abas, o mesmo dado visto pelos dois lados:
       Módulos: cada módulo, quem tem (níveis) e as funções dele (GC: participante × liderança);
       Níveis:  cada nível com os módulos ligados.
     O banco decide (app.v39_access_modules_get / v39_level_module_set / v39_gc_role_defaults_get/set). Só o master altera, com motivo;
     o pastor vê. Módulo que ainda não está pronto aparece travado, com a regra em uma frase (mnRegra). */
  var MN = { aba: 'mod', nivel: 'disciple', aberto: 'gcs', dados: null, gc: null, min: null, fn: null, adic: {}, adGrupo: '' };
  var ADIC_CODES = ['secretary', 'treasury', 'health_professional', 'institute_volunteer', 'institute_teacher'];   // USUARIOS-23 (ADIC_1); USUARIOS-27 (INST_PERM_1)
  /* USUARIOS-21: com o MIN_PERM_1 no banco (v39_min_role_defaults_get responde), Ministérios e Kids passam a seguir o nível e as funções */
  function mnPronto(m) { return !!(m && (m.pronto || ((m.code === 'ministries' || m.code === 'kids') && MN.min))); }
  var MN_COR = { on: 'var(--g-ink)', onTxt: 'var(--g-surface)', off: 'var(--g-cloud)', offTxt: 'var(--g-ink)', borda: 'var(--g-line-strong)', trilho: 'var(--g-muted)' };   // ACESSOS-CONTRASTE-1: --pr não existia (selecionado ficava sem fundo)
  var MN_TIPO = { nivel: 'Pelo nível', vinculo: 'Pelo vínculo (GC, casa, equipe)', adicional: 'Módulos adicionais' };
  /* USUARIOS-30 (MURAL-TODOS-1): o mural é para todos os usuários ativos da igreja (regra do banco: private.v39_mural_me). Só as regras abaixo ficam restritas. */
  var MURAL_TODOS = 'avisos';
  function muralRegras() {
    var li = function (a, b) { return '<div style="display:flex;gap:8px;padding:6px 0;border-top:1px solid var(--g-line);font-size:12.5px;line-height:1.35"><span style="flex:1">' + a + '</span><span style="flex:0 0 auto;max-width:48%;text-align:right;color:var(--g-muted);font-size:11.5px">' + b + '</span></div>'; };
    return '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:12px 0 2px">Regras do mural</div>' +
      li('Ver o mural, publicar recado e pedido de oração', '✓ todos os usuários') +
      li('Vou orar, Curti e Amei', '✓ todos os usuários') +
      li('Apagar a mensagem', '🔒 só o autor, o pastor ou o master') +
      li('Permissões de gestão da comunicação (abaixo, na ficha)', 'sem efeito no app hoje');
  }
  /* USUARIOS-44 (MODULOS-CLARO-1): aba Funções. Só DESCREVE como cada função é liberada hoje; quem decide continua sendo o banco.
     Regra que mudar no banco muda aqui na mesma entrega. */
  var SELOS = { todos: ['Todos', 'success'], nivel: ['Nível', 'neutral'], vinculo: ['Vínculo', 'neutral'], adicional: ['Adicional', 'neutral'], master: ['Só Master', 'warning'] };
  var CATALOGO = [
    ['Comunicação', [
      ['Ver o mural, publicar recado e pedir oração', 'Todos os usuários ativos da igreja.', ['todos']],
      ['Apagar mensagem do mural', 'O autor, o Pastor e o Master.', ['vinculo', 'nivel']]]],
    ['Lar de Vida', [
      ['Participar das visitas', 'Discípulo, voluntário do Lar de Vida ou quem for liberado na ficha. O bloqueio na ficha vale acima de tudo.', ['nivel']],
      ['Cuidar do Lar de Vida do GC', 'Líder e co-líder, só no próprio GC. Para eles executarem a visita, o Master libera na ficha.', ['vinculo']]]],
    ['Página pública e pedidos do site', [
      ['Editar a página pública', 'Só o Master.', ['master']],
      ['Palavra do pastor', 'Pastor e Master.', ['nivel']],
      ['Pedidos: quero ser membro', 'Secretaria, Pastor e Master.', ['adicional', 'nivel']],
      ['Pedidos de oração', 'Pastor e Master.', ['nivel']],
      ['Pedidos: quero servir', 'Líder ou auxiliar do ministério, Pastor e Master.', ['vinculo', 'nivel']],
      ['Pedidos: quero conhecer um GC', 'Líder do GC, supervisor e pastor do setor, Pastor e Master.', ['vinculo', 'nivel']]]],
    ['GC, ministérios e agenda', [
      ['Fila de encaminhamento de visitantes', 'Supervisor do setor, Pastor e Master.', ['vinculo', 'nivel']],
      ['Vaquinha: abrir, registrar pagamento, estornar e pedir verba', 'Líder ou auxiliar do ministério e quem gerencia Ministérios.', ['vinculo']],
      ['Bloquear a agenda', 'Líder de GC ou de ministério bloqueia a própria. Cultos e a igreja toda: quem cria cultos.', ['vinculo', 'nivel']]]],
    ['Ministérios: músicas e escala', [
      ['Ver o repertório e sugerir músicas', 'Quem é da equipe do ministério e quem gerencia Ministérios.', ['vinculo']],
      ['Cadastrar músicas, avaliar sugestões e orientar o culto', 'Líder ou auxiliar do ministério e quem gerencia Ministérios.', ['vinculo']]]],
    ['Gabinete, planejamento e Instituto', [
      ['Mudar a própria agenda pastoral', 'Só o dono da agenda. Quem recebe “atender” se escolhe na aba Módulos; quem atende vê a agenda dos outros sem alterar.', ['vinculo']],
      ['Registrar o atendimento como realizado ou falta', 'Só o pastor dono da agenda. Quem marca pode agendar e confirmar.', ['vinculo']],
      ['Ler e imprimir as anotações do atendimento', 'Só quem atendeu.', ['vinculo']],
      ['Planejamento: compromissos e ações do GC', 'O líder cria compromissos só nas suas áreas. Ações e reuniões do GC: a liderança do GC.', ['vinculo']],
      ['Prontuário e nomes de pacientes do Instituto', 'Só o Profissional de saúde. O Master não vê.', ['adicional']]]],
    ['Estoque e usuários', [
      ['Aprovar contagem de inventário', 'Tesouraria, Pastor e Master.', ['adicional', 'nivel']],
      ['Convidar pessoa para o app', 'Quem pode aprovar cadastros.', ['nivel']],
      ['Desbloquear conta travada por senha errada', 'Só o Master.', ['master']],
      ['Dar o nível Pastor', 'Só o Master.', ['master']],
      ['Dar Tesouraria, Secretaria, Profissional de saúde ou Gestor do Atendimento', 'Só o Master.', ['master']]]],
    ['Administração', [
      ['Quem está usando o app', 'Só o Master.', ['master']],
      ['Salvar as Configurações da igreja', 'Só o Master. O Pastor vê, sem alterar.', ['master']],
      ['Privacidade (LGPD) e auditoria', 'Só o Master.', ['master']]]]
  ];
  /* USUARIOS-48 (CAT-FUNC-1): o cadastro de funções vem do banco (v39_function_catalog_get). Sem ele, vale a lista CATALOGO acima.
     semEfeito: funções que o Master liga e que ainda não mudam nada no app (conferidas em 24/12/2026). */
  var CAT = null;
  function catCarregar() {
    return rpc('v39_function_catalog_get', { p_church_id: igrejaId() }).then(function (r) { CAT = r && Array.isArray(r.itens) && r.itens.length ? r : null; }, function () { CAT = null; });
  }
  function catGrupos() {
    if (!CAT) return CATALOGO.map(function (g) { return [g[0], g[1].map(function (f) { return [f[0], f[1], f[2], '', null]; })]; });
    var g = [], por = {};
    CAT.itens.forEach(function (i) { if (!por[i.area]) { por[i.area] = [i.area, []]; g.push(por[i.area]); } por[i.area][1].push([i.titulo, i.detalhe, i.como || [], i.onde || '', i.alvo]); });
    return g;
  }
  function mnSemEf(code) {
    return CAT && (CAT.semEfeito || []).indexOf(code) >= 0 ? ' <span style="font-size:11px;color:var(--g-muted)">· ainda sem efeito</span>' : '';
  }
  function mnSemAcento(t) { return String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase(); }
  /* USUARIOS-51 (AJUSTES-IGREJA-1): o que a igreja mudou em relação ao padrão (v39_church_adjustments_get). Só mostra. */
  function mnAjItem(busca, corpo) {
    return '<div class="g-card" data-mn-item="' + esc(mnSemAcento(busca)) + '" style="margin-bottom:8px;padding:10px 14px;font-size:13px;line-height:1.45">' + corpo + '</div>';
  }
  function mnAjData(d) { return d ? String(d).split('-').reverse().join('/') : ''; }
  function mnAjustes() {
    var a = MN.aj; if (!a) return '';
    var regras = a.regras || [], pessoas = a.pessoas, total = a.totalPessoas || 0;
    var h = regras.map(function (r) {
      var agora = r.agora ? 'ligado' : 'desligado', padrao = r.agora ? 'desligado' : 'ligado';
      return mnAjItem(['ajuste', r.area, r.quem, r.oque].join(' '),
        '<div style="font-size:11.5px;color:var(--g-muted)">' + esc(r.area) + '</div><b>' + esc(r.quem) + ' · ' + esc(r.oque) + '</b><div style="margin-top:4px"><span class="g-badge g-badge--' + (r.agora ? 'success' : 'warning') + '" style="margin-right:6px">' + agora + '</span>' +
        '<span style="color:var(--g-muted)">padrão: ' + padrao + (r.em ? ' · mudado em ' + mnAjData(r.em) : '') + '</span></div>');
    }).join('');
    h += (pessoas || []).map(function (p) {
      var lib = p.itens.filter(function (i) { return i.tipo === 'liberado'; }).length, blo = p.itens.length - lib;
      var resumo = [lib ? lib + (lib === 1 ? ' função liberada' : ' funções liberadas') : '', blo ? blo + (blo === 1 ? ' bloqueada' : ' bloqueadas') : ''].filter(Boolean).join(' · ');
      return mnAjItem(['ajuste pessoa', p.nome].concat(p.itens.map(function (i) { return i.oque + ' ' + (i.motivo || ''); })).join(' '),
        '<div style="font-size:11.5px;color:var(--g-muted)">Só para esta pessoa</div><b>' + esc(p.nome) + '</b><div>' + esc(resumo) + '</div>' +
        '<details style="margin-top:4px"><summary style="cursor:pointer;font-weight:600">Ver funções e motivos</summary>' + p.itens.map(function (i) {
          return '<div style="margin-top:6px">' + esc(i.oque) + (i.tipo === 'bloqueado' ? ' <b>(bloqueado)</b>' : '') + '<div style="font-size:12px;color:var(--g-muted)">Motivo: ' + esc(i.motivo || 'não informado') +
            (i.desde ? ' · desde ' + mnAjData(i.desde) : '') + (i.ate ? ' · até ' + mnAjData(i.ate) : '') + '</div></div>';
        }).join('') + '</details>');
    }).join('');
    if (!pessoas && total) h += mnAjItem('ajuste pessoa', total + (total === 1 ? ' pessoa tem' : ' pessoas têm') + ' ajuste na ficha. Só o Master vê os nomes.');
    if (!h) h = mnAjItem('ajuste', 'Nada foi mudado: vale o padrão do 2Gather.');
    return '<div data-mn-grupo="1"><div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:12px 0 4px">O que a sua igreja ajustou</div>' + h + '</div>';
  }
  function mnListaFuncoes() {
    return '<div data-mn-padrao="1" style="font-size:12.5px;line-height:1.45;border:1px solid var(--g-line-strong);background:var(--g-cloud);border-radius:var(--g-r-md);padding:8px 10px;margin-bottom:10px">Estes textos mostram o <b>padrão do 2Gather</b>. O que vale na sua igreja é o que está marcado nas abas <b>Módulos</b> e <b>Níveis</b> e na ficha de cada usuário.' + (MN.aj ? ' O que a sua igreja mudou está logo abaixo.' : '') + '</div>' +   // USUARIOS-49/51
      '<div style="font-size:12.5px;color:var(--g-muted);line-height:1.45;margin-bottom:8px">Funções que não se ligam por nível nas outras abas: como cada uma é liberada hoje.</div>' +
      '<input class="g-input" type="search" data-mn-busca="1" placeholder="Buscar função ou perfil" aria-label="Buscar função ou perfil" style="width:100%;margin:0 0 10px">' +
      mnAjustes() +
      catGrupos().map(function (g) {
        return '<div data-mn-grupo="1"><div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:12px 0 4px">' + esc(g[0]) + '</div>' +
          g[1].map(function (f) {
            var selos = f[2].filter(function (k) { return SELOS[k]; }), nomes = selos.map(function (k) { return SELOS[k][0]; });
            return '<div class="g-card" data-mn-item="' + esc(mnSemAcento([g[0], f[0], f[1], f[3], nomes.join(' ')].join(' '))) + '" style="margin-bottom:8px;padding:10px 14px">' +
              '<b style="font-size:14px">' + esc(f[0]) + '</b><div style="font-size:12.5px;color:var(--g-muted);line-height:1.45;margin:2px 0 6px">' + esc(f[1]) + '</div>' +
              selos.map(function (k) { return '<span class="g-badge g-badge--' + SELOS[k][1] + '" style="margin-right:6px">' + esc(SELOS[k][0]) + '</span>'; }).join('') +
              (f[3] ? '<div style="font-size:12px;margin-top:6px"><b>Onde liberar:</b> ' + esc(f[3]) + '</div>' : '') +
              (f[4] === 'usuarios' ? '<button type="button" class="g-btn g-btn--outline g-btn--sm" data-mn-usu="1" style="margin-top:6px">Abrir usuários ›</button>' : '') + '</div>';
          }).join('') + '</div>';
      }).join('') +
      '<div class="g-empty" data-mn-nada="1" style="display:none">Nenhuma função encontrada.</div>' +
      '<div style="font-size:11.5px;color:var(--g-muted);line-height:1.5;margin:8px 0">Todos: qualquer usuário ativo. Nível: vem do nível da pessoa. Vínculo: vem do cadastro do GC, ministério ou setor. Adicional: dado na ficha da pessoa.</div>' +
      '<button type="button" class="g-btn g-btn--outline" data-mn-usu="1" style="width:100%">Abrir usuários ›</button>';
  }
  function mnBuscar(o, texto) {
    var t = mnSemAcento(texto).trim(), achou = 0;
    Array.prototype.forEach.call(o.querySelectorAll('[data-mn-grupo]'), function (g) {
      var n = 0;
      Array.prototype.forEach.call(g.querySelectorAll('[data-mn-item]'), function (i) {
        var ok = !t || i.getAttribute('data-mn-item').indexOf(t) >= 0; i.style.display = ok ? '' : 'none'; if (ok) n++;
      });
      g.style.display = n ? '' : 'none'; achou += n;
    });
    var nada = o.querySelector('[data-mn-nada]'); if (nada) nada.style.display = achou ? 'none' : '';
  }
  var MN_NIVEL_TXT = { volunteer_level: 'Primeiro nível. Vê o que é da igreja toda e da equipe em que serve.', disciple: 'Participa de um GC.',
    leader: 'Lidera um GC.', supervisor: 'Supervisiona os GCs de um setor.', pastor: 'Tem todos os módulos. O financeiro depende do acesso financeiro e exclusões, dado pelo Master na ficha da pessoa.' };
  function mnChip(txt, on, attrs, trava) {
    return '<button type="button" ' + (attrs || '') + ' style="border:1.5px solid ' + (on ? MN_COR.on : MN_COR.borda) + ';border-radius:999px;padding:6px 12px;margin:3px 4px 3px 0;font-size:13px;font-weight:600;cursor:' + (trava ? 'default' : 'pointer') + ';' +
      'background:' + (on ? MN_COR.on : MN_COR.off) + ';color:' + (on ? MN_COR.onTxt : MN_COR.offTxt) + (trava ? ';opacity:.75' : '') + '">' + (on ? '✓ ' : '') + esc(txt) + (trava ? ' 🔒' : '') + '</button>';
  }
  function mnAbas() {
    return '<div style="display:flex;background:var(--g-cloud);border:1px solid var(--g-line-strong);border-radius:12px;padding:3px;margin:4px 0 12px">' +
      [['mod', 'Módulos'], ['niv', 'Níveis'], ['fun', 'Funções'], ['del', 'Delegação']].map(function (a) {
        var on = MN.aba === a[0];
        return '<button type="button" data-mn-aba="' + a[0] + '" style="flex:1;border:0;border-radius:10px;padding:9px;font-weight:700;font-size:14px;cursor:pointer;background:' + (on ? MN_COR.on : 'transparent') + ';color:' + (on ? MN_COR.onTxt : MN_COR.offTxt) + (on ? ';box-shadow:var(--g-shadow)' : '') + '">' + a[1] + '</button>';
      }).join('') + '</div>';
  }
  function abrirModulosNiveis() {
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Módulos e níveis</h2><div style="font-size:12.5px;color:var(--g-muted)">O que cada nível da igreja recebe e o que cada módulo faz.</div>' +
      '<div id="g2mn-abas"></div><div id="g2mn-corpo"><div class="g-empty">Carregando...</div></div>' +
      '<button class="g-btn g-btn--outline" id="g2mn-voltar" style="width:100%;margin-top:10px">Fechar</button>');
    o.querySelector('#g2mn-voltar').addEventListener('click', fecharJanela);
    o.addEventListener('click', mnClique);
    o.addEventListener('input', function (ev) { if (ev.target.getAttribute && ev.target.getAttribute('data-mn-busca')) mnBuscar(o, ev.target.value); });
    MN.adic = {};   // USUARIOS-23: relê os adicionais a cada abertura
    return mnCarregar(o);
  }
  function mnCarregar(o) {
    return Promise.all([rpc('v39_access_modules_get', { p_church_id: igrejaId() }), rpc('v39_gc_role_defaults_get', { p_church_id: igrejaId() }).catch(function () { return null; }),
                        rpc('v39_min_role_defaults_get', { p_church_id: igrejaId() }).catch(function () { return null; }),   // USUARIOS-21
                        rpc('v39_level_functions_get', { p_church_id: igrejaId() }).catch(function () { return null; }), catCarregar(),
                        rpc('v39_church_adjustments_get', { p_church_id: igrejaId() }).catch(function () { return null; })])   // USUARIOS-22 (ACESSO_MOD_2)
      .then(function (x) { MN.dados = x[0] || {}; MN.gc = x[1] ? lista(x[1]).sort(ordemGC) : null; MN.min = x[2] && x[2].funcoes ? x[2] : null;
        MN.fn = x[3] && Array.isArray(x[3].funcoes) ? x[3] : null; MN.aj = x[5] && Array.isArray(x[5].regras) ? x[5] : null; mnDesenhar(o); })
      .catch(function (e) {
        var c = o.querySelector('#g2mn-corpo'); if (!c) return;
        c.innerHTML = '<div class="g-empty">' + esc(/PGRST202|find the function|does not exist/i.test(String(e && (e.message || e.details))) ? 'Rode o ACESSO_MOD_1 no Supabase.' : traduz(e)) + '</div>';
      });
  }
  function mnDesenhar(o) {
    var a = o.querySelector('#g2mn-abas'), c = o.querySelector('#g2mn-corpo'); if (!a || !c) return;
    var folha = o.firstElementChild; if (folha) { folha.style.minHeight = '75vh'; folha.scrollTop = 0; }   // USUARIOS-19: a janela não encolhe nem pula ao trocar de aba
    a.innerHTML = mnAbas();
    var d = MN.dados || {}, podeAlt = !!d.podeAlterar;
    var aviso = podeAlt ? '' : '<div style="font-size:12px;color:var(--g-warning-ink);background:var(--g-warning-soft);border-radius:10px;padding:8px 10px;margin-bottom:10px">Só o master altera. Você está vendo.</div>';
    try { c.innerHTML = aviso + mnDicaAba() + (MN.aba === 'niv' ? mnNiveis(d, podeAlt) : MN.aba === 'fun' ? mnListaFuncoes() : MN.aba === 'del' ? '<div id="g2mn-del"></div>' : mnModulos(d, podeAlt));
      if (MN.aba === 'del') { var dl = c.querySelector('#g2mn-del'); if (window.G2_DELEG && podeAlt) window.G2_DELEG.abaMaster(dl); else dl.innerHTML = '<div class="g-empty">Só o Master define o que os líderes podem liberar.</div>'; } }
    catch (e) { console.warn('[2Gather][módulos e níveis]', e); c.innerHTML = '<div class="g-empty">Não foi possível mostrar esta aba: ' + esc(e && e.message || e) + '</div>'; }
  }
  /* USUARIOS-51: o que cada aba faz, para a igreja não confundir Módulos com Níveis */
  var MN_DICA = { mod: 'Escolha um módulo para ver quem o tem e quais funções ele libera. Ligar um módulo aqui ou na aba Níveis é a mesma configuração.',
    niv: 'Escolha um nível para ver todos os módulos dele. É a mesma configuração da aba Módulos; as funções de cada módulo ficam lá.',
    fun: 'Só consulta: nada se liga nesta aba.',
    del: 'O que os líderes podem liberar para a própria equipe.' };
  function mnDicaAba() { return '<div style="font-size:12.5px;line-height:1.45;color:var(--g-muted);margin-bottom:10px">' + (MN_DICA[MN.aba] || MN_DICA.mod) + '</div>'; }
  var MN_REGRA = { life_home: 'Não se liga por nível: vem do vínculo com o GC e do Lar de Vida (veja a aba Funções).',
    ministries: 'Vem da equipe do ministério.', kids: 'Vem da equipe do Kids.', config: 'Não se liga por nível. Só o Master salva; o Pastor vê.' };
  function mnRegra(code) { return MN_REGRA[code] || 'Não se liga por nível: segue o perfil da pessoa.'; }
  function mnNomeNivel(code) { var n = ((MN.dados || {}).niveis || []).filter(function (x) { return x.code === code; })[0]; return n ? n.nome : code; }
  /* ── aba Módulos: cada módulo com quem tem e as funções ── */
  function mnModulos(d, podeAlt) {
    var ms = d.modulos || [], niv = d.niveis || [], h = '', grupo = '';
    ms.forEach(function (m) {
      if (m.tipo !== 'adicional' && grupo !== 'base') { grupo = 'base'; h += '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:6px 0 6px">Módulos da igreja</div>'; }
      if (m.tipo === 'adicional' && grupo !== 'adic') { grupo = 'adic'; h += '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:16px 0 2px">Módulos adicionais</div>' +
        '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px">Dados só a uma pessoa, na ficha dela (Usuários). Não entram em nenhum nível.</div>'; }
      var aberto = MN.aberto === m.code, liga = 0;
      if (m.niveis) niv.forEach(function (n) { if (m.niveis[n.code]) liga++; });
      var resumo = m.tipo === 'adicional' ? (m.usuarios || 0) + ' pessoa(s)' : m.code === MURAL_TODOS ? 'para todos os usuários' : liga === niv.length ? 'todos os níveis' : liga ? liga + ' de ' + niv.length + ' níveis' : 'nenhum nível';   // USUARIOS-30
      h += '<div class="g-card" style="margin-bottom:8px;padding:0;overflow:hidden">' +
        '<div data-mn-mod="' + esc(m.code) + '" style="display:flex;align-items:center;gap:10px;padding:12px 14px;cursor:pointer">' +
          '<div style="flex:1;min-width:0"><b style="font-size:15px">' + esc(m.nome) + '</b>' +
          '<div style="font-size:12px;color:var(--g-muted)">' + esc(resumo) + (mnPronto(m) || m.tipo === 'adicional' || m.code === MURAL_TODOS ? '' : ' · não se liga por nível') + (m.ajustado ? ' · <span style="color:var(--g-warning-ink)">ajustado nesta igreja</span>' : '') + '</div></div>' +
          '<span style="color:var(--g-muted);font-size:18px;transform:rotate(' + (aberto ? '90' : '0') + 'deg)">›</span></div>' +
        (aberto ? '<div style="padding:0 14px 12px;border-top:1px solid var(--g-line)">' + mnDetalheModulo(m, niv, podeAlt) + '</div>' : '') + '</div>';
    });
    return h || '<div class="g-empty">Nenhum módulo.</div>';
  }
  function mnDetalheModulo(m, niv, podeAlt) {
    var h = '<div style="font-size:12.5px;color:var(--g-muted);margin:10px 0 8px;line-height:1.45">' + esc(m.descricao || '') + '</div>';
    if (m.tipo === 'adicional') {
      return h + '<div style="font-size:13px"><b>' + (m.usuarios || 0) + '</b> pessoa(s) com este módulo.</div>' +
        '<button type="button" class="g-btn g-btn--outline" data-mn-usu="1" style="width:100%;margin-top:8px">Dar ou tirar na ficha do usuário ›</button>' +
        mnFuncoesAdic(m, podeAlt);   // USUARIOS-23 (ADIC_1)
    }
    if (m.code === MURAL_TODOS) {   // USUARIOS-30: para todos, sem liga/desliga por nível
      return h + '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin-bottom:2px">Quem tem</div><div>' +
        niv.map(function (n) { return mnChip(n.nome, true, 'data-mn-liga="' + esc(m.code) + '|' + esc(n.code) + '" data-trava="1"', true); }).join('') + '</div>' +
        '<div style="font-size:12px;color:var(--g-muted);margin-top:6px">Liberado a todos os usuários ativos da igreja, em qualquer nível e também a quem só tem módulos adicionais.</div>' +
        muralRegras() + (MN.fn ? mnFuncoesNivel(m, niv, podeAlt) : '');
    }
    var soAdic = m.code === 'atendimento';   // USUARIOS-39 (ATEND_PERM_2): Atendimento não é dado por nível, só pelos adicionais
    var edita = podeAlt && m.pronto && !soAdic;   // ligar/desligar por nível: só módulo pronto no banco (v39_level_module_set)
    h += '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin-bottom:2px">Quem tem</div><div>' +
      niv.map(function (n) {
        var on = !!(m.niveis || {})[n.code], trava = !edita || n.code === 'pastor';
        return mnChip(n.nome, on, 'data-mn-liga="' + esc(m.code) + '|' + esc(n.code) + '"' + (trava ? ' data-trava="1"' : ''), trava);
      }).join('') + '</div>';
    if (soAdic) h += '<div style="font-size:12px;color:var(--g-ink);background:var(--g-warning-soft);border-radius:10px;padding:8px 10px;margin-top:8px;line-height:1.45">Não é dado por nível. Quem usa o Atendimento recebe, na ficha da pessoa, o adicional <b>Atendente WhatsApp</b> (ver e responder) ou <b>Gestor do Atendimento</b> (tudo). Veja em Módulos adicionais, logo abaixo.</div>' +
      '<button type="button" class="g-btn g-btn--outline" data-mn-usu="1" style="width:100%;margin-top:8px">Dar ou tirar na ficha do usuário ›</button>';
    else if (!mnPronto(m)) h += '<div style="font-size:12px;color:var(--g-muted);margin-top:6px">' + esc(mnRegra(m.code)) + '</div>';
    else if (!m.pronto) h += '<div style="font-size:12px;color:var(--g-muted);margin-top:6px">Não se liga por nível. As funções abaixo já valem.</div>';
    if (m.code === 'gcs') h += mnFuncoesGC(podeAlt);
    if ((m.code === 'ministries' || m.code === 'kids') && MN.min) h += mnFuncoesMin(m.code, podeAlt);
    if (MN.fn) h += mnFuncoesNivel(m, niv, podeAlt);   // USUARIOS-22
    return h;
  }
  /* funções do GC: o que o participante e a liderança fazem no GC (padrão de todos os GCs da igreja) */
  function mnFuncoesGC(podeAlt) {
    if (!MN.gc) return '<div style="font-size:12px;color:var(--g-muted);margin-top:10px">Funções do GC: não foi possível carregar.</div>';
    var col = [['participante', 'Participante'], ['lideranca', 'Liderança']];
    return '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:14px 0 4px">Funções no GC</div>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:6px;line-height:1.45">Participante: Discípulo (e Voluntário liberado). Liderança: líder, co-líder e supervisor do setor. Vale para todos os GCs; para uma pessoa só, use a ficha dela.</div>' +
      '<div style="display:grid;grid-template-columns:1fr 76px 76px;align-items:center;font-size:11.5px;color:var(--g-muted);font-weight:700;padding:4px 0">' +
        '<span></span><span style="text-align:center">Participante</span><span style="text-align:center">Liderança</span></div>' +
      MN.gc.map(function (p) {
        var trava = !podeAlt || p.critica || p.code === 'gcs.assignments.manage';
        return '<div style="display:grid;grid-template-columns:1fr 76px 76px;align-items:center;padding:7px 0;border-top:1px solid var(--g-line)">' +
          '<span style="font-size:13px;line-height:1.3">' + esc(p.nome) + mnSemEf(p.code) + (p.critica ? ' <span style="font-size:11px;color:var(--g-muted)">🔒 só master</span>' : '') +
            (p.ajustado ? ' <span style="font-size:11px;color:var(--g-warning-ink)">· ajustado</span>' : '') + '</span>' +
          col.map(function (c) {
            var on = !!p[c[0]];
            return '<span style="text-align:center"><button type="button" data-mn-gc="' + esc(p.code) + '|' + c[0] + '"' + (trava ? ' data-trava="1"' : '') +
              ' style="width:30px;height:30px;border-radius:50%;border:1.5px solid ' + (on ? MN_COR.on : MN_COR.borda) + ';cursor:' + (trava ? 'default' : 'pointer') + ';font-size:15px;font-weight:700;background:' + (on ? MN_COR.on : MN_COR.off) + ';color:' + (on ? MN_COR.onTxt : MN_COR.offTxt) + (trava ? ';opacity:.6' : '') + '">' + (on ? '✓' : '–') + '</button></span>';
          }).join('') + '</div>';
      }).join('') +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">Master pode tudo em todos os GCs. Pastor também, menos excluir o GC.</div>';
  }
  /* USUARIOS-21 (MIN_PERM_1): funções de Ministérios / Kids: o que o voluntário e o líder da equipe fazem (padrão de todas as equipes da igreja) */
  var MIN_NOME = {   // USUARIOS-21: textos da tabela aprovada (os nomes antigos do banco vêm sem acento)
    'ministries.view': 'Ver a equipe e os eventos do ministério', 'ministries.schedules.respond': 'Ver a escala e responder à escala',
    'ministries.schedules.manage': 'Montar a escala e as salas do evento', 'ministries.events.manage': 'Criar e editar eventos do ministério',
    'ministries.members.manage': 'Incluir ou tirar pessoas da equipe', 'ministries.functions.manage': 'Criar e editar as funções da equipe',
    'ministries.details.manage': 'Editar descrição, propósito e observações do ministério' };
  function nomeMin(p) { return MIN_NOME[p.code] || p.nome || p.code; }
  function mnFuncoesMin(mod, podeAlt) {
    var fs = (MN.min.funcoes || []).filter(function (p) { return p.modulo === mod; });
    var col = [['voluntario', 'Voluntário'], ['lider', 'Líder']];
    return '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:14px 0 4px">' + (mod === 'kids' ? 'Funções no Kids' : 'Funções na equipe do ministério') + '</div>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:6px;line-height:1.45">' + (mod === 'kids' ? 'Valem na equipe do Kids. Ver a equipe, a escala e montar as salas ficam em Ministérios.' :
        'Valem em todas as equipes (inclusive o Kids). Voluntário: quem está na equipe. Líder: líder e auxiliar do ministério e quem é líder ou coordenador na equipe.') +
        ' Para uma pessoa só, use a ficha dela.</div>' +
      '<div style="display:grid;grid-template-columns:1fr 76px 76px;align-items:center;font-size:11.5px;color:var(--g-muted);font-weight:700;padding:4px 0">' +
        '<span></span><span style="text-align:center">Voluntário</span><span style="text-align:center">Líder</span></div>' +
      fs.map(function (p) {
        var trava = !podeAlt || !MN.min.podeAlterar;
        return '<div style="display:grid;grid-template-columns:1fr 76px 76px;align-items:center;padding:7px 0;border-top:1px solid var(--g-line)">' +
          '<span style="font-size:13px;line-height:1.3">' + esc(nomeMin(p)) + (p.ajustado ? ' <span style="font-size:11px;color:var(--g-warning-ink)">· ajustado</span>' : '') +
            (p.descricao ? '<span style="display:block;font-size:11px;color:var(--g-muted)">' + esc(p.descricao) + '</span>' : '') + '</span>' +
          col.map(function (c) {
            var on = !!p[c[0]];
            return '<span style="text-align:center"><button type="button" data-mn-min="' + esc(p.code) + '|' + c[0] + '"' + (trava ? ' data-trava="1"' : '') +
              ' style="width:30px;height:30px;border-radius:50%;border:1.5px solid ' + (on ? MN_COR.on : MN_COR.borda) + ';cursor:' + (trava ? 'default' : 'pointer') + ';font-size:15px;font-weight:700;background:' + (on ? MN_COR.on : MN_COR.off) + ';color:' + (on ? MN_COR.onTxt : MN_COR.offTxt) + (trava ? ';opacity:.6' : '') + '">' + (on ? '✓' : '–') + '</button></span>';
          }).join('') + '</div>';
      }).join('') +
      (mod === 'ministries' ? '<div style="display:grid;grid-template-columns:1fr 152px;align-items:center;padding:7px 0;border-top:1px solid var(--g-line)"><span style="font-size:13px">' + esc((MN.min.critica || {}).nome || 'Criar, editar ou inativar o ministério') + '</span>' +
        '<span style="text-align:center;font-size:11.5px;color:var(--g-muted)">🔒 só master e pastor</span></div>' : '') +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-top:6px">Master e pastor podem tudo em todos os ministérios. A função só vale na equipe em que a pessoa está.</div>';
  }
  /* USUARIOS-22 (ACESSO_MOD_2): funções dos módulos do nível. Cada função mostra os níveis que a têm (toque liga/desliga; só o master,
     com motivo). Vale só se o módulo também estiver ligado no nível (acima). Pastor sempre tem; críticas (Usuários, Configurações) travadas.
     A Secretaria (módulo adicional) aparece só para leitura: muda na próxima etapa (ADIC_1). */
  var FN_NOME = {
    'worship.view': 'Ver os cultos e eventos', 'worship.attendance.manage': 'Cadastrar visitantes no culto',
    'worship.create': 'Criar e liberar cultos e eventos', 'worship.update': 'Recados e tema do culto',
    'people.view_restricted': 'Consultar o cadastro completo (telefone, endereço)', 'people.update': 'Editar o cadastro de qualquer pessoa',
    'people.journey.manage': 'Editar as etapas da jornada', 'pastoral.schedule': 'Agendar atendimentos pastorais', 'pastoral.cabinet.view': 'Ver o Gabinete', 'pastoral.care': 'Ter agenda pastoral e atender',
    'general_meetings.create': 'Criar treinamentos e reuniões e fazer a chamada', 'access.request.approve': 'Aprovar usuários e acessos',
    'access.view': 'Ver as configurações da igreja' };
  var FN_OBS = { 'worship.update': 'Grava junto com o culto: precisa também de "Criar e liberar cultos e eventos".' };
  /* USUARIOS-23 (ADIC_1): o que o módulo adicional libera nesta igreja (todas as funções do sistema, por grupo) */
  function mnAdicCarregar(code) {
    var o = $('g2-acessos-modal');
    MN.adic[code] = 'carregando';
    return rpc('v39_addon_functions_get', { p_church_id: igrejaId(), p_code: code })
      .then(function (r) { MN.adic[code] = r && Array.isArray(r.funcoes) ? r : false; }, function (e) { MN.adic[code] = semFuncao(e) ? false : { erro: traduz(e) }; })
      .then(function () { if (o && MN.aberto === code) mnDesenhar(o); });
  }
  function mnFuncoesAdic(m, podeAlt) {
    if (ADIC_CODES.indexOf(m.code) < 0) return '';
    var d = MN.adic[m.code];
    if (d === undefined) { mnAdicCarregar(m.code); d = 'carregando'; }
    if (d === 'carregando') return '<div style="font-size:12px;color:var(--g-muted);margin-top:10px">Carregando as funções...</div>';
    if (d === false) return '';   // banco sem ADIC_1: como antes
    if (d.erro) return '<div style="font-size:12px;color:var(--g-danger);margin-top:10px">' + esc(d.erro) + '</div>';
    var alt = podeAlt && d.podeAlterar, grupos = {};
    (d.funcoes || []).forEach(function (f) { (grupos[f.modulo] = grupos[f.modulo] || []).push(f); });
    var ks = Object.keys(grupos).sort(function (a, b) {
      var la = grupos[a].filter(function (f) { return f.liberada; }).length, lb = grupos[b].filter(function (f) { return f.liberada; }).length;
      return (lb > 0) - (la > 0) || nomeModulo(a).localeCompare(nomeModulo(b), 'pt-BR');
    });
    var tot = (d.funcoes || []).filter(function (f) { return f.liberada; }).length;
    return '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:14px 0 4px">O que este módulo libera nesta igreja · ' + tot + ' função(ões)</div>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:6px;line-height:1.45">Vale para todas as pessoas que têm este módulo, só nesta igreja. ' +
        (alt ? 'Toque na função para liberar ou tirar.' : '') + ' "Ajustado" = diferente do padrão do 2Gather.</div>' +
      ks.map(function (k) {
        var fs = grupos[k], n = fs.filter(function (f) { return f.liberada; }).length, aj = fs.some(function (f) { return f.ajustado; });
        return '<details data-mn-adg="' + esc(k) + '"' + (MN.adGrupo === k ? ' open' : '') + ' style="border-top:1px solid var(--g-line);padding:6px 0">' +
          '<summary style="cursor:pointer;display:flex;align-items:center;gap:8px;list-style:none"><span style="flex:1;font-size:13px;font-weight:600">' + esc(nomeModulo(k)) +
            (aj ? ' <span style="font-size:11px;color:var(--g-warning-ink)">· ajustado</span>' : '') + '</span>' +
            '<span style="border-radius:999px;padding:1px 8px;font-size:11.5px;font-weight:700;background:' + (n ? (n === fs.length ? 'var(--g-success)' : 'var(--g-warning)') : 'var(--g-cloud)') + ';color:' + (n ? 'var(--g-on-ink)' : 'var(--g-muted)') + '">' + n + '/' + fs.length + '</span></summary>' +
          fs.map(function (f) {
            var tv = !alt || f.critica;
            return '<div style="display:flex;align-items:center;gap:8px;padding:5px 0 5px 4px">' +
              '<div style="flex:1;min-width:0;font-size:12.5px;line-height:1.3">' + esc(FN_NOME[f.code] || f.nome || f.code) + mnSemEf(f.code) +
                (/high|alta|sens|crit/i.test(f.sensibilidade || '') ? ' <span style="font-size:11px;color:var(--g-danger);font-weight:700">· sensível</span>' : '') +
                (f.critica ? ' <span style="font-size:11px;color:var(--g-muted)">🔒 só o Pastor</span>' : '') +
                (f.ajustado ? ' <span style="font-size:11px;color:var(--g-warning-ink)">· ajustado (padrão: ' + (f.padrao ? 'liberada' : 'não') + ')</span>' : '') + '</div>' +
              mnChip(f.liberada ? 'Liberada' : 'Não', !!f.liberada, 'data-mn-ad="' + esc(m.code) + '|' + esc(f.code) + '"' + (tv ? ' data-trava="1"' : ''), tv) + '</div>';
          }).join('') + '</details>';
      }).join('');
  }
  function mnFuncoesNivel(m, niv, podeAlt) {
    var fs = (MN.fn.funcoes || []).filter(function (f) { return f.modulo === m.code; });
    if (!fs.length) return '';
    var alt = podeAlt && MN.fn.podeAlterar;
    return '<div style="font-size:12px;font-weight:700;color:var(--g-ink);margin:14px 0 4px">Funções do módulo</div>' +
      '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:6px;line-height:1.45">Toque no nível para ligar ou desligar a função. Só vale para o nível que também tem o módulo ligado. Para uma pessoa só, use a ficha dela.</div>' +
      fs.map(function (f) {
        var trava = !alt || f.critica || !m.pronto, nv = f.niveis || {};
        return '<div style="padding:8px 0;border-top:1px solid var(--g-line)">' +
          '<div style="font-size:13px;font-weight:600;line-height:1.3">' + esc(FN_NOME[f.code] || f.nome || f.code) + mnSemEf(f.code) +
            (f.critica ? ' <span style="font-size:11px;color:var(--g-muted)">🔒 só o Pastor</span>' : '') + (f.ajustado ? ' <span style="font-size:11px;color:var(--g-warning-ink)">· ajustado</span>' : '') + '</div>' +
          (FN_OBS[f.code] ? '<div style="font-size:11px;color:var(--g-muted)">' + esc(FN_OBS[f.code]) + '</div>' : '') +
          '<div>' + niv.map(function (n) {
            var tv = trava || n.code === 'pastor';
            return mnChip(n.nome, !!nv[n.code], 'data-mn-fn="' + esc(f.code) + '|' + esc(n.code) + '"' + (tv ? ' data-trava="1"' : ''), tv);
          }).join('') + '</div>' +
          '<div style="font-size:11px;color:var(--g-muted)">Secretaria (módulo adicional): ' + (nv.secretary ? 'tem' : 'não tem') + ' · muda em Módulos adicionais › Secretaria</div></div>';
      }).join('');
  }
  /* ── aba Níveis: cada nível com os módulos ligados ── */
  function mnNiveis(d, podeAlt) {
    var niv = d.niveis || [], ms = (d.modulos || []).filter(function (m) { return m.tipo !== 'adicional'; });
    if (!niv.some(function (n) { return n.code === MN.nivel; })) MN.nivel = (niv[1] || niv[0] || {}).code;
    var h = '<div style="display:flex;gap:6px;overflow-x:auto;padding-bottom:4px;margin-bottom:6px">' + niv.map(function (n) {
      var on = n.code === MN.nivel;
      return '<button type="button" data-mn-niv="' + esc(n.code) + '" style="flex:0 0 auto;border:1.5px solid ' + (on ? MN_COR.on : MN_COR.borda) + ';border-radius:999px;padding:7px 14px;font-weight:700;font-size:13.5px;cursor:pointer;background:' + (on ? MN_COR.on : 'var(--g-surface)') + ';color:' + (on ? MN_COR.onTxt : MN_COR.offTxt) + '">' + esc(n.nome) + '</button>';
    }).join('') + '</div>';
    h += '<div class="g-sm g-muted" style="margin-bottom:16px">' + esc(MN_NIVEL_TXT[MN.nivel] || '') + '</div>';
    var nOn = ms.filter(function (m) { return (m.niveis || {})[MN.nivel]; }).length;
    h += '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px"><b style="color:var(--g-ink)">' + nOn + '</b> de ' + ms.length + ' módulos ligados</div>';
    h += ms.map(function (m) {
      var on = m.code === MURAL_TODOS || !!(m.niveis || {})[MN.nivel], trava = !podeAlt || !m.pronto || MN.nivel === 'pastor' || m.code === MURAL_TODOS;   // USUARIOS-30
      return '<div style="display:flex;align-items:center;gap:10px;padding:10px 2px;border-top:1px solid var(--g-line)">' +
        '<div style="flex:1;min-width:0"><div style="font-size:14px;font-weight:600">' + esc(m.nome) + '</div>' +
        '<div style="font-size:11.5px;color:var(--g-muted)">' + (m.code === MURAL_TODOS ? 'Para todos os usuários' : esc(MN_TIPO[m.tipo] || '') + (m.pronto ? '' : mnPronto(m) ? ' · funções em Módulos' : ' · não se liga por nível')) + '</div></div>' +   // USUARIOS-30
        '<button type="button" data-mn-liga="' + esc(m.code) + '|' + esc(MN.nivel) + '"' + (trava ? ' data-trava="1"' : '') + ' aria-label="' + esc(m.nome) + '" ' +
          'style="flex:0 0 auto;width:50px;height:28px;border-radius:999px;border:0;position:relative;cursor:' + (trava ? 'default' : 'pointer') + ';background:' + (on ? MN_COR.on : MN_COR.off) + ';box-shadow:inset 0 0 0 1.5px ' + (on ? MN_COR.on : MN_COR.trilho) + (trava ? ';opacity:.5' : '') + '">' +
          '<span style="position:absolute;top:3px;left:' + (on ? '25px' : '3px') + ';width:22px;height:22px;border-radius:50%;background:' + (on ? 'var(--g-surface)' : MN_COR.trilho) + ';box-shadow:var(--g-shadow)"></span></button></div>';
    }).join('');
    h += '<div style="font-size:11.5px;color:var(--g-muted);margin-top:10px;line-height:1.45">Os módulos adicionais (Recepção, Secretaria, Tesouraria, Profissional de saúde) não ficam no nível: são dados na ficha de cada pessoa. GC, casa e equipe valem só onde a pessoa está.</div>';
    return h;
  }
  function mnClique(ev) {
    var o = $('g2-acessos-modal'); if (!o) return;
    var t = ev.target.closest && ev.target.closest('[data-mn-aba],[data-mn-mod],[data-mn-niv],[data-mn-liga],[data-mn-gc],[data-mn-min],[data-mn-fn],[data-mn-usu],[data-mn-ad],[data-mn-adg] > summary'); if (!t) return;
    if (t.tagName === 'SUMMARY') { var gk = t.parentNode.getAttribute('data-mn-adg'); MN.adGrupo = t.parentNode.open ? '' : gk; return; }   // USUARIOS-23: lembra o grupo aberto
    if (t.hasAttribute('data-mn-aba')) { MN.aba = t.getAttribute('data-mn-aba'); if (!MN.dados || !MN.dados.modulos) return mnCarregar(o); return mnDesenhar(o); }
    if (t.hasAttribute('data-mn-mod')) { var c = t.getAttribute('data-mn-mod'); MN.aberto = MN.aberto === c ? '' : c; return mnDesenhar(o); }
    if (t.hasAttribute('data-mn-niv')) { MN.nivel = t.getAttribute('data-mn-niv'); return mnDesenhar(o); }
    if (t.hasAttribute('data-mn-usu')) return abrirUsuarios();
    if (t.getAttribute('data-trava')) {
      var d = MN.dados || {};
      if ((t.getAttribute('data-mn-liga') || '').split('|')[0] === MURAL_TODOS) return toast('O mural é para todos os usuários da igreja.');   // USUARIOS-30
      return toast(!d.podeAlterar ? 'Só o master altera.' : (t.getAttribute('data-mn-liga') || '').split('|')[1] === 'pastor' ? 'O Pastor tem todos os módulos.' :
        (t.getAttribute('data-mn-fn') || '').split('|')[1] === 'pastor' ? 'O Pastor tem todas as funções.' : 'Este item não se liga por aqui. A regra está no próprio módulo ou na aba Funções.');
    }
    if (t.hasAttribute('data-mn-liga')) {
      var p = t.getAttribute('data-mn-liga').split('|'), m = (MN.dados.modulos || []).filter(function (x) { return x.code === p[0]; })[0] || {};
      var ligar = !(m.niveis || {})[p[1]];
      return pedirMotivo((ligar ? 'Ligar' : 'Desligar') + ' o módulo "' + (m.nome || p[0]) + '" no nível ' + mnNomeNivel(p[1]) + '.' + (p[0] === 'gcs' && p[1] === 'volunteer_level' ? '\nVale para todos os voluntários que participam de GC.' : '')).then(function (mot) {   // PROMPT-1
        if (!mot) return;
        t.disabled = true;
        return rpc('v39_level_module_set', { p_church_id: igrejaId(), p_level_code: p[1], p_module_code: p[0], p_enabled: ligar, p_reason: mot })
          .then(function () { toast('Módulo ' + (ligar ? 'ligado' : 'desligado') + ' ✓'); recarregarAcessoGC(); return mnCarregar(o); })
          .catch(function (e) { t.disabled = false; toast(traduz(e), 5000, true); });
      });
    }
    if (t.hasAttribute('data-mn-gc')) {
      var q = t.getAttribute('data-mn-gc').split('|'), f = (MN.gc || []).filter(function (x) { return x.code === q[0]; })[0] || {};
      var lig = !f[q[1]];
      return pedirMotivo((lig ? 'Ligar' : 'Desligar') + ' "' + (f.nome || q[0]) + '" para ' + (q[1] === 'lideranca' ? 'a liderança' : 'os participantes') + ' de todos os GCs.').then(function (mo) {   // PROMPT-1
        if (!mo) return;
        t.disabled = true;
        return rpc('v39_gc_role_defaults_set', { p_church_id: igrejaId(), p_role: q[1], p_permission_code: q[0], p_allowed: lig, p_reason: mo })
          .then(function () { toast('Função do GC atualizada ✓'); recarregarAcessoGC(); return mnCarregar(o); })
          .catch(function (e) { t.disabled = false; toast(traduz(e), 5000, true); });
      });
    }
    if (t.hasAttribute('data-mn-ad')) {   // USUARIOS-23 (ADIC_1)
      var ad = t.getAttribute('data-mn-ad').split('|'), da = MN.adic[ad[0]] || {}, fa = (da.funcoes || []).filter(function (x) { return x.code === ad[1]; })[0] || {};
      var mod = ((MN.dados || {}).modulos || []).filter(function (x) { return x.code === ad[0]; })[0] || {};
      var la = !fa.liberada;
      return pedirMotivo((la ? 'Liberar' : 'Tirar') + ' "' + (FN_NOME[fa.code] || fa.nome || ad[1]) + '" do módulo adicional ' + (mod.nome || ad[0]) + ' nesta igreja.\nVale para todas as pessoas que têm este módulo.').then(function (ma) {   // PROMPT-1
        if (!ma) return;
        t.disabled = true;
        return rpc('v39_addon_function_set', { p_church_id: igrejaId(), p_code: ad[0], p_permission_code: ad[1], p_allowed: la, p_reason: ma })
          .then(function () { toast('Função ' + (la ? 'liberada' : 'tirada') + ' ✓. Vale no próximo acesso das pessoas.', 5000); return mnAdicCarregar(ad[0]).then(function () { if (ad[0] === 'secretary') return mnCarregar(o); }); })
          .catch(function (e) { t.disabled = false; toast(traduz(e), 5000, true); });
      });
    }
    if (t.hasAttribute('data-mn-fn')) {   // USUARIOS-22 (ACESSO_MOD_2)
      var w = t.getAttribute('data-mn-fn').split('|'), ff = ((MN.fn || {}).funcoes || []).filter(function (x) { return x.code === w[0]; })[0] || {};
      var on2 = !(ff.niveis || {})[w[1]];
      return pedirMotivo((on2 ? 'Ligar' : 'Desligar') + ' "' + (FN_NOME[ff.code] || ff.nome || w[0]) + '" para o nível ' + mnNomeNivel(w[1]) + '.').then(function (mf) {   // PROMPT-1
        if (!mf) return;
        t.disabled = true;
        return rpc('v39_level_function_set', { p_church_id: igrejaId(), p_level_code: w[1], p_permission_code: w[0], p_allowed: on2, p_reason: mf })
          .then(function () { toast('Função ' + (on2 ? 'ligada' : 'desligada') + ' ✓. Vale no próximo acesso das pessoas.', 5000); return mnCarregar(o); })
          .catch(function (e) { t.disabled = false; toast(traduz(e), 5000, true); });
      });
    }
    if (t.hasAttribute('data-mn-min')) {   // USUARIOS-21 (MIN_PERM_1)
      var r = t.getAttribute('data-mn-min').split('|'), fm = ((MN.min || {}).funcoes || []).filter(function (x) { return x.code === r[0]; })[0] || {};
      var lg = !fm[r[1]];
      return pedirMotivo((lg ? 'Ligar' : 'Desligar') + ' "' + nomeMin(fm) + '" para ' + (r[1] === 'lider' ? 'os líderes' : 'os voluntários') + ' de todas as equipes.').then(function (mt) {   // PROMPT-1
        if (!mt) return;
        t.disabled = true;
        return rpc('v39_min_role_defaults_set', { p_church_id: igrejaId(), p_role: r[1], p_permission_code: r[0], p_allowed: lg, p_reason: mt })
          .then(function () { toast('Função do ministério atualizada ✓'); return mnCarregar(o); })
          .catch(function (e) { t.disabled = false; toast(traduz(e), 5000, true); });
      });
    }
  }
  /* USUARIOS-24 (CADASTRO_2): o que aparece na tela Solicitar acesso (antes, na ficha de cada perfil em Níveis e perfis) */
  var CAD_GRUPOS = [['jornada', 'Nível na igreja', 'Um por pessoa. O nível puxa os módulos de Módulos e níveis.']];
  function cadGrupo(p) { return ehVisao(p) ? 'visao' : p.grupo === 'jornada' ? 'jornada' : 'funcao'; }
  function cadPerfisDesenhar(box, ps, aberto) {
    var h = '<div style="font-weight:700;margin:2px 0 2px">O que aparece na tela Solicitar acesso</div>' +
      '<div style="font-size:12px;color:var(--g-muted);margin-bottom:6px;line-height:1.45">A pessoa escolhe o nível e marca os ministérios em que serve. ' +
        'Na liberação você confirma: o nível puxa os módulos (Módulos e níveis), a equipe do ministério puxa as funções do ministério, e os módulos adicionais (Secretaria, Tesouraria, Profissional de saúde) você dá na ficha do usuário.</div>';
    CAD_GRUPOS.forEach(function (g) {
      var l = ps.filter(function (p) { return cadGrupo(p) === g[0]; });
      if (!l.length) return;
      l.sort(function (a, b) { var ca = a.cadastro || {}, cb = b.cadastro || {};
        return (cb.mostrar ? 1 : 0) - (ca.mostrar ? 1 : 0) || (ca.ordem == null ? 100 : ca.ordem) - (cb.ordem == null ? 100 : cb.ordem) || nomePerfil(a).localeCompare(nomePerfil(b), 'pt-BR'); });
      h += '<div style="font-size:12px;font-weight:700;color:var(--g-muted);text-transform:uppercase;letter-spacing:.04em;margin:12px 0 2px">' + esc(g[1]) + '</div>' +
        '<div style="font-size:11.5px;color:var(--g-muted);margin-bottom:4px">' + esc(g[2]) + '</div>';
      l.forEach(function (p) {
        var c = p.cadastro || {}, ab = aberto === p.code, equipe = g[0] === 'visao', ehP2 = g[0] === 'funcao';
        h += '<div class="g-card" style="margin-bottom:6px;padding:0;overflow:hidden"><div data-cadp="' + esc(p.code) + '" style="display:flex;align-items:center;gap:10px;padding:10px 12px;cursor:pointer">' +
          '<span style="width:22px;height:22px;border-radius:50%;flex:0 0 22px;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;background:' + (c.mostrar ? 'var(--g-success)' : 'var(--g-cloud)') + ';color:' + (c.mostrar ? 'var(--g-on-ink)' : 'var(--g-muted)') + '">' + (c.mostrar ? '✓' : '') + '</span>' +
          '<div style="flex:1;min-width:0"><div style="font-size:14px;font-weight:600">' + esc(c.mostrar && c.rotulo ? c.rotulo : nomePerfil(p)) + '</div>' +
          '<div style="font-size:11.5px;color:var(--g-muted)">' + (c.mostrar ? 'aparece · ordem ' + esc(c.ordem == null ? 100 : c.ordem) + (c.rotulo && c.rotulo !== nomePerfil(p) ? ' · perfil ' + esc(nomePerfil(p)) : '') + (c.pedeGc ? ' · pede GC' : '') : 'não aparece') +
            (equipe && p.ministerio ? ' · ' + esc(p.ministerio) : '') + (p.ativo === false ? ' · <b style="color:var(--g-danger)">inativo</b>' : '') + '</div></div>' +
          '<span style="color:var(--g-muted);font-size:18px;transform:rotate(' + (ab ? '90' : '0') + 'deg)">›</span></div>' +
          (!ab ? '' : '<div style="padding:0 12px 12px;border-top:1px solid var(--g-line)">' +
            '<label style="display:flex;gap:10px;align-items:center;font-weight:600;cursor:pointer;margin-top:10px"><input type="checkbox" id="g2cp-mostrar"' + (c.mostrar ? ' checked' : '') + ' style="width:auto"> Mostrar no cadastro</label>' +
            '<label>Nome mostrado</label><input id="g2cp-rotulo" maxlength="80" value="' + esc(c.rotulo || nomePerfil(p)) + '">' +
            '<label>Explicação curta (opcional)</label><input id="g2cp-exp" maxlength="200" value="' + esc(c.explicacao || '') + '" placeholder="Ex.: ajuda nas salas do Kids">' +
            '<label>Ordem na lista</label><input id="g2cp-ordem" type="number" min="0" max="999" value="' + esc(c.ordem == null ? 100 : c.ordem) + '">' +
            (equipe || ehP2 ? '' : '<label style="display:flex;gap:10px;align-items:center;font-weight:600;cursor:pointer;margin-top:8px"><input type="checkbox" id="g2cp-gc"' + (c.pedeGc ? ' checked' : '') + ' style="width:auto"> Pede GC no cadastro</label>') +
            '<button type="button" class="g-btn g-btn--primary g-btn--sm" data-cadsalvar="' + esc(p.code) + '" style="width:100%;margin-top:10px">Salvar</button></div>') + '</div>';
      });
    });
    box.innerHTML = h;
  }
  function blocoCadPerfis(box, abrirCode) {
    var ps = [], aberto = abrirCode || '';
    function carregarLista() {
      return rpc('v39_profiles_admin', { p_church_id: igrejaId() }).then(function (adm) {
        admPerfis = adm || admPerfis;
        ps = ((adm && adm.perfis) || []).filter(function (p) { return p.grupo === 'jornada' && !ehVisao(p); });   // só os níveis (modelo novo)
        if (!ps.length) { box.innerHTML = ''; return; }
        cadPerfisDesenhar(box, ps, aberto);
        if (aberto) { var a = box.querySelector('[data-cadp="' + aberto + '"]'); if (a && a.scrollIntoView) a.scrollIntoView({ block: 'center' }); }
      }, function (e) { box.innerHTML = semFuncao(e) ? '' : '<div class="g-empty">' + esc(traduz(e)) + '</div>'; });
    }
    box.addEventListener('click', function (ev) {
      var a = ev.target.closest('[data-cadp]');
      if (a) { var c = a.getAttribute('data-cadp'); aberto = aberto === c ? '' : c; return cadPerfisDesenhar(box, ps, aberto); }
      var b = ev.target.closest('[data-cadsalvar]'); if (!b) return;
      var code = b.getAttribute('data-cadsalvar'), perf = ps.filter(function (p) { return p.code === code; })[0] || { code: code };
      var dados = { mostrar: box.querySelector('#g2cp-mostrar').checked, rotulo: box.querySelector('#g2cp-rotulo').value.trim(),
                    explicacao: box.querySelector('#g2cp-exp').value.trim(), ordem: parseInt(box.querySelector('#g2cp-ordem').value, 10) };
      if (isNaN(dados.ordem)) dados.ordem = 100;
      var gc = box.querySelector('#g2cp-gc'); if (gc) dados.pedeGc = gc.checked;
      if (dados.mostrar && !dados.rotulo) return toast('Informe o nome mostrado no cadastro.');
      b.disabled = true;
      rpc('v39_profile_signup_set', { p_church_id: igrejaId(), p_profile_code: code, p: dados })
        .then(function () { toast('Cadastro atualizado ✓ ' + (dados.mostrar ? '"' + dados.rotulo + '" aparece' : nomePerfil(perf) + ' não aparece') + ' na tela Solicitar acesso.', 5000); return carregarLista(); })
        .catch(function (e) { b.disabled = false; toast(traduz(e), 5000, true); });
    });
    box.innerHTML = '<div class="g-empty">Carregando...</div>';
    return carregarLista();
  }
  function abrirCadIgreja(abrirCode) {
    var d = cadIgr.dados || {};
    var o = janela('<h2 class="g-h2" style="margin:0 0 4px">Cadastro de novos usuários</h2>' +
      '<div style="font-size:13.5px;font-weight:600">Aceita cadastro pela tela Solicitar acesso: <span class="pill ' + (d.aceita ? 'p-verde' : 'p-cinza') + '">' + (d.aceita ? 'sim' : 'não') + '</span></div>' +
      '<div style="font-size:12px;color:var(--g-muted);line-height:1.5;margin-top:6px">' + (d.temPolitica
        ? (d.aparece ? 'Esta igreja <b>aparece</b> no campo "Igreja" do cadastro (Política de Privacidade versão ' + esc(d.versaoPolitica || '') + ').' : 'Esta igreja <b>não aparece</b> no cadastro.')
        : 'Publique a Política de Privacidade desta igreja (Configurações da igreja › Privacidade e LGPD) antes de aceitar cadastros.') +
      ' Com uma igreja só liberada, o campo "Igreja" fica escondido.</div>' +
      '<div style="height:12px"></div>' + (d.aceita || d.temPolitica ? '<button class="g-btn ' + (d.aceita ? 'g-btn--outline' : 'g-btn--primary') + '" id="g2c-mudar" style="width:100%">' + (d.aceita ? 'Tirar do cadastro' : 'Liberar no cadastro') + '</button><div class="gap"></div>' : '') +
      '<div id="g2c-perfis" style="margin-top:8px"></div>' +   // USUARIOS-24 (CADASTRO_2)
      '<button class="g-btn g-btn--outline" id="g2c-x" style="width:100%;margin-top:8px">Fechar</button>');
    o.querySelector('#g2c-x').addEventListener('click', fecharJanela);
    blocoCadPerfis(o.querySelector('#g2c-perfis'), typeof abrirCode === 'string' ? abrirCode : '');
    var b = o.querySelector('#g2c-mudar'); if (!b) return;
    b.addEventListener('click', function () {
      var novo = !d.aceita;
      window.__gc.gConfirmar(novo ? 'Liberar esta igreja?' : 'Tirar esta igreja?', novo ? 'Ela passa a aparecer no campo "Igreja" da tela Solicitar acesso.' : 'Ela sai da tela Solicitar acesso. Pedidos já enviados continuam na lista para liberar.', novo ? 'Sim, liberar' : 'Sim, tirar', function () {
        b.disabled = true;
      rpc('v39_signup_church_set', { p_church_id: igrejaId(), p_aceita: novo })
        .then(function () { toast(novo ? 'Igreja liberada no cadastro ✓' : 'Igreja retirada do cadastro.'); })
        .catch(function (e) { toast(/SIGNUP_POLICY_REQUIRED/.test(String(e && (e.message || e.details))) ? 'Publique a Política de Privacidade antes de liberar o cadastro.' : 'Não foi possível salvar. Tente de novo.', 5000, true); })
        .then(function () { return carregarCadIgr(); }).then(function () { fecharJanela(); pintarBotaoUsuarios(); });
      });
    });
  }
  document.addEventListener('click', function (ev) {
    var r = ev.target.closest && ev.target.closest('[data-pa]'); if (!r || !ehMaster()) return;
    var a = r.getAttribute('data-pa');
    if (a === 'ped') carregar(true).then(abrirLista); else if (a === 'usu') abrirUsuarios(); else if (a === 'per') abrirPerfis(); else if (a === 'cad') abrirCadIgreja(); else if (a === 'mod') abrirModulosNiveis();
  });
  setInterval(pintarBotaoUsuarios, 700);
  /* item "Meus dados" no menu das iniciais */
  new MutationObserver(function () {
    var m = $('g2-umenu'); if (!m || m.querySelector('[data-g2meus]')) return;
    var ref = m.querySelector('[data-a="trocarSenha"]'); if (!ref) return;
    var it = document.createElement('button'); it.type = 'button'; it.setAttribute('data-g2meus', '1');
    it.innerHTML = '<svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M4 21c1.5-4 4.5-6 8-6s6.5 2 8 6"/></svg>Meus dados';
    it.addEventListener('click', function () { setTimeout(abrirMeusDados, 0); });
    ref.parentNode.insertBefore(it, ref);
  }).observe(document.body, { childList: true });

  /* ── tela de login: cadastro ainda não liberado ── */
  var CHAVE = 'g2_cadastro_pendente';
  function guardarPendente(u) { try { if (u) localStorage.setItem(CHAVE, String(u).toLowerCase()); } catch (e) {} }
  function usuarioPendente() { try { return localStorage.getItem(CHAVE) || ''; } catch (e) { return ''; } }
  function limparPendente() { try { localStorage.removeItem(CHAVE); localStorage.removeItem(CHAVE_INFO); } catch (e) {} pintarAvisoLogin(); }
  /* USUARIOS-40: aviso fixo na tela de login enquanto o cadastro feito neste aparelho espera a liberação (30 dias).
     Só lembra: não libera nada. Some quando a pessoa entra (o cadastro foi liberado) ou toca em "Ocultar". */
  var CHAVE_INFO = 'g2_cadastro_pendente_info';
  function infoPendente() {
    try { var i = JSON.parse(localStorage.getItem(CHAVE_INFO) || 'null'); if (i && i.em && Date.now() - i.em < 30 * 864e5) return i; } catch (e) {}
    return null;
  }
  function guardarInfo(c) {
    if (!c || !c.usuario) return;
    try { localStorage.setItem(CHAVE_INFO, JSON.stringify({ u: String(c.usuario).toLowerCase(), email: String(c.email || ''), google: !!c.google, em: Date.now() })); } catch (e) {}
  }
  function pintarAvisoLogin() {
    var card = $('b-entrar') && $('b-entrar').closest('.g-auth__card'); if (!card) return;
    var i = infoPendente(), av = $('g2-aviso-pend');
    if (!i || logado()) { if (av) av.remove(); return; }
    if (!av) { av = document.createElement('div'); av.id = 'g2-aviso-pend'; av.className = 'g-alert g-alert--warning'; av.style.cssText = 'margin:0 0 14px;text-align:left'; card.insertBefore(av, card.firstChild); }
    var dt = new Date(i.em), dia = ('0' + dt.getDate()).slice(-2) + '/' + ('0' + (dt.getMonth() + 1)).slice(-2);
    av.innerHTML = '<b>Seu cadastro está aguardando a liderança.</b><br>Enviado em ' + dia + ' (usuário <b>' + esc(i.u) + '</b>). ' +
      'O login só funciona depois que o acesso for liberado' + (i.email ? ': você recebe um e-mail em <b>' + esc(i.email) + '</b> avisando' : '') + '. ' +
      'Até lá, não precisa tentar entrar.' +
      '<div style="margin-top:6px;font-size:12.5px"><a href="#" id="g2-aviso-pend-x">Já fui liberado / não sou eu: ocultar aviso</a></div>';
    av.querySelector('#g2-aviso-pend-x').addEventListener('click', function (ev) { ev.preventDefault(); try { localStorage.removeItem(CHAVE_INFO); } catch (e) {} pintarAvisoLogin(); });
  }

  function msgLogin(texto) {
    var t = String(texto || ''); if (!t) return t;
    var u = (($('l-usuario') || {}).value || '').trim().toLowerCase();
    if (/email not confirmed|e-mail n[aã]o confirmado|confirm/i.test(t))
      return 'Confirme seu e-mail antes de entrar: abra a mensagem que enviamos e toque no link. Depois disso, seu cadastro ainda precisa ser liberado pela liderança.';
    if (/aguard|pendente|pending|aprova|n[aã]o liberad|not approved|sem acesso|inativ/i.test(t))
      return 'Seu cadastro foi recebido e está aguardando aprovação da liderança. Assim que for liberado, você consegue entrar' +
        ((infoPendente() || {}).google ? ': toque em Entrar com Google.' : ' com este usuário e senha.') + ' Você recebe um e-mail quando for liberado.';
    if (u && u === usuarioPendente() && /inv[aá]lid|incorret|n[aã]o encontrad|credenciais|invalid/i.test(t))
      return 'Seu cadastro foi recebido e está aguardando aprovação da liderança. Assim que for liberado, você consegue entrar com este usuário e senha. Se já foi liberado, confira a senha.';
    return t;
  }
  function vigiarLogin() {
    var el = $('l-erro'); if (!el || el.__g2) return !!el;
    el.__g2 = true; var trocando = false;
    new MutationObserver(function () {
      if (trocando) return; var a = el.textContent, b = msgLogin(a);
      if (b !== a) { trocando = true; el.textContent = b; trocando = false; }
    }).observe(el, { childList: true, characterData: true, subtree: true });
    return true;
  }
  function vigiarCadastroOk() {
    var ok = $('cad-ok'); if (!ok || ok.__g2) return !!ok;
    ok.__g2 = true;
    new MutationObserver(function () {
      if (ok.classList.contains('hide')) return;
      var cE = window.G2_CADASTRO_ENVIADO || {};   // USUARIOS-40 (ACESSO-14 grava)
      guardarPendente(cE.usuario || ($('l-usuario') || {}).value);
      guardarInfo(cE.usuario ? cE : { usuario: ($('l-usuario') || {}).value });
      var velho = $('g2-aviso-aprov'); if (velho) velho.remove();   // cada envio monta os passos do seu tipo
      {
        var p = document.createElement('div'); p.id = 'g2-aviso-aprov';
        p.style.cssText = 'background:var(--g-warning-soft);border-left:4px solid var(--g-warning);border-radius:8px;padding:10px;margin:10px 0;font-size:13.5px;text-align:left';
        p.innerHTML = cE.google
          ? '<b>Próximos passos</b><br>1. Aguarde a liderança liberar o seu acesso. <b>Até lá o login ainda não funciona.</b><br>2. Você recebe um e-mail quando for liberado.<br>3. Depois, toque em <b>Entrar com Google</b> com a mesma conta.'
          : '<b>Próximos passos</b><br>1. Abra seu e-mail e toque no link de confirmação.<br>2. Aguarde a liderança liberar o seu acesso. <b>Até lá o login ainda não funciona.</b> Você recebe um e-mail quando for liberado.<br>3. Depois de liberado, entre com o usuário e a senha que você criou.';
        ok.insertBefore(p, ok.children[1] || null);
      }
    }).observe(ok, { attributes: true, attributeFilter: ['class'] });
    return true;
  }

  /* ── ligação ── */
  var n = 0, t = setInterval(function () { var a = vigiarLogin(), b = vigiarCadastroOk(); if ((a && b) || ++n > 60) clearInterval(t); }, 300);
  pintarAvisoLogin(); document.addEventListener('click', function () { setTimeout(pintarAvisoLogin, 0); }, true);   // USUARIOS-40
  var mainObs = null;
  setInterval(function () {
    if (!logado()) { pendentes = []; podeAprovar = null; return; }
    if (usuarioPendente()) limparPendente();               // entrou: o cadastro foi liberado
    if (!mainObs && $('main')) { mainObs = new MutationObserver(function () { if (!$('g2-acessos')) pintar(); }); mainObs.observe($('main'), { childList: true }); }
    if (podeAprovar !== false) carregar(false);
  }, 2000);
  setInterval(function () { if (logado() && podeAprovar) carregar(true); }, 120000);

  /* ═══════════ CAD-COMPLETAR-1: aviso "Complete seus dados" no Início ═══════════
     Aparece só na tela de Início, para a própria pessoa, quando faltam nascimento, sexo, WhatsApp ou endereço (os mesmos campos de
     Meus dados; o CPF continua opcional e não entra no aviso). "Completar agora" abre Meus dados; "Agora não" esconde por 3 dias neste
     aparelho. Lê só os próprios dados (v39_get_my_profile), no máximo a cada 10 minutos; nada muda no banco. */
  var CMP = { dados: null, t: 0, lendo: false, uid: '' };
  function cmpLimpar() { CMP.dados = null; CMP.t = 0; }
  function cmpChave() { var u = cfg().usuario || {}; return 'g2_completar_adiado_' + (u.usuario || u.id || '') + '_' + (igrejaId() || ''); }
  function cmpAdiado() { try { return +(localStorage.getItem(cmpChave()) || 0) > Date.now(); } catch (e) { return false; } }
  function cmpFaltam(d) {
    if (!d || d.__erro) return [];
    var f = [];
    if (!d.nasc) f.push('data de nascimento');
    if (!d.sexo) f.push('sexo');
    if (soDig(d.fone).length < 10) f.push('WhatsApp');
    if (!String(d.endereco || '').trim() || !String(d.bairro || '').trim() || !String(d.cidade || '').trim()) f.push('endereço');
    return f;
  }
  function cmpInicioAba() { var nav = document.querySelector('nav'), b = nav && nav.querySelector('button[data-v]'); return b ? String(b.getAttribute('data-v') || '') : ''; }
  function cmpTelaInicio(main) {   // mesma regra do destaque do Início (app_v39_correcoes.js): bloco "ini-ola" + aba do primeiro botão do menu
    var a = String(cfg().aba || ''), ini = cmpInicioAba();
    return !!main.querySelector('.ini-ola') && (a === '' || (ini !== '' && a === ini));
  }
  function cmpLer() {
    if (CMP.lendo) return;
    CMP.lendo = true;
    rpc('v39_get_my_profile', {}).then(function (d) { CMP.dados = d || {}; })
      .catch(function () { CMP.dados = { __erro: true }; })   // sem cadastro ligado ou banco fora: não mostra o aviso; tenta de novo em 10 min
      .then(function () { CMP.t = Date.now(); CMP.lendo = false; });
  }
  function cmpPintar() {
    var main = $('main'), velho = $('g2-completar');
    if (!main || !logado()) { if (velho) velho.remove(); return; }
    var uid = igrejaId() + '|' + ((cfg().usuario || {}).usuario || '');
    if (CMP.uid !== uid) { CMP.uid = uid; cmpLimpar(); }
    if (!cmpTelaInicio(main) || cmpAdiado()) { if (velho) velho.remove(); return; }
    if (!CMP.dados || Date.now() - CMP.t > 600000) cmpLer();
    var falta = cmpFaltam(CMP.dados);
    if (!falta.length) { if (velho) velho.remove(); return; }
    var txt = falta.length > 1 ? falta.slice(0, -1).join(', ') + ' e ' + falta[falta.length - 1] : falta[0];
    if (velho && velho.getAttribute('data-txt') === txt && main.contains(velho)) return;
    if (velho) velho.remove();
    var ola = main.querySelector('.ini-ola'), sub = ola.nextElementSibling, ref = sub && sub.classList.contains('ini-sub') ? sub : ola;
    var c = document.createElement('div');
    c.id = 'g2-completar'; c.className = 'g-card'; c.setAttribute('role', 'status'); c.setAttribute('data-txt', txt);
    c.style.cssText = 'margin:12px 0 4px;padding:14px 16px;background:var(--g-warning-soft);border-color:var(--g-warning-soft);border-left:4px solid var(--g-warning);box-shadow:none';
    c.innerHTML = '<div style="font-weight:700;color:var(--g-ink)">Complete seus dados</div>' +
      '<div style="font-size:13.5px;color:var(--g-warning-ink, var(--g-ink));margin:4px 0 10px">Falta: ' + esc(txt) + '. Assim a liderança consegue falar com você, ' +
      'lembrar do seu aniversário e achar o GC mais perto da sua casa.</div>' +
      '<div style="display:flex;gap:8px;flex-wrap:wrap"><button type="button" class="g-btn g-btn--primary g-btn--sm" data-cmp="abrir">Completar agora</button>' +
      '<button type="button" class="g-btn g-btn--ghost g-btn--sm" data-cmp="depois">Agora não</button></div>';
    ref.parentNode.insertBefore(c, ref.nextSibling);
  }
  document.addEventListener('click', function (ev) {
    var b = ev.target.closest && ev.target.closest('#g2-completar [data-cmp]'); if (!b) return;
    if (b.getAttribute('data-cmp') === 'abrir') { abrirMeusDados(); return; }
    try { localStorage.setItem(cmpChave(), String(Date.now() + 3 * 24 * 3600 * 1000)); } catch (e) {}
    var c = $('g2-completar'); if (c) c.remove();
  });
  setInterval(cmpPintar, 1000);

  window.G2_USUARIOS = { versao: VERSAO, contaPerfisAcessos: htmlContaPA, meusDados: function () { abrirMeusDados(); }, /* CONFIG-3 */ abrir: function () { carregar(true).then(abrirLista); }, usuarios: abrirUsuarios, hub: abrirHub, perfis: abrirPerfis, modulos: abrirModulosNiveis, cadastro: abrirCadIgreja, irPerfisAcessos: function () { var g = G(); if (g) g.irAba('conta'); }, meusDados: abrirMeusDados, recarregar: function () { return carregar(true); } };
})();
