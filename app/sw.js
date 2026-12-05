/* 2Gather v39 · Service Worker · SYNC-V39-7
   Troque VERSAO a cada publicação: os aparelhos descartam o cache antigo sozinhos.
   - Arquivos do app (HTML/JS/CSS/config) sempre buscados na internet primeiro, sem cache HTTP.
   - Sem internet: usa a última cópia guardada.
   - Pré-cache tolerante: um arquivo ausente não impede a instalação da versão nova. */
var VERSAO = '2gather-v39-muralreacao1';   // MURAL-REACAO-1 (Curti e Amei em todas as mensagens do mural; MURAL_REACAO_1) + LGPD-CADASTRO-1 (autorização LGPD lida e gravada no cadastro da pessoa; LGPD_CADASTRO_1). Antes: cadgc1 · CAD-GC-1 (Solicitar acesso: todos os níveis escolhem o GC, Voluntário inclusive; ACESSO-11, ACESSO-GC-2; CAD_GC_1). Antes: iniciologo2 · INICIO-LOGO-2 (sem a linha da igreja abaixo do título em todas as páginas). Antes: iniciologo1 · INICIO-LOGO-1 (logo da igreja no topo, 2Gather no rodapé). Antes: senha1 · SENHA-1 (trocar senha dentro do app pela Edge auth). Antes: gcescala1 · GC-ESCALA-1 (escala do encontro do GC gravada e lida no banco pela v39_gc_escala_salvar / v39_gc_escalas, chave = conta do usuário, GC_ESCALA_1B; pregador segue no resumo do encontro; agenda do GC com vigência: mudança encerra a atual e abre outra, líder não duplica agenda, P1.4.6; horário sem segundos; Novo GC com a cidade da igreja; chamada no celular sem nome quebrado, tokens DS-10; GC_ESCALA_1). Antes: gccartao1 · GC-CARTAO-1 (cartão do GC: dia e horário lidos do banco pela v39_gc_agendas e gravados pela set_growth_group_schedule; linha Setor atualiza; GC_AGENDA_1). Antes: pwaatualizar1 · PWA-ATUALIZAR-1 (procura versão nova ao voltar do segundo plano; botão Atualizar funciona). Antes: log1 (registro de acessos e erros) · sobre1 (Configurações › Sobre) · dshotfix1 (gBadgeCls e gTok visíveis para os módulos) · ds9-perfisfimc · DS-9 + PERFIS-FIM-C (merge da main no branch do Design Kit Ink + Coral; no branch: DS-1 a DS-9, ver design/RELATORIO_INK_CORAL.md). Na main: PERFIS-FIM-C (Líder de ministério sai; botão Perfis da Equipe só para quem ainda tem perfil no ministério; MIN-16). Antes: lvdecisao1 · LV-DECISAO-1 (fim do Lar de Vida: discípulo conclui, líder decide o próximo passo da jornada; histórico da casa unificado; painel do Lar de Vida; LV_DECISAO_1). Antes: membrossessao2 · MEMBROS-SESSAO-2 (lista de pessoas vazia: a leitura do Supabase falhava com 'P13 is not defined' desde o MEMBROS-FOTO-1). Antes: membrosfoto1 · MEMBROS-FOTO-1 (foto da pessoa: enquadrar o rosto ao tirar/escolher e tocar para ver a foto inteira) + MEMBROS-SESSAO-1 (sessão conferida antes de ler: a lista não some mais quando a sessão cai; correcao-10). Antes: lvvisita2b · LV-VISITA-2B (Combinar visita com dias para tocar e combinado em branco depois da visita; casa com foto e dados do cadastro). Antes: lvvisita2 · LV-VISITA-2 (Lar de Vida: combinado até 7 dias depois da última visita, vai para o histórico da visita e a tela de Combinar abre após registrar; histórico com combinado x realizado e horário diferente; LV_VISITA_2). Antes: perfisfimb · PERFIS-FIM-B (tela Níveis e perfis, + Novo perfil, perfis padrão do ministério e "Como você serve?" saem; USUARIOS-28, ACESSO-10, MIN-15). Antes: lvvisita1c · LV-VISITA-1C (Registrar visita do Lar de Vida: opts pela ponte). Antes: lvvisita1b · LV-VISITA-1B (módulo do Lar de Vida passa a se instalar pela ponte window.__gcLV do app.js). Antes: instperm1 · INST-PERM-1 (INST_PERM_1: Instituto em Módulos e níveis; Voluntário Instituto e Professor do Instituto como adicionais; agenda liga quem tem a função de atender). Antes: perfisfima · USUARIOS-26 (PERFIS_FIM_A: Financeiro, Pessoas, Eventos e Usuários em Módulos e níveis). Antes: lvvisita1 · LV-VISITA-1 (Lar de Vida: visita com a data de hoje conferida pelo banco, GPS x endereço, combinar visita, motivo de data/local, conferência das visitas e não executadas; LV_VISITA_1). Antes: lvperm1 · PESSOAS-USU-1 (usuário de acesso em Pessoas) + LV-PERM-1 (Lar de Vida: cada um vê só as suas casas; LV_PERM_1) + USUARIOS-25/CPF-3 (CPF opcional na liberação sem pular ministérios). Antes: cadastro2 · USUARIOS-24 (CADASTRO_2: o que aparece no Solicitar acesso fica em Cadastro de novos usuários). Antes: adic1 · USUARIOS-23 (ADIC_1: Secretaria, Tesouraria e Profissional de saúde por igreja em Módulos e níveis). Antes: acessomod2 · ACESSO-MOD-2 (menu dos módulos do nível pelo banco, v39_my_menu) + USUARIOS-22 (funções de Cultos, Pessoas, Agenda pastoral e Treinamentos em Módulos e níveis). Antes: min14 · MIN-14 (MIN_PERM_2: líder edita os detalhes do ministério) + USUARIOS-21 (MIN_PERM_1: funções de Ministérios e Kids em Módulos e níveis; exceções por equipe na ficha). Antes: usuarios20 · USUARIOS-20 (X no topo das janelas de acesso; aba Níveis clicável). Antes: usuarios19 · USUARIOS-19 (GC liberado na ficha; aba Níveis protegida). Antes: usuarios18 · USUARIOS-18 (ficha do usuário por módulo). Antes: usuarios17 · USUARIOS-17 (ACESSO-TELA-1: tela Módulos e níveis) + GC-VOL-1 (Voluntário com Ver o GC liberado vê a aba do GC; GC_VOL_1). Antes: usuarios16 · USUARIOS-16 (nomes dos módulos na ficha; No GC do Voluntário). Antes: usuarios15 · USUARIOS-15 (ACESSO_MOD_1: ficha do usuário com "Ver o GC" para quem está no nível Voluntário). Antes: gcacessos2 · GC-ACESSOS-2 (acessos do GC só em Configurações: Perfis › Líder de GC/Discípulo e ficha do usuário; USUARIOS-14). Antes: gcfaltas1 · GC-FALTAS-1 (mensagem de faltas registrada, justificativa/retorno, Lar de Vida automático, chamada até 2h). Antes: gcchamada2 · GC-CHAMADA-2 (dados do encontro só em Editar encontro e escala). Antes: gcperm1b · GC-PERM-1B (motivo da falta justificada; pregador de quem edita o encontro; textos dos perfis). Antes: gcperm1 · GC-PERM-1 (permissões do GC por vínculo: participante vê o GC, chamada e encontro no horário; Acessos dos participantes; Padrão do módulo GC). Antes: instalar1 · INSTALAR-1 (botão instalar o app). Antes: cadmin2 · CAD-MIN-2 (líder vem do nível). Antes: cadmin1 · CAD-MIN-1 (cadastro por ministério). Antes: email1 · EMAIL-1 (confirmação de e-mail, usuário disponível, nova senha, e-mail de aprovação) + MULTI-1. Antes: multi1 · MULTI-1 (login neutro multi-igreja + link da igreja). Antes: landing1 · LANDING-1 (app em /app/; raiz = página de apresentação). Antes: raiz2 · RAIZ-2 (v39 na raiz do repositório; v38 na tag v38-final). Antes: raiz1 · RAIZ-1 (v39 na raiz do domínio). Antes: dominio1 · DOMINIO-1 (domínio oficial 2gather.app.br + APPS-SCRIPT-0). Antes: usuarios10 · USUARIOS-10 (tela Perfis: acesso pelo vínculo). Antes: escala7 · ESCALA-7 (Minhas escalas só com algo para responder). Antes: inicio1 · INICIO-1 (tela Início com os módulos para todos). Antes: encaminhagc1 · ENCAMINHA-GC-1 (GC sugerido pelo sistema, liberado pelo supervisor). Antes: perfis3b · PERFIS-3B (menu calculado para quem não lista pessoas). Antes: perfis3 · PERFIS-3 (perfil novo abre módulos no menu; PERFIS_2C). Antes: menumin1 · MENU-MIN-1 (aba Ministérios no modo voluntário). Antes: perfis2b · PERFIS-2B (perfil escolhido na janela Incluir na equipe; MIN-12). Antes: perfis2 · PERFIS-2 (nível + perfis com ministério; USUARIOS-9, ACESSO-6; líder dá perfis na Equipe do ministério, MIN-11). Antes: gcs3 · GCS-3 (Perfis e acessos num lugar só; USUARIOS-8). Antes: gcs2 · GCS-2 (lista de GCs nova, filtro por setor; SETOR-2) + JORNADA-1 (jornada x funções; USUARIOS-7). Antes: cadigreja1 ·   // CAD-IGREJA-1 (campo Igreja no Solicitar acesso; ACESSO-5, LGPD-4). Antes: perfis1 ·   // PERFIS-1 (visões por ministério e função; cadastro pelo banco; ACESSO-4, USUARIOS-6). Antes: fin27 ·   // FIN-ALL-27 (FIN_SEC_1: botões Cancelar e Convênio conforme a permissão). Antes: fin26 ·   // FIN-ALL-26 (Visão geral sem piscar, mais rápida, celular). Antes: fin25 ·   // FIN-ALL-25 (Financeiro no menu lateral do app). Antes: fin24 ·   // FIN-ALL-24 (novo layout do Financeiro). Antes: fin23 ·   // FIN-ALL-23 (PC-2: verba de convênio na despesa/entrada). Antes: fin22 ·   // FIN-ALL-22 (PC-1: plano de contas em árvore, convênio x conta contábil). Antes: aud1 ·   // AUD-1 (logout limpa fotos; login pela Edge). Antes: kids13 ·   // KIDS-12/MIN-10/ESCALA-6 (salas no estilo app de escalas; confirmadas nos Avisos; lembretes). Antes: kids12
var PRECACHE = ['./', './index.html', './manifest.webmanifest', './config.js', './app.js', './icons/icon-192.png', './icons/favicon.svg', '../design/tokens.css', '../design/legacy.css'];

self.addEventListener('install', function (e) {
  e.waitUntil(caches.open(VERSAO).then(function (c) {
    return Promise.all(PRECACHE.map(function (u) {
      return fetch(u, { cache: 'no-store' }).then(function (r) { if (r && r.ok) return c.put(u, r); }).catch(function () {});
    }));
  }).then(function () { return self.skipWaiting(); }));
});

self.addEventListener('activate', function (e) {
  e.waitUntil(caches.keys().then(function (k) {
    return Promise.all(k.filter(function (x) { return x !== VERSAO; }).map(function (x) { return caches.delete(x); }));
  }).then(function () { return self.clients.claim(); }));
});

self.addEventListener('message', function (e) {
  if (e.data === 'SKIP_WAITING' || (e.data && e.data.tipo === 'SKIP_WAITING')) self.skipWaiting();
});

self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (req.method !== 'GET') return;
  var u = new URL(req.url);
  if (u.origin !== location.origin) return;                     // Supabase, mapas, CDNs: direto, sem interferência
  var codigo = req.mode === 'navigate' || /\.(html|js|css|json|webmanifest)$/i.test(u.pathname) || u.pathname.endsWith('/');
  var busca = codigo ? fetch(req, { cache: 'no-cache' }) : fetch(req);
  e.respondWith(busca.then(function (r) {
    if (r && r.ok && r.type === 'basic') { var c2 = r.clone(); caches.open(VERSAO).then(function (c) { c.put(req, c2); }); }
    return r;
  }).catch(function () {
    return caches.match(req).then(function (m) {
      return m || caches.match(req, { ignoreSearch: true }).then(function (m2) {
        return m2 || (req.mode === 'navigate' ? caches.match('./index.html') : undefined);
      });
    });
  }));
});

/* Toque na notificação: abre o app e leva aos avisos */
self.addEventListener('notificationclick', function (e) {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (l) {
    for (var i = 0; i < l.length; i++) { l[i].postMessage({ tipo: 'ABRIR' }); if ('focus' in l[i]) return l[i].focus(); }
    return self.clients.openWindow('./');
  }));
});
