/* 2Gather v39 · Financeiro completo · FIN-ALL-27
   FIN-ALL-27 (auditoria de segurança FIN_SEC_1, 28/11/2026): botão Cancelar da despesa aprovada só para a tesouraria;
     botão Convênio para quem só lança despesa: só nas próprias, antes da aprovação (o banco confere o mesmo e o mês fechado).
   FIN-ALL-26 (só tela; pedido do Diogo em 28/11/2026):
   - A tela antiga do Financeiro não aparece mais antes da Visão geral: ao entrar, a área mostra na hora um esqueleto da Visão geral.
   - Carga mais rápida: permissões e CNPJs buscados uma vez (em paralelo, guardados por 30 s e adiantados logo após o login);
     a Visão geral busca o catálogo junto com o resto e não repete a lista de despesas abertas. Voltar à Visão geral mostra na hora
     o que já estava carregado (mesmo mês e CNPJ, até 5 min) e atualiza por trás. As permissões continuam conferidas no servidor.
   - Celular: cabeçalho, seletor Igreja/Instituto e aviso de CNPJ mais compactos; "Mês a mês" vira lista em cartões. Nada foi removido.
   FIN-ALL-25 (só tela; pedido do Diogo em 28/11/2026):
   - Entrar no Financeiro abre direto a Visão geral do módulo (substitui o painel antigo que aparecia antes de "Abrir Livro financeiro").
   - No computador (a partir de 1024 px), enquanto o Financeiro está aberto, o MENU LATERAL DO APP mostra só "Início" + as seções do Financeiro
     (Visão geral, Movimentações, Conferir e conciliar, Campanhas, Convênios, Cadastros, Relatórios). A coluna de menu dentro do módulo sai e o conteúdo usa
     a largura toda. Ao sair do Financeiro o menu do app volta ao normal; as demais telas não mudam. No celular a barra de baixo do app não muda e o módulo
     mantém o botão "Menu".
   - O botão de voltar do cabeçalho leva ao Início do app. No Livro, o resumo de cima não aparece (o Livro já tem o resumo completo do mês).
   FIN-ALL-24 (só tela; não exige SQL novo). NOVO LAYOUT do Financeiro (aprovado pelo Diogo em 28/11/2026, inspirado nos prints de referência):
   - Menu lateral agrupado no lugar da fileira de 11 abas (no celular vira gaveta pelo botão "Menu"):
     Financeiro: Visão geral · Movimentações (Livro, Receitas, Despesas, A pagar, Transferências e cartões) · Conferir e conciliar (A conferir, Conciliação);
     Projetos: Campanhas · Convênios; Cadastros e relatórios: Cadastros (filtro Contas / Plano de contas / Fornecedores) · Relatórios.
     Nenhuma aba saiu e cada uma continua com a mesma permissão; a seção some quando a pessoa não pode ver nenhuma aba dela.
   - Faixa com o ano e os 12 meses (e "Hoje") no lugar das setas, nas abas que dependem do mês (agora também Visão geral e Receitas).
   - Movimentações: resumo do mês no topo (saldo atual de todas as contas ou de uma; receitas e despesas realizado de previsto, mesmo modelo do painel).
   - Visão geral: o painel do Financeiro dentro do módulo (resumo, pendências, lançamentos futuros, gráficos, saldo por conta, campanhas, últimos lançamentos).
   - Receitas: passa a listar as receitas do mês (com as ações de sempre) e as receitas previstas, além do botão "Nova receita".
   - Situação por cor na borda das linhas do Livro, Receitas, Despesas e A pagar (verde pago/recebido, amarelo em aberto, vermelho vencido, cinza cancelado/estornado/transferência).
   FIN-ALL-23 (PC-2; requer sql/PC_2_convenio_vinculo_aplicar.sql). VERBA DE CONVÊNIO na despesa e na entrada:
   - Nova despesa / Editar despesa: campo "A verba sai de um convênio?" (convênios em execução ou em prestação de contas), com a conta bancária do convênio,
     o disponível depois desta despesa e aviso se a conta contábil não é do convênio. Trocar ou retirar pede motivo (histórico; nada é apagado).
   - Lista de despesas: selo "convênio · <concedente>" e botão "Convênio" (vincula/troca/retira também despesa já aprovada ou paga).
   - Pagar: a conta do convênio já vem escolhida; pagar por outra conta ou cartão aparece como divergência.
   - Nova entrada: campo "É recurso de convênio?".
   - Convênios: cartão com despesas vinculadas, comprometido e disponível; prestação de contas com as despesas e entradas vinculadas e a divergência de vínculo.
   - Lista de conta contábil: o GRUPO aparece como título (não pode ser escolhido) e as contas finais abaixo dele. O plano modelo agora cria também
     as contas finais 3.3.01, 3.3.02, 4.1.01, 4.1.02, 4.4.01 e 4.5.02 (antes só os grupos, que não recebem lançamento).
   Sem o SQL PC_2 o campo de convênio não aparece e o resto funciona como no FIN-ALL-22.
   FIN-ALL-22 (PC-1; requer sql/PC_1_plano_contas_aplicar.sql). PLANO DE CONTAS EM ÁRVORE ligado aos lançamentos e aos convênios:
   - Cadastros › Plano de contas em árvore (grupo › conta, macro → micro), com "Grupo de contas" e "Criar plano de contas modelo" (3 Receitas / 4 Despesas, ITG 2002).
     Grupo só soma as contas dentro dele e não recebe lançamento (as listas de conta contábil dos lançamentos não mostram grupos; o banco também recusa).
   - Conta padrão do sistema: escolhe o grupo e o código contábil DESTA igreja (antes o código valia para todas as igrejas).
   - Relatório do período: "Resultado por categoria" com subtotal por grupo e as contas abaixo (mesmo total).
   - Convênios: cada convênio tem as suas contas contábeis (marcar um grupo vale para as contas dentro dele). A conta bancária continua sendo a fonte dos totais;
     a prestação de contas mostra as contas do convênio, marca "fora do convênio" e lista o que foi pago/recebido por outra conta bancária. CSV com a coluna "Conta do convenio".
   Sem o SQL PC_1 a tela continua funcionando como no FIN-ALL-21 (tudo num nível só).
   FIN-ALL-21 (parte do FIN-ALL-20.2; não exige SQL novo). CARTÕES: cada cartão em Transf. e cartões passa a mostrar, além da fatura do mês e do total no cartão:
     - SALDO ATUAL DA FATURA: o que falta pagar na fatura vigente (lançado + previsto) e, em vermelho, o que ficou em aberto de faturas anteriores.
     - SALDO FUTURO: soma das faturas seguintes, com o valor de cada mês (jan/27 R$ ..., fev/27 R$ ...).
     Mesma fonte e mesma regra da tela (mês da fatura = mês do vencimento); confere com a função v39_fin_card_balance testada em rollback (CARD-BAL-2).
   FIN-ALL-20.2 (substitui o 20.1; parte do FIN-ALL-20 publicado). CONVÊNIOS:
   - Códigos que o BANCO aceita (restrições da tabela v39_fin_grants): instrumento emenda_parlamentar, contrato_patrocinio, doacao_vinculada; origem international e other; situação reporting.
   - Campo SITUAÇÃO no cadastro (rascunho, em execução, em prestação de contas, encerrado, cancelado): a função v39_fin_grant_save aceita e grava. Para encerrar ou passar para prestação de contas, edite o convênio.
   - Regra da conta bancária igual à do servidor: recurso público só EXIGE conta quando a situação é "em execução" (rascunho, em prestação, encerrado e cancelado podem ficar sem conta).
   - PRESTAÇÃO DE CONTAS com totais corretos: Entradas e Saídas não contam mais o saldo inicial da conta, as transferências nem os estornos (o estorno abate o que desfez); "Receitas/Despesas por conta contábil"
     usam só contas de entrada e de saída. Aviso quando há saldo inicial ou transferência no período. (Os cartões Recebido/Gasto da lista vêm do servidor: corrigir com FIN_S18_convenios_totais.sql.)
   - Alerta "sem conta bancária" só para recurso público em andamento. A lista separa "Em andamento" de "Rascunhos, encerrados e cancelados".
   Base FIN-ALL-20:
   FIN-ALL-20: CONVÊNIOS. Nova aba "Convênios" (usa as funções que o banco já tem: v39_fin_grants_list, v39_fin_grant_save e v39_fin_grant_report; não exige SQL novo).
   - Lista com valor, recebido, gasto, saldo e % gasto de cada convênio (da conta bancária dele), alertas de vigência (vence em até 60 dias / encerrada) e de falta de conta.
   - Cadastro e edição (concedente, instrumento, nº, objeto, vigência, valor, contrapartida, conta bancária). Recurso público exige conta bancária específica (art. 51 da Lei 13.019/14).
   - PRESTAÇÃO DE CONTAS: por período, com o cabeçalho e o CNPJ da entidade, resumo (saldo inicial, entradas, saídas, saldo final), receitas e despesas por conta contábil (com código),
     movimentação com comprovante, avisos (sem comprovante, conta sem código, diferença de saldo), assinatura, Imprimir/PDF e CSV.
   - Respeita o seletor Igreja | Instituto. Quem só tem o Livro vê a lista; cadastrar exige gerenciar contas; a prestação exige o relatório financeiro.
   FIN-ALL-19 (incluído): conta contábil em despesa, entrada, voto e saída.
   Base FIN-ALL-19:
   FIN-ALL-19: CONTA CONTÁBIL em despesa, entrada, voto e saída (requer FIN_S17_conta_contabil.sql só para votos/campanhas; o resto funciona sem ele).
   - O campo "Categoria" passou a se chamar "Conta contábil" e mostra o CÓDIGO CONTÁBIL na frente ("4.2.1 · Energia"); contas sem código aparecem no fim da lista,
     marcadas, e a tela avisa que o código está faltando. É obrigatória (o servidor já recusava lançamento sem conta).
   - Cadastro de conta nova (Plano de contas): o código contábil passa a ser OBRIGATÓRIO (também ao editar uma conta padrão do sistema).
   - Cadastros: aviso com o número de contas SEM código contábil.
   - VOTOS e CAMPANHAS: cada campanha/voto tem uma "Conta contábil dos recebimentos" (padrão); no recebimento a conta já vem preenchida e pode ser trocada.
   - SAÍDAS: o pagamento continua herdando a conta contábil da despesa (a tela da despesa mostra a conta).
   FIN-ALL-18 (incluído): modelo único do período, cartão consolidado.
   Base FIN-ALL-18:
   FIN-ALL-18: MODELO ÚNICO DO PERÍODO (caixa: pago + a pagar), igual no painel, no Livro e nos Relatórios. Não exige SQL novo.
   - Despesas do mês = tudo que FOI PAGO (saída de caixa, inclui pagamento de fatura de cartão) + tudo que AINDA VENCE no mês (parcelas, faturas, despesas aprovadas).
     Receitas do mês = recebidas + a receber que vencem no mês. Resultado = Receitas − Despesas.
   - Saldo final do mês = saldo inicial + o que já mexeu no caixa + a receber − a pagar do mês (previsto); mostra também o "realizado até agora".
   - RESULTADO POR CATEGORIA no mesmo modelo (colunas Pago / A pagar / Total) e fecha com o card Despesas. O cartão de crédito aparece CONSOLIDADO em uma linha
     (a categoria "Cartão de crédito" do plano de contas, se existir; senão "Cartão de crédito"): faturas pagas + faturas e parcelas a pagar no período.
   - Mês a mês, gráfico do ano e "De onde vem / Para onde vai" usam o mesmo modelo.
   FIN-ALL-17 (incluído): Livro em formato de extrato. FIN-ALL-16: estorno correto e "Alterar saldo".
   Base FIN-ALL-17:
FIN-ALL-17: LIVRO EM FORMATO DE EXTRATO (inspirado no extrato bancário) — requer FIN_S16_saldo_inicial.sql só para "Alterar saldo"; o resto não exige SQL novo.
   - Resumo do período: Saldo inicial · Receitas · Despesas · Saldo final. Lançamentos futuros: A receber · A pagar · Saldo previsto.
   - Gráfico de receitas e despesas por dia. Detalhe de lançamentos em ordem cronológica, com "Saldo anterior" e "Saldo do dia".
   - Filtro "Futuro": lista de lançamentos futuros (a receber e a pagar) com data, valor e saldo previsto, com os botões de Receber/Pagar.
   - O mesmo painel no início do Financeiro e nos Relatórios.
   FIN-ALL-16 (incluído): estorno não aparece mais como entrada nem soma saída em dobro; "Alterar saldo" da conta (requer FIN_S16).
   Base FIN-ALL-15:
FIN-ALL-15 (requer FIN_S15_visao_cnpj_itens.sql no Supabase; inclui tudo do FIN-ALL-13)
   - SELETOR IGREJA | INSTITUTO (CNPJ): no painel e no Livro. A escolha vale para Livro, Despesas, Entrada, A pagar, Cartões, Conciliação, Campanhas/votos,
     Relatórios e para o que for lançado. Faixa "Você está vendo e lançando em ..." mostra o CNPJ em todas as telas. "A conferir" (GC e cultos) é só da Igreja.
   - DESPESA: mostra em qual CNPJ será lançada e, na visão do Instituto, tem os ITENS COMPRADOS (produto, quantidade e valor unitário). A entrada de estoque
     do Instituto usa esses itens (só despesas do CNPJ do Instituto).
   - CAMPANHAS E VOTOS por CNPJ (nova campanha fica no CNPJ escolhido; botão "Mover" para trocar).
   - LANÇAMENTOS FUTUROS: "Saldo previsto" = saldo das contas hoje + a receber − a pagar (todos os meses, faturas de cartão e parcelas), com quadro mês a mês no Livro,
     no painel e nos Relatórios. Relatórios explicam a diferença entre resultado (competência) e caixa.
   - CORREÇÃO: o campo de busca do Livro mostrava "true" (variável com o mesmo nome da função de escape).
Substitui o app_v39_financeiro.js (FIN-ALL-1 a 6): no index.html deixe só este arquivo.
   Carregar DEPOIS do app.js e dos módulos v39. Não altera o app.js.
   Requer no Supabase: v39_financeiro_completo.sql, v39_campanhas_equipe_c2.sql e v39_cartoes_c3.sql.

   FIN-ALL-13 (requer FIN_P5_fatura_itens.sql + FIN_P5b_estorno_v2.sql + FIN_P5c_relatorio_estorno.sql no Supabase; FIN_P6 só para o botão de estorno)
   - PAGAR FATURA POR ITENS: a tela lista as compras e o saldo anterior da fatura com caixas de seleção (todas marcadas). O valor vem da soma dos itens
     marcados e pode ser reduzido. Se pagar menos que o saldo, é pagamento PARCIAL: a tela mostra quanto passa para a fatura seguinte ("saldo anterior")
     e abre o campo de juros e encargos, que viram despesa na fatura seguinte. Avisa quando a data do pagamento é anterior ao vencimento.
   - ESTORNAR PAGAMENTO DE FATURA: botão no detalhe da fatura (desfaz saldo anterior e juros; bloqueia se a fatura seguinte já foi paga).
   - DETALHE DA FATURA mostra "Saldo anterior", o que já foi pago em cada item e o que passou para a fatura seguinte.
   - WHATSAPP DE CAMPANHAS E VOTOS: o telefone do participante passa a vir do cadastro (WhatsApp principal) quando o compromisso não traz o número.
     Vale para o botão WhatsApp, a confirmação de recebimento e a fila de mensagens.
   FIN-ALL-12 (não exige SQL novo; inclui tudo do FIN-ALL-11)
   - CARTÕES (Transf. e cartões): ao lado de cada cartão aparecem a fatura do mês (valor, vencimento, situação; o mês da fatura é o mês do VENCIMENTO)
     e o total no cartão (o que ainda falta pagar, lançado + previsto; diminui a cada pagamento). Botão "Detalhar fatura": itens da fatura (já lançados e
     previstos) com setas para o mês atual e os seguintes; "Pagar fatura" na fatura do mês. A data de cada compra no Livro não muda.
   - SALDO PREVISTO no Livro (no lugar de "A receber"): receitas previstas − despesas previstas do mês escolhido + atrasadas. Abaixo da lista: "Receitas previstas"
     e "Despesas previstas" (despesas aprovadas, parcelas, faturas e compras no cartão ainda não lançadas).
   - COMPRAS NO CARTÃO NO LIVRO: aparecem como "na fatura · a pagar" (sem sinal, em cinza), ficam fora de Entradas/Saídas e do filtro Saídas (filtro novo "No cartão").
   - Vencimento previsto da fatura passa a seguir a mesma regra do servidor quando fechamento e vencimento caem no mesmo dia.
   FIN-ALL-11
   - SAÍDAS DO LIVRO = CAIXA: Entradas, Saídas e Resultado do Livro e do painel passam a ser o que entrou e saiu das contas no mês, e por isso
     o pagamento da fatura do cartão conciliado entra em Saídas (a compra no cartão, sozinha, não mexe no caixa; ela vira saída quando a fatura é paga).
   - A PAGAR NO LIVRO e aba "A pagar" com a mesma lista; ABAS em linhas (sem rolagem lateral).
   FIN-ALL-10 (requer FIN_P1_cartao.sql, FIN_P2_parcelas.sql e FIN_P3_correcoes.sql no Supabase; inclui tudo do FIN-ALL-9)
   - CORREÇÃO: despesa aprovada, paga ou lançada no cartão ganha o botão "Corrigir". Mudar o VALOR (para mais ou para menos) devolve a
     despesa para aprovação e estorna os pagamentos / a compra no cartão (a tela avisa antes). Sem mudar o valor, descrição, categoria,
     fornecedor e anexo são corrigidos direto. Entrada manual: "Editar" agora também aceita novo valor; o valor novo vai para aprovação
     (lista "Correções de valor de entradas") e só altera o Livro quando outro usuário aprova. Mês fechado: valem as regras do servidor.
   FIN-ALL-9
   - CARTÃO: a despesa é aprovada pelo total; cada parcela entra no Livro na data de vencimento da fatura. "Lançar na fatura" mostra a
     prévia de cada parcela, não pede anexo de novo (o comprovante da compra fica na despesa) e some depois de lançada (não duplica).
   - DESPESA PARCELADA SEM CARTÃO: em "Nova despesa" informe o nº de parcelas; o app sugere datas e valores (editáveis; a soma tem de
     fechar com o valor). Em "Pagar" escolhe-se a parcela (valor fixo). Nova aba "A pagar": parcelas e faturas em aberto por vencimento.
   FIN-ALL-8
   - COMPROVANTE DA COMPRA NO CARTÃO: a despesa no cartão de crédito agora exige o anexo da compra já na criação (Nova despesa).
     Em "Lançar na fatura", se a despesa antiga foi criada sem anexo, aparece o campo para anexar e o app avisa com clareza
     quando o servidor ainda recusar. Despesas que já têm anexo seguem direto, sem pedir de novo.

   FIN-ALL-7
   - CARTÃO DE CRÉDITO LIGADO À DESPESA: em "Nova despesa" escolha "Cartão de crédito" (cartão, data da compra, parcelas).
     A despesa segue solicitar → aprovar; depois a Tesouraria lança na fatura ("Lançar na fatura", já abre no cartão certo).
     Em Transf. e cartões aparece "Despesas no cartão · previstas na fatura" (em qual fatura cada uma vai cair).
   - IMPORTAR FATURA (OFX/CSV e/ou PDF): guarda o total e as compras da fatura do banco e CONFERE com o que está lançado:
     o que bate fica "no sistema", o que falta vira despesa no cartão com um toque, e a diferença aparece na fatura.
   - Pop-up: não fecha mais ao clicar fora. Só pelo botão X no canto, por Cancelar ou por Esc. Botões do rodapé alinhados. */
(function () {
  'use strict';
  var VERSAO = 'FIN-ALL-28';   // LOG-1C (lista de entidades só com permissão do Financeiro). Antes: FIN-ALL-27
  if (window.G2_FIN) return;
  window.G2_FIN = { versao: VERSAO };
  console.info('[2Gather] financeiro ' + VERSAO);

  /* ───────────── utilidades ───────────── */
  function $(id) { return document.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function G() { return window.__gc || null; }
  function cfg() { var g = G(); try { return (g && g.cfg && g.cfg()) || {}; } catch (e) { return {}; } }
  function eu() { return cfg().usuario || {}; }
  function igrejaId() {
    var V = window.G2_V39 || {};
    if (V.churchContext && typeof V.churchContext.ensure === 'function') { try { var c = V.churchContext.ensure(); if (c) return c; } catch (e) { /* segue */ } }
    return eu().igrejaId || null;
  }
  function v39() { return cfg().token === 'supabase-v39'; }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function isoD(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function hoje() { return isoD(new Date()); }
  function addDias(iso, n) { var p = String(iso).split('-'); var d = new Date(+p[0], +p[1] - 1, +p[2]); d.setDate(d.getDate() + n); return isoD(d); }
  function difDias(a, b) { var x = String(a).split('-'), y = String(b).split('-'); return Math.round((new Date(+y[0], +y[1] - 1, +y[2]) - new Date(+x[0], +x[1] - 1, +x[2])) / 864e5); }
  function dataBR(s) { if (!s) return ''; var p = String(s).slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] + '/' + p[0] : String(s); }
  function dataCurta(s) { var p = String(s).slice(0, 10).split('-'); return p.length === 3 ? p[2] + '/' + p[1] : ''; }
  var DSEM = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];
  function dataDia(s) { var p = String(s).slice(0, 10).split('-'); if (p.length !== 3) return ''; var d = new Date(+p[0], +p[1] - 1, +p[2]); return DSEM[d.getDay()] + ', ' + p[2] + '/' + p[1]; }
  function num(v) { v = Number(v); return isFinite(v) ? v : 0; }
  function arr2(v) { return Math.round(num(v) * 100) / 100; }
  function brl(v) { return num(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }); }
  function brlK(v) { v = num(v); var a = Math.abs(v); return a >= 1000000 ? (v / 1000000).toLocaleString('pt-BR', { maximumFractionDigits: 1 }) + ' mi' : a >= 10000 ? (v / 1000).toLocaleString('pt-BR', { maximumFractionDigits: 0 }) + ' mil' : brl(v); }
  function lerOfx(t) { var n = Number(String(t || '').trim().replace(',', '.')); return t && isFinite(n) ? Math.round(n * 100) / 100 : null; }
  function lerValor(s) {
    s = String(s == null ? '' : s).trim().replace(/[R$\s]/g, '');
    if (!s) return null;
    if (s.indexOf(',') >= 0 && s.lastIndexOf('.') > s.lastIndexOf(',')) {   // FIN-P2D (F43): 1,234.56
      if (!/^-?\d{1,3}(,\d{3})+\.\d*$/.test(s)) return null;
      s = s.replace(/,/g, '');
    } else if (s.indexOf(',') >= 0) s = s.replace(/\./g, '').replace(',', '.');
    else if (/^-?[1-9]\d{0,2}(\.\d{3})+$/.test(s)) s = s.replace(/\./g, '');   // VALOR-1: 1.000 = mil
    var v = Number(s); return isFinite(v) ? Math.round(v * 100) / 100 : null;
  }
  function uuid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (c) { var r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3 | 8)).toString(16); });
  }
  function primeiro(n) { return String(n || '').trim().split(' ')[0]; }
  function iniciais(n) { var p = String(n || '').trim().split(/\s+/); return ((p[0] || '').charAt(0) + (p.length > 1 ? p[p.length - 1].charAt(0) : '')).toUpperCase() || '?'; }
  var MESES = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
  var MES3 = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

  /* ───────────── ícones ───────────── */
  var IC = {
    plus: '<path d="M12 5v14M5 12h14"/>', check: '<path d="M20 6L9 17l-5-5"/>',
    checkc: '<circle cx="12" cy="12" r="9"/><path d="M8 12l3 3 5-6"/>', x: '<path d="M18 6L6 18M6 6l12 12"/>',
    xc: '<circle cx="12" cy="12" r="9"/><path d="M15 9l-6 6M9 9l6 6"/>', ban: '<circle cx="12" cy="12" r="9"/><path d="M5.6 5.6l12.8 12.8"/>',
    clip: '<path d="M21 12.5l-8.5 8.5a5.5 5.5 0 0 1-7.8-7.8l9-9a3.7 3.7 0 0 1 5.2 5.2l-9 9a1.8 1.8 0 0 1-2.6-2.6l8.3-8.3"/>',
    pencil: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
    undo: '<path d="M3 7v6h6"/><path d="M21 17a9 9 0 0 0-15-6.7L3 13"/>', down: '<path d="M12 5v14M5 12l7 7 7-7"/>', up: '<path d="M12 19V5M5 12l7-7 7 7"/>',
    swap: '<path d="M7 7h13l-4-4M17 17H4l4 4"/>', cash: '<rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="12" cy="12" r="2.5"/><path d="M6 12h.01M18 12h.01"/>',
    chat: '<path d="M21 11.5a8.4 8.4 0 0 1-12.4 7.3L3 20l1.3-5A8.5 8.5 0 1 1 21 11.5z"/>', send: '<path d="M22 2L11 13"/><path d="M22 2l-7 20-4-9-9-4z"/>',
    cal: '<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>', clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    dl: '<path d="M12 3v12M7 10l5 5 5-5M5 21h14"/>', lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
    unlock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V8a4 4 0 0 1 7.5-2"/>', chevl: '<path d="M15 18l-6-6 6-6"/>', chevr: '<path d="M9 18l6-6-6-6"/>',
    book: '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H20v15H6.5A2.5 2.5 0 0 0 4 20.5z"/><path d="M4 20.5A2.5 2.5 0 0 0 6.5 23H20v-5"/>',
    inbox: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5h13l3.5 7v6a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-6z"/>',
    receipt: '<path d="M6 2h12v20l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6"/>', card: '<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/>',
    scale: '<path d="M12 3v18M5 7h14"/><path d="M5 7l-3 7a3 3 0 0 0 6 0zM19 7l-3 7a3 3 0 0 0 6 0z"/>', flag: '<path d="M4 22V4M4 4h13l-2 4 2 4H4"/>',
    target: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1"/>',
    sliders: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/>', chart: '<path d="M3 3v18h18"/><path d="M7 15l4-4 3 3 5-6"/>',
    user: '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    users: '<path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.9M16 3.1a4 4 0 0 1 0 7.8"/>',
    userplus: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M19 8v6M22 11h-6"/>', info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>',
    trend: '<path d="M3 17l6-6 4 4 8-8"/><path d="M14 7h7v7"/>', wallet: '<path d="M3 7a2 2 0 0 1 2-2h13v4"/><path d="M3 7v11a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-9a1 1 0 0 0-1-1H5a2 2 0 0 1-2-2z"/><path d="M16 14h.01"/>',
    bank: '<path d="M3 21h18M5 21V10M9 21V10M15 21V10M19 21V10M2 10l10-7 10 7z"/>', search: '<circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/>',
    list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>', repeat: '<path d="M17 1l4 4-4 4"/><path d="M3 11V9a4 4 0 0 1 4-4h14M7 23l-4-4 4-4"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/>',
    dot: '<circle cx="12" cy="12" r="2"/>', tag: '<path d="M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L2 12V2h10l8.6 8.6a2 2 0 0 1 0 2.8z"/><path d="M7 7h.01"/>',
    file: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M8 13h8M8 17h6"/>'
  };
  function ic(n, sz) { return '<svg class="g2f-svg" viewBox="0 0 24 24" aria-hidden="true"' + (sz ? ' style="width:' + sz + 'px;height:' + sz + 'px"' : '') + '>' + (IC[n] || IC.dot) + '</svg>'; }

  var ROT = {
    mov: { income: 'Entrada', expense: 'Saída', transfer_in: 'Transferência (entrada)', transfer_out: 'Transferência (saída)', opening_balance: 'Saldo inicial', adjustment: 'Ajuste', reversal: 'Estorno' },
    movSt: { draft: 'Rascunho', posted: 'Lançado', reconciled: 'Conciliado', reversed: 'Estornado', cancelled: 'Cancelado' },
    desp: { draft: 'Rascunho', pending_approval: 'Aguardando aprovação', correction_requested: 'Correção pedida', approved: 'Aprovada', partially_paid: 'Paga em parte', paid: 'Paga', rejected: 'Recusada', cancelled: 'Cancelada', reversed: 'Estornada' },
    conta: { checking: 'Conta corrente', savings: 'Poupança', cash: 'Caixa (dinheiro)', pix: 'PIX', digital_wallet: 'Carteira digital', investment: 'Investimento', other: 'Outra' },
    nat: { income: 'Entrada', expense: 'Saída', neutral: 'Neutra' },
    comp: { draft: 'Rascunho', active: 'Em dia', due_soon: 'Vence logo', overdue: 'Atrasado', paid: 'Quitado', cancelled: 'Cancelado' },
    fat: { open: 'Aberta', closed: 'Fechada', partially_paid: 'Paga em parte', paid: 'Paga', cancelled: 'Cancelada' },
    lote: { draft: 'Rascunho', submitted: 'Enviado', posted: 'Lançado', reversed: 'Estornado', cancelled: 'Cancelado' },
    camp: { draft: 'Rascunho', planned: 'Planejada', active: 'Ativa', completed: 'Concluída', cancelled: 'Cancelada' },
    campTipo: { campaign: 'Campanha', vow: 'Voto', project: 'Projeto', fundraising: 'Arrecadação', other: 'Outra' },
    rec: { monthly: 'Mensal', quarterly: 'Trimestral', semiannual: 'Semestral', annual: 'Anual' }
  };
  var MSG = {
    PERMISSION_DENIED: 'Você não tem permissão para esta ação.', TREASURY_ONLY: 'Somente a Tesouraria (ou o Master) faz este lançamento.',
    FIN_START_REQUIRED: 'Defina primeiro a data de início do Financeiro (Cadastros).', FIN_START_LOCKED: 'Já existem lançamentos: a data de início não pode mais mudar.',
    FIN_BEFORE_START: 'A data é anterior ao início do Financeiro.', FIN_FUTURE_DATE: 'A data está no futuro.', FIN_DATE_REQUIRED: 'Informe uma data válida.',
    PERIOD_CLOSED: 'Este mês está fechado. Lance em um mês aberto ou reabra o mês (Tesouraria: atual ou anterior; Master: qualquer um).', PERIOD_NOT_ENDED: 'O mês ainda não começou.',
    FIN_SOURCE_DIFF: 'O valor contado difere do informado no culto/GC: explique em Observação.', FIN_DONOR_EXCEEDS: 'A soma dos dizimistas passa do dízimo lançado.',
    PERIOD_PREVIOUS_OPEN: 'Feche antes os meses anteriores.', PERIOD_HAS_PENDING: 'Há lançamentos ou lotes pendentes neste mês.',
    PERIOD_NOT_RECONCILED: 'Há lançamentos não conciliados neste mês.', PERIOD_LATER_CLOSED: 'Reabra antes os meses seguintes.',
    PERIOD_NOT_CLOSED: 'Este mês não está fechado.', PERIOD_INVALID: 'Período inválido.', FIN_EVIDENCE_REQUIRED: 'Anexe o comprovante.',
    FIN_EVIDENCE_INVALID: 'O arquivo não foi encontrado. Envie de novo.', FIN_EVIDENCE_SETUP: 'Comprovante sem registro oficial no banco. Avise o administrador.',
    FIN_AMOUNT_INVALID: 'Confira o valor informado.', FIN_ACCOUNT_INVALID: 'Escolha uma conta ativa (origem e destino diferentes).',
    FIN_CATEGORY_INVALID: 'Escolha uma categoria válida para este lançamento.', FIN_METHOD_INVALID: 'Escolha a forma de pagamento/recebimento.',
    FIN_PERSON_INVALID: 'Escolha a pessoa na lista.', FIN_NAME_REQUIRED: 'Preencha os campos obrigatórios.', FIN_STATUS_INVALID: 'Situação inválida.',
    FIN_NOT_FOUND: 'Registro não encontrado. Atualize a tela.', FIN_NOT_EDITABLE: 'Este registro não pode mais ser alterado.',
    FIN_NOT_REVERSIBLE: 'Este lançamento não pode ser estornado.', FIN_REVERSE_AT_ORIGIN: 'Estorne pela tela de origem (despesa, campanha, lote ou transferência).',
    FIN_NOT_APPROVED: 'A despesa ainda não foi aprovada.', FIN_NOT_PENDING: 'A despesa não está aguardando aprovação.',
    FIN_SELF_APPROVAL: 'Quem solicitou não pode decidir o próprio pedido.', FIN_OPENING_EXISTS: 'Esta conta já tem saldo inicial.', FIN_OPENING_MISSING: 'Esta conta ainda não tem saldo inicial: use o botão "Saldo inicial".',
    FIN_CARD_INVALID: 'Confira os dados do cartão.', FIN_SOURCE_INVALID: 'Origem inválida.', FIN_SOURCE_DONE: 'Este encontro/culto já foi lançado no Livro.',
    FIN_MATCH_INVALID: 'O lançamento tem conta ou valor diferente da linha do extrato.', FIN_IMPORT_INVALID: 'Arquivo inválido ou grande demais.',
    FIN_SCHEDULE_SUM: 'A soma das parcelas precisa ser igual ao valor total.', FIN_SCHEDULE_LOCKED: 'Já há recebimento: as datas não podem mais mudar.',
    FIN_SCHEDULE_INVALID: 'Confira as datas e os valores das parcelas.', REASON_REQUIRED: 'Informe o motivo (mínimo 5 letras).',
    FIN_INSTALLMENT_REQUIRED: 'Escolha a parcela a pagar.', FIN_CARD_ALREADY: 'Esta despesa já foi lançada na fatura do cartão.',
    FIN_CARD_SCHEDULE: 'Despesa com parcelas por vencimento não vai para o cartão.',
    FIN_SCHEDULE_MISMATCH: 'O valor aprovado difere da soma das parcelas. Aprove o valor total ou peça correção do cronograma.',
    FIN_PENDING: 'Já existe uma correção de valor aguardando aprovação para este lançamento.',
    FIN_CLOSED_CORRECTION: 'Mês fechado: a categoria só muda estornando em mês aberto (altere o valor) ou com o Master reabrindo o mês.',
    FIN_STATEMENT_PAID: 'A fatura de uma das parcelas já foi paga: estorne o pagamento da fatura antes de corrigir o valor.',
      FIN_NEXT_STATEMENT_CLOSED: 'A fatura seguinte já foi fechada ou paga: não dá para passar o saldo para ela. Pague o valor total.',
      FIN_NEXT_STATEMENT_PAID: 'A fatura que recebeu o saldo já foi paga: estorne antes o pagamento dela.',
      FIN_INTEREST_LIMIT: 'Juros acima de 20% do saldo que passa para a próxima fatura. Confira o valor.',
      FIN_PAYEE_PAID: 'Despesa já paga ou no cartão: estorne antes de trocar o favorecido.',
      FIN_EDITOR_APPROVAL: 'Você alterou esta despesa, então outra pessoa precisa aprovar.',
      FIN_SECOND_APPROVER: 'Você já fez a 1ª aprovação: a 2ª precisa ser de outra pessoa.',
      FIN_PAYER_IS_APPROVER: 'Quem aprovou não pode pagar esta despesa (regra da igreja).',
      FIN_NEGATIVE_BALANCE: 'Saldo insuficiente na conta. Nada foi lançado.',
      FIN_RECON_DIFF: 'O saldo do extrato difere do sistema. Nada foi registrado.',
      FIN_RECONCILED: 'Lançamento conciliado: desfaça a conciliação antes de estornar.',
      FIN_ITEMS_SUM: 'A soma dos itens não bate com o valor da despesa.',
      FIN_OPENING_USE_CHANGE: 'Saldo inicial se corrige pelo botão "Alterar saldo inicial".',
      FIN_INTEREST_CATEGORY: 'Cadastre a categoria de despesa "Juros e encargos do cartão" em Cadastros.',
      FIN_ITEMS_LOCKED: 'Esta despesa já recebeu entradas no estoque: os itens comprados não podem mais mudar.',
      FIN_ITEMS_INVALID: 'Confira os itens comprados: produto, quantidade e valor unitário.',
      GRANT_ACCOUNT_REQUIRED: 'Recurso público exige uma conta bancária específica para o convênio (Lei 13.019/14, art. 51). Escolha a conta.',
      GRANT_ACCOUNT_IN_USE: 'Esta conta já está ligada a outro convênio em execução. Use uma conta própria para cada convênio.',
      // PC-1 (as chaves mais longas vêm antes de FIN_CATEGORY_GROUP, porque a busca é por trecho)
      FIN_CATEGORY_GROUP_IN_USE: 'Esta conta já tem lançamentos e não pode virar grupo. Crie um grupo novo e coloque a conta dentro dele.',
      FIN_CATEGORY_GROUP_SYSTEM: 'Conta padrão do sistema não pode ser grupo.',
      FIN_CATEGORY_GROUP_NATURE: 'Grupo só pode ser de entrada ou de saída.',
      FIN_CATEGORY_GROUP: 'Esta conta é um GRUPO (só soma as contas abaixo dele). Escolha uma conta dentro do grupo.',
      FIN_CATEGORY_HAS_CHILDREN: 'Este grupo tem contas abaixo dele. Mova ou inative essas contas antes.',
      FIN_CATEGORY_PARENT_INVALID: 'O grupo escolhido precisa ser um grupo ativo, da mesma natureza (entrada ou saída).',
      FIN_CATEGORY_CYCLE: 'Um grupo não pode ficar dentro dele mesmo.',
      // PC-2
      GRANT_NOT_ACTIVE: 'Este convênio não está em execução nem em prestação de contas. Edite a situação dele em Convênios.',
      GRANT_ENTITY: 'O convênio é de outro CNPJ (Igreja x Instituto). Troque o seletor no topo do Financeiro.',
      GRANT_INVALID: 'Convênio não encontrado. Atualize a tela.'
  };
  function traduz(e) {
    var t = String((e && (e.message || e.details || e.hint || e.code)) || e || '');
    var d = String((e && e.details) || '');
    if (/violates check constraint/i.test(t) && /grant/i.test(t)) return 'O banco não aceitou algum dado do convênio (origem, instrumento ou situação). Atualize a página e tente de novo; se continuar, avise o administrador.';
    if (/PGRST202|find the function|does not exist/i.test(t) && /grant_link|grant_items_map/i.test(t)) return 'Falta rodar o SQL PC_2_convenio_vinculo_aplicar.sql no Supabase.';
    if (/PGRST202|find the function|does not exist/i.test(t) && /plano_modelo|cat_arvore|cat_code|grant_ramo|grant_diverg/i.test(t)) return 'Falta rodar o SQL PC_1_plano_contas_aplicar.sql no Supabase.';
    if (/PGRST202|find the function|does not exist/i.test(t) && /grants?_(list|save|report)/i.test(t)) return 'Faltam no Supabase as funções de convênio (INST_S7). Avise o administrador.';
    for (var k in MSG) if (t.indexOf(k) >= 0 || d === k) return MSG[k];
    if (/PGRST202|find the function/i.test(t) && /fin_rules_/i.test(t)) return 'As regras de aprovação ainda não estão no servidor (falta o FIN_P3).';
    if (/PGRST202|find the function|does not exist/i.test(t) && /view_set|expense_items|campaign_entities|campaign_adopt|campaign_move|campaign_account/i.test(t)) return 'Falta rodar o SQL FIN_S15_visao_cnpj_itens.sql (ou FIN_S17_conta_contabil.sql) no Supabase.';
      if (/PGRST202|find the function|does not exist/i.test(t) && /opening_balance_change/i.test(t)) return 'Falta rodar o SQL FIN_S16_saldo_inicial.sql no Supabase.';
      if (/PGRST202|find the function|does not exist/i.test(t)) return /statement_payments/i.test(t) ? 'Falta rodar o SQL FIN_P6_lista_pagamentos_fatura.sql no Supabase.' : /payables|installments|correct|corrections/i.test(t) ? 'Falta rodar os SQL FIN_P2_parcelas.sql e FIN_P3_correcoes.sql no Supabase.' : 'Falta rodar o SQL novo no Supabase (v39_cartoes_c3.sql).';
    if (/JWT|token|401/i.test(t)) return 'Sua sessão expirou. Entre de novo.';
    if (/Failed to fetch|NetworkError/i.test(t)) return 'Sem conexão. Tente novamente.';
    var m = t.match(/^[A-Z_]+:\s*(.+)$/); if (m) return m[1];
    if (e && (e.code === 'P0001' || !e.code) && /[a-zà-ú ]{12,}/i.test(t) && !/[{}()]|function|column|relation|syntax|violates/i.test(t)) return t.charAt(0).toUpperCase() + t.slice(1);
    return 'Não foi possível concluir. Tente novamente.';
  }
  function toast(msg, ms) {
    if (window.__gc && window.__gc.gMsg) return window.__gc.gMsg(msg, false, ms);   // MSG-TELAS-2
    var t = $('g2f-toast');
    if (!t) { t = document.createElement('div'); t.id = 'g2f-toast'; document.body.appendChild(t); }
    t.textContent = msg; t.style.display = 'block'; clearTimeout(toast._t);
    toast._t = setTimeout(function () { t.style.display = 'none'; }, ms || 4500);
  }
  function cliente() {
    var V = window.G2_V39 || {};
    var pr = (!V.client && typeof V.init === 'function') ? Promise.resolve(V.init()) : Promise.resolve();
    return pr.then(function () { if (!V.client) throw new Error('Sem conexão com o servidor.'); return V.client; });
  }
  /* FIN-P3: o banco pede justificativa (saldo negativo, extrato diferente do sistema) */
  function justificar(e, args, repetir) {
    var t = String((e && ((e.message || '') + ' ' + (e.details || ''))) || ''), neg = /FIN_NEGATIVE_BALANCE|Saldo insuficiente/i.test(t), dif = /FIN_RECON_DIFF|saldo do extrato difere/i.test(t);
    if (!(neg && args && args.p) && !(dif && args)) return Promise.reject(e);
    var det = ''; try { det = JSON.parse(e.details).message || ''; } catch (_) {}   // o banco manda o código em message e a explicação em details
    return window.gPedirTexto({ titulo: neg ? 'Saldo insuficiente' : 'Extrato diferente do sistema', texto: det || String(e.message || '').replace(/^[A-Z_]+:\s*/, ''), ok: 'Registrar mesmo assim',
      erro: function (v) { return String(v || '').trim().length < 5 ? 'Escreva a justificativa (pelo menos 5 letras).' : ''; } }).then(function (j) {
      if (j == null) throw e;
      if (neg) args.p.justificativaNegativo = j; else args.p_just = j;
      return repetir();
    });
  }
  function rpc(nome, args) {
    return cliente().then(function (c) { var b = c.schema('app'); return (b.__rpcOriginal || b.rpc).call(b, nome, args || {}); })
      .then(function (r) { if (r.error) throw r.error; return r.data; })
      .catch(function (e) { return justificar(e, args, function () { return rpc(nome, args); }); });
  }
  function C(extra) { var a = { p_church_id: igrejaId() }; for (var k in extra) a[k] = extra[k]; return a; }

  /* ───────────── estado ───────────── */
  var S = { ctx: null, cat: null, aberto: false, aba: 'livro', ano: new Date().getFullYear(), mes: new Date().getMonth() + 1, ov: null,
    despFiltro: 'abertas', concConta: '', relMes: true, livroFiltro: 'tudo', livroBusca: '', cache: null, visao: null, entidades: null, entEm: 0 };
  var CAMPS = [], SENT = null;
  function pode(p) { return !!(S.ctx && S.ctx.perms && S.ctx.perms.indexOf(p) >= 0); }
  function algum() { return !!(S.ctx && S.ctx.perms && S.ctx.perms.length); }
  function tes() { return !!(S.ctx && S.ctx.tesouraria); }

  /* ───────────── estilo: usa as classes do próprio app (.card, .row, .chips, .stats…) ───────────── */
  function css() {
    if ($('g2f-css')) return;
    var s = document.createElement('style'); s.id = 'g2f-css';
    s.textContent = [
      '.g2f-oculto{display:none!important}',
      /* FIN-ALL-24: layout com menu lateral agrupado (gaveta no celular), faixa de meses, resumo do mês e situação por cor */
      '.g2f-shell{display:block}',
      '.g2f-nav{display:none;background:var(--g-surface);border-radius:16px;padding:6px;box-shadow:var(--g-shadow);margin:0 0 12px}.g2f-nav.aberto{display:block}',
      '@media(min-width:769px){#g2fin .g2f-nav{display:none!important}}',
      /* FIN-ALL-25: itens do Financeiro dentro do menu lateral do app (computador) */
      '#nav .g2f-navgt{display:none}@media(min-width:769px){#s-app nav .g2f-navgt{display:block;font-size:11px;font-weight:800;color:var(--tx3);text-transform:uppercase;letter-spacing:.4px;padding:14px 14px 4px;width:100%}}',
      '#nav button.g2f-navfin .g2f-svg{width:21px;height:21px}',
      '.g2f-nav .gt{font-size:11px;font-weight:800;color:var(--tx3);text-transform:uppercase;letter-spacing:.4px;padding:10px 10px 4px}',
      '#g2fin .g2f-nav{position:static;width:auto;height:auto;inset:auto;transform:none;z-index:auto}',
      '#g2fin .g2f-nav button{display:flex!important;flex-direction:row!important;align-items:center!important;justify-content:flex-start!important;gap:10px!important;width:100%!important;height:auto!important;min-height:0!important;margin:0!important;border:none!important;background:none;padding:9px 10px!important;border-radius:10px!important;font-family:inherit;font-size:13.5px!important;font-weight:600;color:var(--tx2);cursor:pointer;text-align:left;box-shadow:none!important}',
      '#g2fin .g2f-nav button:hover{background:var(--bg)}#g2fin .g2f-nav button.on{background:var(--pri-s);color:var(--pri)}#g2fin .g2f-nav button .g2f-svg{width:17px;height:17px}',
      '#g2fin .g2f-sub button,#g2fin .g2f-meses button{flex-direction:row!important;min-height:0!important;height:auto!important;margin:0!important;box-shadow:none!important}',
      '.g2f-menu{display:inline-flex;margin-left:auto}@media(min-width:769px){.g2f-menu{display:none!important}}',
      '.g2f-sub{display:flex;gap:20px;border-bottom:1px solid var(--ln);margin:0 0 12px;overflow-x:auto;scrollbar-width:none}',
      '.g2f-sub button{flex:0 0 auto;border:none;background:none;padding:10px 0 9px;font-family:inherit;font-size:13.5px;font-weight:600;color:var(--tx2);border-bottom:2px solid transparent;cursor:pointer;white-space:nowrap}',
      '.g2f-sub button.on{color:var(--tx);border-bottom-color:var(--tx)}',
      '.g2f-meses{display:flex;gap:2px;align-items:center;flex-wrap:nowrap;overflow-x:auto;scrollbar-width:none;background:var(--g-surface);border-radius:14px;padding:6px;margin:0 0 12px;box-shadow:var(--g-shadow)}',
      '.g2f-meses .ano{display:flex;align-items:center;gap:2px;margin-right:6px}.g2f-meses .ano b{font-size:14px;padding:0 4px}',
      '.g2f-meses button{border:none;background:none;padding:7px 7px;border-radius:9px;font-family:inherit;font-size:12.5px;color:var(--tx2);cursor:pointer;flex:1 0 auto;display:inline-flex;align-items:center;justify-content:center}',
      '.g2f-meses .ano button{flex:0 0 auto;padding:6px}.g2f-meses button.on{background:var(--tx);color:var(--g-on-ink);font-weight:700}.g2f-meses button.hoje{font-weight:700;color:var(--pri)}',
      '.g2f-res{display:grid;grid-template-columns:1fr;gap:10px;margin:0 0 12px}@media(min-width:760px){.g2f-res{grid-template-columns:minmax(0,1fr) minmax(0,1.6fr)}}',
      '.g2f-res .c{background:var(--g-surface);border-radius:16px;padding:12px 14px;box-shadow:var(--g-shadow);min-width:0}',
      '.g2f-res select{border:none;background:var(--bg);border-radius:9px;padding:5px 8px;font-family:inherit;font-size:12.5px;color:var(--tx2);max-width:100%}',
      '.g2f-res .sal b{display:block;font-size:24px;font-weight:800;letter-spacing:-.3px;margin-top:6px}.g2f-res .sal small{font-size:11.5px;color:var(--tx3)}',
      '.g2f-res .lin{display:flex;justify-content:space-between;gap:8px;font-size:12.5px;flex-wrap:wrap}.g2f-res .bar{height:7px;border-radius:99px;background:var(--ln);margin:5px 0 10px;overflow:hidden}.g2f-res .bar i{display:block;height:100%;border-radius:99px}',
      '.g2f-mv.st-ok{box-shadow:inset 4px 0 0 var(--g-success)}.g2f-mv.st-ab{box-shadow:inset 4px 0 0 var(--g-warning)}.g2f-mv.st-at{box-shadow:inset 4px 0 0 var(--g-danger)}.g2f-mv.st-cz{box-shadow:inset 4px 0 0 var(--g-line)}',
      '@media print{.g2f-shell{display:block!important}.g2f-nav,.g2f-meses,.g2f-sub,.g2f-res{display:none!important}}',
      '.g2f-legst{display:flex;gap:14px;flex-wrap:wrap;font-size:11.5px;color:var(--tx3);margin:4px 4px 12px}.g2f-legst i{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:5px;vertical-align:-1px}',
      '#g2fin *,#g2f-dash *{box-sizing:border-box}',
      '.g2f-svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round;flex:0 0 auto}',
      '.g2f-head{display:flex;align-items:center;gap:12px;margin:2px 0 14px}',
      '.g2f-sk{border-radius:14px;margin:0 0 12px;background:var(--g-cloud);animation:g2fsk 1.2s ease-in-out infinite}',
      '.g2f-skg{display:grid;grid-template-columns:1fr 1fr;gap:10px}.g2f-skg .g2f-sk{margin:0 0 2px}@media(min-width:760px){.g2f-skg{grid-template-columns:repeat(4,1fr)}}.g2f-skg{margin:0 0 12px}',
      /* FIN-ALL-26: celular (até 599 px) — cabeçalho, seletor de CNPJ, aviso e "Mês a mês" mais compactos; nada some, só muda o arranjo */
      '@media(max-width:599px){' +
        '#g2fin .g2f-head{gap:10px;margin:0 0 10px}#g2fin .g2f-head .ini-ola{font-size:22px;line-height:1.15}#g2fin .g2f-head .ini-sub{font-size:12px;line-height:1.3}' +
        '#g2fin .g2f-back{width:38px;height:38px;flex:0 0 38px}#g2fin .g2f-menu{padding:7px 10px}' +
        '#g2fin .g2f-vis{gap:6px;flex-wrap:nowrap;margin-bottom:10px}#g2fin .g2f-vis button{flex:1 1 0;min-width:0;padding:7px 10px;border-radius:12px}#g2fin .g2f-vis button b{font-size:13px}#g2fin .g2f-vis button small{font-size:10px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%}' +
        '#g2fin .g2f-banner{font-size:11.5px;padding:7px 10px;gap:6px;flex-wrap:nowrap;align-items:flex-start}#g2fin .g2f-banner .g2f-dica{display:none}' +
        '#g2fin .g2f-meses{margin-bottom:10px}#g2fin .g2f-ext .c{padding:10px 12px}#g2fin .g2f-ext b{font-size:18px}#g2fin .g2f-ext .big b{font-size:19px}' +
        '#g2fin .g2f-dh{flex-wrap:wrap}#g2fin .g2f-dh .g2f-mut{font-size:11px}#g2fin .g2f-ch{height:120px}#g2fin .g2f-note{font-size:11px}' +
        '#g2fin .g2f-fut thead{display:none}#g2fin .g2f-fut,#g2fin .g2f-fut tbody{display:block;width:100%}' +
        '#g2fin .g2f-fut tr{display:grid;grid-template-columns:1fr 1fr;gap:2px 10px;padding:9px 2px;border-bottom:1px solid var(--ln)}#g2fin .g2f-fut tr:last-child{border-bottom:none}' +
        '#g2fin .g2f-fut td{display:block;padding:0!important;border:none!important;text-align:left!important;font-size:12.5px}' +
        '#g2fin .g2f-fut td:first-child{font-weight:800;font-size:13px}#g2fin .g2f-fut td:last-child{grid-column:2;grid-row:1;text-align:right!important}' +
        '#g2fin .g2f-fut td:nth-child(2)::before,#g2fin .g2f-fut td:nth-child(3)::before{content:attr(data-l) " ";color:var(--tx3);font-size:11px}' +
        '#g2fin .g2f-fut td:nth-child(3){text-align:right!important}' +
      '}',
      '@keyframes g2fsk{0%,100%{opacity:1}50%{opacity:.55}}@media(prefers-reduced-motion:reduce){.g2f-sk{animation:none}}',
      '.g2f-head .ini-ola{margin:0}.g2f-head .ini-sub{margin:2px 0 0}',
      '.g2f-back{flex:0 0 38px;width:38px;height:38px;border:none;border-radius:12px;background:var(--g-surface);box-shadow:var(--g-shadow);display:flex;align-items:center;justify-content:center;cursor:pointer;color:var(--tx)}',
      '.g2f-tabs button{display:inline-flex;align-items:center;gap:6px}.g2f-tabs button .g2f-svg{width:15px;height:15px}',
        '#g2fin .g2f-tabs{display:flex!important;flex-wrap:wrap!important;gap:6px!important;overflow:visible!important;white-space:normal!important;margin:0 0 12px!important;padding:0!important}',
        '#g2fin .g2f-tabs button{flex:0 0 auto!important;margin:0!important;max-width:100%}',
      '.g2f-per{display:flex;align-items:center;gap:8px;background:var(--g-surface);border-radius:16px;padding:5px;margin-bottom:12px;box-shadow:var(--g-shadow)}',
      '.g2f-per b{flex:1;text-align:center;font-size:14px}',
      '.g2f-per button{width:36px;height:36px;border:none;border-radius:12px;background:var(--bg);color:var(--tx);display:flex;align-items:center;justify-content:center;cursor:pointer}',
      '.g2f-per .g2f-hoje{width:auto;padding:0 12px;font-size:12px;font-weight:700;font-family:inherit}',
      '.g2f-btn{display:inline-flex;align-items:center;justify-content:center;gap:6px;height:38px;padding:0 15px;border:none;border-radius:12px;background:var(--tx);color:var(--g-on-ink);font-weight:700;font-size:13px;font-family:inherit;line-height:1;cursor:pointer;white-space:nowrap}',
      '.g2f-btn .g2f-svg{width:16px;height:16px}',
      '.g2f-btn.g2f-soft{background:var(--g-cloud);color:var(--tx)}.g2f-btn.g2f-acc{background:var(--pri);color:var(--g-on-ink)}',
      '.g2f-btn.g2f-sm{height:32px;padding:0 11px;font-size:12px;border-radius:10px}.g2f-btn:disabled{opacity:.5;cursor:default}',
      '.g2f-tool{display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin:0 0 12px}',
      '.g2f-tool .busca{flex:1 1 220px;margin:0}',
      '.g2f-ib{display:inline-flex;align-items:center;justify-content:center;gap:5px;width:32px;height:32px;padding:0;border:none;border-radius:10px;background:var(--g-cloud);color:var(--tx2);font-family:inherit;font-weight:700;font-size:12px;cursor:pointer;text-decoration:none}',
      '.g2f-ib .g2f-svg{width:16px;height:16px}.g2f-ib.t{width:auto;padding:0 11px}',
      '.g2f-ib.pri{background:var(--pri-s);color:var(--pri)}.g2f-ib.ok{background:var(--g-cloud);color:var(--g-success-ink)}.g2f-ib.dg{background:var(--g-cloud);color:var(--g-danger)}',
      '.g2f-ib:focus-visible,.g2f-btn:focus-visible,.g2f-back:focus-visible,.g2f-per button:focus-visible{outline:2px solid var(--pri);outline-offset:2px}',
      '.g2f-acts{flex:0 0 100%;display:flex;gap:6px;justify-content:flex-end;flex-wrap:wrap;align-items:center}',
      '@media(min-width:700px){.g2f-acts{flex:0 0 auto;flex-wrap:nowrap}}',
      '.g2f-mv{flex-wrap:wrap}.g2f-mv .info{flex:1 1 150px}.g2f-mv .nm,.g2f-pt .nm{white-space:normal!important}',
      '.g2f-ri{flex:0 0 40px;width:40px;height:40px;border-radius:14px;display:flex;align-items:center;justify-content:center;background:var(--g-cloud);color:var(--tx2)}',
      '.g2f-ri.in{background:var(--g-cloud);color:var(--g-success-ink)}.g2f-ri.out{background:var(--g-cloud);color:var(--g-danger)}.g2f-ri.pri{background:var(--pri-s);color:var(--pri)}.g2f-ri.amb{background:var(--g-warning-soft);color:var(--g-warning-ink)}',
      '.g2f-amt{display:flex;flex-direction:column;align-items:flex-end;gap:4px;font-weight:800;font-size:14px;text-align:right}',
      '.g2f-pos{color:var(--g-success-ink)}.g2f-neg{color:var(--g-danger)}.g2f-mut{color:var(--tx2);font-size:12px}',
      '.g2f-sti{position:absolute;right:12px;top:12px;width:28px;height:28px;border-radius:9px;display:flex;align-items:center;justify-content:center;background:var(--g-cloud);color:var(--tx2)}',
      '.g2f-sti.in{background:var(--g-cloud);color:var(--g-success-ink)}.g2f-sti.out{background:var(--g-cloud);color:var(--g-danger)}.g2f-sti.pri{background:var(--pri-s);color:var(--pri)}.g2f-sti.amb{background:var(--g-warning-soft);color:var(--g-warning-ink)}',
      '#g2fin .stats .st,#g2f-dash .stats .st{position:relative}',
      '.g2f-prog{height:7px;border-radius:99px;background:var(--ln);overflow:hidden;margin-top:8px}.g2f-prog i{display:block;height:100%;background:var(--verde);border-radius:99px}',
      '.g2f-prog.sm{height:5px;margin-top:6px}',
      '.g2f-pl{position:relative;height:11px;border-radius:99px;background:var(--ln);overflow:hidden;margin:2px 0 0}.g2f-pl i{position:absolute;left:0;top:0;bottom:0;border-radius:99px}.g2f-pl .ac{background:var(--pri-s)}.g2f-pl .rc{background:var(--verde)}',
      '.g2f-note{color:var(--tx3);font-size:11.5px;line-height:1.5;margin:6px 4px 14px}',
      '.g2f-help summary{cursor:pointer;font-weight:700;font-size:13.5px;display:flex;align-items:center;gap:8px;list-style:none}.g2f-help summary::-webkit-details-marker{display:none}',
      '.g2f-help p{margin:8px 0 0;font-size:13px;line-height:1.55;color:var(--tx2)}',
      '.g2f-par{margin-top:6px}.g2f-par summary{cursor:pointer;font-size:12px;color:var(--pri);font-weight:700}',
      '.g2f-par div{font-size:12px;color:var(--tx2);padding:2px 0}',
      '.g2f-tbl{width:100%;border-collapse:collapse;font-size:13px}',
      '.g2f-tbl th{color:var(--tx3);font-size:11px;font-weight:800;text-transform:uppercase;text-align:left;padding:8px 6px;border-bottom:1px solid var(--ln)}',
      '.g2f-tbl td{padding:9px 6px;border-bottom:1px solid var(--ln);vertical-align:top}.g2f-tbl td.r,.g2f-tbl th.r{text-align:right;white-space:nowrap}',
      '.g2f-tw{overflow-x:auto}',
      '.g2f-dashper{margin-bottom:12px}',
      '.g2f-ch{display:flex;align-items:flex-end;gap:5px;height:140px;padding-top:6px}',
      '.g2f-col{flex:1;min-width:0;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;height:100%}',
      '.g2f-bars{display:flex;align-items:flex-end;gap:2px;width:100%;height:calc(100% - 16px)}',
      '.g2f-bars i{flex:1;min-width:2px;border-radius:4px 4px 0 0;min-height:0}',
      '.g2f-bars i.in{background:var(--g-success)}.g2f-bars i.out{background:var(--g-danger)}',
      '.g2f-col small{font-size:10px;color:var(--tx3);margin-top:4px;height:12px;line-height:12px;white-space:nowrap}',
      '.g2f-col.on small{color:var(--tx);font-weight:800}.g2f-col:not(.on) .g2f-bars i{opacity:.55}',
      '.g2f-ch.dia{gap:2px}.g2f-ch.dia .g2f-bars{gap:1px}',
      '.g2f-leg{display:flex;gap:14px;flex-wrap:wrap;font-size:12px;color:var(--tx2);margin-top:10px}.g2f-leg i{display:inline-block;width:9px;height:9px;border-radius:3px;margin-right:5px}',
      '.g2f-two{display:grid;grid-template-columns:1fr;gap:0 12px}@media(min-width:760px){.g2f-two{grid-template-columns:1fr 1fr}}',
      '.g2f-hb{margin:9px 0}.g2f-hb .t{display:flex;justify-content:space-between;font-size:13px;gap:8px}.g2f-hb .t span:first-child{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.g2f-hb .t b{white-space:nowrap}',
      '.g2f-hb .b{height:7px;border-radius:99px;background:var(--ln);margin-top:4px;overflow:hidden}.g2f-hb .b i{display:block;height:100%;border-radius:99px}',
      '.g2f-dh{display:flex;justify-content:space-between;align-items:center;gap:8px;margin:0 0 4px}.g2f-dh h3{margin:0}.g2f-dh .g2f-mut{white-space:nowrap}',
      '.g2f-click{cursor:pointer}',
        '.g2f-ext{display:grid;grid-template-columns:repeat(2,1fr);gap:1px;background:var(--ln);border-radius:16px;overflow:hidden;margin:0 0 12px}',
        '.g2f-ext .c{background:var(--bg2);padding:12px 14px;min-width:0}.g2f-ext.fut .c{background:var(--bg3)}',
        '.g2f-ext.c3 .c:last-child{grid-column:1/-1}',
        '@media(min-width:760px){.g2f-ext.c4{grid-template-columns:repeat(4,1fr)}.g2f-ext.c3{grid-template-columns:repeat(3,1fr)}.g2f-ext.c3 .c:last-child{grid-column:auto}}',
        '.g2f-ext small{display:block;font-size:12px;color:var(--tx2)}',
        '.g2f-ext b{display:block;font-size:20px;font-weight:800;letter-spacing:-.3px;margin-top:2px;overflow-wrap:anywhere}',
        '.g2f-ext .big b{color:var(--pri);font-size:22px}',
        '.g2f-ext .d{font-size:11px;color:var(--tx3);margin-top:3px;line-height:1.4}',
        '.g2f-xh{margin:16px 2px 8px;font-size:14px;font-weight:800;color:var(--pri)}.g2f-xh span{font-weight:500;font-size:11.5px;color:var(--tx3);margin-left:6px}',
        '.g2f-xl .g-card.lp .row:nth-child(even){background:var(--bg2)}',
        '.g2f-sdia{display:flex;justify-content:space-between;align-items:center;gap:8px;padding:9px 14px;border-top:1px solid var(--ln);background:var(--bg2);font-size:12.5px;color:var(--tx2)}',
        '.g2f-sdia b{font-size:14px;color:var(--tx)}.g2f-sdia.ant{border:1px solid var(--ln);border-radius:12px;margin-bottom:8px}',
        '.g2f-futl td{padding:9px 5px}.g2f-futl td:first-child{white-space:nowrap;width:1%;color:var(--tx2);font-size:12px}.g2f-futl tr.atraso td:first-child{color:var(--g-danger);font-weight:800}',
        '.g2f-futl .nm{font-weight:700;font-size:13px}.g2f-futl .g2f-acts{margin-top:5px}.g2f-futl tbody tr:nth-child(even){background:var(--bg2)}',
        '.g2f-vis{display:flex;gap:8px;margin:0 0 12px;flex-wrap:wrap}',
        '.g2f-vis button{flex:1 1 150px;display:flex;flex-direction:column;align-items:flex-start;gap:1px;padding:9px 14px;border:1.5px solid var(--ln);border-radius:14px;background:var(--g-surface);color:var(--tx);font-family:inherit;cursor:pointer;text-align:left}',
        '.g2f-vis button b{font-size:14px}.g2f-vis button small{font-size:11px;color:var(--tx3)}',
        '.g2f-vis button.on{border-color:var(--pri);background:var(--pri-s)}.g2f-vis button.on small{color:var(--pri)}',
        '.g2f-vis button:focus-visible{outline:2px solid var(--pri);outline-offset:2px}',
        '.g2f-banner{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:0 0 12px;padding:9px 12px;border-radius:12px;background:var(--pri-s);color:var(--pri);font-size:12.5px;line-height:1.4}',
        '.g2f-banner.ig{background:var(--g-cloud);color:var(--tx2)}',
        '#g2f-mod .g2f-it{display:grid;grid-template-columns:1fr 74px 92px 34px;gap:6px;margin-bottom:6px;align-items:center}',
        '#g2f-mod .g2f-it select,#g2f-mod .g2f-it input{padding:9px 8px;font-size:14px;min-width:0}',
        '#g2f-mod .g2f-it .g2f-ib{width:34px;height:34px}','#g2f-mod .g2f-it select,#g2f-mod .g2f-it input{box-sizing:border-box}',
        '.g2f-fut td.r b{font-weight:800}',
      /* pop-up: sem fechar ao clicar fora; botão X fixo no canto; rodapé com botões alinhados */
      '#g2f-mod{position:fixed;inset:0;background:var(--g-scrim);z-index:9995;display:flex;align-items:flex-end;justify-content:center}',
      '#g2f-mod .box{position:relative;display:flex;flex-direction:column;background:var(--g-surface);color:var(--g-ink);width:100%;max-width:560px;max-height:92vh;overflow:hidden;border-radius:24px 24px 0 0;font:14px/1.45 var(--g-font-ui)}',
      '#g2f-mod .bd2{overflow:auto;padding:18px 16px;-webkit-overflow-scrolling:touch}',
      '@media(min-width:700px){#g2f-mod{align-items:center}#g2f-mod .box{border-radius:24px}}',
      '#g2f-mod .g2f-x{position:absolute;top:10px;right:10px;z-index:5;width:34px;height:34px;padding:0;border:none;border-radius:50%;background:var(--g-cloud);color:var(--g-ink);display:flex;align-items:center;justify-content:center;cursor:pointer}',
      '#g2f-mod .g2f-x:hover{background:var(--g-cloud)}#g2f-mod .g2f-x:focus-visible{outline:2px solid var(--pri);outline-offset:2px}',
      '#g2f-mod h3{margin:0 0 10px;padding-right:42px;font-size:17px}',
      '#g2f-mod label{display:block;font-size:12px;color:var(--g-muted);margin:10px 0 4px;font-weight:700}',
      '#g2f-mod input,#g2f-mod select,#g2f-mod textarea{width:100%;border:1.5px solid var(--g-line);border-radius:14px;padding:11px;font:inherit;font-size:15px;background:var(--g-surface);color:var(--g-ink)}',
      '#g2f-mod input:focus,#g2f-mod select:focus,#g2f-mod textarea:focus{outline:none;border-color:var(--pri)}',
      '#g2f-mod textarea{min-height:76px}',
      '#g2f-mod .chk{display:flex;gap:8px;align-items:center;margin-top:10px}#g2f-mod .chk input{width:auto}#g2f-mod .chk label{margin:0}',
      '#g2f-mod .g2f-ck{display:flex;gap:9px;align-items:flex-start;margin:7px 0;font-size:13.5px;font-weight:500;color:var(--g-ink)}#g2f-mod .g2f-ck input{width:auto;margin-top:3px;flex:0 0 auto}#g2f-mod .g2f-ck span{flex:1;line-height:1.35}',
        '#g2f-mod .hint{font-size:12px;color:var(--g-muted);margin-top:4px;line-height:1.45}',
      '#g2f-mod .err{color:var(--g-danger);font-size:13px;margin-top:10px;min-height:1em}',
      '#g2f-mod .ft{display:flex;gap:8px;justify-content:flex-end;align-items:stretch;flex-wrap:wrap;margin-top:14px}',
      '#g2f-mod .ft button{display:inline-flex;align-items:center;justify-content:center;height:42px;margin:0;padding:0 18px;border:none;border-radius:13px;background:var(--pri);color:var(--g-on-ink);font:inherit;font-weight:800;font-size:14px;line-height:1;cursor:pointer}',
      '#g2f-mod .ft button.sec{background:var(--g-cloud);color:var(--g-ink)}',
      '#g2f-mod .pl{border:1.5px solid var(--g-line);border-radius:12px;margin-top:4px;max-height:160px;overflow:auto}',
      '#g2f-mod .pl div{padding:8px 10px;cursor:pointer}#g2f-mod .pl div:hover{background:var(--g-cloud)}',
      '#g2f-mod .g2f-pr{display:grid;grid-template-columns:34px 1fr 1fr;gap:8px;align-items:center;margin-bottom:6px}',
      '#g2f-mod .g2f-pr span{font-size:12.5px;font-weight:800;color:var(--g-muted)}#g2f-mod .g2f-pr input{padding:9px 8px;font-size:14px}',
      '#g2f-toast{position:fixed;left:50%;transform:translateX(-50%);bottom:92px;z-index:9999;background:var(--g-ink);color:var(--g-on-ink);padding:11px 16px;border-radius:14px;max-width:90vw;display:none;font:13.5px var(--g-font-ui);border-left:4px solid var(--pri)}',
      '@media print{body *{visibility:hidden!important}#g2fin,#g2fin *{visibility:visible!important}#g2fin{position:absolute;left:0;top:0;width:100%}.g2f-noprint{display:none!important}.card{box-shadow:none;break-inside:avoid}}'
    ].join('\n');
    document.head.appendChild(s);
  }

  /* ───────────── botões ───────────── */
  var BTI = {
    Comprovante: { i: 'clip' }, Documento: { i: 'clip' }, Conciliar: { i: 'checkc' }, Desconciliar: { i: 'ban' }, Editar: { i: 'pencil' },
    Estornar: { i: 'undo' }, Aprovar: { i: 'check', t: 1, tone: 'ok' }, Recusar: { i: 'x' }, Cancelar: { i: 'xc' }, Pagar: { i: 'cash', t: 1, l: 'Pagar' },
    Enviar: { i: 'send', t: 1, l: 'Enviar' }, Receber: { i: 'cash', t: 1, tone: 'ok' }, Pedir: { i: 'pencil' }, WhatsApp: { i: 'chat', tone: 'ok' },
    Itens: { i: 'list' }, Conferir: { i: 'check', t: 1, tone: 'ok', l: 'Conferir' }, Gerar: { i: 'repeat', t: 1, l: 'Gerar' }, Casar: { i: 'check', t: 1, l: 'Casar' }, Exportar: { i: 'dl' },
    Ignorar: { i: 'x' }, Voltar: { i: 'undo' }, Saldo: { i: 'plus', t: 1, l: 'Saldo inicial' }, Reabrir: { i: 'unlock', t: 1 }, Fechar: { i: 'lock', t: 1 },
    Mover: { i: 'swap' }, Alterar: { i: 'pencil', t: 1, l: 'Alterar saldo' }, Participante: { i: 'userplus', t: 1 }, Dispensar: { i: 'x' }, Detalhar: { i: 'list', t: 1, l: 'Detalhar fatura' }, Corrigir: { i: 'pencil', t: 1, l: 'Corrigir' },
    'Lançar': { i: 'card', t: 1, tone: 'ok', l: 'Lançar na fatura' }, Criar: { i: 'plus', t: 1, tone: 'ok', l: 'Criar despesa' }, 'Prestação': { i: 'file', t: 1, l: 'Prestação de contas' },
    'Convênio': { i: 'bank', t: 1, l: 'Convênio' }, Ver: { i: 'search', t: 1, l: 'Ver mês' }, Dizimistas: { i: 'users', t: 1 }
  };
  function bt(a, v, t, cls) {
    var w = String(t).split(' ')[0], m = BTI[w] || { i: 'dot' };
    var tone = cls === 'red' ? 'dg' : cls === 'sec' ? '' : (m.tone || 'pri');
    return '<button type="button" class="g2f-ib' + (m.t ? ' t' : '') + (tone ? ' ' + tone : '') + '" data-a="' + a + '" data-v="' + esc(v) + '" title="' + esc(t) + '" aria-label="' + esc(t) + '">' +
      ic(m.i) + (m.t ? '<span>' + esc(m.l || t) + '</span>' : '') + '</button>';
  }
  function btn(a, label, icone, cls, v) {
    return '<button type="button" class="g2f-btn' + (cls ? ' ' + cls : '') + '" data-a="' + a + '"' + (v != null ? ' data-v="' + esc(v) + '"' : '') + '>' + (icone ? ic(icone) : '') + esc(label) + '</button>';
  }
  var TOM_BADGE = { verde: 'success', amarelo: 'warning', vermelho: 'danger', cinza: 'neutral', dour: 'coral', azul: 'coral', roxo: 'lavender', preto: 'lavender' };   // DS-7: badges do kit
  function pill(txt, tom) { return '<span class="g-badge g-badge--' + (TOM_BADGE[tom || 'cinza'] || 'neutral') + '">' + esc(txt) + '</span>'; }

  /* ───────────── janela de formulário (campos que aparecem/mudam conforme a escolha) ───────────── */
  function campoHtml(c, i) {
    var id = 'g2f-f' + i, v = c.v == null ? '' : c.v, rq = c.req ? ' *' : '', h = '<div class="g2f-fld" data-i="' + i + '">';
    if (c.t === 'preview') return h + '<div class="hint" id="' + id + '" style="margin-top:8px"></div></div>';
    if (c.t === 'info') return h + '<div class="hint" style="margin-top:8px">' + c.l + '</div></div>';
    if (c.t === 'check') return h + '<div class="chk"><input type="checkbox" id="' + id + '"' + (v ? ' checked' : '') + '><label for="' + id + '">' + esc(c.l) + '</label></div></div>';
    h += '<label for="' + id + '">' + esc(c.l) + rq + '</label>';
    if (c.t === 'select') {
      h += '<select id="' + id + '">' + (c.vazio !== false ? '<option value="">' + esc(c.vazio || '— escolha —') + '</option>' : '') + (c.o || []).map(function (x) { return opcaoHtml(x, v); }).join('') + '</select>';
    } else if (c.t === 'textarea') h += '<textarea id="' + id + '">' + esc(v) + '</textarea>';
    else if (c.t === 'file') h += '<input type="file" id="' + id + '" accept="' + esc(c.accept || 'image/*,application/pdf') + '">';
    else if (c.t === 'pessoa') h += '<input type="text" id="' + id + '" autocomplete="off" placeholder="Digite 3 letras do nome" value="' + esc(c.nome || '') + '" data-pid="' + esc(v) + '"><div class="pl" id="' + id + '-l" hidden></div>';
    else if (c.t === 'checks') h += '<div id="' + id + '">' + (c.o || []).map(function (x) {
        return '<label class="g2f-ck"><input type="checkbox" data-ck="' + esc(x[0]) + '"' + (x[2] === false ? '' : ' checked') + '><span>' + esc(x[1]) + '</span></label>'; }).join('') + '</div>';
      else if (c.t === 'parcelas') h += '<div id="' + id + '"></div>';
      else if (c.t === 'itens') h += '<div id="' + id + '" class="g2f-itens"></div>';
    else {
      var tp = c.t === 'date' ? 'date' : (c.t === 'number' ? 'number' : 'text'), im = c.t === 'money' ? ' inputmode="decimal" placeholder="0,00"' : '';
      var vv = c.t === 'money' && v !== '' ? String(v).replace('.', ',') : v;
      h += '<input type="' + tp + '" id="' + id + '"' + im + ' value="' + esc(vv) + '">';
    }
    if (c.h) h += '<div class="hint">' + esc(c.h) + '</div>';
    return h + '</div>';
  }
  function form(titulo, campos, okTxt, aoSalvar) {
    if (window.G2_FIN && window.G2_FIN._t && window.G2_FIN._t.interceptForm) return window.G2_FIN._t.interceptForm(titulo, campos, okTxt, aoSalvar);   // gancho só para testes
    fecharMod();
    var o = document.createElement('div'); o.id = 'g2f-mod';
    var h = '<div class="box" role="dialog" aria-modal="true" aria-label="' + esc(titulo) + '"><button type="button" class="g2f-x" data-g2x="1" data-x="fechar" aria-label="Fechar" title="Fechar">' + ic('x', 16) + '</button><div class="bd2"><h3>' + esc(titulo) + '</h3><form novalidate>';
    campos.forEach(function (c, i) { h += campoHtml(c, i); });
    h += '<div class="err" aria-live="polite"></div><div class="ft"><button type="button" class="sec" data-x="cancelar">Cancelar</button><button type="submit">' + esc(okTxt || 'Salvar') + '</button></div></form></div></div>';
    o.innerHTML = h;
    // Clicar fora do pop-up NÃO fecha mais (evita perder o que foi digitado). Fecha pelo X, por Cancelar ou por Esc.
    document.body.appendChild(o);
    o.querySelector('[data-x="cancelar"]').addEventListener('click', fecharMod);
    o.querySelector('[data-x="fechar"]').addEventListener('click', fecharMod);
    var f = o.querySelector('form'), btn1 = f.querySelector('button[type="submit"]'), err = f.querySelector('.err');

    function wrap(i) { return o.querySelector('.g2f-fld[data-i="' + i + '"]'); }
    function ler(validar) {
      var val = {}, falta = [];
      campos.forEach(function (c, i) {
        if (c.t === 'info' || c.t === 'preview') return;
        var el = $('g2f-f' + i), w = wrap(i), x;
        if (w && w.hidden) { val[c.k] = c.t === 'check' ? false : ''; return; }
        if (c.t === 'check') x = el.checked;
        else if (c.t === 'file') x = el.files && el.files[0] ? el.files[0] : null;
        else if (c.t === 'pessoa') { x = el.getAttribute('data-pid') || ''; val[c.k + '_nome'] = el.value; val[c.k + '_w'] = el.getAttribute('data-w') || ''; }
        else if (c.t === 'checks') x = [].slice.call(el.querySelectorAll('input[data-ck]')).filter(function (i) { return i.checked; }).map(function (i) { return i.getAttribute('data-ck'); });
        else if (c.t === 'parcelas') {
          x = []; var rs = el.querySelectorAll('.g2f-pr');
          Array.prototype.forEach.call(rs, function (r, n) { var d = r.querySelector('input[data-p="d"]'), vl = r.querySelector('input[data-p="v"]'); x.push({ n: n + 1, venc: d.value, valor: lerValor(vl.value) }); });
        } else if (c.t === 'itens') {
          x = [];
          [].forEach.call(el.querySelectorAll('.g2f-it'), function (r, n) {
            var sel = r.querySelector('select[data-it="p"]'), q = lerValor(r.querySelector('input[data-it="q"]').value), vu = lerValor(r.querySelector('input[data-it="v"]').value);
            var op = sel.options[sel.selectedIndex];
            if (!sel.value && q == null && vu == null) return;
            if (!sel.value) { if (validar) falta.push('item ' + (n + 1) + ': escolha o produto'); return; }
            if (!(q > 0)) { if (validar) falta.push('item ' + (n + 1) + ': informe a quantidade'); return; }
            x.push({ produtoId: sel.value, tipo: op.getAttribute('data-t') || null, descricao: op.getAttribute('data-n') || op.textContent, unidade: op.getAttribute('data-u') || 'un', qtd: q, valorUnit: vu == null ? 0 : vu });
          });
        } else if (c.t === 'money') { x = lerValor(el.value); if (validar && el.value.trim() && x == null) falta.push(c.l + ' (valor inválido)'); }
        else x = String(el.value || '').trim();
        if (validar && c.req && (x === '' || x == null || x === false)) falta.push(c.l);
        val[c.k] = x;
      });
      return { val: val, falta: falta };
    }
    function atualizar() {
      for (var pass = 0; pass < 2; pass++) {
        var vals = ler(false).val;
        campos.forEach(function (c, i) {
          var w = wrap(i), el = $('g2f-f' + i);
          if (c.vis && w) w.hidden = !c.vis(vals);
          if (c.opts && el) {
            var lista = c.opts(vals) || [], sig = JSON.stringify(lista);
            if (el.getAttribute('data-sig') !== sig) {
              var cur = el.value;
              el.innerHTML = (c.vazio !== false ? '<option value="">' + esc(c.vazio || '— escolha —') + '</option>' : '') + lista.map(function (x) { return opcaoHtml(x, null); }).join('');
              el.setAttribute('data-sig', sig);
              el.value = lista.some(function (x) { return x[2] !== true && String(x[0]) === String(cur); }) ? cur : '';
            }
            if (c.unico && lista.length === 1 && !el.value) el.value = lista[0][0];
          }
          if (c.fill && el) {
            var deps = String(c.fill.dep).split(','), dv = deps.map(function (k) { return String(vals[k] == null ? '' : vals[k]); }).join('|');
            if (el.getAttribute('data-dep') !== dv) {
              el.setAttribute('data-dep', dv);
              var nv = c.fill.fn(vals);
              if (nv != null && (c.fill.sempre || dv.replace(/\|/g, '') !== '')) el.value = c.t === 'money' ? String(nv).replace('.', ',') : nv;
            }
          }
          if (c.t === 'preview' && el) { var ph = c.gen(vals) || ''; if (el.getAttribute('data-sig') !== ph) { el.setAttribute('data-sig', ph); el.innerHTML = ph; } }
          if (c.t === 'itens' && el) {
            var tt = el.querySelector('.g2f-itt'), li = vals[c.k] || [];
            if (tt && Array.isArray(li)) {
              var tot = arr2(li.reduce(function (z, i) { return z + num(i.qtd) * num(i.valorUnit); }, 0)), vd = num(vals.valor);
              tt.textContent = li.length ? 'Total dos itens: ' + brl(tot) + (vd > 0 && Math.abs(vd - tot) > 0.009 ? ' · valor da despesa: ' + brl(vd) + ' (diferença de ' + brl(arr2(vd - tot)) + ': frete, desconto ou outros custos)' : '') : '';
            }
          }
          if (c.t === 'parcelas' && el) {
            var sig2 = JSON.stringify(c.deps.map(function (k) { return vals[k]; }));
            if (el.getAttribute('data-sig') !== sig2) {
              el.setAttribute('data-sig', sig2);
              var ps = c.gen(vals) || [];
              el.innerHTML = ps.map(function (p) {
                return '<div class="g2f-pr"><span>' + p.n + 'ª</span><input type="date" data-p="d" value="' + esc(p.venc) + '"><input type="text" inputmode="decimal" data-p="v" value="' + esc(String(p.valor).replace('.', ',')) + '"></div>';
              }).join('') || '<div class="hint">Informe o valor, o número de parcelas e o 1º vencimento.</div>';
            }
          }
        });
      }
    }
    campos.forEach(function (c, i) {
      if (c.t !== 'itens') return;
      var box = $('g2f-f' + i);
      function linhaIt(it) {
        it = it || {};
        var ops = '<option value="">Produto…</option>' + (c.o || []).map(function (p) {
          return '<option value="' + esc(p.id) + '" data-t="' + esc(p.tipo) + '" data-u="' + esc(p.unidade) + '" data-n="' + esc(p.nome) + '"' + (String(it.produtoId || '') === String(p.id) ? ' selected' : '') + '>' + esc(p.rot) + '</option>'; }).join('');
        return '<div class="g2f-it"><select data-it="p" aria-label="Produto">' + ops + '</select><input type="text" inputmode="decimal" data-it="q" placeholder="Qtd" aria-label="Quantidade" value="' + esc(it.qtd != null && it.qtd !== '' ? String(it.qtd).replace('.', ',') : '') + '">' +
          '<input type="text" inputmode="decimal" data-it="v" placeholder="R$ unit." aria-label="Valor unitário" value="' + esc(it.valorUnit != null && it.valorUnit !== '' ? String(it.valorUnit).replace('.', ',') : '') + '">' +
          '<button type="button" class="g2f-ib dg" data-it="rm" aria-label="Remover item">' + ic('x', 14) + '</button></div>';
      }
      box.innerHTML = ((c.o || []).length ? '' : '<div class="hint" style="margin:0 0 6px">Nenhum produto cadastrado no Instituto (ou sem acesso). Cadastre os produtos no Mercado/Farmácia Solidária para listar aqui o que foi comprado.</div>') +
        '<div class="g2f-itl">' + ((c.v && c.v.length) ? c.v.map(linhaIt).join('') : linhaIt()) + '</div>' +
        '<button type="button" class="g2f-btn g2f-soft g2f-sm" data-it="add"' + ((c.o || []).length ? '' : ' disabled') + '>+ Item</button><div class="hint g2f-itt"></div>';
      box.addEventListener('click', function (ev) {
        var b = ev.target.closest('[data-it]'); if (!b) return;
        var k = b.getAttribute('data-it'), lst = box.querySelector('.g2f-itl');
        if (k === 'add') { lst.insertAdjacentHTML('beforeend', linhaIt()); }
        else if (k === 'rm') { var r = b.closest('.g2f-it'); if (lst.children.length > 1) r.remove(); else { r.querySelector('select').value = ''; r.querySelectorAll('input').forEach(function (q) { q.value = ''; }); } }
        atualizar();
      });
    });
    campos.forEach(function (c, i) {
      if (c.t !== 'pessoa') return;
      var inp = $('g2f-f' + i), lst = $('g2f-f' + i + '-l'), tmr;
      inp.addEventListener('input', function () {
        inp.setAttribute('data-pid', ''); clearTimeout(tmr);
        var q = inp.value.trim(); if (q.length < 3) { lst.hidden = true; return; }
        tmr = setTimeout(function () {
          rpc('search_people', { p_church_id: igrejaId(), p_query: q, p_limit: 12 }).then(function (r) {
            r = Array.isArray(r) ? r : [];
            lst.innerHTML = r.length ? r.map(function (p) { return '<div data-id="' + esc(p.person_id) + '" data-w="' + esc(p.primary_whatsapp || '') + '">' + esc(p.full_name) + (p.primary_whatsapp ? ' <span class="hint">' + esc(p.primary_whatsapp) + '</span>' : '') + '</div>'; }).join('') : '<div class="hint">Ninguém encontrado</div>';
            lst.hidden = false;
          }).catch(function () { lst.hidden = true; });
        }, 300);
      });
      lst.addEventListener('click', function (ev) {
        var d = ev.target.closest('[data-id]'); if (!d) return;
        inp.value = d.firstChild.textContent; inp.setAttribute('data-pid', d.getAttribute('data-id')); inp.setAttribute('data-w', d.getAttribute('data-w') || ''); lst.hidden = true;
        atualizar();
      });
    });
    f.addEventListener('change', atualizar); f.addEventListener('input', function (ev) { if (ev.target && ev.target.getAttribute && ev.target.getAttribute('data-pid') === null) atualizar(); });
    var chaveForm = '', conteudoForm = null;   // FIN-P2B (F16): reenviar o mesmo conteúdo usa a mesma chave; mudou o conteúdo, chave nova
    f.addEventListener('submit', function (ev) {
      ev.preventDefault(); err.textContent = '';
      var r = ler(true); if (r.falta.length) { err.textContent = 'Preencha: ' + r.falta.join(', ') + '.'; return; }
      btn1.disabled = true; btn1.textContent = 'Salvando…';
      var conteudo = JSON.stringify(r.val); if (conteudo !== conteudoForm) { conteudoForm = conteudo; chaveForm = uuid(); }
      r.val._chave = chaveForm;
      Promise.resolve().then(function () { return aoSalvar(r.val); }).then(function (msg) {
        fecharMod(); if (msg !== false) toast(msg || 'Salvo.'); S.cache = null; recarregar(); dashCarregar(true);
      }).catch(function (e) {
        console.warn('[2Gather][fin]', e); err.textContent = traduz(e); btn1.disabled = false; btn1.textContent = okTxt || 'Salvar';
      });
    });
    atualizar();
    var first = o.querySelector('.g2f-fld:not([hidden]) input,.g2f-fld:not([hidden]) select,.g2f-fld:not([hidden]) textarea'); if (first) setTimeout(function () { first.focus(); }, 50);
  }
  function fecharMod() { var o = $('g2f-mod'); if (o) o.remove(); }
  function motivo(titulo, aoOk, okTxt) {
    form(titulo, [{ k: 'm', l: 'Motivo', t: 'textarea', req: true, h: 'Fica registrado no histórico (mínimo 5 letras).' }], okTxt || 'Confirmar', function (v) { return aoOk(v.m); });
  }

  /* ───────────── comprovantes ───────────── */
  function enviarComprovante(arq) {
    if (!arq) return Promise.resolve(null);
    if (arq.size > 10 * 1024 * 1024) return Promise.reject(new Error('Arquivo maior que 10 MB.'));
    var d = new Date(), nome = String(arq.name || 'comprovante').replace(/[^A-Za-z0-9._-]+/g, '_').slice(-80);
    var path = igrejaId() + '/' + d.getFullYear() + '/' + pad(d.getMonth() + 1) + '/' + uuid() + '-' + nome;
    return cliente().then(function (c) {
      return c.storage.from('fin-comprovantes').upload(path, arq, { contentType: arq.type || 'application/octet-stream', upsert: false });
    }).then(function (r) {
      if (r.error) throw r.error;
      return rpc('v39_fin_evidence_register', C({ p_path: path, p_name: arq.name || nome, p_mime: arq.type || null, p_size: arq.size || null }));
    }).then(function (r) { return r && r.id; });
  }
  function abrirComprovante(path) {
    if (!path) return toast('Sem comprovante.');
    var w = window.open('', '_blank');
    cliente().then(function (c) { return c.storage.from('fin-comprovantes').createSignedUrl(path, 300); })
      .then(function (r) { if (r.error) throw r.error; if (w) w.location = r.data.signedUrl; else window.location.href = r.data.signedUrl; })
      .catch(function (e) { if (w) w.close(); toast(traduz(e)); });
  }

  /* ───────────── listas para selects ───────────── */
  function opContas(soAtivas) { return ((S.cat && S.cat.contas) || []).filter(function (a) { return !soAtivas || a.status === 'active'; }).map(function (a) { return [a.id, a.nome + ' · ' + (ROT.conta[a.tipo] || a.tipo)]; }); }
  /* conta contábil = categoria do plano de contas, com o código do contador na frente */
  function catPor(id) { return achar((S.cat && S.cat.categorias) || [], id); }
  function semCodigoContabil(id) { var c = catPor(id); return !!(c && !String(c.contabil || '').trim()); }
  function nSemCodigo() { return ((S.cat && S.cat.categorias) || []).filter(function (c) { return c.ativa && !String(c.contabil || '').trim(); }).length; }
  /* PC-1: plano de contas em árvore (grupo = conta sintética, só soma; lançamento só na conta final).
     Sem o SQL PC_1 o banco não manda paiId/grupo e tudo fica num nível só, como antes. */
  function catsTodas() { return (S.cat && S.cat.categorias) || []; }
  function temArvore() { return catsTodas().some(function (c) { return c.grupo; }); }
  function chaveCat(c) { return String(c.contabil || '').trim(); }
  // com código primeiro (ordem do código: 4.2 antes de 4.10), sem código no fim; depois pelo nome
  function cmpCat(a, b) { var ka = chaveCat(a), kb = chaveCat(b); return (ka ? 0 : 1) - (kb ? 0 : 1) || ka.localeCompare(kb, 'pt-BR', { numeric: true }) || String(a.nome).localeCompare(String(b.nome), 'pt-BR'); }
  // [{ c, nivel }] em ordem de árvore (grupo antes das contas dele); nat opcional
  function arvoreCats(nat) {
    var l = catsTodas().filter(function (c) { return !nat || c.natureza === nat; }), ids = {}, filhos = {}, out = [], vis = {};
    l.forEach(function (c) { ids[c.id] = 1; });
    l.forEach(function (c) { var p = c.paiId && ids[c.paiId] ? c.paiId : ''; (filhos[p] = filhos[p] || []).push(c); });
    (function desce(p, n) { (filhos[p] || []).sort(cmpCat).forEach(function (c) { if (vis[c.id] || n > 12) return; vis[c.id] = 1; out.push({ c: c, nivel: n }); desce(c.id, n + 1); }); })('', 0);
    return out;
  }
  function paiDe(c) { return c && c.paiId ? catPor(c.paiId) : null; }
  function ancestrais(id) { var out = [], c = paiDe(catPor(id)), n = 0; while (c && n++ < 15) { out.unshift(c); c = paiDe(c); } return out; }
  function ehDescendente(id, de) { var c = catPor(id), n = 0; while (c && n++ < 15) { if (c.id === de) return true; c = paiDe(c); } return false; }
  function rotCat(c) { var k = String(c.contabil || '').trim(); return (k ? k + ' · ' : '') + c.nome; }
  // grupos ativos que podem ser pai (mesma natureza; nunca a própria conta nem um grupo abaixo dela)
  function opGrupos(nat, selfId) {
    return arvoreCats(nat).filter(function (x) { return x.c.grupo && x.c.ativa && (!selfId || !ehDescendente(x.c.id, selfId)); })
      .map(function (x) { return [x.c.id, new Array(x.nivel + 1).join('— ') + rotCat(x.c)]; });
  }
  /* Lista de conta contábil dos lançamentos. Com grupos (PC-1): em ordem de árvore, o GRUPO aparece como título
     (opção desativada, não pode ser escolhida) e as contas finais logo abaixo, recuadas. Sem grupos: lista plana como antes. */
  function opCats(nat) {
    var rot = function (c) { var k = String(c.contabil || '').trim(); return k ? k + ' · ' + c.nome : c.nome + ' — sem código contábil'; };
    if (!temArvore()) return catsTodas().filter(function (c) { return c.ativa && c.natureza === nat && !c.grupo; })
      .sort(function (a, b) { var ta = String(a.contabil || '').trim() ? 0 : 1, tb = String(b.contabil || '').trim() ? 0 : 1; return ta - tb || String(a.contabil || '').localeCompare(String(b.contabil || ''), 'pt-BR', { numeric: true }) || String(a.nome).localeCompare(String(b.nome), 'pt-BR'); })
      .map(function (c) { return [c.id, rot(c)]; });
    var arv = arvoreCats(nat), temFolha = {};
    arv.forEach(function (x) { if (!x.c.grupo && x.c.ativa) ancestrais(x.c.id).forEach(function (g) { temFolha[g.id] = 1; }); });
    var out = [];
    arv.forEach(function (x) {
      var ind = new Array(x.nivel + 1).join('   ');
      if (x.c.grupo) { if (x.c.ativa && temFolha[x.c.id]) out.push(['__g:' + x.c.id, ind + '▸ ' + rot(x.c).replace(' — sem código contábil', ''), true]); }
      else if (x.c.ativa) out.push([x.c.id, ind + rot(x.c)]);
    });
    return out;
  }
  // <option> (x[2] === true = título de grupo, desativado)
  function opcaoHtml(x, v) {
    return '<option value="' + esc(x[2] === true ? '' : x[0]) + '"' + (x[2] === true ? ' disabled style="font-weight:700"' : '') + (x[2] !== true && String(x[0]) === String(v) ? ' selected' : '') + '>' + esc(x[1]) + '</option>';
  }
  // contas de entrada para votos/campanhas: todas, menos a conta padrão do sistema (que é o "vazio" da lista)
  function opCatsVoto() { return opCats('income').filter(function (c) { var k = catPor(c[0]); return !(k && k.codigo === 'campaign_receipt'); }); }
  function avisoSemCodigo(campo) {
    return { t: 'info', l: '⚠ Esta conta ainda <b>não tem código contábil</b>. O lançamento sai, mas no relatório do contador ela aparece sem código. Cadastre em <b>Cadastros › Plano de contas</b>.', vis: function (v) { return v[campo || 'categoriaId'] !== '__camp' && semCodigoContabil(v[campo || 'categoriaId']); } };
  }
  function opFormas(semCartao) { return ((S.cat && S.cat.formas) || []).filter(function (f) { return f.ativa && (!semCartao || f.tipo !== 'card'); }).map(function (f) { return [f.id, f.nome]; }); }
  function formaTipo(id) { var f = ((S.cat && S.cat.formas) || []).filter(function (x) { return x.id === id; })[0]; return f ? f.tipo : ''; }
  function formaNome(id) { var f = ((S.cat && S.cat.formas) || []).filter(function (x) { return x.id === id; })[0]; return f ? f.nome : ''; }
  function opFornec() { return ((S.cat && S.cat.fornecedores) || []).filter(function (f) { return f.status !== 'inactive'; }).map(function (f) { return [f.id, f.nome]; }); }
  function opCartoes() { return ((S.cat && S.cat.cartoes) || []).filter(function (k) { return k.status === 'active'; }).map(function (k) { return [k.id, k.nome + ' •' + k.final]; }); }
  function opCampanhas() { return (CAMPS || []).filter(function (g) { return ['cancelled', 'completed'].indexOf(g.status) < 0; }).map(function (g) { return [g.id, g.nome]; }); }

  /* ───────────── abas, abrir/fechar, base ───────────── */
  var ABAS = [
    { id: 'painel', nome: 'Visão geral', i: 'chart', ok: function () { return algum(); } },
    { id: 'livro', nome: 'Livro', i: 'book', ok: function () { return pode('financial.book.view'); } },
    { id: 'conferir', nome: 'A conferir', i: 'inbox', ok: function () { return pode('financial.sources.view'); } },
    { id: 'entrada', nome: 'Receitas', i: 'down', ok: function () { return pode('financial.movements.create') && tes(); } },
    { id: 'despesas', nome: 'Despesas', i: 'receipt', ok: function () { return pode('financial.expenses.create') || pode('financial.expenses.view'); } },
    { id: 'pagar', nome: 'A pagar', i: 'clock', ok: function () { return pode('financial.expenses.view') || pode('financial.expenses.pay') || pode('financial.book.view'); } },
    { id: 'transf', nome: 'Transferências e cartões', i: 'card', ok: function () { return pode('financial.transfers.manage') || pode('financial.cards.manage'); } },
    { id: 'conc', nome: 'Conciliação', i: 'scale', ok: function () { return pode('financial.reconciliation.manage') && tes(); } },
    { id: 'camp', nome: 'Campanhas', i: 'flag', ok: function () { return pode('financial.campaigns.view'); } },
    { id: 'conv', nome: 'Convênios', i: 'bank', ok: function () { return pode('financial.reports.view') || pode('financial.book.view'); } },
    { id: 'cad', nome: 'Cadastros', i: 'sliders', ok: function () { return pode('financial.accounts.manage') || pode('financial.categories.manage') || (S.ctx && S.ctx.master); } },
    { id: 'rel', nome: 'Relatórios', i: 'chart', ok: function () { return pode('financial.reports.view'); } }
  ];
  var PERIODO = ['painel', 'livro', 'entrada', 'transf', 'conc', 'rel'];
  function abasVisiveis() { return ABAS.filter(function (a) { return a.ok(); }); }
  /* FIN-ALL-24: menu lateral agrupado. Cada seção junta abas que já existiam (nenhuma saiu); com mais de uma aba, elas viram abas internas. */
  var SECOES = [
    { id: 'painel', nome: 'Visão geral', i: 'chart', g: 'Financeiro', abas: ['painel'] },
    { id: 'mov', nome: 'Movimentações', i: 'book', g: 'Financeiro', abas: ['livro', 'entrada', 'despesas', 'pagar', 'transf'] },
    { id: 'conf', nome: 'Conferir e conciliar', i: 'inbox', g: 'Financeiro', abas: ['conferir', 'conc'] },
    { id: 'camp', nome: 'Campanhas', i: 'flag', g: 'Projetos', abas: ['camp'] },
    { id: 'conv', nome: 'Convênios', i: 'bank', g: 'Projetos', abas: ['conv'] },
    { id: 'cad', nome: 'Cadastros', i: 'sliders', g: 'Cadastros e relatórios', abas: ['cad'] },
    { id: 'rel', nome: 'Relatórios', i: 'chart', g: 'Cadastros e relatórios', abas: ['rel'] }
  ];
  function secaoDe(aba) { for (var i = 0; i < SECOES.length; i++) if (SECOES[i].abas.indexOf(aba) >= 0) return SECOES[i]; return SECOES[1]; }
  function abasDaSecao(s) { var vis = abasVisiveis().map(function (a) { return a.id; }); return s.abas.filter(function (id) { return vis.indexOf(id) >= 0; }); }
  function abaPor(id) { return ABAS.filter(function (a) { return a.id === id; })[0] || { nome: id, i: 'dot' }; }

  function esconderMain(main, sim) {
    Array.prototype.forEach.call(main.children, function (el) {
      if (el.id === 'g2fin') return;
      if (sim) { if (!el.classList.contains('g2f-oculto')) { el.classList.add('g2f-oculto'); el.setAttribute('data-g2f-esc', '1'); } }
      else if (el.getAttribute('data-g2f-esc') === '1') { el.classList.remove('g2f-oculto'); el.removeAttribute('data-g2f-esc'); }
    });
  }
  function montar() {
    var main = $('main'); if (!main) return false;
    var o = $('g2fin');
    if (!o || !main.contains(o)) {
      if (o) o.remove();
      o = document.createElement('div'); o.id = 'g2fin';
      o.addEventListener('click', clique); o.addEventListener('change', mudanca); o.addEventListener('input', digita);
      main.appendChild(o);
    }
    esconderMain(main, true);
    return true;
  }
  /* FIN-ALL-26: enquanto as permissões chegam, a área principal mostra um esqueleto da Visão geral (a tela antiga não aparece antes) */
  function esqueleto() {
    if (S.aberto || !montar()) return;
    var o = $('g2fin'); if (!o || o.querySelector('.g2f-skw')) return;
    var b = function (h, w) { return '<div class="g2f-sk" style="height:' + h + 'px' + (w ? ';width:' + w : '') + '"></div>'; };
    o.innerHTML = '<div class="g2f-skw" aria-busy="true" aria-label="Carregando o Financeiro"><div class="g2f-head"><button type="button" class="g2f-back" data-a="fechar" aria-label="Voltar ao início">' + ic('chevl', 20) + '</button>' +
      '<div><div class="ini-ola">Visão geral</div><div class="ini-sub">Financeiro · carregando…</div></div></div>' + b(46) + '<div class="g2f-skg">' + b(74) + b(74) + b(74) + b(74) + '</div>' + b(64) + b(160) + '</div>';
  }
  function desfazerEsqueleto() {
    var o = $('g2fin'); if (o && !S.aberto) o.remove();
    var main = $('main'); if (main && !S.aberto) esconderMain(main, false);
  }
  function abrir(aba) {
    if (!v39()) return toast('O Financeiro novo funciona só na versão v39.');
    css();
    var seq = S.abrindo = (S.abrindo || 0) + 1;
    if (!S.aberto) esqueleto();
    carregarCtx().then(function () {
      if (S.abrindo !== seq) return;   // saiu da tela ou abriu de novo enquanto carregava
      S.abrindo = 0;
      if (!algum()) { S.semAcessoFin = true; desfazerEsqueleto(); return toast('Você não tem acesso ao Financeiro.'); }
      S.semAcessoFin = false;
      var vis = abasVisiveis();
      if (aba && vis.some(function (a) { return a.id === aba; })) S.aba = aba;
      if (!vis.some(function (a) { return a.id === S.aba; })) S.aba = vis.length ? vis[0].id : 'despesas';
      S.aberto = true; S.cache = null; S.cartDet = null;
      if (!montar()) return;
      pintarBase(); recarregar(); window.scrollTo(0, 0);
    }).catch(function (e) { if (S.abrindo === seq) { S.abrindo = 0; desfazerEsqueleto(); } toast(traduz(e)); });
  }
  function fechar() {
    S.abrindo = 0; S.aberto = false; S.cache = null; S.cartDet = null; ANO = null; GREP = null; fecharMod();
    var o = $('g2fin'); if (o) o.remove();
    var main = $('main'); if (main) esconderMain(main, false);
    navAppDevolver(); window.scrollTo(0, 0);
    // FIN-ALL-25: a Visão geral substituiu o painel antigo; "voltar" leva ao Início do app
    var ini = inicioApp(), g = G();
    var b = document.querySelector('#nav button[data-a="nav"][data-v="' + ini + '"]');
    if (b) return b.click();   // mesmo caminho do botão Início do menu do app
    try { if (g && typeof g.irAba === 'function') g.irAba(ini); } catch (e) { /* segue */ }
  }
  document.addEventListener('keydown', function (ev) { if (ev.key === 'Escape' && $('g2f-mod')) fecharMod(); });

  function pintarBase() {
    var o = $('g2fin'); if (!o) return;
    var cur = abaPor(S.aba), comPer = PERIODO.indexOf(S.aba) >= 0, sec = secaoDe(S.aba), subs = abasDaSecao(sec), gAnt = '';
    var nav = SECOES.filter(function (s) { return abasDaSecao(s).length; }).map(function (s) {
      var gt = s.g !== gAnt ? '<div class="gt">' + esc(s.g) + '</div>' : ''; gAnt = s.g;
      return gt + '<button type="button" data-a="secao" data-v="' + s.id + '" class="' + (s === sec ? 'on' : '') + '"' + (s === sec ? ' aria-current="page"' : '') + '>' + ic(s.i) + esc(s.nome) + '</button>'; }).join('');
    o.innerHTML = '<div class="g2f-shell"><div role="navigation" class="g2f-nav g2f-noprint' + (S.navAberto ? ' aberto' : '') + '" id="g2f-nav" aria-label="Menu do Financeiro">' + nav + '</div><div class="g2f-main">' +
      '<div class="g2f-head g2f-noprint"><button type="button" class="g2f-back" data-a="fechar" aria-label="Voltar ao início" title="Voltar ao início">' + ic('chevl', 20) + '</button>' +
      '<div><div class="ini-ola">' + esc(sec.nome) + '</div><div class="ini-sub">' + esc(subs.length > 1 ? cur.nome : 'Financeiro') + (temInstituto() ? ' · ' + esc(visaoRot()) : '') + (comPer ? ' · ' + MESES[S.mes - 1] + ' de ' + S.ano : '') + '</div></div>' +
      '<button type="button" class="g2f-btn g2f-soft g2f-sm g2f-menu" data-a="menuNav" aria-controls="g2f-nav" aria-expanded="' + (S.navAberto ? 'true' : 'false') + '">' + ic('list') + 'Menu</button></div>' +
      htmlSeletor('livro') +
      (subs.length > 1 ? '<div class="g2f-sub g2f-noprint" role="tablist">' + subs.map(function (id) {
        return '<button type="button" role="tab" data-a="aba" data-v="' + id + '" class="' + (id === S.aba ? 'on' : '') + '"' + (id === S.aba ? ' aria-selected="true"' : '') + '>' + esc(abaPor(id).nome) + '</button>'; }).join('') + '</div>' : '') +
      (comPer ? htmlMeses() : '') +
      (sec.id === 'mov' && S.aba !== 'livro' && podeAno() ? '<div id="g2f-res" class="g2f-res g2f-noprint"></div>' : '') +   // o Livro já tem o resumo completo do mês
      '<div id="g2f-bd" aria-live="polite"><div class="g-empty">Carregando…</div></div></div></div>';
    navApp();
    // no celular a faixa de meses e as abas internas rolam: deixa o item atual à vista
    if (o.querySelectorAll) [].forEach.call(o.querySelectorAll('.g2f-meses .on,.g2f-sub .on'), function (x) { var pai = x.parentNode; if (pai && pai.scrollWidth > pai.clientWidth) pai.scrollLeft = Math.max(0, x.offsetLeft - pai.clientWidth / 2 + x.offsetWidth / 2); });
  }
  function irSecao(v) {
    var sc = SECOES.filter(function (x) { return x.id === v; })[0]; if (!sc) return;
    var lst = abasDaSecao(sc), lembra = S.secAba && S.secAba[sc.id]; if (!lst.length) return;
    S.aba = lst.indexOf(lembra) >= 0 ? lembra : (lst.indexOf(S.aba) >= 0 ? S.aba : lst[0]); S.cartDet = null; GREP = null; S.cache = null; S.navAberto = false;
    pintarBase(); window.scrollTo(0, 0); return recarregar();
  }
  /* FIN-ALL-25: no computador, enquanto o Financeiro está aberto, o menu lateral do app mostra só "Início" + as seções do Financeiro.
     Ao sair do Financeiro o app redesenha o próprio menu (e, se for preciso, devolvemos o que estava lá). No celular nada muda no menu do app. */
  function desktop() { try { return window.matchMedia('(min-width:769px)').matches; } catch (e) { return false; } }
  function inicioApp() { try { if (typeof window.inicioId === 'function') return window.inicioId(); } catch (e) { /* segue */ } var b = document.querySelector('#nav button[data-a="nav"]'); return b ? b.getAttribute('data-v') : 'painel'; }
  function navApp() {
    var nav = $('nav'); if (!nav) return;
    if (!S.aberto || !desktop() || !$('g2fin')) return navAppDevolver();
    if (!nav.__g2fCap) {
      nav.__g2fCap = true;
      nav.addEventListener('click', function (ev) {
        var b = ev.target.closest && ev.target.closest('[data-fsec]'); if (!b) return;
        ev.preventDefault(); ev.stopPropagation(); irSecao(b.getAttribute('data-fsec'));
      }, true);
    }
    var sec = secaoDe(S.aba), ini = inicioApp(), gAnt = '';
    var sig = 'g2f|' + sec.id + '|' + ini + '|' + abasVisiveis().map(function (a) { return a.id; }).join(',');
    if (nav.getAttribute('data-g2f') === sig && nav.querySelector('[data-fsec]')) return;
    if (!nav.querySelector('[data-fsec]')) nav.__g2fOrig = nav.innerHTML;   // o que o app tinha desenhado
    var bIni = nav.__g2fOrig ? (function () { var d = document.createElement('div'); d.innerHTML = nav.__g2fOrig; var x = d.querySelector('button[data-v="' + ini + '"]'); return x ? x.innerHTML : ''; })() : '';
    nav.innerHTML = '<button type="button" class="g-nav-item" data-a="nav" data-v="' + esc(ini) + '">' + (bIni || ic('home') + 'Início') + '</button>' +
      SECOES.filter(function (s) { return abasDaSecao(s).length; }).map(function (s) {
        var gt = s.g !== gAnt ? '<div class="g-nav-section g2f-navgt">' + esc(s.g) + '</div>' : ''; gAnt = s.g;
        return gt + '<button type="button" class="g-nav-item g2f-navfin' + (s === sec ? ' is-active on' : '') + '" data-fsec="' + s.id + '"' + (s === sec ? ' aria-current="page"' : '') + '>' + ic(s.i) + esc(s.nome) + '</button>'; }).join('');
    nav.setAttribute('data-g2f', sig); nav.classList.remove('muitas');
  }
  function navAppDevolver() {
    var nav = $('nav'); if (!nav || !nav.querySelector('[data-fsec]')) return;
    nav.innerHTML = nav.__g2fOrig || ''; nav.removeAttribute('data-g2f'); nav.__g2fOrig = null;
  }
  try { window.matchMedia('(min-width:769px)').addEventListener('change', function () { navApp(); }); } catch (e) { /* navegador antigo: o intervalo cobre */ }
  function htmlMeses() {
    var ag = new Date(), ehHoje = S.ano === ag.getFullYear() && S.mes === ag.getMonth() + 1;
    return '<div class="g2f-meses g2f-noprint" role="group" aria-label="Mês"><span class="ano"><button type="button" data-a="anoAnt" aria-label="Ano anterior">' + ic('chevl') + '</button><b>' + S.ano + '</b><button type="button" data-a="anoProx" aria-label="Próximo ano">' + ic('chevr') + '</button></span>' +
      MES3.map(function (m, i) { var on = i + 1 === S.mes; return '<button type="button" data-a="mesSel" data-v="' + (i + 1) + '" class="' + (on ? 'on' : '') + '"' + (on ? ' aria-current="true"' : '') + ' aria-label="' + MESES[i] + ' de ' + S.ano + '">' + m + '</button>'; }).join('') +
      (ehHoje ? '' : '<button type="button" class="hoje" data-a="mesHoje">Hoje</button>') + '</div>';
  }
  /* resumo do mês em Movimentações: saldo atual (todas as contas ou uma) e receitas/despesas realizado de previsto (mesmo modelo do painel) */
  var RES = { k: null, ov: null };
  function pintarResumo(forcar) {
    var el = $('g2f-res'); if (!el) return;
    var k = S.ano + '-' + pad(S.mes) + '|' + (S.visao || 'ig');
    if (!forcar && RES.k === k && RES.ov) return desenharResumo();
    RES.k = k; RES.ov = null; el.innerHTML = '<div class="c"><span class="g2f-mut">Carregando o resumo do mês…</span></div>';
    Promise.all([rpc('v39_fin_overview', C({ p_year: S.ano, p_month: S.mes })), carregarAPagar().catch(function () {}),
      pode('financial.campaigns.view') ? rpcCamps().then(function (c) { CAMPS = c; }).catch(function () {}) : null]).then(function (r) {
      if (RES.k !== k) return; RES.ov = r[0] || {}; desenharResumo();
    }).catch(function () { var x = $('g2f-res'); if (x) x.innerHTML = '<div style="grid-column:1/-1">' + aviso('<b>Não foi possível carregar o resumo do mês.</b> Atualize a tela.') + '</div>'; });
  }
  function desenharResumo() {
    var el = $('g2f-res'); if (!el || !RES.ov) return;
    var ov = RES.ov, contas = ov.contas || [], kD = S.ano + '-' + pad(S.mes), R = modeloPeriodo(kD + '-01', ymFim(kD), ov.livro || [], null);
    var sel = contas.filter(function (a) { return a.id === S.resConta; })[0], saldo = sel ? num(sel.saldoAtual) : contas.reduce(function (s, a) { return s + num(a.saldoAtual); }, 0);
    var bar = function (rot, real, tot, cor, cls) { var pc = tot > 0 ? Math.round(real / tot * 100) : 0;
      return '<div class="lin"><span>' + rot + '</span><span><b class="' + cls + '">' + brl(real) + '</b> <span class="g2f-mut">de ' + brl(tot) + '</span></span></div><div class="bar" role="img" aria-label="' + rot + ': ' + pc + '% realizado"><i style="width:' + Math.min(100, pc) + '%;background:' + cor + '"></i></div>'; };
    var falhas = avisoCorte([ov]) + avisoPrevisto();
    el.innerHTML = (falhas ? '<div style="grid-column:1/-1">' + falhas + '</div>' : '') + '<div class="c sal"><select data-c="resConta" aria-label="Conta do saldo"><option value="">Todas as contas</option>' + contas.map(function (a) { return '<option value="' + esc(a.id) + '"' + (sel && sel.id === a.id ? ' selected' : '') + '>' + esc(a.nome) + '</option>'; }).join('') + '</select>' +
      '<b class="' + (saldo < 0 ? 'g2f-neg' : '') + '">' + brl(saldo) + '</b><small>saldo atual</small></div>' +
      '<div class="c">' + bar('Receitas', R.recPago, R.recPago + R.recAb, 'var(--g-success)', 'g2f-pos') + bar('Despesas', R.despPago, R.despPago + R.despAb, 'var(--g-danger)', 'g2f-neg') +
      '<div class="g2f-mut" style="font-size:11px;margin-top:-4px">Realizado (recebido/pago) de previsto no mês · ' + MESES[S.mes - 1] + '</div></div>';
  }
  function legendaSt() {
    return '<div class="g2f-legst"><span><i style="background:var(--g-success)"></i>pago ou recebido</span><span><i style="background:var(--g-warning)"></i>em aberto</span><span><i style="background:var(--g-danger)"></i>vencido</span><span><i style="background:var(--g-line-strong)"></i>cancelado, estornado ou transferência</span></div>';
  }
  function mover(d) { var m = S.mes + d; if (m < 1) { m = 12; S.ano--; } else if (m > 12) { m = 1; S.ano++; } S.mes = m; S.cache = null; pintarBase(); recarregar(); }
  // guarda o que está na tela: se o app redesenhar a área principal, voltamos NA HORA sem buscar de novo no servidor
  function corpo(h) {
    if (temInstituto() && String(h).indexOf('Carregando…') < 0) h = bannerVisao() + h;
    var b = $('g2f-bd'); if (b) b.innerHTML = h;
    if (S.aberto && String(h).indexOf('Carregando…') < 0) S.cache = { aba: S.aba, ano: S.ano, mes: S.mes, html: h, t: Date.now() };
  }
  /* FIN-ALL-26: o contexto (permissões) era buscado 3 vezes em fila a cada tela. Agora: uma busca, guardada por 30 s,
     com contexto e CNPJs em paralelo. As permissões continuam sendo conferidas no servidor em cada RPC. */
  var CTX = { em: 0, p: null, ig: '' };
  function carregarCtx(forcar) {
    if (!igrejaId()) return Promise.reject(new Error('Igreja não identificada. Atualize a página.'));
    var ig = igrejaId();
    if (!forcar && S.ctx && CTX.ig === ig && Date.now() - CTX.em < 30000) return Promise.resolve();
    if (!forcar && CTX.p && CTX.ig === ig) return CTX.p;
    /* LOG-1C: a lista de entidades exige alguma permissão financial.* (a mesma conta que v39_fin_context devolve em perms).
       Quem já tem permissão conhecida nesta igreja carrega as duas juntas, como antes; senão, o contexto vem primeiro e a
       lista só sai se houver permissão. Antes, quem não tinha Financeiro recebia "permissão negada" na lista a cada abertura. */
    var jaTem = !!(S.ctx && CTX.ig === ig && (S.ctx.perms || []).length);
    CTX.ig = ig;
    var duas = jaTem ? Promise.all([rpc('v39_fin_context', C({})), carregarEntidades(forcar)])
      : rpc('v39_fin_context', C({})).then(function (ctx) {
          return ((ctx && ctx.perms) || []).length ? carregarEntidades(forcar).then(function () { return [ctx]; }) : [ctx];
        });
    var pr = CTX.p = duas.then(function (r) {
      if (CTX.p === pr) { CTX.p = null; CTX.em = Date.now(); }
      S.ctx = r[0] || { perms: [] };
    }, function (e) { if (CTX.p === pr) CTX.p = null; throw e; });
    return pr;
  }
  /* ───────────── FIN-ALL-15: CNPJ em uso (Igreja ou Instituto) ───────────── */
  function carregarEntidades(forcar) {
    if (!forcar && S.entidades && Date.now() - S.entEm < 20000) return Promise.resolve();
    return rpc('v39_fin_entities_list', C({})).then(function (r) {
      S.entidades = (r && r.entidades) || []; S.visao = (r && r.atual) || null; S.entEm = Date.now();
      var ok = !S.visao || S.entidades.some(function (e) { return e.id === S.visao; });
      if (!ok) { S.visao = null; return rpc('v39_fin_view_set', C({ p_entity: null })).catch(function () { return null; }); }
    }).catch(function (e) { S.entidades = S.entidades || []; console.warn('[2Gather][fin] entidades: ' + traduz(e)); });
  }
  function temInstituto() { return (S.entidades || []).some(function (e) { return e.tipo === 'institute' && e.ativa !== false; }); }
  function visaoInst() { return !!S.visao; }
  function entAtual() { var id = S.visao || null, l = S.entidades || []; for (var i = 0; i < l.length; i++) if ((l[i].id || null) === id) return l[i]; return null; }
  function visaoRot() { return visaoInst() ? 'Instituto' : 'Igreja'; }
  function cnpjFmt(t) {
    var d = String(t || '').replace(/\D/g, '').slice(0, 14);
    return d.length === 14 ? d.slice(0, 2) + '.' + d.slice(2, 5) + '.' + d.slice(5, 8) + '/' + d.slice(8, 12) + '-' + d.slice(12) : d;
  }
  function visaoCnpj() { var e = entAtual(); return e && e.cnpjEfetivo ? cnpjFmt(e.cnpjEfetivo) : ''; }
  function bannerVisao() {
    var e = entAtual(), cn = visaoCnpj();
    return '<div class="g2f-banner' + (visaoInst() ? '' : ' ig') + ' g2f-noprint">' + ic('bank', 16) + '<span>Você está vendo e lançando em <b>' + esc(visaoRot()) + '</b>' + (e && e.nome ? ' · ' + esc(e.nome) : '') + ' · ' + (cn ? 'CNPJ ' + esc(cn) + (e && e.usaCnpjDaIgreja ? ' (o da Igreja)' : '') : '<b>CNPJ não informado</b>') + '.<span class="g2f-dica"> Para mudar, use o seletor no topo.</span></span></div>';
  }
  function htmlSeletor(modo) {
    if (!temInstituto()) return '';
    var l = (S.entidades || []).filter(function (e) { return e.tipo === 'church' || e.ativa !== false; });
    return '<div class="g2f-vis g2f-noprint" role="group" aria-label="Escolher o CNPJ">' + l.map(function (e) {
      var on = (e.id || null) === (S.visao || null), cn = e.cnpjEfetivo ? cnpjFmt(e.cnpjEfetivo) : '';
      return '<button type="button" ' + (modo === 'dash' ? 'data-d="visao"' : 'data-a="visao"') + ' data-v="' + esc(e.id || '') + '" class="' + (on ? 'on' : '') + '" aria-pressed="' + (on ? 'true' : 'false') + '">' +
        '<b>' + esc(e.tipo === 'church' ? 'Igreja' : 'Instituto') + '</b><small>' + (cn ? 'CNPJ ' + esc(cn) : 'CNPJ não informado') + '</small></button>';
    }).join('') + '</div>';
  }
  function trocarVisao(id) {
    id = id || null;
    if ((S.visao || null) === id) return Promise.resolve();
    return rpc('v39_fin_view_set', C({ p_entity: id })).then(function () {
      S.visao = id; S.cat = null; S.cache = null; S.cartDet = null; S.ov = null; S.rep = null; S.entEm = 0; D.dados = null; ANO = null;
      GRANTS = []; GREP = null; CAMPS = []; CAMPMAP = {}; CAMPCONTA = {}; APAGAR = []; PREV = []; DESP = []; DESP_AB = []; ITENS = {}; PLANOS = {}; FATS = []; FATIMP = []; SENT = null; CORR = [];
      if (S.aberto) { pintarBase(); recarregar(); }
      else { var dd = $('g2f-dash'); if (dd) dd.remove(); dashCarregar(true); }
    }).catch(function (e) { console.warn('[2Gather][fin]', e); toast(traduz(e)); });
  }
  var ITENS = {}, PRODS = null, CAMPMAP = {}, CAMPCONTA = {};   // CAMPCONTA: campanha -> conta contábil padrão dos recebimentos
  function normItens(l) { return (l || []).map(function (i) { return { p: String(i.produtoId || ''), q: Math.round(num(i.qtd) * 1000) / 1000, v: Math.round(num(i.valorUnit) * 10000) / 10000 }; }); }
  function fmtQtd(q) { return String(Math.round(num(q) * 1000) / 1000).replace('.', ','); }
  function itensTxt(id) {
    var l = ITENS[id]; if (!l || !l.length) return '';
    return l.map(function (i) { return fmtQtd(i.qtd) + ' ' + esc(i.unidade || 'un') + ' ' + esc(i.descricao); }).join(' · ');
  }
  function carregarItens(lista) {
    var ids = (lista || []).map(function (e) { return e.id; }).filter(Boolean);
    if (!ids.length || !visaoInst()) return Promise.resolve();
    return rpc('v39_fin_expense_items_get', C({ p_ids: ids })).then(function (l) {
      ids.forEach(function (i) { ITENS[i] = []; }); (l || []).forEach(function (x) { ITENS[x.expenseId] = x.itens || []; });
    }).catch(function (e) { console.warn('[2Gather][fin] itens: ' + traduz(e)); });
  }
  /* produtos do Instituto (Mercado e Farmácia) para a lista de itens da despesa */
  function carregarProdutosEst() {
    if (PRODS && Date.now() - PRODS.em < 60000) return Promise.resolve(PRODS.l);
    function um(tipo, rot) {
      return rpc('v39_est_dados', C({ p_tipo: tipo })).then(function (r) {
        return ((r && r.produtos) || []).filter(function (p) { return p.ativa !== false; }).map(function (p) {
          return { id: p.id, tipo: tipo, unidade: p.unidade || 'un', nome: p.nome + (p.apresentacao ? ' · ' + p.apresentacao : ''), rot: p.nome + (p.apresentacao ? ' · ' + p.apresentacao : '') + ' (' + rot + ', ' + (p.unidade || 'un') + ')' };
        });
      }).catch(function () { return []; });
    }
    return Promise.all([um('mercado', 'Mercado'), um('farmacia', 'Farmácia')]).then(function (r) { var l = r[0].concat(r[1]); PRODS = { em: Date.now(), l: l }; return l; });
  }
  var CAMPS_ERRO = '';   // FIN-P2C (F38)
  function rpcCamps() {
    return Promise.all([rpc('v39_fin_campaigns', C({})), rpc('v39_fin_campaign_entities', C({})).catch(function () { return null; }), rpc('v39_fin_campaign_accounts', C({})).catch(function () { return null; })]).then(function (r) {
      CAMPCONTA = (r[2] && r[2].mapa) || {};
      CAMPS_ERRO = '';
      var lista = r[0] || [], mapa = r[1] && r[1].mapa;
      if (!mapa) { CAMPMAP = {}; return lista; }   // sem o SQL novo: mantém tudo junto, como antes
      CAMPMAP = mapa;
      return lista.filter(function (g) { return (mapa[g.id] || null) === (S.visao || null); });
    }, function (e) { CAMPS_ERRO = traduz(e); throw e; });
  }
  function carregarCat() { return rpc('v39_fin_catalogs', C({})).then(function (x) { S.cat = x || {}; }); }
  function recarregar() {
    if (!S.aberto || !$('g2fin')) return;
    corpo('<div class="g-empty">Carregando…</div>');
    if ($('g2f-res')) pintarResumo(true);
    var r = { painel: tPainel, livro: tLivro, conferir: tConferir, entrada: tEntrada, despesas: tDespesas, pagar: tPagar, transf: tTransf, conc: tConc, camp: tCamp, conv: tConv, cad: tCad, rel: tRel }[S.aba];
    carregarCtx().then(function () { return S.aba === 'painel' ? null : carregarCat(); })   /* a Visão geral busca o catálogo junto com o resto, se faltar */.then(function () { return r(); }).catch(function (e) { console.warn('[2Gather][fin]', e); corpo('<div class="g-card">' + esc(traduz(e)) + '</div>'); });
  }
  function restaurar() {
    if (!montar()) return;
    pintarBase();
    var c = S.cache;
    if (c && c.aba === S.aba && c.ano === S.ano && c.mes === S.mes && Date.now() - c.t < 180000) {
      var b = $('g2f-bd'); if (b) b.innerHTML = c.html;
      if (S.aba === 'livro' && S.ov) pintarLista();
      pintarResumo(false);
    } else recarregar();
  }
  // F25: mês reaberto fica à vista até ser fechado
  function avisoReaberto() {
    var L = (S.ov && S.ov.periodo && S.ov.periodo.reabertos) || [];
    return L.map(function (x) {
      return '<div class="g-alert g-alert--warning"><b>' + esc(MESES[x.mes - 1] + '/' + x.ano) + ' está reaberto.</b> Depois de lançar o que falta, feche o mês. ' +
        bt('verReaberto', x.ano + '-' + x.mes, 'Ver mês', 'sec') + '</div>';
    }).join('');
  }
  function aviso(txt) { return '<div class="g-alert g-alert--warning">' + txt + '</div>'; }
  // FIN-P2C (F38): previsto com pedaço faltando não passa por completo
  function avisoPrevisto() {
    var f = []; if (APAGAR_ERRO) f.push('as contas a pagar'); if (CAMPS_ERRO) f.push('as campanhas');
    return f.length ? aviso('<b>Não foi possível carregar ' + f.join(' e ') + '.</b> Os lançamentos futuros e o saldo previsto podem estar incompletos. Atualize a tela.') : '';
  }
  // FIN-P2C (F35): o banco entrega no máximo 1.000 lançamentos por mês
  function avisoCorte(lista) {
    return (lista || []).some(function (o) { return o && o.livro && o.livro.length >= 1000; })
      ? aviso('<b>Este mês chegou a 1.000 lançamentos.</b> Só os 1.000 mais recentes entram aqui: a lista, os totais e o CSV podem estar incompletos.') : '';
  }
  function avisoInicio() {
    if (S.ctx && S.ctx.inicio) return avisoReaberto();
    return '<div class="g-alert g-alert--warning"><b>Defina a data de início do Financeiro.</b> Ela marca o primeiro dia do Livro; GC e cultos a partir dessa data aparecem em "A conferir". ' +
      (S.ctx && S.ctx.master ? 'Vá em Cadastros › Início do Financeiro.' : 'Peça ao Master.') + '</div>';
  }
  function stat(rot, val, tom, icone, cls, sub) {
    return '<div class="st"><span class="g2f-sti ' + tom + '">' + ic(icone, 16) + '</span><small>' + esc(rot) + '</small><b class="' + (cls || '') + '">' + val + '</b>' + (sub ? '<div class="d">' + sub + '</div>' : '') + '</div>';
  }
  function norm(s) { s = String(s || '').toLowerCase(); try { s = s.normalize('NFD').replace(/[\u0300-\u036f]/g, ''); } catch (e) { /* sem normalize */ } return s; }

  /* ───────────── CAMPANHAS: dados derivados (a receber, fila de mensagens) ───────────── */
  function achaComp(id) {
    for (var i = 0; i < (CAMPS || []).length; i++) { var cs = CAMPS[i].compromissos || []; for (var j = 0; j < cs.length; j++) if (cs[j].id === id) return { g: CAMPS[i], c: cs[j], gi: i, ci: j }; }
    return null;
  }
  function partsDe(cid) {
    var g = (CAMPS || []).filter(function (x) { return x.id === cid; })[0]; if (!g) return [];
    return (g.compromissos || []).filter(function (c) { return ['cancelled', 'paid', 'draft'].indexOf(c.status) < 0 && num(c.saldo) > 0; })
      .map(function (c) { return [c.id, c.pessoa + ' · falta ' + brl(c.saldo)]; });
  }
  function previstos() {
    var out = [], hj = hoje();
    (CAMPS || []).forEach(function (g, gi) {
      if (g.status === 'cancelled') return;
      (g.compromissos || []).forEach(function (c, ci) {
        if (['cancelled', 'paid', 'draft'].indexOf(c.status) >= 0) return;
        var ds = c.datas || [], tot = ds.length || c.parcelas || 1;
        ds.forEach(function (d) {
          var pend = arr2(num(d.valor) - num(d.recebido)), v = String(d.venc || '').slice(0, 10);
          if (d.status === 'paid' || d.status === 'cancelled' || pend <= 0) return;
          out.push({ gi: gi, ci: ci, g: g, c: c, n: d.n, tot: tot, venc: v, valor: pend, atraso: !!v && v < hj });
        });
        if (!ds.length && num(c.saldo) > 0) { var v2 = String(c.proximo || '').slice(0, 10); out.push({ gi: gi, ci: ci, g: g, c: c, n: 1, tot: 1, venc: v2, valor: arr2(c.saldo), atraso: !!v2 && v2 < hj }); }
      });
    });
    out.sort(function (a, b) { return a.venc < b.venc ? -1 : a.venc > b.venc ? 1 : 0; });
    return out;
  }
  function somaPrev(l) { return arr2(l.reduce(function (s, p) { return s + p.valor; }, 0)); }
  function jaEnviou(c, k, n) { return !!(SENT && SENT.map[c + '|' + k + '|' + n]); }
  function carregarSent() {
    if (!pode('financial.commitments.communicate')) { SENT = null; return Promise.resolve(); }
    return rpc('v39_fin_msg_sent_list', C({})).then(function (l) {
      SENT = { map: {} }; (l || []).forEach(function (x) { SENT.map[x.c + '|' + x.k + '|' + x.n] = 1; });
    }).catch(function (e) { console.warn('[2Gather][fin] mensagens: ' + traduz(e)); SENT = null; });
  }
  function filaMsgs() {
    if (!SENT) return [];
    var q = [], hj = hoje(), lim = addDias(hj, -30);
    (CAMPS || []).forEach(function (g, gi) {
      if (g.status !== 'active') return;
      (g.compromissos || []).forEach(function (c, ci) {
        if (['cancelled', 'paid', 'draft'].indexOf(c.status) >= 0) return;
        var ini = String(g.inicio || '').slice(0, 10);
        if ((!ini || ini <= hj) && !jaEnviou(c.id, 'inicio', 0) && !jaEnviou(c.id, 'resumo', 0)) q.push({ tipo: 'inicio', gi: gi, ci: ci, n: 0, dias: 0 });
        (c.datas || []).forEach(function (d) {
          var v = String(d.venc || '').slice(0, 10), pend = num(d.valor) - num(d.recebido);
          if (!v || d.status === 'paid' || d.status === 'cancelled' || pend <= 0.004) return;
          if (v === hj && !jaEnviou(c.id, 'venc', d.n)) q.push({ tipo: 'venc', gi: gi, ci: ci, n: d.n, dias: 0 });
          else if (v < hj && v >= lim && !jaEnviou(c.id, 'atraso', d.n)) q.push({ tipo: 'atraso', gi: gi, ci: ci, n: d.n, dias: difDias(v, hj) });
        });
      });
    });
    return q;
  }
  function waLink(fone, txt) {
    var f = String(fone || '').replace(/\D/g, ''); if (f.length < 10) return '';
    if (f.length <= 11) f = '55' + f;
    return 'https://wa.me/' + f + '?text=' + encodeURIComponent(txt);
  }
  function parcelaDe(c, n) { var l = c.datas || []; for (var i = 0; i < l.length; i++) if (l[i].n === n) return l[i]; return null; }
  // Mensagens ao membro: NUNCA mostram saldo, quanto falta ou quanto já foi pago.
  function msgTexto(tipo, g, c, p) {
    var nome = primeiro(c.pessoa), forma = formaNome(c.formaId), ds = c.datas || [];
    var forma1 = forma ? ' (' + forma + ')' : '';
    var assina = '\n\nQualquer dúvida, é só nos chamar. Deus abençoe você! 🙏';
    if (tipo === 'inicio' || tipo === 'resumo') {
      var L = ['Olá, ' + nome + '! Paz do Senhor 🙏', '', 'Hoje ' + (tipo === 'inicio' ? 'começamos' : 'registramos') + ' a campanha *' + g.nome + '*' + (g.objetivo ? ' — ' + g.objetivo : '') + '. Muito obrigado por abraçar este compromisso conosco!', '',
        'Segue um resumo do que combinamos:', '• Valor: ' + brl(c.acordado) + (c.parcelas > 1 ? ' em ' + c.parcelas + ' parcelas' : ' à vista'), forma ? '• Forma: ' + forma : ''].filter(function (x, i) { return x !== '' || i === 1 || i === 3; });
      if (ds.length) { L.push('• Datas:'); ds.forEach(function (d) { L.push('   ' + d.n + 'ª — ' + dataBR(d.venc) + ' — ' + brl(d.valor)); }); }
      return L.join('\n') + assina;
    }
    if (tipo === 'venc') {
      var d = p && p.n ? parcelaDe(c, p.n) : null, val = d ? arr2(num(d.valor) - num(d.recebido)) : (p && p.valor) || c.proximoValor;
      return 'Olá, ' + nome + '! Paz do Senhor 🙏\n\nPassando com carinho para lembrar que hoje é a data combinada ' + (c.parcelas > 1 && p && p.n ? 'da ' + p.n + 'ª parcela ' : 'do seu compromisso ') + '(' + brl(val) + ') com a campanha *' + g.nome + '*' + forma1 +
        '.\n\nSe você já realizou, por favor desconsidere — e muito obrigado! 🙏' + assina;
    }
    if (tipo === 'atraso') {
      var d2 = p && p.n ? parcelaDe(c, p.n) : null;
      return 'Olá, ' + nome + '! Paz do Senhor 🙏\n\nPassando para lembrar, sem pressa, ' + (d2 ? 'da parcela de ' + dataBR(d2.venc) + ' (' + brl(arr2(num(d2.valor) - num(d2.recebido))) + ') ' : 'do seu compromisso ') + 'com a campanha *' + g.nome + '*. Se precisar combinar uma nova data, é só nos avisar — estamos juntos! 🙏' + assina;
    }
    return 'Olá, ' + nome + '! Recebemos a sua contribuição' + (p && p.valor ? ' de ' + brl(p.valor) : '') + ' para a campanha *' + g.nome + '*. Muito obrigado pela sua generosidade! Deus abençoe você. 🙏';
  }
  function marcarMsg(compId, kind, n, texto, dispensar) {
    return rpc('v39_fin_msg_mark', C({ p_commitment: compId, p_kind: kind, p_n: n || 0, p_text: dispensar ? null : (texto || null), p_dismiss: !!dispensar }))
      .then(function () { if (SENT) SENT.map[compId + '|' + kind + '|' + (n || 0)] = 1; })
      .catch(function (e) { console.warn('[2Gather][fin] marcar mensagem: ' + traduz(e)); });
  }
  /* telefone do participante: o compromisso nem sempre traz o número; completa pelo WhatsApp principal do cadastro (mesma busca de "Pessoa") */
  var FONE = {}, FONE_T = {};
  function foneDe(c) { return (c && (c.telefone || FONE[c.id])) || ''; }
  // forcar = o usuário acabou de pedir (botão WhatsApp): busca de novo; a carga automática da tela não repete a busca por 10 min para quem não tem número
  function resolverFone(c, forcar) {
    if (!c) return Promise.resolve('');
    if (foneDe(c)) return Promise.resolve(foneDe(c));
    if (!forcar && FONE_T[c.id] && Date.now() - FONE_T[c.id] < 600000) return Promise.resolve('');
    var q = String(c.pessoa || '').trim(); if (q.length < 3) return Promise.resolve('');
    var pid = c.pessoaId || c.personId || c.pessoa_id || '';
    return rpc('search_people', { p_church_id: igrejaId(), p_query: q, p_limit: 12 }).then(function (r) {
      r = Array.isArray(r) ? r : [];
      var a = null;
      if (pid) a = r.filter(function (x) { return String(x.person_id) === String(pid); })[0] || null;
      if (!a) {
        var mesmos = r.filter(function (x) { return norm(x.full_name) === norm(q); });
        if (mesmos.length === 1) a = mesmos[0];
        else { var com = mesmos.filter(function (x) { return x.primary_whatsapp; }); if (com.length === 1) a = com[0]; }
      }
      var f = a && a.primary_whatsapp ? String(a.primary_whatsapp) : '';
      if (f) { FONE[c.id] = f; c.telefone = f; } else FONE_T[c.id] = Date.now();
      return f;
    }).catch(function (e) { console.warn('[2Gather][fin] telefone de ' + q + ': ' + traduz(e)); return ''; });
  }
  // completa o telefone de quem está na fila/lista (poucas buscas em paralelo); devolve se achou algum
  function resolverFonesCamp() {
    var lista = [];
    (CAMPS || []).forEach(function (g) {
      if (g.status === 'cancelled') return;
      (g.compromissos || []).forEach(function (c) { if (['cancelled', 'paid', 'draft'].indexOf(c.status) < 0 && !foneDe(c) && lista.length < 60) lista.push(c); });
    });
    var achou = false, i = 0;
    function worker() {
      if (i >= lista.length) return Promise.resolve();
      var c = lista[i++];
      return resolverFone(c).then(function (f) { if (f) achou = true; }).then(worker);
    }
    return Promise.all([worker(), worker(), worker(), worker()]).then(function () { return achou; });
  }
  function ofertarRecibo(g, c, valor) {
    if (!pode('financial.commitments.communicate') || !c) return;
    return resolverFone(c, true).then(function () { abrirRecibo(g, c, valor); });
  }
  function abrirRecibo(g, c, valor) {
    form('Avisar ' + primeiro(c.pessoa) + ' pelo WhatsApp?', [
      { t: 'info', l: 'Recebimento registrado. Quer enviar a confirmação? A mensagem não mostra saldo nem valores em aberto.' },
      { k: 'tel', l: 'Telefone (com DDD)', v: foneDe(c), req: true, h: foneDe(c) ? '' : 'Sem WhatsApp no cadastro desta pessoa: digite o número.' },
      { k: 'texto', l: 'Mensagem', t: 'textarea', v: msgTexto('recibo', g, c, { valor: valor }), req: true }
    ], 'Abrir WhatsApp', function (v) {
      var url = waLink(v.tel, v.texto); if (!url) return Promise.reject(new Error('Telefone inválido.'));
      window.open(url, '_blank');
      return marcarMsg(c.id, 'recibo', 0, v.texto, false).then(function () { return 'Mensagem registrada.'; });
    });
  }

  /* ───────────── LIVRO ───────────── */
  function movVis(m) {
    var t = m.tipo;
    if (t === 'income') return { i: 'down', c: 'in' };
    if (t === 'expense') return { i: 'up', c: 'out' };
    if (t === 'transfer_in' || t === 'transfer_out') return { i: 'swap', c: '' };
    if (t === 'opening_balance') return { i: 'bank', c: 'pri' };
    return { i: 'undo', c: 'amb' };
  }
  function linhaMov(m, fechado) {
    var vis = movVis(m), v = num(m.valor) * num(m.efeitoCaixa || m.efeitoResultado || 0), a = [], nc = ehNoCartao(m);
    if (m.comprovantePath) a.push(bt('verComp', m.comprovantePath, 'Comprovante', 'sec'));
    if (tes() && !fechado && pode('financial.reconciliation.manage') && m.status === 'posted' && m.efeitoCaixa !== 0) a.push(bt('conc', m.id, 'Conciliar', 'sec'));
    if (tes() && !fechado && pode('financial.reconciliation.manage') && m.status === 'reconciled') a.push(bt('desconc', m.id, 'Desconciliar', 'sec'));
    if (tes() && m.manual && m.status === 'posted' && m.tipo === 'income' && pode('financial.movements.update')) a.push(bt('editMov', m.id, 'Editar', 'sec'));
    if (tes() && pode('financial.movements.reverse') && (m.status === 'posted' || m.status === 'reconciled') && m.tipo !== 'reversal') a.push(bt('estornar', m.id, 'Estornar', 'red'));
    var st = m.status === 'reconciled' ? pill('conciliado', 'verde') : m.status === 'reversed' ? pill('estornado', 'vermelho') : pill((ROT.movSt[m.status] || m.status).toLowerCase(), 'cinza');
    var stc = nc ? 'st-ab' : (m.status === 'reversed' || m.tipo === 'reversal' || m.tipo === 'transfer_in' || m.tipo === 'transfer_out' || m.tipo === 'opening_balance') ? 'st-cz' : 'st-ok';
    return '<div class="row g2f-mv ' + stc + '"><span class="g2f-ri ' + vis.c + '">' + ic(vis.i) + '</span><div class="info"><div class="nm">' + esc(m.descricao) + '</div>' +
      '<div class="sb">' + esc([nc ? 'Compra no cartão' : (ROT.mov[m.tipo] || m.tipo), m.categoria, m.conta, m.forma, m.pessoa].filter(Boolean).join(' · ')) + '</div></div>' +
      (nc ? '<div class="g2f-amt"><span class="g2f-mut">' + brl(m.valor) + '</span>' + pill('na fatura · a pagar', 'amarelo') + '</div>'
          : '<div class="g2f-amt"><span class="' + (v < 0 ? 'g2f-neg' : v > 0 ? 'g2f-pos' : '') + '">' + (v > 0 ? '+ ' : '') + brl(v) + '</span>' + st + '</div>') +
      (a.length ? '<div class="g2f-acts g2f-noprint">' + a.join('') + '</div>' : '') + '</div>';
  }
  function linhaPrev(p) {
    var forma = formaNome(p.c.formaId);
    return '<div class="row g2f-mv"><span class="g2f-ri amb">' + ic('clock') + '</span><div class="info"><div class="nm">' + esc(p.c.pessoa) + ' · ' + esc(p.g.nome) + '</div>' +
      '<div class="sb">' + (p.tot > 1 ? 'parcela ' + p.n + '/' + p.tot + ' · ' : '') + (p.atraso ? 'venceu ' : 'vence ') + dataBR(p.venc) + (forma ? ' · ' + esc(forma) : '') + '</div></div>' +
      '<div class="g2f-amt"><span>' + brl(p.valor) + '</span>' + (p.atraso ? pill('atrasada', 'vermelho') : pill('previsto', 'amarelo')) + '</div>' +
      (tes() && pode('financial.commitments.receive') ? '<div class="g2f-acts g2f-noprint">' + bt('receber', p.gi + '|' + p.ci, 'Receber') + '</div>' : '') + '</div>';
  }
  /* Caixa do mês: o que entrou e saiu das contas. Transferência e saldo inicial ficam de fora; estornos entram com o efeito contrário. */
  function efCaixa(m) {
    if (['posted', 'reconciled', 'reversed'].indexOf(m.status) < 0) return 0;
    if (m.tipo === 'transfer_in' || m.tipo === 'transfer_out' || m.tipo === 'opening_balance') return 0;
    var c = num(m.efeitoCaixa); return c > 0 ? 1 : c < 0 ? -1 : 0;
  }
  /* FIN-CRIT-1: o banco informa fatura e o tipo do lançamento estornado; o texto da descrição só vale para banco sem essa informação */
  function ehFaturaPaga(m) { return typeof m.fatura === 'boolean' ? m.fatura : norm(m.descricao).indexOf('liquidacao de fatura') >= 0; }
  /* estorno: de que lado ele desfaz? 'expense' = devolveu uma saída; 'income' = desfez uma entrada; '' = não mexe nos totais (saldo inicial, transferência) */
  function natEstorno(m) {
    var d = norm(m.descricao);
    if (ehFaturaPaga(m)) return 'expense';
    if (m.origTipo ? ['opening_balance', 'transfer_in', 'transfer_out'].indexOf(m.origTipo) >= 0
      : d.indexOf('saldo inicial') >= 0 || d.indexOf('transfer') >= 0) return '';
    var cat = achar((S.cat && S.cat.categorias) || [], m.categoriaId);
    if (cat) return cat.natureza === 'expense' || cat.natureza === 'income' ? cat.natureza : '';
    return efCaixa(m) > 0 ? 'expense' : 'income';
  }
  /* quanto este lançamento conta em entradas (e), saídas (s) e faturas pagas (f). O estorno abate o que desfez; não vira entrada nova. */
  function parteCaixa(m) {
    var c = efCaixa(m), v = num(m.valor), r = { e: 0, s: 0, f: 0 };
    if (!c) return r;
    if (m.tipo === 'reversal') {
      var nat = natEstorno(m);
      if (nat === 'expense') { r.s = -v; if (ehFaturaPaga(m)) r.f = -v; } else if (nat === 'income') r.e = -v;
      return r;
    }
    if (c > 0) r.e = v; else { r.s = v; if (ehFaturaPaga(m)) r.f = v; }
    return r;
  }
  function totaisCaixa(L) {
    var e = 0, sd = 0, fat = 0;
    (L || []).forEach(function (m) { var p = parteCaixa(m); e += p.e; sd += p.s; fat += p.f; });
    return { entradas: arr2(e), saidas: arr2(sd), resultado: arr2(e - sd), faturas: arr2(Math.max(0, fat)) };
  }
  /* efeito real no saldo das contas (inclui saldo inicial e transferências; o estornado e o estorno se anulam) */
  function cashDelta(m) {
    if (['posted', 'reconciled', 'reversed'].indexOf(m.status) < 0) return 0;
    return arr2(num(m.valor) * num(m.efeitoCaixa));
  }
  function ehEntrada(m) { return m.tipo === 'income' || (m.tipo === 'adjustment' && efCaixa(m) > 0); }
  function ehSaida(m) { return (m.tipo === 'expense' || m.tipo === 'adjustment') && efCaixa(m) < 0; }
  /* compra no cartão já lançada na fatura: vale como despesa, mas o dinheiro só sai quando a fatura é paga */
  function ehNoCartao(m) { return m.tipo === 'expense' && num(m.efeitoCaixa) === 0 && ['posted', 'reconciled'].indexOf(m.status) >= 0; }

  /* meses "AAAA-MM" */
  function ym(iso) { return String(iso || '').slice(0, 7); }
  function ymAdd(k, n) { var y = +k.slice(0, 4), m = +k.slice(5, 7) - 1 + n; y += Math.floor(m / 12); m = ((m % 12) + 12) % 12; return y + '-' + pad(m + 1); }
  function ymRot(k) { return MESES[+k.slice(5, 7) - 1] + ' de ' + k.slice(0, 4); }
  function ymFim(k) { return isoD(new Date(+k.slice(0, 4), +k.slice(5, 7), 0)); }
  /* previsto do Livro: o que vence no mês escolhido + o que está atrasado (só a partir do mês atual); sem data = vence hoje */
  function noEscopoLivro() {
    var k = S.ano + '-' + pad(S.mes), ini = k + '-01', fim = ymFim(k), hj = hoje(), futuro = k >= ym(hj);
    return function (v) { v = v || hj; return (v >= ini && v <= fim) || (futuro && v < hj); };
  }

  /* A pagar: parcelas e faturas (servidor) + despesas aprovadas sem parcelas e fora do cartão (saldo = aprovado − pago) */
  var APAGAR = [], APAGAR_ERRO = '', PREV = [];
  function listaAPagar(srv, exps) {
    var out = (srv || []).map(function (x) {
      var v = String(x.vencimento || '').slice(0, 10);
      return { tipo: x.tipo, id: x.id, despesaId: x.despesaId, descricao: x.descricao, parcela: x.parcela, vencimento: v, valor: num(x.valor), vencida: !!x.vencida };
    });
    (exps || []).forEach(function (e) {
      if (['approved', 'partially_paid'].indexOf(e.status) < 0) return;
      if ((e.cronograma || []).filter(function (x) { return x.status !== 'cancelled'; }).length) return;   // parcelada: vem do servidor, parcela a parcela
      if (e.noCartao || PLANOS[e.id]) return;                                                               // cartão: fatura (lançada) ou compra prevista
      var saldo = arr2(num(e.aprovado || e.valor) - num(e.pago)); if (!(saldo > 0)) return;
      var v = e.vencimento ? String(e.vencimento).slice(0, 10) : '';
      out.push({ tipo: 'despesa', id: e.id, despesaId: e.id, descricao: e.descricao + (e.fornecedor ? ' · ' + e.fornecedor : ''), vencimento: v, valor: saldo, vencida: !!v && v < hoje() });
    });
    return out;
  }
  /* compras no cartão de despesas aprovadas que ainda não foram lançadas na fatura: uma linha por parcela, no vencimento da fatura em que vão cair */
  function parcelasPrevistas() {
    var out = [], pend = 0, hj = hoje();
    (DESP_AB || []).forEach(function (e) {
      var pl = PLANOS[e.id]; if (!pl || pl.lancada || e.noCartao) return;
      if (['cancelled', 'rejected', 'reversed', 'paid'].indexOf(e.status) >= 0) return;
      if (['approved', 'partially_paid'].indexOf(e.status) < 0) { pend++; return; }
      var k = cartao(pl.cartaoId); if (!k) return;
      var n = Math.max(1, parseInt(pl.parcelas, 10) || 1), tot = arr2(num(e.aprovado || e.valor)), base = arr2(tot / n), d = String(pl.data).slice(0, 10);
      for (var i = 0; i < n; i++) {
        var f = mesFechamento(k, d, i), venc = vencFatura(k, f.ano, f.mes), rf = mesRef(k, f);
        out.push({ tipo: 'cartao', id: e.id + ':' + (i + 1), despesaId: e.id, cartaoId: k.id, cartao: k.nome + ' •' + k.final, descricao: e.descricao, parcela: n > 1 ? (i + 1) + '/' + n : '',
          compra: d, ref: pad(rf.mes) + '/' + rf.ano, vencimento: venc, valor: i < n - 1 ? base : arr2(tot - base * (n - 1)), vencida: !!venc && venc < hj });
      }
    });
    out.pendentes = pend;
    return out;
  }
  function despesasPrevistas(esc) {
    var l = APAGAR.concat(PREV);
    if (esc) l = l.filter(function (x) { return esc(x.vencimento); });
    l.sort(function (a, b) {
      var x = a.vencimento || '9999-99-99', y = b.vencimento || '9999-99-99';
      return x < y ? -1 : x > y ? 1 : String(a.descricao).localeCompare(String(b.descricao), 'pt-BR');
    });
    return l;
  }
  function carregarAPagar() {
    APAGAR_ERRO = '';
    if (!(pode('financial.expenses.view') || pode('financial.book.view') || pode('financial.expenses.pay'))) { APAGAR = []; PREV = []; return Promise.resolve([]); }
    var verFat = pode('financial.book.view') || pode('financial.cards.manage');
    return Promise.all([
      rpc('v39_fin_payables', C({})).catch(function (e) { APAGAR_ERRO = traduz(e); console.warn('[2Gather][fin] a pagar: ' + traduz(e)); return []; }),
      rpc('v39_fin_expenses', C({ p_filter: 'abertas' })).catch(function (e) { APAGAR_ERRO = traduz(e); return []; }),
      carregarPlanos(),
      verFat ? rpc('v39_fin_card_statements', C({})).catch(function (e) { APAGAR_ERRO = traduz(e); return []; }) : Promise.resolve([])
    ]).then(function (r) { DESP_AB = r[1] || []; FATS = r[3] || []; APAGAR = listaAPagar(r[0] || [], DESP_AB); PREV = parcelasPrevistas(); return APAGAR; });
  }
  function somaPag(l) { return arr2((l || []).reduce(function (t, x) { return t + num(x.valor); }, 0)); }
  function linhaPagar(x) {
    var ehF = x.tipo === 'fatura', ehC = x.tipo === 'cartao', podeP = tes() && pode('financial.expenses.pay'), a = '';
    if (podeP) a = ehF ? bt('pagarFaturaId', x.id, 'Pagar fatura') : ehC ? bt('pagarDesp', x.despesaId, 'Lançar na fatura') : x.tipo === 'parcela' ? bt('pagarParc', x.despesaId + '|' + x.id, 'Pagar parcela') : bt('pagarDesp', x.despesaId, 'Pagar');
    var sub = ehC ? 'prevista na fatura ' + x.ref + ' · ' + x.cartao + (x.vencimento ? ' · vence ' + dataBR(x.vencimento) : '')
      : (x.vencimento ? (x.vencida ? 'venceu ' : 'vence ') + dataBR(x.vencimento) : 'sem vencimento') + (ehF ? ' · fatura do cartão' : '');
    return '<div class="row g2f-mv ' + (x.vencida ? 'st-at' : 'st-ab') + '"><span class="g2f-ri ' + (x.vencida ? 'out' : 'amb') + '">' + ic(ehF || ehC ? 'card' : 'receipt') + '</span><div class="info"><div class="nm">' + esc(x.descricao) + (x.parcela ? ' · parcela ' + esc(x.parcela) : '') + '</div>' +
      '<div class="sb">' + esc(sub) + '</div></div><div class="g2f-amt"><span>' + brl(x.valor) + '</span>' + (ehC ? pill('prevista', 'amarelo') : x.vencida ? pill('vencida', 'vermelho') : pill('a vencer', 'amarelo')) + '</div>' +
      (a ? '<div class="g2f-acts g2f-noprint">' + a + '</div>' : '') + '</div>';
  }
  function blocoRecPrev(lim, esc) {
    var prev = previstos().filter(function (p) { return esc(p.venc); }); if (!prev.length) return '';
    var vis = prev.slice(0, lim || 12);
    return '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>Receitas previstas</span><span class="g2f-mut">' + brl(somaPrev(prev)) + '</span></h2><div class="g-card lp">' + vis.map(linhaPrev).join('') + '</div>' +
      (prev.length > vis.length ? '<div class="g2f-note">Mostrando ' + vis.length + ' de ' + prev.length + '. A lista completa está em Campanhas.</div>' : '') +
      '<div class="g2f-note">Valores acordados em campanhas e votos que vencem neste mês ou estão atrasados. Só entram no Livro e no saldo quando forem recebidos.</div>';
  }
  function blocoDespPrev(lim, dp) {
    if (!dp.length) return '';
    var vis = dp.slice(0, lim || 12);
    return '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>Despesas previstas</span><span class="g2f-mut">' + brl(somaPag(dp)) + '</span></h2><div class="g-card lp">' + vis.map(linhaPagar).join('') + '</div>' +
      (dp.length > vis.length ? '<div class="g2f-note">Mostrando ' + vis.length + ' de ' + dp.length + '. A lista completa está na aba A pagar.</div>' : '') +
      '<div class="g2f-note">Despesas aprovadas, parcelas, faturas de cartão e compras no cartão ainda não lançadas, que vencem neste mês ou estão atrasadas. A saída só entra no Livro e no saldo quando for paga.</div>';
  }
  function blocoPrevisto(lim) {
    var prev = previstos(); if (!prev.length) return '';
    var vis = prev.slice(0, lim || 12);
    return '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>A receber · previsto</span><span class="g2f-mut">' + brl(somaPrev(prev)) + '</span></h2><div class="g-card lp">' + vis.map(linhaPrev).join('') + '</div>' +
      (prev.length > vis.length ? '<div class="g2f-note">Mostrando ' + vis.length + ' de ' + prev.length + '. A lista completa está em Campanhas.</div>' : '') +
      '<div class="g2f-note">Valores acordados em campanhas e votos. Só entram no Livro e no saldo quando forem recebidos.</div>';
  }
  /* ───────────── FIN-ALL-15: lançamentos futuros e saldo previsto ───────────── */
  function saldoDe(ov) { var c = (ov && ov.contas) || []; return arr2(c.reduce(function (t, a) { return t + num(a.saldoAtual); }, 0)); }
  // saldo previsto = saldo das contas hoje + tudo a receber − tudo a pagar (vencido e a vencer, todos os meses)
  function futuroCalc(saldo) {
    var rec = previstos(), pag = despesasPrevistas(null), hj = hoje(), M = {};
    function bucket(v) { return !v ? 'z-sem' : v < hj ? '0-atraso' : '1-' + ym(v); }
    function add(k, campo, v) { if (!M[k]) M[k] = { k: k, rec: 0, pag: 0, nr: 0, np: 0 }; M[k][campo] = arr2(M[k][campo] + v); M[k][campo === 'rec' ? 'nr' : 'np']++; }
    rec.forEach(function (p) { add(bucket(p.venc), 'rec', p.valor); });
    pag.forEach(function (x) { add(bucket(x.vencimento), 'pag', x.valor); });
    var ks = Object.keys(M).sort(), acum = saldo, linhas = ks.map(function (k) {
      var m = M[k]; acum = arr2(acum + m.rec - m.pag);
      m.rot = k === '0-atraso' ? 'Em atraso' : k === 'z-sem' ? 'Sem vencimento' : ymRot(k.slice(2)); m.acum = acum; return m;
    });
    var tr = somaPrev(rec), tp = somaPag(pag);
    return { saldo: saldo, rec: tr, pag: tp, nrec: rec.length, npag: pag.length, saldoPrev: arr2(saldo + tr - tp), linhas: linhas };
  }
  function n2(v) { return num(v).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  function sgn(v) { v = num(v); return (v > 0 ? '+ ' : v < 0 ? '− ' : '') + brl(Math.abs(v)); }
  /* o = { ini, rec, desp, fim, fimRot, sub, nota } — ini/fim podem ser null (não calculáveis) */
  function painelPeriodo(o) {
    var c = [];
    if (o.ini != null) c.push('<div class="c"><small>Saldo inicial</small><b>' + brl(o.ini) + '</b></div>');
    c.push('<div class="c"><small>Receitas</small><b class="g2f-pos">' + brl(o.rec) + '</b>' + (o.subRec ? '<div class="d">' + o.subRec + '</div>' : '') + '</div>');
    c.push('<div class="c"><small>Despesas</small><b class="g2f-neg">' + brl(o.desp) + '</b>' + (o.subDesp ? '<div class="d">' + o.subDesp + '</div>' : '') + '</div>');
    c.push('<div class="c big"><small>' + esc(o.fimRot || 'Saldo final') + '</small><b class="' + (num(o.fim) < 0 ? 'g2f-neg' : '') + '">' + (o.fim == null ? '—' : brl(o.fim)) + '</b>' + (o.sub ? '<div class="d">' + o.sub + '</div>' : '') + '</div>');
    return '<div class="g2f-ext ' + (c.length === 4 ? 'c4' : 'c3') + '" role="group" aria-label="Resumo do período">' + c.join('') + '</div>';
  }
  function cardsFuturo(fu, comSaldo) {
    return avisoPrevisto() + '<div class="g2f-ext fut ' + (comSaldo ? 'c3' : 'c3') + '" role="group" aria-label="Lançamentos futuros">' +
      '<div class="c"><small>A receber</small><b class="g2f-pos">' + brl(fu.rec) + '</b><div class="d">' + fu.nrec + ' lançamento(s) · campanhas e votos</div></div>' +
      '<div class="c"><small>A pagar</small><b class="g2f-neg">' + brl(fu.pag) + '</b><div class="d">' + fu.npag + ' lançamento(s) · faturas, parcelas e despesas</div></div>' +
      '<div class="c big"><small>Saldo previsto</small><b class="' + (fu.saldoPrev < 0 ? 'g2f-neg' : '') + '">' + brl(fu.saldoPrev) + '</b><div class="d">saldo hoje ' + brl(fu.saldo) + ' + tudo a receber − tudo a pagar</div></div></div>';
  }
  function tabelaFuturo(fu, compacto) {
    if (!fu.linhas.length) return '<div class="g2f-note">Nada a receber nem a pagar em aberto.</div>';
    return '<h2 class="g-section-title">Mês a mês</h2><div class="g-card"><div class="g2f-tw"><table class="g2f-tbl g2f-fut"><thead><tr><th>Quando</th><th class="r">A receber</th><th class="r">A pagar</th><th class="r">Saldo previsto</th></tr></thead><tbody>' +
      fu.linhas.slice(0, compacto ? 7 : 24).map(function (m) {
        return '<tr><td data-l="Quando">' + esc(m.rot) + '</td><td data-l="A receber" class="r g2f-pos">' + (m.rec ? brl(m.rec) : '—') + '</td><td data-l="A pagar" class="r g2f-neg">' + (m.pag ? brl(m.pag) : '—') + '</td><td data-l="Saldo previsto" class="r ' + (m.acum < 0 ? 'g2f-neg' : '') + '"><b>' + brl(m.acum) + '</b></td></tr>'; }).join('') +
      '</tbody></table></div></div><div class="g2f-note">O saldo previsto começa no saldo atual das contas e vai somando o que vence em cada mês. Compras no cartão entram pelo vencimento da fatura em que caem: a segunda parcela só pesa no mês dela.</div>';
  }
  function blocoFuturo(fu, compacto) {
    return '<h2 class="g-section-title">Lançamentos futuros</h2>' + cardsFuturo(fu, true) + tabelaFuturo(fu, compacto);
  }
  function tLivro() {
    var pc = pode('financial.campaigns.view');
    return Promise.all([rpc('v39_fin_overview', C({ p_year: S.ano, p_month: S.mes })), pc ? rpcCamps().catch(function () { return []; }) : Promise.resolve([]),
      carregarAPagar().catch(function () { APAGAR = []; PREV = []; return []; }),
      pode('financial.reports.view') ? rpc('v39_fin_report', C({ p_year: S.ano, p_month: S.mes })).catch(function () { return null; }) : Promise.resolve(null)]).then(function (r) {
      S.ov = r[0] || {}; CAMPS = r[1] || []; S.rep = r[3] || null; S.repKey = S.ano + '-' + pad(S.mes); S.futTodos = false; desenharLivro();
    });
  }
  function ehMesAtual() { var ag = new Date(); return S.ano === ag.getFullYear() && S.mes === ag.getMonth() + 1; }
  function netCaixa(L) { return arr2((L || []).reduce(function (t, m) { return t + cashDelta(m); }, 0)); }
  // saldo de todas as contas no começo do mês: do relatório; senão, no mês atual, saldo de hoje menos o que mexeu no mês
  function saldoIniMes(x) {
    var f = S.rep && S.repKey === S.ano + '-' + pad(S.mes) && S.rep.fluxo;
    if (f && f.caixaInicial != null && String(f.caixaInicial) !== '') return arr2(num(f.caixaInicial));
    if (ehMesAtual() && x && x.contas) return arr2(saldoDe(x) - netCaixa(x.livro));
    return null;
  }
  function itensFuturos() {
    var hj = hoje(), out = [], saldo = saldoDe(S.ov);
    previstos().forEach(function (p) {
      out.push({ data: p.venc || hj, sem: !p.venc, desc: p.c.pessoa + ' · ' + p.g.nome, sub: (p.tot > 1 ? 'parcela ' + p.n + '/' + p.tot + ' · ' : '') + 'recebimento previsto', valor: p.valor, atraso: p.atraso,
        acao: tes() && pode('financial.commitments.receive') ? bt('receber', p.gi + '|' + p.ci, 'Receber') : '' });
    });
    despesasPrevistas(null).forEach(function (x) {
      var ehF = x.tipo === 'fatura', ehC = x.tipo === 'cartao', podeP = tes() && pode('financial.expenses.pay');
      var a = podeP ? (ehF ? bt('pagarFaturaId', x.id, 'Pagar fatura') : ehC ? bt('pagarDesp', x.despesaId, 'Lançar na fatura') : x.tipo === 'parcela' ? bt('pagarParc', x.despesaId + '|' + x.id, 'Pagar parcela') : bt('pagarDesp', x.despesaId, 'Pagar')) : '';
      out.push({ data: x.vencimento || hj, sem: !x.vencimento, desc: x.descricao + (x.parcela ? ' · parcela ' + x.parcela : ''), sub: ehC ? 'prevista na fatura ' + x.ref + ' · ' + x.cartao : ehF ? 'fatura do cartão' : 'pagamento previsto',
        valor: -num(x.valor), atraso: !!x.vencida, acao: a });
    });
    out.forEach(function (it, i) { it.i = i; });
    out.sort(function (a, b) { return a.data < b.data ? -1 : a.data > b.data ? 1 : (b.valor > 0) - (a.valor > 0) || a.i - b.i; });
    out.forEach(function (it) { saldo = arr2(saldo + it.valor); it.saldo = saldo; });
    return out;
  }
  function htmlFuturos(q, limite) {
    var l = itensFuturos(), tot = l.length;
    if (q) l = l.filter(function (it) { return norm(it.desc + ' ' + it.sub).indexOf(q) >= 0; });
    if (!l.length) return '<div class="g2f-xh">Lançamentos futuros</div><div class="g-card"><div class="g-empty">Nada a receber nem a pagar em aberto' + (q ? ' com esta busca' : '') + '.</div></div>';
    var vis = limite && l.length > limite ? l.slice(0, limite) : l;
    return '<div class="g2f-xh">Lançamentos futuros <span>a receber e a pagar · saldo previsto a partir do saldo de hoje</span></div><div class="g-card"><div class="g2f-tw"><table class="g2f-tbl g2f-futl"><thead><tr><th>Data</th><th>Lançamento</th><th class="r">Valor (R$)</th><th class="r">Saldo (R$)</th></tr></thead><tbody>' +
      vis.map(function (it) {
        return '<tr' + (it.atraso ? ' class="atraso"' : '') + '><td>' + (it.sem ? 'sem data' : String(it.data).slice(0, 4) === String(new Date().getFullYear()) ? dataBR(it.data).slice(0, 5) : dataBR(it.data).slice(0, 6) + String(it.data).slice(2, 4)) + (it.atraso ? '<div>atraso</div>' : '') + '</td><td><div class="nm">' + esc(it.desc) + '</div><div class="g2f-mut">' + esc(it.sub) + '</div>' + (it.acao ? '<div class="g2f-acts g2f-noprint">' + it.acao + '</div>' : '') + '</td>' +
          '<td class="r ' + (it.valor < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + (it.valor < 0 ? '− ' : '+ ') + n2(Math.abs(it.valor)) + '</td><td class="r ' + (it.saldo < 0 ? 'g2f-neg' : '') + '"><b>' + n2(it.saldo) + '</b></td></tr>'; }).join('') +
      '</tbody></table></div></div>' + (vis.length < l.length ? '<div class="g2f-tool g2f-noprint"><button type="button" class="g2f-btn g2f-soft" data-a="futTodos">Ver os ' + l.length + ' lançamentos futuros</button></div>' : '') +
      '<div class="g2f-note">Só entram no Livro e no saldo quando forem recebidos ou pagos. Compras no cartão entram pelo vencimento da fatura em que caem.</div>';
  }
  function graficoDia(L) {
    var dias = new Date(S.ano, S.mes, 0).getDate(), pd = []; for (var i = 1; i <= dias; i++) pd.push({ a: 0, b: 0 });
    (L || []).forEach(function (m) { var p = parteCaixa(m), d = parseInt(String(m.data).slice(8, 10), 10); if (d >= 1 && d <= dias) { pd[d - 1].a += Math.max(0, p.e); pd[d - 1].b += Math.max(0, p.s); } });
    var cols = pd.map(function (x, k) { var dia = k + 1; return { rot: (dia === 1 || dia % 5 === 0) ? String(dia) : '', a: x.a, b: x.b, on: false, tit: 'Dia ' + dia + ': receitas ' + brl(x.a) + ' · despesas ' + brl(x.b) }; });
    var tem = pd.some(function (x) { return x.a > 0 || x.b > 0; });
    var di = pad(1) + '/' + pad(S.mes) + '/' + S.ano, df = pad(dias) + '/' + pad(S.mes) + '/' + S.ano;
    return '<div class="g2f-xh">Receitas e despesas por dia <span>de ' + di + ' a ' + df + '</span></div><div class="g-card">' + (tem ? grafico(cols, 'dia') : '<div class="g-empty">Sem lançamentos neste mês.</div>') + '</div>';
  }
function desenharLivro() {
    var x = S.ov, L = x.livro || [], per = x.periodo || {}, fechado = per.status === 'closed', fu = futuroCalc(saldoDe(x));
    var k = S.ano + '-' + pad(S.mes), R = modeloPeriodo(k + '-01', ymFim(k), L, saldoIniMes(x));
    var cont = { tudo: L.length, 'in': 0, out: 0, tr: 0, conc: 0, cartao: 0, fut: itensFuturos().length };
    L.forEach(function (m) {
      if (ehEntrada(m)) cont['in']++; else if (ehSaida(m)) cont.out++; else if (ehNoCartao(m)) cont.cartao++; else if (m.tipo === 'transfer_in' || m.tipo === 'transfer_out') cont.tr++;
      if (m.status === 'posted' && m.efeitoCaixa !== 0) cont.conc++;
    });
    var h = avisoInicio() + avisoCorte([S.ov]);
    h += resumoModelo(R, 'Resumo de ' + MESES[S.mes - 1] + ' de ' + S.ano, 'Saldo final do mês') + notaModelo();
    h += '<div class="g2f-xh">Lançamentos futuros <span>todos os meses, a partir de hoje</span></div>' + cardsFuturo(fu, true);
    h += graficoDia(L);
    var di = '01/' + pad(S.mes), df = pad(new Date(S.ano, S.mes, 0).getDate()) + '/' + pad(S.mes);
    var chipsDef = [['tudo', 'Tudo'], ['in', 'Entradas'], ['out', 'Saídas'], ['fut', 'Futuro']]; if (cont.cartao) chipsDef.push(['cartao', 'No cartão']); chipsDef.push(['tr', 'Transferências'], ['conc', 'A conciliar']);
    h += '<div class="g2f-xh">Detalhe de lançamentos <span>de ' + di + ' a ' + df + '</span></div>';
    h += '<div class="g2f-tool g2f-noprint"><div class="busca"><svg viewBox="0 0 24 24"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4.3-4.3"/></svg><input data-c="livroBusca" id="g2f-livro-busca" aria-label="Buscar lançamentos" placeholder="Buscar descrição, pessoa ou conta" value="' + esc(typeof S.livroBusca === 'string' ? S.livroBusca : '') + '" autocomplete="off"></div>' +
      (pode('financial.reports.export') ? bt('csvLivro', '', 'Exportar CSV', 'sec') : '') +
      (fechado ? ((per.podeReabrir == null ? S.ctx.podeReabrir : per.podeReabrir) ? bt('reabrir', '', 'Reabrir mês', 'sec') : '<span class="g-badge g-badge--neutral">mês fechado</span>') + (per.formal === false && S.ctx.podeFechar ? bt('fecharMes', '', 'Fechar mês', 'sec') : '') : (S.ctx.podeFechar ? bt('fecharMes', '', 'Fechar mês', 'sec') : '')) + '</div>';
    h += '<div class="chips g2f-noprint" role="radiogroup" aria-label="Exibir">' + chipsDef.map(function (f) {
      return '<button type="button" role="radio" aria-checked="' + (S.livroFiltro === f[0] ? 'true' : 'false') + '" data-a="livroFiltro" data-v="' + f[0] + '" class="' + (S.livroFiltro === f[0] ? 'on' : '') + '">' + f[1] + ' <span>' + cont[f[0]] + '</span></button>'; }).join('') + '</div>';
    h += '<div id="g2f-lista" class="g2f-xl"></div>';
    corpo(h); pintarLista();
  }
  function pintarLista() {
    var el = $('g2f-lista'); if (!el) return;
    var x = S.ov || {}, L = x.livro || [], fechado = x.periodo && x.periodo.status === 'closed', q = norm(typeof S.livroBusca === 'string' ? S.livroBusca : ''), f = S.livroFiltro;
    if (f === 'fut') { el.innerHTML = htmlFuturos(q, 0); if (S.cache && S.cache.aba === 'livro') S.cache.t = Date.now(); return; }
    var ini = saldoIniMes(x), mostrarSaldo = ini != null && f === 'tudo' && !q;
    // saldo ao fim de cada dia (todos os lançamentos do mês, qualquer filtro)
    var ord = L.map(function (m, i) { return { m: m, i: i }; }).sort(function (a, b) { var da = String(a.m.data).slice(0, 10), db = String(b.m.data).slice(0, 10); return da < db ? -1 : da > db ? 1 : a.i - b.i; });
    var saldoDia = {}, ac = ini == null ? 0 : ini;
    ord.forEach(function (o) { ac = arr2(ac + cashDelta(o.m)); saldoDia[String(o.m.data).slice(0, 10)] = ac; });
    var l = ord.map(function (o) { return o.m; }).filter(function (m) {
      if (f === 'in' && !ehEntrada(m)) return false;
      if (f === 'out' && !ehSaida(m)) return false;
      if (f === 'cartao' && !ehNoCartao(m)) return false;
      if (f === 'tr' && m.tipo !== 'transfer_in' && m.tipo !== 'transfer_out') return false;
      if (f === 'conc' && !(m.status === 'posted' && m.efeitoCaixa !== 0)) return false;
      return !q || norm([m.descricao, m.pessoa, m.conta, m.categoria, m.forma].join(' ')).indexOf(q) >= 0;
    });
    var h = '';
    if (!l.length) h = '<div class="g-card"><div class="g-empty">Nenhum lançamento ' + (L.length ? 'com este filtro' : 'neste mês') + '.</div></div>';
    else {
      var gr = {}, ordem = [];
      l.forEach(function (m) { var d = String(m.data).slice(0, 10); if (!gr[d]) { gr[d] = []; ordem.push(d); } gr[d].push(m); });
      if (mostrarSaldo) h += '<div class="g2f-sdia ant"><span>Saldo anterior</span><b>' + brl(ini) + '</b></div>';
      h += ordem.map(function (d) {
        return '<div class="letra">' + esc(dataDia(d)) + '</div><div class="g-card lp">' + gr[d].map(function (m) { return linhaMov(m, fechado); }).join('') +
          (mostrarSaldo ? '<div class="g2f-sdia"><span>Saldo do dia</span><b class="' + (saldoDia[d] < 0 ? 'g2f-neg' : '') + '">' + brl(saldoDia[d]) + '</b></div>' : '') + '</div>';
      }).join('');
    }
    if (f === 'tudo') h += htmlFuturos(q, S.futTodos ? 0 : 12);
    el.innerHTML = h;
    if (S.cache && S.cache.aba === 'livro') S.cache.t = Date.now();
  }
  /* FIN-P2A (F18): texto que o Excel leria como fórmula ganha apóstrofo; número negativo continua número */
  function csvTxt(c) { c = String(c == null ? '' : c); if (/^[=+\-@\t\r]/.test(c) && !/^-?\d+([.,]\d+)?$/.test(c)) c = "'" + c; return /[;"\n\r]/.test(c) ? '"' + c.replace(/"/g, '""') + '"' : c; }
  function csvLivro() {
    var L = (S.ov && S.ov.livro) || []; if (!L.length) return toast('Nada para exportar.');
    var lin = [['Data', 'Tipo', 'Descricao', 'Categoria', 'Conta', 'Forma', 'Pessoa', 'Caixa', 'Resultado', 'Situacao']].concat(L.map(function (m) {
      return [dataBR(m.data), ROT.mov[m.tipo] || m.tipo, m.descricao, m.categoria, m.conta, m.forma || '', m.pessoa || '', String((num(m.valor) * num(m.efeitoCaixa)).toFixed(2)).replace('.', ','), String((num(m.valor) * num(m.efeitoResultado)).toFixed(2)).replace('.', ','), ROT.movSt[m.status] || m.status];
    }));
    var txt = '\ufeff' + lin.map(function (r) { return r.map(csvTxt).join(';'); }).join('\r\n');
    var b = new Blob([txt], { type: 'text/csv;charset=utf-8' }), a = document.createElement('a');
    a.href = URL.createObjectURL(b); a.download = 'livro_' + S.ano + '-' + pad(S.mes) + '.csv'; document.body.appendChild(a); a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  }
  function editMov(id) {
    var m = ((S.ov && S.ov.livro) || []).filter(function (x) { return x.id === id; })[0]; if (!m) return;
    var mudouV = function (v) { return Math.abs(num(v.valor) - num(m.valor)) > 0.004; };
    form('Editar entrada', [
      { k: 'descricao', l: 'Descrição', v: m.descricao },
      { k: 'valor', l: 'Valor', t: 'money', v: m.valor, req: true, h: 'Se o valor mudar, o pedido vai para aprovação de outro usuário.' },
      { k: 'categoriaId', l: 'Conta contábil', t: 'select', o: opCats('income'), v: m.categoriaId, req: true }, avisoSemCodigo(),
      { k: 'formaId', l: 'Forma de recebimento', t: 'select', o: opFormas(true), v: m.formaId, req: true },
      { k: 'anonimo', l: 'Contribuição anônima', t: 'check', v: m.anonimo },
      { k: 'pessoaId', l: 'Pessoa (se identificada)', t: 'pessoa', v: m.pessoaId || '', nome: m.anonimo ? '' : m.pessoa },
      { k: 'arq', l: 'Trocar/anexar comprovante', t: 'file' },
      { k: 'm', l: 'Motivo da correção de valor', t: 'textarea', req: true, vis: mudouV, h: 'Fica registrado no histórico (mínimo 5 letras).' },
      { t: 'info', l: 'Mudar o valor: o lançamento original só é estornado e refeito quando outro usuário aprovar. Data e conta mudam por estorno + novo lançamento.' }
    ], 'Salvar', function (v) {
      return enviarComprovante(v.arq).then(function (ev) {
        return rpc('v39_fin_income_correct', C({ p_id: id, p: { descricao: v.descricao, valor: v.valor, motivo: v.m || null, categoriaId: v.categoriaId, formaId: v.formaId, anonimo: v.anonimo || !v.pessoaId, pessoaId: v.pessoaId || null, comprovanteId: ev } }));
      }).then(function (r) { return r && r.aprovacao ? 'Correção de valor enviada para aprovação. O Livro só muda depois que outro usuário aprovar.' : 'Entrada atualizada.'; });
    });
  }

  /* ───────────── A CONFERIR ───────────── */
  var PEND = [], CONT = null;   // CONT: exige comprovante da contagem (null = banco sem o pacote 4)
  function tConferir() {
    if (visaoInst()) {
      corpo('<div class="g-card"><div class="g-empty">Encontros de GC e cultos pertencem à <b>Igreja</b>. Troque o seletor para <b>Igreja</b> para conferir e lançar os valores deles.</div></div>');
      return Promise.resolve();
    }
return Promise.all([rpc('v39_fin_source_pending', C({})), rpc('v39_fin_sources', C({ p_from: null }))]).then(function (r) {
      var p = r[0] || {}, lotes = r[1] || []; PEND = p.itens || []; CONT = p.exigeComprovante == null ? null : !!p.exigeComprovante;
      var h = avisoInicio() + '<h2 class="g-section-title">A conferir (' + PEND.length + ')</h2>';
      h += '<div class="g-card lp">' + (PEND.length ? PEND.map(function (x, i) {
        var tot = num(x.dizimo) + num(x.oferta) + num(x.outras);
        return '<div class="row g2f-mv"><span class="g2f-ri pri">' + ic(x.tipo === 'gc' ? 'users' : 'cal') + '</span><div class="info"><div class="nm">' + esc(x.titulo) + '</div>' +
          '<div class="sb">' + esc(dataBR(x.data) + ' · ' + (x.tipo === 'gc' ? 'Encontro de GC' : 'Culto/evento') + ' · Dízimos ' + brl(x.dizimo) + ' · Ofertas ' + brl(x.oferta) + (num(x.outras) ? ' · Outras ' + brl(x.outras) : '')) + '</div></div>' +
          '<div class="g2f-amt"><span>' + brl(tot) + '</span></div>' + (tes() && pode('financial.sources.post') ? '<div class="g2f-acts">' + bt('lancarLote', i, 'Conferir e lançar') + '</div>' : '') + '</div>';
      }).join('') : '<div class="g-empty">Nada pendente.</div>') + '</div>' +
        '<div class="g2f-note">Valores que o líder informou no encontro do GC e na ficha do culto' + (p.inicio ? ', desde ' + dataBR(p.inicio) : '') + '. Só entram no Livro e no saldo depois que a Tesouraria confere e lança.</div>';
      h += '<h2 class="g-section-title">Lotes lançados</h2><div class="g-card lp">' + (lotes.length ? lotes.slice(0, 200).map(function (b) {
        return '<div class="row g2f-mv"><span class="g2f-ri in">' + ic('check') + '</span><div class="info"><div class="nm">' + esc(b.titulo) + '</div><div class="sb">' + esc(dataBR(b.data) + ' · ' + (b.modulo === 'gc' ? 'GC' : 'Culto/evento')) + '</div></div>' +
          '<div class="g2f-amt"><span>' + brl(b.total) + '</span>' + pill((ROT.lote[b.status] || b.status).toLowerCase(), b.status === 'posted' ? 'verde' : b.status === 'reversed' ? 'vermelho' : 'cinza') + '</div>' +
          (b.status === 'posted' && tes() && CONT != null ? '<div class="g2f-acts">' + bt('dizimistas', b.id, 'Dizimistas', 'sec') + '</div>' : '') +
          (b.status === 'posted' && tes() && pode('financial.sources.reverse') ? '<div class="g2f-acts">' + bt('estLote', b.id, 'Estornar', 'red') + '</div>' : '') + '</div>';
      }).join('') : '<div class="g-empty">Nenhum lote ainda.</div>') + '</div>';
      corpo(h);
    });
  }
  function lancarLote(i) {
    var x = PEND[i]; if (!x) return;
    var caixa = ((S.cat.contas || []).filter(function (a) { return a.status === 'active' && a.tipo === 'cash'; })[0] || {}).id || '';
    var din = ((S.cat.formas || []).filter(function (f) { return f.ativa && f.tipo === 'cash'; })[0] || {}).id || '';
    form('Conferir e lançar · ' + x.titulo + ' · ' + dataBR(x.data), [
      { t: 'info', l: 'Informado: dízimos ' + brl(x.dizimo) + ', ofertas ' + brl(x.oferta) + (num(x.outras) ? ', outras ' + brl(x.outras) : '') + '. Lance o valor contado; se for diferente, explique em Observação.' },
      { k: 'dizimo', l: 'Dízimos contados', t: 'money', v: x.dizimo }, { k: 'oferta', l: 'Ofertas contadas', t: 'money', v: x.oferta }, { k: 'outras', l: 'Outras entradas', t: 'money', v: x.outras },
      { k: 'contaId', l: 'Conta onde o dinheiro entrou', t: 'select', o: opContas(true), v: caixa, req: true },
      { k: 'formaId', l: 'Forma', t: 'select', o: opFormas(true), v: din, req: true }, { k: 'obs', l: 'Observação', t: 'textarea' }
    ].concat(CONT == null ? [] : [{ k: 'arq', l: 'Comprovante da contagem' + (CONT ? '' : ' (opcional)'), t: 'file', req: CONT }]), 'Lançar no Livro', function (v) {
      var dif = num(v.dizimo) !== num(x.dizimo) || num(v.oferta) !== num(x.oferta) || num(v.outras) !== num(x.outras);
      if (dif && String(v.obs || '').length < 5) return Promise.reject(new Error('REASON_REQUIRED'));
      var itens = [];
      if (num(v.dizimo) > 0) itens.push({ rotulo: 'dizimo', valor: v.dizimo, informado: x.dizimo });
      if (num(v.oferta) > 0) itens.push({ rotulo: 'oferta', valor: v.oferta, informado: x.oferta });
      if (num(v.outras) > 0) itens.push({ rotulo: 'outras', valor: v.outras, informado: x.outras });
      return enviarComprovante(v.arq).then(function (ev) { return rpc('v39_fin_source_post', C({ p: { tipo: x.tipo, entidadeId: x.entidadeId, data: String(x.data).slice(0, 10), contaId: v.contaId, formaId: v.formaId, titulo: x.titulo, itens: itens, obs: v.obs || null, comprovanteId: ev } })); })
        .then(function (r) { return 'Lançado no Livro: ' + brl(r && r.total); });
    });
  }

  // F34: quem deu o dízimo do culto/GC (só Tesouraria e Master; o Livro continua sem nome)
  function dizimistas(lote) {
    rpc('v39_fin_donor_list', C({ p_batch: lote })).then(function (g) {
      var itens = g.itens || [], soma = itens.reduce(function (t, d) { return t + num(d.valor); }, 0);
      form('Dizimistas do lançamento', [
        { t: 'info', l: 'Dízimo lançado: <b>' + brl(g.dizimo) + '</b> · identificado: <b>' + brl(soma) + '</b>. Opcional; só a Tesouraria e o Master veem os nomes.' },
        { k: 'pessoaId', l: 'Pessoa', t: 'pessoa' }, { k: 'valor', l: 'Valor', t: 'money' }
      ].concat(itens.length ? [{ k: 'rem', l: 'Marque para remover', t: 'checks', o: itens.map(function (d) { return [d.id, d.nome + ' · ' + brl(d.valor), false]; }) }] : []), 'Salvar', function (v) {
        var fila = Promise.resolve();
        if ((v.pessoaId || num(v.valor) > 0) && (!v.pessoaId || !(num(v.valor) > 0))) return Promise.reject(new Error('Escolha a pessoa na lista e informe o valor.'));
        (v.rem || []).forEach(function (id) { fila = fila.then(function () { return rpc('v39_fin_donor_remove', C({ p_id: id })); }); });
        if (v.pessoaId) fila = fila.then(function () { return rpc('v39_fin_donor_add', C({ p_batch: lote, p_person: v.pessoaId, p_value: num(v.valor) })); });
        return fila.then(function () { return 'Dizimistas atualizados.'; });
      });
    }, function (e) { toast(traduz(e)); });
  }

  /* ───────────── ENTRADA (inclui recebimento de campanha ou voto) ───────────── */
  function tEntrada() {
    var topo = avisoInicio() + '<div class="g2f-tool g2f-noprint">' + btn('novaEntrada', 'Nova receita', 'plus') + '</div>' +
      '<div class="g2f-note" style="margin-top:0">Dízimos, ofertas, doações, eventos e outras entradas. PIX e transferência exigem comprovante. ' +
      'Para registrar o pagamento de um participante de campanha ou voto, escolha o tipo <b>Recebimento de campanha ou voto</b> no formulário.</div>';
    if (!pode('financial.book.view')) { corpo(topo); return Promise.resolve(); }
    return rpc('v39_fin_overview', C({ p_year: S.ano, p_month: S.mes })).catch(function () { return null; }).then(function (ov) {
      var L = ((ov && ov.livro) || []).filter(function (m) { return m.tipo === 'income'; }), fechado = !!(ov && ov.periodo && ov.periodo.status === 'closed');
      var tot = arr2(L.filter(function (m) { return m.status !== 'reversed'; }).reduce(function (s, m) { return s + num(m.valor); }, 0));
      L.sort(function (a, b) { return String(b.data).localeCompare(String(a.data)); });
      corpo(topo + '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>Receitas de ' + MESES[S.mes - 1] + '</span><span class="g2f-pos">' + brl(tot) + '</span></h2>' +
        '<div class="g-card lp">' + (L.length ? L.map(function (m) { return linhaMov(m, fechado); }).join('') : '<div class="g-empty">Nenhuma receita lançada neste mês.</div>') + '</div>' + legendaSt() +
        blocoRecPrev(12, function (v) { return String(v || '').slice(0, 7) === S.ano + '-' + pad(S.mes); }));
    });
  }
  function novaEntrada() {
    var pc = pode('financial.commitments.receive') && pode('financial.campaigns.view') ? rpcCamps().catch(function () { return CAMPS || []; }) : Promise.resolve(CAMPS || []);
    Promise.all([pc, convPrep().catch(function () {})]).then(function (r) { CAMPS = r[0] || []; abrirFormEntrada(); });
  }
  function abrirFormEntrada() {
    var temCamp = pode('financial.commitments.receive');
    var cats = opCats('income').filter(function (c) { return !temCamp || !/campanha|voto/.test(norm(c[1])); });
    var vistos = {}; cats = cats.filter(function (c) { var k = norm(c[1]).replace(/\(.*\)/, '').trim(); if (vistos[k]) return false; vistos[k] = 1; return true; });
    if (temCamp) cats = [['__camp', 'Recebimento de campanha ou voto']].concat(cats);
    var ehC = function (v) { return v.categoriaId === '__camp'; }, naoC = function (v) { return !ehC(v); };
    form('Nova entrada', [
      { k: 'categoriaId', l: 'Conta contábil (tipo de entrada)', t: 'select', o: cats, req: true }, avisoSemCodigo()
    ].concat(camposConv('', 'ent', function (v) { return v.categoriaId; }, function (v) { return v.valor; }, naoC)).concat([
      { k: 'campanhaId', l: 'Campanha ou voto', t: 'select', o: opCampanhas(), req: true, vis: ehC, h: opCampanhas().length ? '' : 'Nenhuma campanha ativa. Crie uma em Campanhas.' },
      { k: 'catCamp', l: 'Conta contábil do recebimento', t: 'select', o: opCatsVoto(), vazio: 'Padrão do sistema (recebimento de campanha ou voto)', vis: function (v) { return ehC(v) && !!v.campanhaId; },
        fill: { dep: 'campanhaId', sempre: true, fn: function (v) { return CAMPCONTA[v.campanhaId] || ''; } }, h: 'Já vem a conta definida na campanha. Troque se este recebimento for em outra conta.' },
      { k: 'compromissoId', l: 'Quem está pagando', t: 'select', req: true, vis: function (v) { return ehC(v) && !!v.campanhaId; }, opts: function (v) { return partsDe(v.campanhaId); }, unico: true,
        h: 'Só aparecem participantes com valor a receber.' },
      { k: 'data', l: 'Data', t: 'date', v: hoje(), req: true },
      { k: 'valor', l: 'Valor', t: 'money', req: true, fill: { dep: 'compromissoId', fn: function (v) { var x = achaComp(v.compromissoId); return x ? arr2(x.c.proximoValor || x.c.saldo) : null; } } },
      { k: 'contaId', l: 'Conta / caixa', t: 'select', o: opContas(true), req: true },
      { k: 'formaId', l: 'Forma de recebimento', t: 'select', o: opFormas(true), req: true, fill: { dep: 'compromissoId', fn: function (v) { var x = achaComp(v.compromissoId); return x && x.c.formaId ? x.c.formaId : null; } } },
      { k: 'anonimo', l: 'Contribuição anônima', t: 'check', vis: naoC },
      { k: 'pessoaId', l: 'Pessoa (se identificada)', t: 'pessoa', vis: naoC },
      { k: 'origemTipo', l: 'Origem', t: 'select', o: [['culto', 'Culto'], ['evento', 'Evento'], ['doacao', 'Doação'], ['avulsa', 'Avulsa']], vazio: '— avulsa —', vis: naoC },
      { k: 'descricao', l: 'Descrição', h: 'Se vazio, usa o nome da categoria.', vis: naoC },
      { k: 'arq', l: 'Comprovante', t: 'file' }, { k: 'obs', l: 'Observação', t: 'textarea' }
    ]), 'Lançar', function (v) {
      var tp = formaTipo(v.formaId);
      if ((tp === 'pix' || tp === 'bank_transfer') && !v.arq) return Promise.reject(new Error('FIN_EVIDENCE_REQUIRED'));
      if (v.categoriaId === '__camp') {
        var x = achaComp(v.compromissoId); if (!x) return Promise.reject(new Error('Escolha a campanha e quem está pagando.'));
        return enviarComprovante(v.arq).then(function (ev) {
          return rpc('v39_fin_commitment_receive', C({ p: { compromissoId: v.compromissoId, data: v.data, valor: v.valor, contaId: v.contaId, formaId: v.formaId, comprovanteId: ev, categoriaId: v.catCamp || null, obs: v.obs || null, chave: v._chave || uuid() } }));
        }).then(function (rr) {
          setTimeout(function () { ofertarRecibo(x.g, x.c, v.valor); }, 500);
          if (rr && rr.categoriaAplicada === false) setTimeout(function () { toast('O recebimento foi lançado, mas a conta contábil não pôde ser aplicada: ' + (rr.categoriaErro || 'o banco recusou a troca') + '. Avise o administrador.', 9000); }, 900);
          return 'Recebimento lançado e baixado da campanha.';
        });
      }
      return enviarComprovante(v.arq).then(function (ev) {
        return rpc('v39_fin_post_income', C({ p: { data: v.data, valor: v.valor, categoriaId: v.categoriaId, contaId: v.contaId, formaId: v.formaId, anonimo: v.anonimo || !v.pessoaId, pessoaId: v.pessoaId || null, origemTipo: v.origemTipo || null, descricao: v.descricao, comprovanteId: ev, obs: v.obs || null, chave: v._chave || uuid() } }));
      }).then(function (r) { return vincularConv('ent', r && r.id, '', v).then(function (a) { return 'Entrada lançada.' + a; }); });
    });
  }

  /* ───────────── CARTÕES: despesa no cartão, fatura prevista e fatura importada ───────────── */
  var PLANOS = {}, FATIMP = [], CARTSQL = true, FATS = [];
  function cartao(id) { return ((S.cat && S.cat.cartoes) || []).filter(function (k) { return k.id === id; })[0] || null; }
  function cartaoNome(id) { var k = cartao(id); return k ? k.nome + ' •' + k.final : 'Cartão'; }
  function carregarPlanos() {
    if (!(pode('financial.expenses.view') || pode('financial.expenses.create') || pode('financial.book.view'))) { PLANOS = {}; return Promise.resolve(); }
    return rpc('v39_fin_expense_cards', C({})).then(function (l) { PLANOS = {}; (l || []).forEach(function (x) { PLANOS[x.expenseId] = x; }); CARTSQL = true; })
      .catch(function (e) { PLANOS = {}; CARTSQL = false; console.warn('[2Gather][fin] cartões: rode o v39_cartoes_c3.sql no Supabase.', e && (e.message || e)); });
  }
  function carregarFaturasImp() {
    if (!(pode('financial.book.view') || pode('financial.cards.manage'))) { FATIMP = []; return Promise.resolve(); }
    return rpc('v39_fin_invoices', C({})).then(function (l) { FATIMP = l || []; }).catch(function () { FATIMP = []; });
  }
  // mês de FECHAMENTO da fatura em que a compra cai (compra depois do dia de fechamento vai para a fatura seguinte)
  function mesFechamento(k, dataISO, extra) {
    var p = String(dataISO).split('-'), y = +p[0], m = +p[1] - 1, d = +p[2], fe = k ? num(k.fechamento) : 0;
    if (fe > 0 && d > fe) m++;
    m += (extra || 0); y += Math.floor(m / 12); m = ((m % 12) + 12) % 12;
    return { ano: y, mes: m + 1 };
  }
  // vencimento provável da fatura que fecha em (ano, mes)
  function vencFatura(k, ano, mes) {
    if (!k || !(num(k.vencimento) > 0)) return '';
    var m = mes - 1 + (num(k.vencimento) < num(k.fechamento) ? 1 : 0), y = ano + Math.floor(m / 12); m = ((m % 12) + 12) % 12;
    var ult = new Date(y, m + 1, 0).getDate();
    return isoD(new Date(y, m, Math.min(num(k.vencimento), ult)));
  }
  /* FIN-P2B (F21): a fatura é chamada pelo mês do VENCIMENTO (mesma regra do banco). mesFechamento/vencFatura seguem como ciclo interno. */
  function difVenc(k) { return k && num(k.vencimento) > 0 && num(k.vencimento) < num(k.fechamento) ? 1 : 0; }
  function mesDe(ano, mes, soma) { var m = mes - 1 + soma, y = ano + Math.floor(m / 12); return { ano: y, mes: ((m % 12) + 12) % 12 + 1 }; }
  function mesRef(k, f) { return mesDe(f.ano, f.mes, difVenc(k)); }
  function previstasCartao(abertas) {
    var out = [];
    (abertas || []).forEach(function (e) {
      var pl = PLANOS[e.id]; if (!pl || pl.lancada) return;
      if (['cancelled', 'rejected', 'reversed', 'paid'].indexOf(e.status) >= 0) return;
      var k = cartao(pl.cartaoId);
      out.push({ e: e, pl: pl, k: k, f: mesFechamento(k, String(pl.data).slice(0, 10), 0) });
    });
    return out;
  }
  function lerArquivoTexto(f) {
    return new Promise(function (res, rej) {
      if (f.size > 3 * 1024 * 1024) return rej(new Error('Arquivo grande demais. O máximo é 3 MB.'));
      var fr = new FileReader();
      fr.onload = function () { res(String(fr.result || '')); };
      fr.onerror = function () { rej(new Error('Não foi possível ler o arquivo.')); };
      fr.readAsText(f, /\.ofx$/i.test(f.name) ? 'ISO-8859-1' : 'UTF-8');
    });
  }
  // lê OFX/CSV de fatura de cartão: separa compras, estornos/créditos e ignora o pagamento da fatura anterior
  function parseFatura(nome, txt) {
    var r = lerExtrato(nome, txt), L = r.linhas || [], neg = 0, pos = 0, sinalPag = 0, out = [], soma = 0;
    var RX_PAG = /pagamento|pgto|saldo anterior|fatura anterior|pag\.? fatura/i;
    L.forEach(function (l) { if (l.valor < 0) neg++; else if (l.valor > 0) pos++; if (RX_PAG.test(l.descricao || '')) sinalPag += l.valor < 0 ? -1 : 1; });
    // qual sinal é "compra"? 1º) o sinal contrário ao do pagamento da fatura anterior; 2º) o sinal da maioria; 3º) padrão do formato (OFX: compra negativa; CSV: positiva)
    var compraNeg = sinalPag !== 0 ? sinalPag > 0 : (neg !== pos ? neg > pos : r.fonte === 'ofx');
    L.forEach(function (l) {
      var desc = String(l.descricao || '').replace(/\s+/g, ' ').trim(), abs = arr2(Math.abs(l.valor)); if (!(abs > 0)) return;
      var ehCompra = compraNeg ? l.valor < 0 : l.valor > 0;
      if (!ehCompra && RX_PAG.test(desc)) return;
      var m = desc.match(/(\d{1,2})\s*\/\s*(\d{1,2})\s*$/), parc = '';
      if (m && +m[2] >= 2 && +m[2] <= 24 && +m[1] >= 1 && +m[1] <= +m[2]) parc = pad(+m[1]) + '/' + pad(+m[2]);
      out.push({ data: l.data, descricao: desc.slice(0, 200), valor: abs, tipo: ehCompra ? 'purchase' : 'credit', parcela: parc });
      soma += ehCompra ? abs : -abs;
    });
    return { fonte: r.fonte, linhas: out, total: arr2(Math.max(0, soma)), erro: r.erro };
  }
  function fatDoMes(cid, ano, mes) { return FATS.filter(function (s) { return s.cartaoId === cid && +s.ano === +ano && +s.mes === +mes; })[0] || null; }
  function impDoMes(cid, ano, mes) { return FATIMP.filter(function (i) { return i.cartaoId === cid && +i.ano === +ano && +i.mes === +mes; })[0] || null; }

  /* FIN-P2D (F42): quanto do sistema se compara com o total do banco. Total igual à soma do arquivo não traz saldo anterior;
     total digitado (ou só PDF) traz. Créditos do arquivo abatem: o sistema não lança crédito. */
  function ladoSistema(s, imp) {
    var comp = s ? num(s.compras) : 0, ant = s ? num(s.saldoAnterior) : 0, L = (imp && imp.linhas) || [], soma = 0, cred = 0, antNoArq = false;
    L.forEach(function (l) {
      if (l.tipo === 'credit') { cred += num(l.valor); soma -= num(l.valor); }
      else { soma += num(l.valor); if (/saldo anterior|fatura anterior/i.test(l.descricao || '')) antNoArq = true; }
    });
    if (L.length && Math.abs(arr2(num(imp.total) - soma)) < 0.01 && !antNoArq) ant = 0;
    var sist = arr2(comp + ant - cred);
    return { sist: sist, ant: arr2(ant), cred: arr2(cred), antNoArq: antNoArq && ant > 0, dif: imp ? arr2(num(imp.total) - sist) : 0 };
  }
  function partesSistema(x) { return (x.ant > 0 || x.cred > 0) ? 'compras' + (x.ant > 0 ? ' + saldo anterior ' + brl(x.ant) : '') + (x.cred > 0 ? ' − créditos ' + brl(x.cred) : '') : 'compras desta fatura'; }
  /* compara as linhas da fatura do banco com as compras que o sistema já tem naquela fatura */
  function conferirFatura(inv) {
    var s = fatDoMes(inv.cartaoId, inv.ano, inv.mes), ls = ladoSistema(s, inv);
    var itens = ((s && s.itens) || []).filter(function (i) { return i.tipo !== 'saldo_anterior'; }).map(function (i) { return { d: String(i.data).slice(0, 10), v: arr2(i.valor), u: false }; });
    var linhas = (inv.linhas || []).map(function (l) {
      var sit;
      if (l.status === 'expense') sit = 'despesa';
      else if (l.status === 'ignored') sit = 'ignorada';
      else if (l.tipo === 'credit') sit = 'credito';
      else if (ls.antNoArq && /saldo anterior|fatura anterior/i.test(l.descricao || '')) sit = 'sistema';
      else {
        var ix = -1, bd = 999;
        itens.forEach(function (it, k) {
          if (it.u || Math.abs(it.v - num(l.valor)) > 0.009) return;
          var dd = l.data ? Math.abs(difDias(String(l.data).slice(0, 10), it.d)) : 0;
          if (dd <= 10 && dd < bd) { bd = dd; ix = k; }
        });
        if (ix >= 0) { itens[ix].u = true; sit = 'sistema'; } else sit = 'falta';
      }
      return { l: l, sit: sit };
    });
    return { s: s, sist: ls.sist, dif: ls.dif, ls: ls, linhas: linhas, sobra: itens.filter(function (i) { return !i.u; }).length,
      falta: linhas.filter(function (x) { return x.sit === 'falta'; }).length, ok: linhas.filter(function (x) { return x.sit === 'sistema'; }).length };
  }
  function cardFaturaImp(inv, ii) {
    var c = conferirFatura(inv), pode_criar = pode('financial.expenses.create') && pode('financial.cards.manage'), batendo = Math.abs(c.dif) < 0.01;
    var h = '<div class="g-card"><div class="row g2f-mv" style="border:none;padding:0 0 8px"><span class="g2f-ri pri">' + ic('file') + '</span><div class="info"><div class="nm">' + esc(cartaoNome(inv.cartaoId)) + ' · fatura ' + pad(inv.mes) + '/' + inv.ano + '</div>' +
      '<div class="sb">' + esc((inv.vencimento ? 'vence ' + dataBR(inv.vencimento) + ' · ' : '') + 'origem: ' + ({ ofx: 'arquivo OFX', csv: 'arquivo CSV', pdf: 'PDF/foto', manual: 'informada à mão' }[inv.fonte] || inv.fonte)) + '</div></div>' +
      '<div class="g2f-acts g2f-noprint">' + (inv.arquivoPath ? bt('verComp', inv.arquivoPath, 'Comprovante', 'sec') : '') + (pode('financial.cards.manage') ? bt('cancFatura', inv.id, 'Cancelar', 'red') : '') + '</div></div>' +
      '<div class="stats">' + stat('Fatura do banco', brl(inv.total), 'pri', 'file') + stat('Lançado no sistema', brl(c.sist), 'pri', 'card', '', c.s ? partesSistema(c.ls) : 'ainda sem compras') +
      stat('Diferença', batendo ? 'Confere ✓' : brl(c.dif), batendo ? 'in' : 'out', 'scale', batendo ? 'g2f-pos' : 'g2f-neg', batendo ? '' : (c.dif > 0 ? 'falta lançar no sistema' : 'sistema tem a mais')) + '</div>';
    if (c.ls.cred > 0) h += '<div class="g2f-note" style="margin:6px 2px">O banco abateu ' + esc(brl(c.ls.cred)) + ' em créditos ou estornos. O sistema não lança crédito, então o valor em aberto nele fica maior nessa diferença.</div>';
    if (!(inv.linhas || []).length) {
      h += '<div class="g2f-note" style="margin:6px 2px">Esta fatura foi registrada só com o total (sem a lista de compras). A comparação é pelo valor. Para conferir compra por compra, importe o arquivo OFX ou CSV do banco.</div>';
    } else {
      h += '<div class="g2f-note" style="margin:2px 2px 6px">' + c.ok + ' compra(s) já estão no sistema · <b>' + c.falta + '</b> faltam lançar' + (c.sobra ? ' · ' + c.sobra + ' do sistema não aparece(m) na fatura do banco' : '') + '.</div><div>';
      h += c.linhas.map(function (x) {
        var l = x.l, ico = 'dot', cls = '', pl = '', a = '';
        if (x.sit === 'sistema') { ico = 'check'; cls = 'in'; pl = pill('no sistema', 'verde'); }
        else if (x.sit === 'falta') {
          ico = 'clock'; cls = 'amb'; pl = pill('falta lançar', 'amarelo');
          a = (pode_criar ? bt('criarFatLinha', ii + '|' + l.id, 'Criar despesa') : '') + (pode('financial.cards.manage') ? bt('ignFatLinha', ii + '|' + l.id, 'Ignorar', 'sec') : '');
        } else if (x.sit === 'despesa') { ico = 'receipt'; cls = 'pri'; pl = pill('virou despesa', 'dour'); }
        else if (x.sit === 'ignorada') { ico = 'ban'; pl = pill('ignorada', 'cinza'); }
        else { ico = 'undo'; cls = 'amb'; pl = pill('crédito/estorno', 'cinza'); }
        return '<div class="row g2f-mv"><span class="g2f-ri ' + cls + '">' + ic(ico) + '</span><div class="info"><div class="nm">' + esc(l.descricao) + (l.parcela ? ' · ' + esc(l.parcela) : '') + '</div>' +
          '<div class="sb">' + esc((l.data ? dataBR(l.data) : 'sem data') + (l.nota ? ' · ' + l.nota : '')) + '</div></div><div class="g2f-amt"><span class="' + (l.tipo === 'credit' ? 'g2f-pos' : '') + '">' + (l.tipo === 'credit' ? '− ' : '') + brl(l.valor) + '</span>' + pl + '</div>' +
          (a ? '<div class="g2f-acts g2f-noprint">' + a + '</div>' : '') + '</div>';
      }).join('') + '</div>';
    }
    return h + '</div>';
  }
  function dueISO(k, ano, mes) { var f = mesDe(ano, mes, -difVenc(k)); return vencFatura(k, f.ano, f.mes) || ''; }   // (ano, mes) = mês do vencimento
  function formImportarFatura() {
    var K = opCartoes(); if (!K.length) return toast('Cadastre um cartão primeiro.');
    var hj = new Date();
    var ult = function (cid) {
      var l = FATS.filter(function (x) { return x.cartaoId === cid && x.status !== 'paid'; }).sort(function (a, b) { return (b.ano * 100 + b.mes) - (a.ano * 100 + a.mes); });
      return l[0] || null;
    };
    form('Importar fatura do cartão', [
      { k: 'cartaoId', l: 'Cartão', t: 'select', o: K, v: K[0][0], req: true, vazio: false },
      { k: 'mes', l: 'Mês da fatura (mês do vencimento)', t: 'select', o: MESES.map(function (m, i) { return [String(i + 1), m]; }), v: String(hj.getMonth() + 1), req: true, vazio: false,
        fill: { dep: 'cartaoId', fn: function (v) { var u = ult(v.cartaoId); return u ? String(u.mes) : null; } } },
      { k: 'ano', l: 'Ano', t: 'number', v: hj.getFullYear(), req: true, fill: { dep: 'cartaoId', fn: function (v) { var u = ult(v.cartaoId); return u ? u.ano : null; } } },
      { k: 'vencimento', l: 'Vencimento da fatura', t: 'date', req: true, fill: { dep: 'cartaoId,mes,ano', sempre: true, fn: function (v) { return dueISO(cartao(v.cartaoId), parseInt(v.ano, 10), parseInt(v.mes, 10)) || null; } } },
      { k: 'total', l: 'Valor total da fatura', t: 'money', h: 'Se enviar o arquivo OFX/CSV e deixar em branco, o total é a soma das compras do arquivo.' },
      { k: 'arqLinhas', l: 'Arquivo do banco para conferir compra por compra (OFX ou CSV)', t: 'file', accept: '.ofx,.csv,.txt', h: 'Opcional. Com ele, o sistema mostra o que já está lançado e o que falta lançar.' },
      { k: 'arqPdf', l: 'Fatura em PDF ou foto (para guardar)', t: 'file' },
      { t: 'info', l: 'Informe pelo menos o valor total ou o arquivo OFX/CSV. Se já existir fatura importada deste cartão e mês, a nova substitui a antiga.' }
    ], 'Importar fatura', function (v) {
      var mes = parseInt(v.mes, 10), ano = parseInt(v.ano, 10);
      if (!v.arqLinhas && v.total == null) return Promise.reject(new Error('Informe o valor total ou envie o arquivo OFX ou CSV.'));
      var leitura = v.arqLinhas ? lerArquivoTexto(v.arqLinhas).then(function (t) { return parseFatura(v.arqLinhas.name, t); }) : Promise.resolve(null);
      return leitura.then(function (pf) {
        if (pf && pf.erro) throw new Error(pf.erro);
        if (v.arqLinhas && (!pf || !pf.linhas.length)) throw new Error('Nenhuma compra reconhecida no arquivo. Use OFX ou CSV com data, descrição e valor.');
        var total = v.total != null ? v.total : (pf ? pf.total : null);
        if (total == null) throw new Error('Informe o valor total da fatura.');
        return enviarComprovante(v.arqPdf).then(function (ev) {
          return rpc('v39_fin_invoice_save', C({ p: { cartaoId: v.cartaoId, ano: ano, mes: mes, vencimento: v.vencimento || null, total: total, evidenciaId: ev,
            fonte: pf ? pf.fonte : (v.arqPdf ? 'pdf' : 'manual'),
            linhas: pf ? pf.linhas.map(function (l) { return { data: l.data, descricao: l.descricao, valor: l.valor, tipo: l.tipo, parcela: l.parcela }; }) : [] } }));
        });
      }).then(function (r) { return 'Fatura importada' + (r && r.linhas ? ' · ' + r.linhas + ' compra(s) para conferir.' : '.'); });
    });
  }

  /* ───────────── DESPESAS ───────────── */
  var DESP = [], DESP_AB = [], RECS = [];   // FIN-P2C (F39): DESP = lista da tela; DESP_AB = em aberto (a pagar)
  function linhaDesp(e) {
    var a = [], st = e.status, pl = PLANOS[e.id], noCartao = !!(pl && !pl.lancada) && !e.noCartao, naFatura = !!(e.noCartao || (pl && pl.lancada));
    var cron = (e.cronograma || []).filter(function (x) { return x.status !== 'cancelled'; });
    var detParc = cron.length > 1 ? '<details class="g2f-par"><summary>Parcelas (' + cron.length + ')</summary>' + cron.map(function (x) {
      return '<div>' + x.n + 'ª · ' + esc(dataBR(x.venc)) + ' · ' + esc(brl(x.valor)) + ' · ' + (x.status === 'paid' ? 'paga' : 'em aberto') + '</div>'; }).join('') + '</details>' : '';
    if ((st === 'draft' || st === 'correction_requested') && e.meu) { a.push(bt('editDesp', e.id, 'Editar', 'sec')); a.push(bt('enviarDesp', e.id, 'Enviar p/ aprovação')); }
    if (st === 'pending_approval' && !e.souSolicitante) {
      if (pode('financial.expenses.approve')) a.push(bt('aprovarDesp', e.id, 'Aprovar'));
      if (pode('financial.expenses.request_correction')) a.push(bt('corrigirDesp', e.id, 'Pedir correção', 'sec'));
      if (pode('financial.expenses.reject')) a.push(bt('recusarDesp', e.id, 'Recusar', 'red'));
    }
    if ((st === 'approved' || st === 'partially_paid') && tes() && pode('financial.expenses.pay')) { if (!naFatura) a.push(noCartao ? bt('pagarDesp', e.id, 'Lançar na fatura') : bt('pagarDesp', e.id, cron.length ? 'Pagar parcela' : 'Pagar')); }
    if (['approved', 'partially_paid', 'paid'].indexOf(st) >= 0 && pode('financial.expenses.create') && (e.meu || tes())) a.push(bt('corrDesp', e.id, 'Corrigir', 'sec'));
    if ((['draft', 'correction_requested', 'pending_approval'].indexOf(st) >= 0 && e.meu) || (['draft', 'correction_requested', 'pending_approval', 'approved'].indexOf(st) >= 0 && (tes() || (pedidoMin(e) && pode('financial.expenses.approve'))))) a.push(bt('cancDesp', e.id, 'Cancelar', 'red'));
    if (tes() && pode('financial.expenses.reverse')) (e.pagamentos || []).forEach(function (p) { if (p.status === 'posted') a.push(bt('estPag', p.id, 'Estornar pgto ' + dataBR(p.data), 'red')); });
    if (e.comprovantePath) a.push(bt('verComp', e.comprovantePath, 'Documento', 'sec'));
    var gConv = convPor(convDe('desp', e.id));
    if (GVINC && !GVINC.semSql && (gConv || convAtivos('').length) && ['cancelled', 'rejected', 'reversed'].indexOf(st) < 0 && (pode('financial.expenses.approve') || pode('financial.accounts.manage') || (pode('financial.expenses.create') && e.meu && ['draft', 'correction_requested', 'pending_approval'].indexOf(st) >= 0))) a.push(bt('convDesp', e.id, 'Convênio', 'sec'));
    var tom = st === 'paid' ? 'verde' : (st === 'pending_approval' || st === 'correction_requested') ? 'amarelo' : (st === 'rejected' || st === 'cancelled') ? 'vermelho' : 'cinza';
    var chip = naFatura ? pill(e.cartaoQuitado ? 'liquidada no cartão' : 'na fatura do cartão', 'verde') : (pl ? pill('cartão ' + (cartao(pl.cartaoId) ? '•' + cartao(pl.cartaoId).final : '') + (pl.parcelas > 1 ? ' · ' + pl.parcelas + 'x' : ''), 'dour') : (cron.length > 1 ? pill(cron.length + ' parcelas', 'dour') : ''));
    var stc = st === 'paid' ? 'st-ok' : ['cancelled', 'rejected', 'reversed'].indexOf(st) >= 0 ? 'st-cz' : (e.vencimento && String(e.vencimento).slice(0, 10) < hoje() && ['approved', 'partially_paid'].indexOf(st) >= 0) ? 'st-at' : 'st-ab';
    return '<div class="row g2f-mv ' + stc + '"><span class="g2f-ri ' + (st === 'paid' ? 'in' : 'out') + '">' + ic(pl ? 'card' : 'receipt') + '</span><div class="info"><div class="nm">' + esc(e.descricao) + '</div>' +
      '<div class="sb">' + esc([temInstituto() ? visaoRot() + (visaoCnpj() ? ' · ' + visaoCnpj() : '') : '', e.categoria, e.fornecedor, e.vencimento ? 'vence ' + dataBR(e.vencimento) : '', e.solicitante ? 'por ' + e.solicitante : ''].filter(Boolean).join(' · ')) + '</div>' +
      (itensTxt(e.id) ? '<div class="sb">Itens: ' + itensTxt(e.id) + '</div>' : '') + pedidoMin(e) + (e.motivo ? '<div class="sb">Motivo: ' + esc(e.motivo) + '</div>' : '') + (e.boleto && e.boleto.linha ? '<div class="sb">Boleto: ' + esc(e.boleto.linha) + '</div>' : '') + detParc + '</div>' +
      '<div class="g2f-amt"><span>' + brl(e.aprovado || e.valor) + '</span>' + (num(e.pago) ? '<span class="g2f-mut">pago ' + brl(e.pago) + '</span>' : '') + pill((ROT.desp[st] || st).toLowerCase(), tom) + chip + (gConv ? pill('convênio · ' + gConv.concedente, 'verde') : (convDe('desp', e.id) ? pill('convênio', 'verde') : '')) + '</div>' +
      (a.length ? '<div class="g2f-acts g2f-noprint">' + a.join('') + '</div>' : '') + '</div>';
  }
  /* VAQ-1: pedido de ministério mostra a justificativa e o link para quem aprova */
  function pedidoMin(e) {
    var o = String(e.obs || ''); if (o.indexOf('Pedido de ministério') !== 0) return '';
    return o.split('\n').slice(1).map(function (l) {
      var u = /^Link: (https?:\/\/\S+)$/i.exec(l);
      return '<div class="sb">' + (u ? 'Link: <a href="' + esc(u[1]) + '" target="_blank" rel="noopener noreferrer">' + esc(u[1]) + '</a>' : esc(l)) + '</div>';
    }).join('');
  }

  function tDespesas() {
    var temRec = pode('financial.recurrences.manage'), ps = [rpc('v39_fin_expenses', C({ p_filter: S.despFiltro })), carregarPlanos()], pConv = convPrep().catch(function () {});
    if (temRec) ps.push(rpc('v39_fin_recurrences', C({})));
    ps.push((tes() || pode('financial.expenses.approve')) ? rpc('v39_fin_income_corrections_list', C({ p_status: 'pending' })).catch(function () { return []; }) : Promise.resolve([]));
    return Promise.all(ps).then(function (r) { return pConv.then(function () { return carregarItens(r[0] || []); }).then(function () { return r; }); }).then(function (r) {
        DESP = r[0] || []; RECS = temRec ? (r[2] || []) : []; CORR = r[r.length - 1] || [];
      var h = '<div class="g2f-tool g2f-noprint">' + (pode('financial.expenses.create') ? btn('novaDesp', 'Nova despesa', 'plus') : '') +
        (pode('financial.expenses.create') || pode('financial.bills.manage') ? btn('novoFornec', 'Fornecedor', 'plus', 'g2f-soft') : '') + '</div>';
      h += '<div class="chips g2f-noprint">' + [['abertas', 'Em andamento'], ['encerradas', 'Encerradas (120 dias)'], ['todas', 'Todas']].map(function (f) {
        return '<button type="button" data-a="despFiltro" data-v="' + f[0] + '" class="' + (S.despFiltro === f[0] ? 'on' : '') + '">' + f[1] + '</button>'; }).join('') + '</div>';
      h += blocoCorr();
      h += '<div class="g-card lp">' + (DESP.length ? DESP.map(linhaDesp).join('') : '<div class="g-empty">Nenhuma despesa neste filtro.</div>') + '</div>' + legendaSt() +
        '<div class="g2f-note">Solicitar → aprovar → pagar. Aprovar não mexe no saldo; só o pagamento sai da conta. Despesa no cartão de crédito é lançada na fatura depois de aprovada. Quem solicitou não decide o próprio pedido.</div>';
      if (temRec) {
        h += '<h2 class="g-section-title">Contas fixas</h2><div class="g2f-tool g2f-noprint">' + btn('novaRec', 'Conta fixa', 'plus', 'g2f-soft') + '</div><div class="g-card lp">' + (RECS.length ? RECS.map(function (rc) {
          return '<div class="row g2f-mv"><span class="g2f-ri pri">' + ic('repeat') + '</span><div class="info"><div class="nm">' + esc(rc.nome) + (rc.status !== 'active' ? ' ' + pill('pausada', 'cinza') : '') + '</div>' +
            '<div class="sb">' + esc((ROT.rec[rc.tipo] || rc.tipo) + ' · próximo ' + dataBR(rc.proximo)) + '</div></div><div class="g2f-amt"><span>' + brl(rc.valor) + '</span></div>' +
            '<div class="g2f-acts">' + bt('editRec', rc.id, 'Editar', 'sec') + (rc.status === 'active' ? bt('gerarRec', rc.id, 'Gerar despesa do mês') : '') + '</div></div>';
        }).join('') : '<div class="g-empty">Nenhuma conta fixa.</div>') + '</div>';
      }
      corpo(h);
    });
  }
  function despesa(id) {
    var f = function (x) { return x.id === id; }, tela = S.aba === 'despesas';
    return (tela ? DESP : DESP_AB).filter(f)[0] || (tela ? DESP_AB : DESP).filter(f)[0] || null;
  }
  function formDesp(e, opts) {
    return Promise.all([visaoInst() ? carregarProdutosEst() : [], convPrep().catch(function () {})]).then(function (r) { return formDespBase(e, opts, r[0]); });
  }
  function formDespBase(e, opts, prods) {
    e = e || {}; opts = opts || {}; prods = prods || [];
    var pre = opts.pre || {}, pl = e.id ? PLANOS[e.id] : null, K = opCartoes(), travada = !!(pl && pl.lancada), convAtual = e.id ? convDe('desp', e.id) : (pre.convenioId || '');
    var temC = K.length > 0 && CARTSQL !== false && !travada, noCartao = function (v) { return temC && v.meio === 'cartao'; };
    var cronExist = (e.cronograma || []).filter(function (x) { return x.status !== 'cancelled'; });
    function genCron(v) {
      var n = Math.max(0, Math.min(36, parseInt(v.nParc, 10) || 0));
      if (cronExist.length && cronExist.length === n && Math.abs(arr2(cronExist.reduce(function (t, x) { return t + num(x.valor); }, 0)) - num(v.valor)) < 0.005 && String(cronExist[0].venc).slice(0, 10) === String(v.vencimento || ''))
        return cronExist.map(function (x) { return { n: x.n, venc: String(x.venc).slice(0, 10), valor: arr2(x.valor) }; });
      return genParcelas({ total: v.valor, parcelas: n, primeiroVencimento: v.vencimento });
    }
    var campos = [
      { k: 'descricao', l: 'Descrição', v: e.descricao || pre.descricao, req: true },
      { k: 'categoriaId', l: 'Conta contábil', t: 'select', o: opCats('expense'), v: e.categoriaId, req: true, h: 'A conta contábil da despesa vale também para o pagamento (saída).' }, avisoSemCodigo(),
      { k: 'valor', l: 'Valor', t: 'money', v: e.valor || pre.valor, req: true }
    ].concat(camposConv(convAtual, 'desp', function (v) { return v.categoriaId; }, function (v) { return v.valor; })).concat([
      { t: 'info', l: '<b>Será lançada em: ' + esc(visaoRot()) + '</b>' + (visaoCnpj() ? ' · CNPJ ' + esc(visaoCnpj()) : '') + '. Para lançar no outro CNPJ, feche e troque o seletor no topo do Financeiro.', vis: function () { return temInstituto(); } },
      { k: 'itens', t: 'itens', l: 'Itens comprados (para o estoque do Instituto)', o: prods, v: (e.id && ITENS[e.id]) ? ITENS[e.id].map(function (i) { return { produtoId: i.produtoId, qtd: i.qtd, valorUnit: i.valorUnit }; }) : [],
        h: 'Opcional. Informe o produto, a quantidade e o valor unitário comprados: na entrada do estoque, o Instituto já traz esses dados.', vis: function () { return visaoInst(); } },
      { k: 'meio', l: 'Como foi ou será pago', t: 'select', o: [['', 'A definir (conta ou caixa)'], ['cartao', 'Cartão de crédito']], v: (pl || pre.cartaoId) ? 'cartao' : '', vazio: false, vis: function () { return temC; } },
      { k: 'cartaoId', l: 'Cartão de crédito', t: 'select', o: K, v: (pl && pl.cartaoId) || pre.cartaoId || '', req: true, vis: noCartao },
      { k: 'dataCompra', l: 'Data da compra', t: 'date', v: (pl && String(pl.data).slice(0, 10)) || pre.dataCompra || hoje(), req: true, vis: noCartao },
      { k: 'parcelasCartao', l: 'Parcelas no cartão', t: 'number', v: (pl && pl.parcelas) || pre.parcelas || 1, vis: noCartao,
        h: '1 = à vista. A despesa entra na fatura em que a compra cai (nomeada pelo mês do vencimento) e nas seguintes. Aprovar não paga: depois de aprovada, a Tesouraria lança na fatura.' },
      { t: 'info', l: K.length ? 'Despesa já lançada na fatura do cartão.' : 'Para marcar como cartão de crédito, cadastre o cartão em Transf. e cartões.', vis: function () { return travada || !K.length; } },
      { t: 'info', l: 'Falta rodar o v39_cartoes_c3.sql no Supabase para marcar despesas como cartão de crédito.', vis: function () { return CARTSQL === false && K.length > 0; } },
      { k: 'fornecedorId', l: 'Fornecedor / beneficiário', t: 'select', o: opFornec(), v: e.fornecedorId, vazio: '— nenhum —' },
      { k: 'emissao', l: 'Emissão', t: 'date', v: e.emissao ? String(e.emissao).slice(0, 10) : '' },
      { k: 'vencimento', l: 'Vencimento (1ª parcela, se parcelada)', t: 'date', v: e.vencimento ? String(e.vencimento).slice(0, 10) : '' },
    { k: 'nParc', l: 'Número de parcelas por vencimento (1 = sem parcelamento)', t: 'number', v: cronExist.length > 1 ? cronExist.length : 1, vis: function (v) { return !noCartao(v) && !travada; },
      h: 'Para despesa parcelada fora do cartão: informe a quantidade e ajuste a data e o valor de cada parcela.' },
    { k: 'cron', l: 'Datas e valores das parcelas', t: 'parcelas', deps: ['valor', 'nParc', 'vencimento'], gen: genCron, vis: function (v) { return !noCartao(v) && !travada && (parseInt(v.nParc, 10) || 1) > 1; },
      h: 'A soma das parcelas precisa ser igual ao valor da despesa.' },
      { k: 'competencia', l: 'Competência (mês de referência)', t: 'date', v: e.competencia ? String(e.competencia).slice(0, 10) : '' },
      { k: 'linhaDigitavel', l: 'Linha digitável do boleto (opcional)' },
      { k: 'arq', l: 'Comprovante da compra / nota / boleto', t: 'file', h: e.comprovantePath ? 'Já existe um anexo nesta despesa. Envie outro só se quiser trocar.' : 'Obrigatório quando a despesa é no cartão de crédito. Nos demais casos, anexe se a configuração financeira exigir.' }, { k: 'obs', l: 'Observação', t: 'textarea', v: e.obs },
      { k: 'enviar', l: 'Já enviar para aprovação', t: 'check', v: !e.id }
    ]);
    form(e.id ? 'Editar despesa' : 'Nova despesa', campos, 'Salvar', function (v) {
      var id = null, nP = Math.max(1, Math.min(36, parseInt(v.nParc, 10) || 1)), cron = [];
      if (v.meio === 'cartao' && !v.arq && !e.comprovantePath) return Promise.reject(new Error('Anexe o comprovante da compra. Ele é exigido para lançar a despesa na fatura do cartão.'));
      if (v.meio !== 'cartao' && !travada && nP > 1) {
        if (!v.vencimento) return Promise.reject(new Error('Informe o vencimento da 1ª parcela.'));
        var ed = v.cron || [];
        if (ed.length !== nP || ed.some(function (p) { return !p.venc || !(p.valor > 0); })) return Promise.reject(new Error('FIN_SCHEDULE_INVALID'));
        if (Math.abs(arr2(ed.reduce(function (t, p) { return t + p.valor; }, 0)) - num(v.valor)) > 0.01) return Promise.reject(new Error('FIN_SCHEDULE_SUM'));
        cron = ed.map(function (p) { return { venc: p.venc, valor: p.valor }; });
      }
      return enviarComprovante(v.arq).then(function (ev) {
        return rpc('v39_fin_expense_save', C({ p_id: e.id || null, p: { descricao: v.descricao, categoriaId: v.categoriaId, valor: v.valor, fornecedorId: v.fornecedorId || null, emissao: v.emissao || null, vencimento: v.vencimento || null, competencia: v.competencia || null, linhaDigitavel: v.linhaDigitavel || null, comprovanteId: ev, obs: v.obs || null, chave: v._chave || uuid(), cronograma: cron } }));
      }).then(function (r) {
        id = r && r.id;
        if (!(visaoInst() && id)) return r;
        var antes = JSON.stringify(normItens(e.id ? ITENS[e.id] : [])), depois = JSON.stringify(normItens(v.itens));
        if (antes === depois) return r;
        return rpc('v39_fin_expense_items_set', C({ p_expense_id: id, p_items: v.itens || [] })).then(function () { ITENS[id] = (v.itens || []).map(function (i) { return { produtoId: i.produtoId, tipo: i.tipo, descricao: i.descricao, unidade: i.unidade, qtd: i.qtd, valorUnit: i.valorUnit }; }); return r; });
      }).then(function (r) {
        if (!id || travada || !(temC || pl)) return '';
        var n = Math.max(1, Math.min(24, parseInt(v.parcelasCartao, 10) || 1));
        var p = v.meio === 'cartao' ? rpc('v39_fin_expense_card_set', C({ p_expense_id: id, p_card_id: v.cartaoId, p_date: v.dataCompra, p_installments: n }))
          : (pl ? rpc('v39_fin_expense_card_set', C({ p_expense_id: id, p_card_id: null })) : Promise.resolve());
        return p.then(function () { return ''; }).catch(function (er) { return ' O cartão não ficou marcado: ' + traduz(er); });
      }).then(function (aviso) {
        return vincularConv('desp', id, convAtual, v).then(function (av2) { return (aviso || '') + av2; });
      }).then(function (aviso) {
        var s = (v.enviar && id && pode('financial.expenses.submit')) ? rpc('v39_fin_expense_submit', C({ p_id: id })).then(function () { return 'Despesa enviada para aprovação.'; }) : Promise.resolve('Despesa salva como rascunho.');
        return s.then(function (m) {
          if (v.meio === 'cartao' && !aviso) m += ' Marcada como cartão de crédito.';
          if (opts.aoSalvar && id) return Promise.resolve(opts.aoSalvar(id)).then(function () { return m + (aviso || ''); }, function () { return m + (aviso || '') + ' A linha da fatura não foi atualizada.'; });
          return m + (aviso || '');
        });
      });
    });
  }
  function previaFatura(v) {
    var k = cartao(v.cartaoId), n = Math.max(1, Math.min(24, parseInt(v.parcelas, 10) || 1)), tot = num(v.valor), d = String(v.data || '');
    if (!k || !(tot > 0) || !/^\d{4}-\d{2}-\d{2}$/.test(d)) return '';
    var base = arr2(tot / n), out = [];
    for (var i = 0; i < n; i++) {
      var parte = i < n - 1 ? base : arr2(tot - base * (n - 1)), f = mesFechamento(k, d, i), venc = vencFatura(k, f.ano, f.mes), rf = mesRef(k, f);
      out.push('<div>' + (i + 1) + 'ª · fatura ' + pad(rf.mes) + '/' + rf.ano + (venc ? ' · vence ' + dataBR(venc) : '') + ' · ' + brl(parte) + '</div>');
    }
    return '<b>Como entra no Livro (previsto):</b>' + out.join('') + '<div style="margin-top:4px">Cada parcela entra no Livro na data de vencimento da fatura. O sistema confirma as datas ao lançar.</div>';
  }
  function pagarDesp(id, parcelaPre) {
    var e = despesa(id); if (!e) return;
    var cronAb = (e.cronograma || []).filter(function (x) { return x.status === 'open'; }), temCron = (e.cronograma || []).some(function (x) { return x.status !== 'cancelled'; });
    var parcPre = parcelaPre || (cronAb[0] && cronAb[0].id) || '', parcObj = cronAb.filter(function (x) { return x.id === parcPre; })[0];
    var saldo = arr2(num(e.aprovado || e.valor) - num(e.pago)), cart = temCron ? [] : opCartoes(), pl = temCron ? null : PLANOS[id], doCartao = !!(pl && !pl.lancada && cart.some(function (c) { return c[0] === pl.cartaoId; }));
    var conta = function (v) { return v.meio !== 'cartao'; }, cartao2 = function (v) { return v.meio === 'cartao'; };
    var gC = convPor(convDe('desp', id));
    form((doCartao ? 'Lançar na fatura · ' : 'Pagar · ') + e.descricao, [
      { t: 'info', l: gC ? '<b>Despesa do convênio ' + esc(gC.concedente) + '.</b> ' + (gC.conta ? 'Pague pela conta do convênio (' + esc(gC.conta) + '): outra conta ou o cartão aparecem como divergência na prestação de contas.' : '') : '', vis: function () { return !!gC; } },
      { t: 'info', l: 'Aprovado ' + brl(e.aprovado || e.valor) + ' · já pago ' + brl(e.pago) + ' · a pagar ' + brl(saldo) + (doCartao ? ' · cartão ' + esc(cartaoNome(pl.cartaoId)) : '') },
      { k: 'data', l: doCartao ? 'Data da compra' : 'Data do pagamento', t: 'date', v: (doCartao && String(pl.data).slice(0, 10)) || hoje(), req: true }, { k: 'parcelaId', l: 'Parcela a pagar', t: 'select', o: cronAb.map(function (x) { return [x.id, x.n + 'ª · vence ' + dataBR(x.venc) + ' · ' + brl(x.valor)]; }), v: parcPre, req: true, vazio: false, vis: function () { return temCron; }, h: 'O valor do pagamento é o da parcela.' },
      { k: 'valor', l: 'Valor', t: 'money', v: temCron ? (parcObj ? parcObj.valor : '') : saldo, req: true,
        fill: temCron ? { dep: 'parcelaId', sempre: true, fn: function (v) { var x = cronAb.filter(function (y) { return y.id === v.parcelaId; })[0]; return x ? arr2(x.valor) : null; } } : undefined },
      { k: 'meio', l: 'Pagar com', t: 'select', o: [['conta', 'Conta / caixa']].concat(cart.length ? [['cartao', 'Cartão de crédito']] : []), v: doCartao ? 'cartao' : 'conta', vazio: false },
      { k: 'contaId', l: 'Conta', t: 'select', o: opContas(true), v: gC && gC.contaId ? gC.contaId : '', vis: conta }, { k: 'formaId', l: 'Forma', t: 'select', o: opFormas(true), vis: conta },
      { k: 'arq', l: 'Comprovante do pagamento', t: 'file', vis: conta, h: 'Obrigatório em conta/caixa.' },
      { k: 'cartaoId', l: 'Cartão', t: 'select', o: cart, v: doCartao ? pl.cartaoId : '', vis: cartao2 }, { k: 'parcelas', l: 'Parcelas no cartão', t: 'number', v: doCartao ? pl.parcelas : 1, vis: cartao2, h: 'No cartão lance o valor total; as parcelas vão para as próximas faturas.' },
      { t: 'preview', vis: cartao2, deps: ['data', 'valor', 'cartaoId', 'parcelas'], gen: previaFatura },
      { k: 'arqCompra', l: 'Comprovante da compra', t: 'file', vis: function (v) { return cartao2(v) && !e.comprovantePath; }, h: 'Esta despesa foi criada sem comprovante. Anexe a nota ou o comprovante da compra.' },
      { t: 'info', l: 'Comprovante da compra já anexado à despesa ✓', vis: function (v) { return cartao2(v) && !!e.comprovantePath; } },
      { k: 'obs', l: 'Observação', t: 'textarea' }
    ], doCartao ? 'Lançar na fatura' : 'Registrar pagamento', function (v) {
      if (v.meio === 'cartao') {
        if (!v.cartaoId) return Promise.reject(new Error('FIN_CARD_INVALID'));
        if (!e.comprovantePath && !v.arqCompra) return Promise.reject(new Error('Anexe o comprovante da compra. Ele é exigido para lançar a despesa na fatura do cartão.'));
        return enviarComprovante(v.arqCompra).then(function (ev) {
          var pay = { data: v.data, valor: v.valor, cartaoId: v.cartaoId, parcelas: Math.max(1, Math.min(24, parseInt(v.parcelas, 10) || 1)), obs: v.obs || null, chave: v._chave || uuid() };
          if (ev) pay.comprovanteId = ev;
          return rpc('v39_fin_expense_pay', C({ p_id: id, p: pay }));
        }).then(function () { return 'Compra lançada na fatura do cartão.'; }, function (er) {
          if (/exige comprovante/i.test(String((er && (er.message || er.details)) || ''))) throw new Error('O servidor não encontrou o comprovante nesta despesa. Cancele a despesa e crie de novo anexando a nota da compra, ou peça ao administrador para conferir a função de pagamento no cartão.');
          throw er;
        });
      }
      if (!v.contaId) return Promise.reject(new Error('FIN_ACCOUNT_INVALID'));
      if (!v.formaId) return Promise.reject(new Error('FIN_METHOD_INVALID'));
      if (!v.arq) return Promise.reject(new Error('FIN_EVIDENCE_REQUIRED'));
      return enviarComprovante(v.arq).then(function (ev) {
        return rpc('v39_fin_expense_pay', C({ p_id: id, p: { parcelaId: v.parcelaId || null, data: v.data, valor: v.valor, contaId: v.contaId, formaId: v.formaId, comprovanteId: ev, obs: v.obs || null, chave: v._chave || uuid() } }));
      }).then(function () { return 'Pagamento registrado.'; });
    });
  }
  var CORR = [];
  function blocoCorr() {
    if (!CORR.length) return '';
    return '<h2 class="g-section-title">Correções de valor de entradas · aguardando aprovação (' + CORR.length + ')</h2><div class="g-card lp">' + CORR.map(function (c) {
      var a = [];
      if (!c.meu && pode('financial.expenses.approve')) { a.push(bt('aprovarCorr', c.id, 'Aprovar')); if (pode('financial.expenses.reject')) a.push(bt('recusarCorr', c.id, 'Recusar', 'red')); }
      if (c.meu) a.push(bt('cancCorr', c.id, 'Cancelar', 'red'));
      return '<div class="row g2f-mv"><span class="g2f-ri amb">' + ic('pencil') + '</span><div class="info"><div class="nm">' + esc(c.descricao) + '</div>' +
        '<div class="sb">' + esc('de ' + brl(c.valorAtual) + ' para ' + brl(c.valorNovo) + ' · lançamento de ' + dataBR(c.data)) + '</div><div class="sb">Motivo: ' + esc(c.motivo) + '</div></div>' +
        '<div class="g2f-amt"><span>' + brl(c.valorNovo) + '</span>' + pill('aguardando aprovação', 'amarelo') + '</div>' + (a.length ? '<div class="g2f-acts g2f-noprint">' + a.join('') + '</div>' : '') + '</div>';
    }).join('') + '</div><div class="g2f-note">Ao aprovar, o lançamento original é estornado e um novo é criado com o valor corrigido. Quem pediu a correção não decide.</div>';
  }
  function formCorrDesp(id) {
    var e = despesa(id); if (!e) return;
    var pl = PLANOS[id], naFatura = !!(e.noCartao || (pl && pl.lancada));
    var nPag = (e.pagamentos || []).filter(function (p) { return p.status === 'posted'; }).length, nCart = naFatura ? Math.max(1, (pl && pl.parcelas) || 1) : 0;
    var cronE = (e.cronograma || []).filter(function (x) { return x.status !== 'cancelled'; });
    var mudou = function (v) { return Math.abs(num(v.valor) - num(e.valor)) > 0.004; };
    function genCron(v) { return genParcelas({ total: v.valor, parcelas: Math.max(0, Math.min(36, parseInt(v.nParc, 10) || 0)), primeiroVencimento: v.vencimento }); }
    var campos = [
      { k: 'descricao', l: 'Descrição', v: e.descricao, req: true },
      { k: 'categoriaId', l: 'Conta contábil', t: 'select', o: opCats('expense'), v: e.categoriaId, req: true, h: 'A conta contábil da despesa vale também para o pagamento (saída).' }, avisoSemCodigo(),
      { k: 'valor', l: 'Valor', t: 'money', v: e.valor, req: true, h: 'Se o valor mudar (para mais ou para menos), a despesa volta para aprovação.' },
      { t: 'preview', deps: ['valor'], gen: function (v) {
        if (!mudou(v)) return (nPag || nCart) ? 'Sem mudar o valor, descrição e categoria também são atualizadas no Livro dos meses abertos.' : '';
        var m = '<b>O valor mudou: a despesa volta para aprovação de outro usuário.</b>';
        if (nPag) m += '<br>' + nPag + ' pagamento(s) será(ão) estornado(s) no Livro (o estorno entra na data de hoje).';
        if (nCart) m += '<br>A compra no cartão (' + nCart + ' parcela(s)) será desfeita e estornada. Depois de aprovada, lance na fatura de novo.';
        return m;
      } },
      { k: 'fornecedorId', l: 'Fornecedor / beneficiário', t: 'select', o: opFornec(), v: e.fornecedorId, vazio: '— nenhum —' },
      { k: 'vencimento', l: 'Vencimento', t: 'date', v: e.vencimento ? String(e.vencimento).slice(0, 10) : '' },
      { k: 'competencia', l: 'Competência (mês de referência)', t: 'date', v: e.competencia ? String(e.competencia).slice(0, 10) : '' },
      { k: 'nParc', l: 'Número de parcelas por vencimento', t: 'number', v: cronE.length || 1, vis: function (v) { return cronE.length > 0 && mudou(v); }, h: 'O valor mudou: informe o novo cronograma de parcelas.' },
      { k: 'cron', l: 'Datas e valores das parcelas', t: 'parcelas', deps: ['valor', 'nParc', 'vencimento'], gen: genCron, vis: function (v) { return cronE.length > 0 && mudou(v) && (parseInt(v.nParc, 10) || 1) > 1; }, h: 'A soma das parcelas precisa ser igual ao valor da despesa.' },
      { k: 'arq', l: 'Trocar/anexar comprovante', t: 'file' },
      { k: 'obs', l: 'Observação', t: 'textarea', v: e.obs },
      { k: 'm', l: 'Motivo da correção', t: 'textarea', req: true, h: 'Fica registrado no histórico (mínimo 5 letras).' }
    ];
    form('Corrigir despesa · ' + e.descricao, campos, 'Salvar correção', function (v) {
      var cron = null;
      if (cronE.length && mudou(v)) {
        var nP = Math.max(1, Math.min(36, parseInt(v.nParc, 10) || 1)), ed = v.cron || [];
        if (nP === 1) ed = [{ venc: v.vencimento, valor: arr2(v.valor) }];
        if (!ed.length || ed.length !== nP || ed.some(function (p) { return !p.venc || !(p.valor > 0); })) return Promise.reject(new Error('FIN_SCHEDULE_INVALID'));
        if (Math.abs(arr2(ed.reduce(function (t, p) { return t + p.valor; }, 0)) - num(v.valor)) > 0.01) return Promise.reject(new Error('FIN_SCHEDULE_SUM'));
        cron = ed.map(function (p) { return { venc: p.venc, valor: p.valor }; });
      }
      return enviarComprovante(v.arq).then(function (ev) {
        var p = { descricao: v.descricao, categoriaId: v.categoriaId, valor: v.valor, fornecedorId: v.fornecedorId || null, vencimento: v.vencimento || null, competencia: v.competencia || null,
          obs: v.obs || null, comprovanteId: ev, motivo: v.m };
        if (cron) p.cronograma = cron;
        return rpc('v39_fin_expense_correct', C({ p_id: id, p: p }));
      }).then(function (r) {
        if (!(r && r.aprovacao)) return 'Despesa corrigida.';
        return 'Correção registrada: a despesa voltou para aprovação.' + (r.pagamentosEstornados ? ' ' + r.pagamentosEstornados + ' pagamento(s) estornado(s).' : '') + (r.comprasCartaoDesfeitas ? ' Compra no cartão desfeita e estornada.' : '');
      });
    });
  }
  function tPagar() {
    return carregarAPagar().then(function () {
      var L = despesasPrevistas(null), tot = somaPag(L), venc = L.filter(function (x) { return x.vencida; }), totV = somaPag(venc);
      var h = (APAGAR_ERRO ? '<div class="g-alert g-alert--warning">' + esc(APAGAR_ERRO) + ' Parcelas e faturas podem estar faltando na lista.</div>' : '') +
        '<div class="stats">' + stat('Total a pagar', brl(tot), 'out', 'cash', 'g2f-neg', L.length + ' item(ns)') +
        stat('Vencidas', brl(totV), venc.length ? 'out' : 'in', 'clock', venc.length ? 'g2f-neg' : 'g2f-pos', venc.length + ' item(ns)') + '</div>';
      if (!L.length) return corpo(h + '<div class="g-card"><div class="g-empty">Nada a pagar no momento.</div></div>');
      var meses = [], por = {};
      L.forEach(function (x) { var k = x.vencimento ? x.vencimento.slice(0, 7) : '9999-99'; if (!por[k]) { por[k] = []; meses.push(k); } por[k].push(x); });
      meses.sort();
      h += meses.map(function (k) {
        var l = por[k], t = somaPag(l), rot = k === '9999-99' ? 'Sem vencimento' : ymRot(k);
        return '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>' + rot + '</span><span class="g2f-mut">' + brl(t) + '</span></h2><div class="g-card lp">' + l.map(linhaPagar).join('') + '</div>';
      }).join('') + '<div class="g2f-note">Despesas aprovadas, parcelas, faturas de cartão em aberto e compras no cartão ainda não lançadas ("prevista"), por vencimento. A compra no cartão já é a despesa; pagar a fatura só liquida.</div>';
      corpo(h);
    });
  }
  function formRec(r) {
    r = r || {};
    form(r.id ? 'Editar conta fixa' : 'Nova conta fixa', [
      { k: 'nome', l: 'Nome', v: r.nome, req: true }, { k: 'categoriaId', l: 'Conta contábil', t: 'select', o: opCats('expense'), v: r.categoriaId, req: true }, avisoSemCodigo(),
      { k: 'fornecedorId', l: 'Fornecedor', t: 'select', o: opFornec(), v: r.fornecedorId, vazio: '— nenhum —' }, { k: 'valor', l: 'Valor padrão', t: 'money', v: r.valor, req: true },
      { k: 'tipo', l: 'Periodicidade', t: 'select', o: [['monthly', 'Mensal'], ['quarterly', 'Trimestral'], ['semiannual', 'Semestral'], ['annual', 'Anual']], v: r.tipo || 'monthly', vazio: false },
      { k: 'inicio', l: 'Primeiro vencimento', t: 'date', v: r.inicio ? String(r.inicio).slice(0, 10) : '', req: !r.id },
      { k: 'fim', l: 'Termina em (opcional)', t: 'date', v: r.fim ? String(r.fim).slice(0, 10) : '' },
      { k: 'status', l: 'Situação', t: 'select', o: [['active', 'Ativa'], ['paused', 'Pausada']], v: r.status || 'active', vazio: false }, { k: 'obs', l: 'Observação', t: 'textarea', v: r.obs }
    ], 'Salvar', function (v) {
      return rpc('v39_fin_recurrence_save', C({ p_id: r.id || null, p: { nome: v.nome, categoriaId: v.categoriaId, fornecedorId: v.fornecedorId || null, valor: v.valor, tipo: v.tipo, inicio: v.inicio || r.inicio, fim: v.fim || null, status: v.status, obs: v.obs || null } })).then(function () { return 'Conta fixa salva.'; });
    });
  }

  /* ───────────── TRANSFERÊNCIAS E CARTÕES ───────────── */
/* ───────────── CARTÕES: fatura do mês, total no cartão e detalhe da fatura (mês = mês do vencimento) ───────────── */
function itensAbertos(f) {
    return (f.itens || []).filter(function (i) { return i.id; }).map(function (i) {
      return { id: i.id, tipo: i.tipo, data: String(i.data || '').slice(0, 10), desc: i.descricao, parc: i.parcela && i.parcela !== '1/1' ? i.parcela : '', valor: num(i.valor), pago: num(i.pago), resta: arr2(num(i.valor) - num(i.pago)) };
    }).filter(function (i) { return i.resta > 0.004; });
  }
  function itensComId(f) { var l = f.itens || []; return l.length > 0 && l.every(function (i) { return !!i.id; }); }
  function catJuros() {
    return ((S.cat && S.cat.categorias) || []).filter(function (c) { return c.ativa && !c.grupo && c.natureza === 'expense' && norm(c.nome).replace(/\s+/g, ' ').trim() === 'juros e encargos do cartao'; })[0] || null;
  }
  // fatura que recebe o saldo: a do mês seguinte (mesma regra do servidor)
  function proximaFatura(f) {
    var k = cartao(f.cartaoId), nk = ymAdd(f.ano + '-' + pad(f.mes), 1), ny = +nk.slice(0, 4), nm = +nk.slice(5, 7);
    var ex = FATS.filter(function (x) { return x.cartaoId === f.cartaoId && +x.ano === ny && +x.mes === nm && x.status !== 'cancelled'; })[0] || null;
    return { ano: ny, mes: nm, rot: pad(nm) + '/' + ny, venc: ex ? String(ex.vencimento).slice(0, 10) : dueISO(k, ny, nm), existe: !!ex, status: ex ? ex.status : 'open' };
  }
  function formPagarFatura(f) {
    var itens = itensAbertos(f), imp = impDoMes(f.cartaoId, f.ano, f.mes), ct = (achar(S.cat.cartoes, f.cartaoId) || {}).contaId || '', aberto = arr2(num(f.aberto)), venc = String(f.vencimento || '').slice(0, 10);
    var somaSel = function (v) { var sel = v.itens || []; return arr2(itens.reduce(function (t, i) { return t + (sel.indexOf(i.id) >= 0 ? i.resta : 0); }, 0)); };
    var parcial = function (v) { return num(v.valor) > 0 && arr2(aberto - num(v.valor)) > 0.004; };
    var campos = [
      { t: 'info', l: 'Em aberto: ' + brl(aberto) + ' · vence ' + dataBR(venc) + '. Marque os itens que está pagando. Pagar a fatura não cria despesa nova (as compras já são as despesas).' +
        (imp ? ' <b>Fatura do banco: ' + esc(brl(imp.total)) + '.</b>' + (Math.abs(ladoSistema(f, imp).dif) >= 0.01 ? ' Há diferença de ' + esc(brl(ladoSistema(f, imp).dif)) + ' entre o banco e o sistema: confira antes de pagar.' : ' Confere com o sistema.') : '') },
      { k: 'itens', l: 'Itens a pagar', t: 'checks', o: itens.map(function (i) { return [i.id, (i.tipo === 'saldo_anterior' ? i.desc : dataBR(i.data) + ' · ' + i.desc + (i.parc ? ' · parcela ' + i.parc : '')) + ' · ' + brl(i.resta) + (i.pago > 0 ? ' (de ' + brl(i.valor) + ')' : '')]; }) },
      { k: 'data', l: 'Data do pagamento', t: 'date', v: hoje(), req: true },
      { k: 'valor', l: 'Valor pago', t: 'money', v: aberto, req: true, fill: { dep: 'itens', sempre: true, fn: function (v) { return Math.min(somaSel(v), aberto); } },
        h: 'Vem da soma dos itens marcados. Reduza o valor para pagar só uma parte.' },
      { t: 'preview', deps: ['data', 'valor', 'itens', 'juros'], gen: function (v) {
        var out = [], val = num(v.valor), resto = arr2(aberto - val);
        if (v.data && venc && v.data < venc) out.push('<b>Atenção:</b> esta fatura vence em ' + dataBR(venc) + ' e a data do pagamento (' + dataBR(v.data) + ') é anterior. Confirme se foi isso mesmo.');
        if (val > 0 && resto > 0.004) {
          var pr = proximaFatura(f);
          out.push('<b>Pagamento parcial:</b> restam ' + brl(resto) + ', que passam para a fatura de ' + pr.rot + (pr.venc ? ' (vence ' + dataBR(pr.venc) + ')' : '') + ' como "saldo anterior".');
          if (pr.existe && pr.status !== 'open') out.push('<b>Não dá:</b> a fatura seguinte (' + pr.rot + ') já foi fechada ou paga. Pague o valor total.');
          if (num(v.juros) > 0) out.push('Juros de ' + brl(v.juros) + ' entram como despesa na fatura de ' + pr.rot + '.' + (catJuros() ? '' : ' <b>Cadastre antes a categoria de despesa "Juros e encargos do cartão" em Cadastros.</b>'));
        }
        return out.join('<br>');
      } },
      { k: 'juros', l: 'Juros e encargos para a próxima fatura (valor total)', t: 'money', vis: parcial, h: 'Opcional, até 20% do saldo que passa para a próxima fatura. Os juros viram uma despesa que outra pessoa precisa aprovar.' },
      { k: 'contaId', l: 'Conta', t: 'select', o: opContas(true), v: ct, req: true }, { k: 'formaId', l: 'Forma', t: 'select', o: opFormas(true), req: true },
      { k: 'arq', l: 'Comprovante', t: 'file', req: true }, { k: 'obs', l: 'Observação', t: 'textarea' }
    ];
    form('Pagar fatura ' + f.cartao + ' · vence ' + dataBR(venc), campos, 'Pagar', function (x) {
      var ids = x.itens || [], val = arr2(num(x.valor));
      if (!ids.length) return Promise.reject(new Error('Marque ao menos um item da fatura.'));
      if (!(val > 0)) return Promise.reject(new Error('FIN_AMOUNT_INVALID'));
      if (val > aberto + 0.004) return Promise.reject(new Error('O valor é maior que o saldo em aberto da fatura: ' + brl(aberto) + '.'));
      if (val > somaSel(x) + 0.004) return Promise.reject(new Error('O valor é maior que o total dos itens marcados: ' + brl(somaSel(x)) + '. Marque mais itens ou reduza o valor.'));
      var resto = arr2(aberto - val), jr = resto > 0.004 ? arr2(num(x.juros)) : 0, pr = proximaFatura(f);
      if (resto > 0.004 && pr.existe && pr.status !== 'open') return Promise.reject(new Error('FIN_NEXT_STATEMENT_CLOSED'));
      if (jr > 0 && !catJuros()) return Promise.reject(new Error('FIN_INTEREST_CATEGORY'));
      return enviarComprovante(x.arq).then(function (ev2) {
        var p = { data: x.data, valor: val, itens: ids, contaId: x.contaId, formaId: x.formaId, comprovanteId: ev2, obs: x.obs || null, chave: x._chave || uuid() };
        if (jr > 0) { p.juros = jr; p.categoriaJurosId = catJuros().id; }
        return rpc('v39_fin_card_statement_pay', C({ p_statement_id: f.id, p: p }));
      }).then(function (r) {
        var tr = num(r && r.transferido);
        if (tr > 0) return 'Fatura paga em parte. ' + brl(tr) + ' passou para a fatura de ' + pr.rot + ' como saldo anterior.' + (jr > 0 ? ' Juros de ' + brl(jr) + ': despesa criada aguardando aprovação.' : '');
        return 'Fatura paga.';
      });
    });
  }
  function estornarFatura(i) {
    var f = FATS[i]; if (!f) return;
    rpc('v39_fin_card_statement_payments', C({ p_statement_id: f.id })).then(function (l) {
      l = Array.isArray(l) ? l : [];
      if (!l.length) return toast('Esta fatura não tem pagamento para estornar.');
      form('Estornar pagamento · ' + f.cartao + ' · vence ' + dataBR(f.vencimento), [
        { t: 'info', l: 'O valor volta ao caixa e a fatura volta a ficar em aberto. Se parte dela passou para a fatura seguinte (saldo anterior e juros), isso também é desfeito. Se a fatura seguinte já foi paga, estorne antes o pagamento dela.' },
        { k: 'pagId', l: 'Pagamento', t: 'select', o: l.map(function (p) { return [p.id, dataBR(p.data) + ' · ' + brl(p.valor) + (num(p.transferido) > 0 ? ' · ' + brl(p.transferido) + ' passou para a fatura seguinte' : '')]; }), v: l[l.length - 1].id, vazio: false, req: true },
        { k: 'm', l: 'Motivo', t: 'textarea', req: true, h: 'Fica registrado no histórico (mínimo 5 letras).' }
      ], 'Estornar pagamento', function (x) {
        return rpc('v39_fin_card_payment_reverse', C({ p_payment_id: x.pagId, p_reason: x.m })).then(function () { return 'Pagamento da fatura estornado.'; });
      });
    }).catch(function (e) { console.warn('[2Gather][fin]', e); toast(traduz(e)); });
  }
  function mapaCartao(k) {
    var m = {};
    FATS.forEach(function (st) { if (st.cartaoId !== k.id || st.status === 'cancelled') return; var q = ym(st.vencimento); (m[q] = m[q] || { s: null, pv: [] }).s = st; });
    PREV.forEach(function (p) { if (p.cartaoId !== k.id || !p.vencimento) return; var q = ym(p.vencimento); (m[q] = m[q] || { s: null, pv: [] }).pv.push(p); });
    return m;
  }
  function resumoMes(g) {
    var compras = g.s ? num(g.s.compras) : 0, prev = somaPrev(g.pv);
    return { compras: compras, prev: prev, total: arr2(compras + prev), pago: g.s ? num(g.s.pago) : 0, aberto: g.s ? num(g.s.aberto) : 0 };
  }
  function pillFatura(g) { return g.s ? pill((ROT.fat[g.s.status] || g.s.status).toLowerCase(), g.s.status === 'paid' ? 'verde' : 'amarelo') : pill('prevista', 'amarelo'); }
  function mesInicialCartao(k) {
    var m = mapaCartao(k), cur = ym(hoje()), ks = Object.keys(m).sort();
    if (m[cur]) return cur;
    var fut = ks.filter(function (q) { return q > cur; }); if (fut.length) return fut[0];
    return ks.length ? ks[ks.length - 1] : cur;
  }
    function linhaCartao(k) {
      var m = mapaCartao(k), cur = ym(hoje()), ks = Object.keys(m).sort(), q = m[cur] ? cur : (ks.filter(function (z) { return z > cur; })[0] || ''), g = q ? m[q] : null, r = g ? resumoMes(g) : null;
      /* FIN-ALL-21: saldo atual e futuro da fatura (mesmas fontes da tela: faturas lançadas + compras previstas; mês = mês do vencimento) */
      var lanc = 0, prevT = 0, ant = 0, atual = 0, fut = 0, futMes = [];
      ks.forEach(function (z) {
        var rr = resumoMes(m[z]), s = m[z].s, ab = arr2((s && s.status !== 'paid' ? rr.aberto : 0) + rr.prev);
        if (s && s.status !== 'paid') lanc += rr.aberto;
        prevT += rr.prev;
        if (z < cur) ant += ab;
        else if (z === q) atual += ab;
        else if (z > q && ab > 0.004) { fut += ab; futMes.push(MES3[+z.slice(5, 7) - 1] + '/' + z.slice(2, 4) + ' ' + brl(ab)); }
      });
      lanc = arr2(lanc); prevT = arr2(prevT); ant = arr2(ant); atual = arr2(atual); fut = arr2(fut);
      var venc = g ? (g.s ? g.s.vencimento : (g.pv[0] && g.pv[0].vencimento) || '') : '';
      var l1 = g ? esc((q === cur ? 'Fatura de ' : 'Próxima fatura · ') + MESES[+q.slice(5, 7) - 1].toLowerCase()) + ': <b>' + brl(r.total) + '</b>' + (venc ? ' · vence ' + esc(dataBR(venc)) : '') + ' ' + pillFatura(g) + (r.prev > 0 ? ' <span class="g2f-mut">inclui ' + brl(r.prev) + ' previsto</span>' : '')
        : esc('Sem fatura em ' + MESES[+cur.slice(5, 7) - 1].toLowerCase());
      var l2 = 'Saldo atual da fatura: <b>' + brl(atual) + '</b> <span class="g2f-mut">' + (atual > 0.004 ? 'a pagar' : 'nada em aberto') + '</span>' +
        (ant > 0.004 ? ' · <span class="g2f-neg">anteriores em aberto: <b>' + brl(ant) + '</b></span>' : '');
      var l3 = 'Saldo futuro: <b>' + brl(fut) + '</b>' + (futMes.length ? ' <span class="g2f-mut">(' + esc(futMes.slice(0, 4).join(' · ')) + (futMes.length > 4 ? ' · +' + (futMes.length - 4) + ' mês(es)' : '') + ')</span>' : ' <span class="g2f-mut">(nenhuma fatura futura)</span>');
      var l4 = 'Total no cartão: <b>' + brl(arr2(lanc + prevT)) + '</b> <span class="g2f-mut">(' + brl(lanc) + ' lançado' + (prevT > 0 ? ' + ' + brl(prevT) + ' previsto' : '') + ')</span>';
      return '<div class="row g2f-mv"><span class="g2f-ri pri">' + ic('card') + '</span><div class="info"><div class="nm">' + esc(k.nome) + ' •' + esc(k.final) + (k.status !== 'active' ? ' ' + pill('inativo', 'cinza') : '') + '</div>' +
        '<div class="sb">' + esc((k.banco || '') + ' · fecha dia ' + k.fechamento + ' · vence dia ' + k.vencimento) + '</div><div class="sb">' + l1 + '</div><div class="sb">' + l2 + '</div><div class="sb">' + l3 + '</div><div class="sb">' + l4 + '</div></div>' +
        '<div class="g2f-acts">' + bt('detCartao', k.id, 'Detalhar fatura') + (pode('financial.cards.manage') ? bt('editCartao', k.id, 'Editar', 'sec') : '') + '</div></div>';
    }
  function htmlDetCartao(k) {
    var d = S.cartDet, g = mapaCartao(k)[d.ym] || { s: null, pv: [] }, st = g.s, r = resumoMes(g), cur = ym(hoje()), podeP = tes() && pode('financial.expenses.pay'), itens = [];
    if (st) (st.itens || []).forEach(function (i) { itens.push({ data: String(i.data || '').slice(0, 10), desc: i.descricao, parc: i.parcela && i.parcela !== '1/1' ? i.parcela : '', valor: num(i.valor), prev: false, tipo: i.tipo, pago: num(i.pago) }); });
    g.pv.forEach(function (p) { itens.push({ data: p.compra, desc: p.descricao, parc: p.parcela, valor: p.valor, prev: true, p: p }); });
    itens.sort(function (a, b) { return a.data < b.data ? -1 : a.data > b.data ? 1 : String(a.desc).localeCompare(String(b.desc), 'pt-BR'); });
    var venc = st ? st.vencimento : (g.pv[0] && g.pv[0].vencimento) || '';
    var h = '<div class="g2f-tool g2f-noprint">' + btn('detVoltar', 'Cartões', 'chevl', 'g2f-soft') + '</div>' +
      '<h2 class="g-section-title">' + esc(k.nome) + ' •' + esc(k.final) + ' · fecha dia ' + esc(k.fechamento) + ' · vence dia ' + esc(k.vencimento) + '</h2>' +
      '<div class="g2f-per g2f-noprint"><button type="button" data-a="detMes" data-v="-1" aria-label="Mês anterior">' + ic('chevl') + '</button><b>' + esc(ymRot(d.ym)) + '</b>' +
      (d.ym === cur ? '' : '<button type="button" class="g2f-hoje" data-a="detHoje">Hoje</button>') + '<button type="button" data-a="detMes" data-v="1" aria-label="Próximo mês">' + ic('chevr') + '</button></div>' +
      '<div class="stats">' + stat('Total da fatura', brl(r.total), 'pri', 'card', '', venc ? 'vence ' + esc(dataBR(venc)) : 'sem lançamentos') +
      stat('Já pago', brl(r.pago), 'in', 'down', 'g2f-pos', st ? esc((ROT.fat[st.status] || st.status).toLowerCase()) : 'fatura ainda não criada') +
      stat('Em aberto', brl(arr2(r.aberto + r.prev)), 'amb', 'clock', '', r.prev > 0 ? 'inclui ' + brl(r.prev) + ' previsto' : 'lançado') + '</div>';
    h += itens.length ? '<div class="g-card lp">' + itens.map(function (i) {
      var a = i.prev && podeP ? '<div class="g2f-acts g2f-noprint">' + bt('pagarDesp', i.p.despesaId, 'Lançar na fatura') + '</div>' : '';
      return '<div class="row g2f-mv"><span class="g2f-ri ' + (i.prev ? 'amb' : 'pri') + '">' + ic(i.prev ? 'clock' : 'receipt') + '</span><div class="info"><div class="nm">' + esc(i.desc) + (i.parc ? ' · parcela ' + esc(i.parc) : '') + '</div>' +
        '<div class="sb">' + esc((i.tipo === 'saldo_anterior' ? 'saldo que passou da fatura anterior' : 'compra de ' + dataBR(i.data)) + (i.pago > 0 ? ' · pago ' + brl(i.pago) : '')) + '</div></div><div class="g2f-amt"><span>' + brl(i.valor) + '</span>' +
          (i.prev ? pill('prevista', 'amarelo') : (i.pago > 0.004 ? (i.pago >= i.valor - 0.004 ? pill('pago', 'verde') : pill('pago em parte', 'amarelo')) : '')) + '</div>' + a + '</div>';
    }).join('') + '</div>' : '<div class="g-card"><div class="g-empty">Nenhuma compra nesta fatura.</div></div>';
    { var bs = '';
      if (st && num(st.aberto) > 0 && st.status !== 'paid' && podeP) bs += btn('pagarFatura', 'Pagar fatura', 'cash', '', String(FATS.indexOf(st)));
      if (st && num(st.pago) > 0 && tes() && pode('financial.expenses.reverse')) bs += btn('estFatura', 'Estornar pagamento', 'undo', 'g2f-soft', String(FATS.indexOf(st)));
      if (bs) h += '<div class="g2f-tool g2f-noprint">' + bs + '</div>'; }
    if (st && num(st.transferido) > 0) h += '<div class="g2f-note">' + esc(brl(st.transferido)) + ' desta fatura não foi pago e passou para a fatura seguinte como "saldo anterior".</div>';
    if (st && num(st.saldoAnterior) > 0) h += '<div class="g2f-note">Inclui ' + esc(brl(st.saldoAnterior)) + ' de saldo anterior, que veio da fatura que veio antes.</div>';
    h += '<div class="g2f-note">O mês da fatura é o mês do vencimento. A data de cada compra no Livro não muda: o dinheiro só sai quando a fatura é paga. Compras "previstas" (despesas aprovadas ainda não lançadas) entram na fatura quando a Tesouraria lançar.' +
      (PREV.pendentes ? ' ' + PREV.pendentes + ' despesa(s) no cartão aguardando aprovação não entram nesta soma.' : '') + '</div>';
    return h;
  }
  function tTransf() {
    var errDesp = false;
    var vb = pode('financial.book.view'), verDesp = vb || pode('financial.expenses.view');
    var ps = [vb ? rpc('v39_fin_transfers', C({ p_year: S.ano, p_month: S.mes })) : Promise.resolve([]), vb ? rpc('v39_fin_card_statements', C({})) : Promise.resolve([]),
      carregarPlanos(), carregarFaturasImp(), verDesp ? rpc('v39_fin_expenses', C({ p_filter: 'abertas' })).catch(function () { errDesp = true; return []; }) : Promise.resolve([])];
    return Promise.all(ps).then(function (r) {
      var T = r[0] || []; FATS = r[1] || []; DESP_AB = r[4] || []; PREV = parcelasPrevistas(); var h = errDesp ? aviso('<b>Não foi possível carregar as despesas em aberto.</b> As parcelas previstas no cartão podem estar faltando. Atualize a tela.') : '';
      if (S.cartDet) { var kd0 = cartao(S.cartDet.id); if (kd0) return corpo(htmlDetCartao(kd0)); S.cartDet = null; }
      if (pode('financial.transfers.manage')) {
        h += '<div class="g2f-tool g2f-noprint">' + (tes() ? btn('novaTransf', 'Transferir', 'swap') : '') + '</div><h2 class="g-section-title">Transferências</h2><div class="g-card lp">' + (T.length ? T.map(function (t) {
          return '<div class="row g2f-mv"><span class="g2f-ri">' + ic('swap') + '</span><div class="info"><div class="nm">' + esc(t.origem) + ' → ' + esc(t.destino) + '</div><div class="sb">' + esc(dataBR(t.data) + (t.descricao ? ' · ' + t.descricao : '')) + '</div></div>' +
            '<div class="g2f-amt"><span>' + brl(t.valor) + '</span>' + pill((ROT.movSt[t.status] || t.status).toLowerCase(), 'cinza') + '</div>' +
            (((t.status === 'posted' || t.status === 'reconciled') && tes()) ? '<div class="g2f-acts">' + bt('estTransf', t.id, 'Estornar', 'red') + '</div>' : '') + '</div>';
        }).join('') : '<div class="g-empty">Nenhuma transferência em ' + MESES[S.mes - 1] + '.</div>') + '</div><div class="g2f-note">Transferir não é entrada nem saída: tira de uma conta e põe na outra (ex.: depósito do caixa no banco).</div>';
      }
      var K = (S.cat && S.cat.cartoes) || [];
      if (pode('financial.cards.manage') || FATS.length || K.length) {
        h += '<h2 class="g-section-title">Cartões de crédito</h2><div class="g2f-tool g2f-noprint">' + (pode('financial.cards.manage') ? btn('novoCartao', 'Cartão', 'plus', 'g2f-soft') : '') +
          (pode('financial.cards.manage') && K.length ? btn('importFatura', 'Importar fatura', 'dl') : '') + '</div><div class="g-card lp">' + (K.length ? K.map(function (k) {
          return linhaCartao(k);
        }).join('') : '<div class="g-empty">Nenhum cartão.</div>') + '</div>';
        if (CARTSQL === false && pode('financial.expenses.create')) h += '<div class="g-alert g-alert--warning">Para ligar despesas ao cartão e importar faturas, rode o <b>v39_cartoes_c3.sql</b> no Supabase.</div>';
        var pv = previstasCartao(DESP_AB);
        if (pv.length) {
          h += '<h2 class="g-section-title" style="display:flex;justify-content:space-between;align-items:center"><span>Despesas no cartão · previstas na fatura</span><span class="g2f-mut">' + brl(arr2(pv.reduce(function (s, x) { return s + num(x.e.aprovado || x.e.valor); }, 0))) + '</span></h2><div class="g-card lp">' + pv.map(function (x) {
            var e = x.e, pl = x.pl, a = [];
            if ((e.status === 'approved' || e.status === 'partially_paid') && tes() && pode('financial.expenses.pay')) a.push(bt('pagarDesp', e.id, 'Lançar na fatura'));
            return '<div class="row g2f-mv"><span class="g2f-ri amb">' + ic('card') + '</span><div class="info"><div class="nm">' + esc(e.descricao) + '</div><div class="sb">' +
              esc(cartaoNome(pl.cartaoId) + ' · compra ' + dataBR(pl.data) + ' · ' + (pl.parcelas > 1 ? pl.parcelas + 'x' : 'à vista') + ' · entra na fatura ' + pad(mesRef(x.k, x.f).mes) + '/' + mesRef(x.k, x.f).ano + ' · ' + (ROT.desp[e.status] || e.status).toLowerCase()) + '</div></div>' +
              '<div class="g2f-amt"><span>' + brl(e.aprovado || e.valor) + '</span>' + pill('prevista', 'amarelo') + '</div>' + (a.length ? '<div class="g2f-acts g2f-noprint">' + a.join('') + '</div>' : '') + '</div>';
          }).join('') + '</div><div class="g2f-note">Despesas marcadas como cartão de crédito em Despesas. Depois de aprovadas, a Tesouraria lança na fatura e a compra passa a valer como despesa. Aprovar não paga nada.</div>';
        }
        h += '<h2 class="g-section-title">Faturas</h2><div class="g-card lp">' + (FATS.length ? FATS.map(function (s, i) {
          var imp = impDoMes(s.cartaoId, s.ano, s.mes), dif = ladoSistema(s, imp).dif;
          return '<div class="row g2f-mv"><span class="g2f-ri amb">' + ic('receipt') + '</span><div class="info"><div class="nm">' + esc(s.cartao) + ' · ' + pad(s.mes) + '/' + s.ano + '</div><div class="sb">' + esc('vence ' + dataBR(s.vencimento) + ' · compras ' + brl(s.compras) + ' · pago ' + brl(s.pago)) + '</div>' +
            (imp ? '<div class="sb ' + (Math.abs(dif) < 0.01 ? 'g2f-pos' : 'g2f-neg') + '">Fatura do banco ' + esc(brl(imp.total)) + (Math.abs(dif) < 0.01 ? ' · confere ✓' : ' · diferença ' + esc(brl(dif))) + '</div>' : '') + '</div>' +
            '<div class="g2f-amt"><span>' + brl(s.aberto) + '</span>' + pill((ROT.fat[s.status] || s.status).toLowerCase(), s.status === 'paid' ? 'verde' : 'amarelo') + '</div>' +
            '<div class="g2f-acts">' + bt('verFatura', i, 'Itens', 'sec') + (tes() && pode('financial.expenses.pay') && num(s.aberto) > 0 && s.status !== 'paid' ? bt('pagarFatura', i, 'Pagar fatura') : '') + '</div></div>';
        }).join('') : '<div class="g-empty">Nenhuma fatura ainda. Elas aparecem quando uma despesa no cartão é lançada, ou importe a fatura do banco.</div>') + '</div><div class="g2f-note">A compra no cartão é a despesa; pagar a fatura só liquida (não duplica a despesa).</div>';
        if (FATIMP.length) h += '<h2 class="g-section-title">Faturas importadas · conferência</h2>' + FATIMP.map(cardFaturaImp).join('');
      }
      corpo(h || '<div class="g-card"><div class="g-empty">Sem acesso a transferências ou cartões.</div></div>');
    });
  }
  function formCartao(k) {
    k = k || {};
    form(k.id ? 'Editar cartão' : 'Novo cartão', [
      { k: 'nome', l: 'Nome do cartão', v: k.nome, req: true }, { k: 'banco', l: 'Banco / emissor', v: k.banco, req: true }, { k: 'final', l: '4 últimos dígitos', v: k.final, req: true },
      { k: 'fechamento', l: 'Dia de fechamento', t: 'number', v: k.fechamento, req: true }, { k: 'vencimento', l: 'Dia de vencimento', t: 'number', v: k.vencimento, req: true },
      { k: 'contaId', l: 'Conta que paga a fatura', t: 'select', o: opContas(true), v: k.contaId, req: true },
      { k: 'responsavelId', l: 'Responsável pelo cartão', t: 'pessoa', v: k.responsavelId || '', h: 'Se vazio, fica você.' },
      { k: 'status', l: 'Situação', t: 'select', o: [['active', 'Ativo'], ['inactive', 'Inativo']], v: k.status || 'active', vazio: false }
    ], 'Salvar', function (v) {
      if (!/^[0-9]{4}$/.test(v.final)) return Promise.reject(new Error('FIN_CARD_INVALID'));
      return rpc('v39_fin_card_save', C({ p_id: k.id || null, p: { nome: v.nome, banco: v.banco, final: v.final, fechamento: parseInt(v.fechamento, 10), vencimento: parseInt(v.vencimento, 10), contaId: v.contaId, responsavelId: v.responsavelId || k.responsavelId || null, status: v.status } })).then(function () { return 'Cartão salvo.'; });
    });
  }

  /* ───────────── CONCILIAÇÃO ───────────── */
  var CONC = null;
  function tConc() {
    var contas = opContas(false);
    if (!S.concConta && contas.length) S.concConta = contas[0][0];
    var h = '<div class="g2f-tool g2f-noprint"><select data-c="concConta" aria-label="Conta" style="flex:1 1 200px">' + contas.map(function (c) { return '<option value="' + esc(c[0]) + '"' + (c[0] === S.concConta ? ' selected' : '') + '>' + esc(c[1]) + '</option>'; }).join('') + '</select>' +
      '<label class="g2f-btn g2f-soft" style="cursor:pointer">' + ic('dl') + 'Importar extrato<input type="file" data-c="extrato" accept=".ofx,.csv,.txt" hidden></label>' + btn('fecharConc', 'Saldo do extrato', 'scale', 'g2f-soft') + '</div>';
    if (!S.concConta) { corpo(h + '<div class="g-card"><div class="g-empty">Cadastre uma conta primeiro.</div></div>'); return Promise.resolve(); }
    return rpc('v39_fin_statement_view', C({ p_account: S.concConta, p_year: S.ano, p_month: S.mes })).then(function (x) {
      CONC = x || {}; var L = CONC.linhas || [], P = CONC.pendentes || [];
      var tem = CONC.sessao && CONC.sessao.saldoExtrato != null, difs = tem ? arr2(num(CONC.sessao.saldoExtrato) - num(CONC.saldoSistema)) : null;
      h += '<div class="stats">' + stat('No sistema', brl(CONC.saldoSistema), 'pri', 'wallet', '', 'fim do mês') + stat('No extrato', tem ? brl(CONC.sessao.saldoExtrato) : '—', 'pri', 'bank') +
        stat('Diferença', difs == null ? '—' : brl(difs), difs ? 'out' : 'in', 'scale', difs ? 'g2f-neg' : 'g2f-pos') + '</div>';
      h += '<h2 class="g-section-title">Linhas do extrato</h2><div class="g-card lp">' + (L.length ? L.map(function (l) {
        var acts = '', sub = dataBR(l.data);
        if (l.status === 'matched') sub += ' · conciliada';
        else if (l.status === 'ignored') acts = bt('ignLinha', l.id, 'Voltar', 'sec');
        else acts = (l.sugestoes || []).map(function (m) { return bt('casar', l.id + '|' + m.id, 'Casar com ' + dataBR(m.data) + ' ' + m.descricao); }).join('') + bt('ignLinha', l.id, 'Ignorar', 'sec');
        if (l.status !== 'matched' && l.status !== 'ignored' && !(l.sugestoes || []).length) sub += ' · sem lançamento igual (±3 dias): lance a entrada/saída e volte aqui';
        return '<div class="row g2f-mv"><span class="g2f-ri ' + (num(l.valor) < 0 ? 'out' : 'in') + '">' + ic(num(l.valor) < 0 ? 'up' : 'down') + '</span><div class="info"><div class="nm">' + esc(l.descricao) + '</div><div class="sb">' + esc(sub) + '</div></div>' +
          '<div class="g2f-amt"><span class="' + (num(l.valor) < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(l.valor) + '</span>' + (l.status === 'matched' ? pill('conciliada', 'verde') : l.status === 'ignored' ? pill('ignorada', 'cinza') : '') + '</div>' +
          (acts ? '<div class="g2f-acts">' + acts + '</div>' : '') + '</div>';
      }).join('') : '<div class="g-empty">Nenhuma linha importada para este mês. Você também pode conciliar manualmente abaixo.</div>') + '</div>';
      h += '<h2 class="g-section-title">Lançamentos do mês nesta conta</h2><div class="g-card lp">' + (P.length ? P.map(function (m) {
        return '<div class="row g2f-mv"><span class="g2f-ri ' + (num(m.valor) < 0 ? 'out' : 'in') + '">' + ic(num(m.valor) < 0 ? 'up' : 'down') + '</span><div class="info"><div class="nm">' + esc(m.descricao) + '</div><div class="sb">' + esc(dataBR(m.data)) + '</div></div>' +
          '<div class="g2f-amt"><span class="' + (num(m.valor) < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(m.valor) + '</span>' + (m.status === 'reconciled' ? pill('conciliado', 'verde') : '') + '</div>' +
          '<div class="g2f-acts">' + (m.status === 'reconciled' ? bt('desconc', m.id, 'Desconciliar', 'sec') : bt('conc', m.id, 'Conciliar')) + '</div></div>';
      }).join('') : '<div class="g-empty">Nenhum lançamento.</div>') + '</div>';
      corpo(h);
    });
  }
  /* CSV-1: leitor de CSV de banco. Respeita aspas, acha as colunas pelo cabeçalho (valor, não saldo) e recusa arquivo ambíguo. */
  function csvCampos(ln, sep) {
    var out = [], cur = '', q = false, i, ch;
    for (i = 0; i < ln.length; i++) {
      ch = ln.charAt(i);
      if (q) { if (ch === '"') { if (ln.charAt(i + 1) === '"') { cur += '"'; i++; } else q = false; } else cur += ch; }
      else if (ch === '"' && !cur.trim()) { q = true; cur = ''; }
      else if (ch === sep) { out.push(cur.trim()); cur = ''; }
      else cur += ch;
    }
    out.push(cur.trim()); return out;
  }
  function csvData(s) {
    s = String(s || '').trim(); var m = s.match(/^(\d{2})\/(\d{2})\/(\d{4})$/);
    return m ? m[3] + '-' + m[2] + '-' + m[1] : (/^\d{4}-\d{2}-\d{2}$/.test(s) ? s : null);
  }
  // aceita 1.234,56 · 1,234.56 · -45,90 · R$ -45,90 · (45,90) · 45,90- · 45,90 D
  function csvNum(s) {
    s = String(s == null ? '' : s).replace(/R\$|\s/g, ''); if (!s) return null;
    var neg = false;
    if (/^\(.*\)$/.test(s)) { neg = true; s = s.slice(1, -1); }
    if (/[dD]$/.test(s)) { neg = true; s = s.slice(0, -1); } else if (/[cC]$/.test(s)) s = s.slice(0, -1);
    if (/-$/.test(s)) { neg = true; s = s.slice(0, -1); }
    if (/^[-+]/.test(s)) { if (s.charAt(0) === '-') neg = true; s = s.slice(1); }
    if (!/^\d[\d.,]*$/.test(s)) return null;
    var p = s.lastIndexOf('.'), v = s.lastIndexOf(',');
    var n = (p >= 0 && v >= 0 && p > v) ? Number(s.replace(/,/g, '')) : lerValor(s);
    if (n == null || !isFinite(n)) return null;
    n = Math.round(n * 100) / 100; return neg ? -Math.abs(n) : n;
  }
  function csvColunas(c) {
    var t = c.map(function (x) { return String(x).toLowerCase().trim(); });
    function acha(rx, nao) { for (var i = 0; i < t.length; i++) if (rx.test(t[i]) && !(nao && nao.test(t[i]))) return i; return -1; }
    var col = { n: c.length, data: acha(/^(data|date|dt\b)/), valor: acha(/^(valor|amount|quantia|value)/, /saldo|balance/),
      cred: acha(/^cr.{0,2}dito/), deb: acha(/^d.{0,2}bito/), dc: acha(/^(d\/c|c\/d|tipo|natureza)/),
      desc: acha(/descri|hist|lan.{0,3}amento|memo|title|estabelecimento|detalhe/, /^data|^valor|^tipo/) };
    return col.data >= 0 && (col.valor >= 0 || (col.cred >= 0 && col.deb >= 0)) ? col : null;
  }
  function lerCsv(txt) {
    var linhas = [], vistos = {}, ignoradas = 0, col = null, erro = '';
    var brutas = String(txt).replace(/^\uFEFF/, '').split(/\r?\n/).filter(function (l) { return l.trim(); });
    function separador(l) { return csvCampos(l, ';').length > 1 ? ';' : (csvCampos(l, '\t').length > 1 ? '\t' : ','); }
    var sep = null, ini = 0, i;
    for (i = 0; i < brutas.length && i < 20; i++) {
      var s0 = separador(brutas[i]), c0 = csvCampos(brutas[i], s0), k = csvColunas(c0);
      if (k) { col = k; sep = s0; ini = i + 1; break; }
    }
    brutas.slice(ini).forEach(function (ln) {
      if (erro) return;
      var sp = sep || separador(ln), c = csvCampos(ln, sp);
      var iData = col ? col.data : 0, iso = csvData(c[iData]); if (!iso) return;
      // vírgula separando campos e vírgula decimal sem aspas: -45,90 vira dois campos
      if (sp === ',' && ln.indexOf('"') < 0 && (col ? c.length > col.n : c.length === 4)) {
        for (var j = col ? 1 : 2; j < c.length - 1; j++) {
          if (/^[-+]?(R\$\s*)?\d{1,3}(\.\d{3})*$|^[-+]?(R\$\s*)?\d+$/.test(c[j]) && /^\d{2}$/.test(c[j + 1])) c.splice(j, 2, c[j] + ',' + c[j + 1]);
        }
      }
      var v = null, desc = '';
      if (col) {
        if (c.length > col.n && c.slice(col.n).some(function (x) { return x !== ''; })) { erro = 'As colunas não batem com o cabeçalho. Exporte com ponto e vírgula (;) ou use OFX.'; return; }
        if (col.valor >= 0) v = csvNum(c[col.valor]);
        else { var cr = csvNum(c[col.cred]), db = csvNum(c[col.deb]); v = cr ? Math.abs(cr) : (db ? -Math.abs(db) : null); }
        if (v != null && col.dc >= 0 && /^(d|d[eé]bito)$/i.test(c[col.dc] || '')) v = -Math.abs(v);
        desc = col.desc >= 0 ? c[col.desc] : c.filter(function (x, n) { return [col.data, col.valor, col.cred, col.deb, col.dc].indexOf(n) < 0; }).join(' ');
      } else {
        while (c.length > 3 && c[c.length - 1] === '') c.pop();
        if (c.length < 3) return;
        if (c.length > 3 && csvNum(c[c.length - 1]) != null && csvNum(c[c.length - 2]) != null) { erro = 'Não dá para saber qual coluna é o valor e qual é o saldo. Use um CSV com cabeçalho (data;descrição;valor) ou OFX.'; return; }
        v = csvNum(c[c.length - 1]); desc = c.slice(1, c.length - 1).join(' ');
      }
      if (v == null) { ignoradas++; return; }
      if (v === 0) return;
      desc = String(desc || '').trim();
      // a chave não depende da posição no arquivo: extratos sobrepostos não duplicam; duas compras iguais no mesmo dia continuam duas
      var base = 'csv|' + iso + '|' + v + '|' + desc.slice(0, 60);
      vistos[base] = (vistos[base] || 0) + 1;
      linhas.push({ fitid: base + '|' + vistos[base], data: iso, valor: v, descricao: desc.slice(0, 300) });
    });
    return erro ? { fonte: 'csv', linhas: [], erro: erro } : { fonte: 'csv', linhas: linhas, ignoradas: ignoradas };
  }
  function lerExtrato(nome, txt) {
    var linhas = [], vistos = {}, ignoradas = 0;
    if (/<STMTTRN>/i.test(txt)) {
      txt.split(/<STMTTRN>/i).slice(1).forEach(function (b) {
        function tag(t) { var m = b.match(new RegExp('<' + t + '>([^<\\r\\n]*)', 'i')); return m ? m[1].trim() : ''; }
        var dt = tag('DTPOSTED'), v = lerOfx(tag('TRNAMT')), id = tag('FITID');
        if (v === 0) return;
        if (!/^\d{8}/.test(dt) || v == null) { ignoradas++; return; }
        // FIN-P7 (A03): sem FITID, duas transações iguais no mesmo dia continuam duas (a 1ª mantém a chave antiga)
        if (!id) { var base = dt + '|' + v + '|' + tag('MEMO'); vistos[base] = (vistos[base] || 0) + 1; id = vistos[base] > 1 ? base + '|' + vistos[base] : base; }
        linhas.push({ fitid: id, data: dt.slice(0, 4) + '-' + dt.slice(4, 6) + '-' + dt.slice(6, 8), valor: v, descricao: (tag('MEMO') || tag('NAME')).slice(0, 300) });
      });
      return { fonte: 'ofx', linhas: linhas, ignoradas: ignoradas };
    }
    return lerCsv(txt);
  }
  function importarExtrato(arq) {
    if (!arq) return;
    if (arq.size > 3 * 1024 * 1024) return toast('Arquivo grande demais (máx. 3 MB).');
    var fr = new FileReader();
    fr.onload = async function () {
      var r = lerExtrato(arq.name, String(fr.result || ''));
      if (r.erro) return toast(r.erro);
      if (!r.linhas.length) return toast('Nenhuma linha reconhecida. Use OFX, ou CSV com data;descrição;valor.');
      if (r.fonte === 'csv') {   // CSV-1: prévia antes de gravar
        var ent = 0, sai = 0; r.linhas.forEach(function (l) { if (l.valor > 0) ent += l.valor; else sai -= l.valor; });
        if (!(await window.__gc.gPergunta('Conferir antes de importar', r.linhas.length + ' linha(s) · entradas ' + brl(ent) + ' · saídas ' + brl(sai) +
          (r.ignoradas ? '\n' + r.ignoradas + ' linha(s) sem valor reconhecido ficaram de fora' : '') + '\n\n' +
          r.linhas.slice(0, 5).map(function (l) { return dataBR(l.data) + '  ' + brl(l.valor) + '  ' + l.descricao.slice(0, 30); }).join('\n'), 'Importar'))) return;
      }
      rpc('v39_fin_statement_import', C({ p_account: S.concConta, p_lines: r.linhas, p_source: r.fonte, p_file: arq.name }))
        .then(function (x) { toast('Extrato: ' + x.novas + ' linha(s) nova(s), ' + x.repetidas + ' repetida(s)' + (r.ignoradas ? ', ' + r.ignoradas + ' não lida(s): confira no arquivo do banco' : '') + '.'); S.cache = null; recarregar(); })
        .catch(function (e) { toast(traduz(e)); });
    };
    fr.onerror = function () { toast('Não foi possível ler o arquivo.'); };
    fr.readAsText(arq, /\.ofx$/i.test(arq.name) ? 'ISO-8859-1' : 'UTF-8');
  }

  /* ───────────── CAMPANHAS E VOTOS ───────────── */
  var FILA = [];
  function compromisso(ref) { var p = String(ref).split('|'), g = CAMPS[+p[0]]; return g ? { g: g, c: (g.compromissos || [])[+p[1]], gi: +p[0], ci: +p[1] } : null; }
  function blocoFila() {
    if (!pode('financial.commitments.communicate')) return '';
    if (!SENT) return '<div class="g-alert g-alert--warning">Para controlar as mensagens da campanha, rode o <b>v39_campanhas_equipe_c2.sql</b> no Supabase.</div>';
    FILA = filaMsgs(); if (!FILA.length) return '';
    var tt = { inicio: 'Início da campanha', venc: 'Vencimento hoje', atraso: 'Parcela atrasada' };
    return '<h2 class="g-section-title">Mensagens para enviar (' + FILA.length + ')</h2>' + (window.G2_AUTO ? G2_AUTO.marca('financeiro_compromisso') : '') + '<div class="g-card lp">' + FILA.map(function (q, i) {
      var g = CAMPS[q.gi], c = g.compromissos[q.ci], url = waLink(foneDe(c), msgTexto(q.tipo, g, c, { n: q.n }));
      return '<div class="row g2f-mv"><span class="g2f-ri ' + (q.tipo === 'atraso' ? 'out' : q.tipo === 'venc' ? 'amb' : 'in') + '">' + ic('chat') + '</span><div class="info"><div class="nm">' + esc(c.pessoa) + '</div>' +
        '<div class="sb">' + esc(tt[q.tipo] + ' · ' + g.nome + (q.tipo === 'atraso' ? ' · há ' + q.dias + ' dia(s)' : '') + (foneDe(c) ? '' : ' · sem telefone')) + '</div></div>' +
        '<div class="g2f-acts">' + (url ? '<a class="g2f-ib t ok"' + (q.tipo === 'venc' ? ' data-g2-man="financeiro_compromisso"' : '') + ' href="' + esc(url) + '" target="_blank" rel="noopener" data-a="msgEnv" data-v="' + i + '">' + ic('send') + '<span>Enviar</span></a>' : '<button type="button" class="g2f-ib t" disabled>sem nº</button>') +
        bt('msgDisp', i, 'Dispensar', 'sec') + '</div></div>';
    }).join('') + '</div><div class="g2f-note">Toque em Enviar: o WhatsApp abre com a mensagem pronta e o envio fica registrado. "Dispensar" tira da fila sem enviar. As mensagens não mostram saldo nem valores em aberto.</div>';
  }
  function linhaPart(g, gi, c, ci) {
    var ac = num(c.acordado), pc = ac > 0 ? Math.min(100, Math.round(num(c.recebido) / ac * 100)) : 0, forma = formaNome(c.formaId), ds = c.datas || [], a = [];
    var aberto = ['active', 'due_soon', 'overdue'].indexOf(c.status) >= 0;
    if (tes() && pode('financial.commitments.receive') && aberto && num(c.saldo) > 0) a.push(bt('receber', gi + '|' + ci, 'Receber'));
    if (pode('financial.commitments.communicate')) a.push(bt('zap', gi + '|' + ci, 'WhatsApp'));
    if (pode('financial.commitments.update') && aberto && num(c.recebido) === 0 && ds.length) a.push(bt('editParc', gi + '|' + ci, 'Editar datas', 'sec'));
    if (pode('financial.commitments.cancel') && ['paid', 'cancelled'].indexOf(c.status) < 0) a.push(bt('cancComp', c.id, 'Cancelar', 'red'));
    if (tes() && pode('financial.commitments.reverse')) (c.recebimentos || []).forEach(function (r) { if (r.status === 'posted') a.push(bt('estRec', r.id, 'Estornar ' + dataBR(r.data), 'red')); });
    var tom = c.status === 'paid' ? 'verde' : c.status === 'overdue' ? 'vermelho' : c.status === 'due_soon' ? 'amarelo' : 'cinza';
    return '<div class="row g2f-pt g2f-mv"><span class="av">' + esc(iniciais(c.pessoa)) + '</span><div class="info"><div class="nm">' + esc(c.pessoa) + '</div>' +
      '<div class="sb">' + esc(brl(c.acordado) + ' · ' + (c.parcelas > 1 ? c.parcelas + 'x' : 'à vista') + (forma ? ' · ' + forma : '') + (c.proximo ? ' · próxima ' + dataCurta(c.proximo) + ' (' + brl(c.proximoValor) + ')' : '')) + '</div>' +
      '<div class="g2f-prog sm"><i style="width:' + pc + '%"></i></div>' +
      '<div class="sb">Pago ' + esc(brl(c.recebido) + ' de ' + brl(c.acordado)) + (num(c.saldo) > 0 ? ' · falta ' + esc(brl(c.saldo)) : '') + '</div>' +
      (ds.length > 1 || (ds.length === 1 && ds[0].status !== 'paid') ? '<details class="g2f-par"><summary>Parcelas</summary>' + ds.map(function (d) {
        return '<div>' + d.n + 'ª · ' + esc(dataBR(d.venc)) + ' · ' + esc(brl(d.valor)) + ' · ' + (d.status === 'paid' ? 'paga' : num(d.recebido) > 0 ? 'parcial (' + esc(brl(d.recebido)) + ')' : 'a vencer') + '</div>'; }).join('') + '</details>' : '') + '</div>' +
      '<div class="g2f-amt">' + pill((ROT.comp[c.status] || c.status).toLowerCase(), tom) + '</div>' + (a.length ? '<div class="g2f-acts g2f-noprint">' + a.join('') + '</div>' : '') + '</div>';
  }
  function blocoMeta(g) {
    var ac = num(g.acordado), rc = num(g.recebido), meta = num(g.meta), aRec = arr2(Math.max(0, ac - rc));
    if (!(meta > 0)) {
      return '<div class="stats">' + stat('Acordado', brl(ac), 'pri', 'flag', '', 'soma dos compromissos') + stat('Já recebido', brl(rc), 'in', 'down', 'g2f-pos') + stat('A receber dos acordos', brl(aRec), 'amb', 'clock', '', 'combinado, ainda não pago') + '</div>' +
        '<div class="g-alert g-alert--warning">Esta campanha ainda não tem <b>meta</b>. Toque no lápis para informar o valor total que a campanha quer arrecadar; assim a tela mostra quanto já foi recebido e quanto ainda falta.</div>';
    }
    var falta = arr2(Math.max(0, meta - rc)), semComp = arr2(Math.max(0, meta - ac)), pr = Math.round(rc / meta * 100), pa = Math.round(ac / meta * 100);   // FIN-P2D (F44): texto mostra o que passou; a barra para em 100%
    return '<div class="stats">' +
      stat('Meta da campanha', brl(meta), 'pri', 'target', '', 'valor total a arrecadar') +
      stat('Já recebido', brl(rc), 'in', 'down', 'g2f-pos', pr + '% da meta') +
      stat('Falta para a meta', brl(falta), falta > 0 ? 'amb' : 'in', 'flag', falta > 0 ? 'g2f-neg' : 'g2f-pos', falta > 0 ? 'ainda a arrecadar' : 'meta atingida 🎉') +
      stat('A receber dos acordos', brl(aRec), 'pri', 'clock', '', 'combinado, ainda não pago') + '</div>' +
      '<div class="g2f-pl" role="img" aria-label="' + pr + '% da meta recebido e ' + pa + '% acordado"><i class="ac" style="width:' + Math.min(100, pa) + '%"></i><i class="rc" style="width:' + Math.min(100, pr) + '%"></i></div>' +
      '<div class="g2f-note" style="margin:6px 2px 8px">Verde = já recebido (' + pr + '%) · azul claro = acordado (' + pa + '%). ' +
      (semComp > 0 ? 'Ainda faltam ' + esc(brl(semComp)) + ' em compromissos para cobrir a meta.' : 'Os compromissos já cobrem toda a meta.') + '</div>';
  }
  function cardCamp(g, gi) {
    var cs = g.compromissos || [], abre = ['draft', 'planned', 'active'].indexOf(g.status) >= 0;
    var h = '<div class="g-card"><div class="row g2f-mv" style="border:none;padding:0 0 8px"><span class="g2f-ri pri">' + ic('flag') + '</span><div class="info"><div class="nm">' + esc(g.nome) + ' ' + pill(ROT.campTipo[g.tipo] || g.tipo, 'dour') + ' ' + pill((ROT.camp[g.status] || g.status).toLowerCase(), g.status === 'active' ? 'verde' : 'cinza') + '</div>' +
      '<div class="sb">' + esc([g.objetivo, g.responsavel ? 'Responsável: ' + g.responsavel : '', dataBR(g.inicio) + (g.fim ? ' a ' + dataBR(g.fim) : '')].filter(Boolean).join(' · ')) + '</div></div>' +
      '<div class="g2f-acts g2f-noprint">' + (pode('financial.campaigns.manage') && abre ? bt('editCamp', gi, 'Editar', 'sec') : '') + (pode('financial.campaigns.manage') && temInstituto() ? bt('moverCamp', gi, 'Mover para outro CNPJ', 'sec') : '') + (pode('financial.commitments.create') && abre ? bt('novoCompCamp', gi, 'Participante') : '') +
        (pode('financial.campaigns.manage') && abre ? bt('fimCamp', gi, 'Finalizar', 'sec') + bt('excCamp', gi, 'Excluir', 'sec') : '') + '</div></div>' +
      blocoMeta(g) +
      '<div class="g2f-note" style="margin:2px 2px 6px">Os valores desta área são internos: o participante recebe só o resumo do próprio compromisso.</div>';
    h += cs.length ? '<div>' + cs.map(function (c, ci) { return linhaPart(g, gi, c, ci); }).join('') + '</div>' : '<div class="g-empty">Nenhum participante ainda. Use "Participante" para incluir quem vai contribuir.</div>';
    return h + '</div>';
  }
  function tCamp() {
    return Promise.all([rpcCamps(), carregarSent()]).then(function (r) {
      CAMPS = r[0] || [];
      corpo(htmlCamp());
      resolverFonesCamp().then(function (achou) {
        if (achou && S.aberto && S.aba === 'camp' && !S.cartDet && !$('g2f-mod')) corpo(htmlCamp());
      });
    });
  }
  function htmlCamp() {
    var h = '<div class="g2f-tool g2f-noprint">' + (pode('financial.campaigns.manage') ? btn('novaCamp', 'Campanha ou voto', 'plus') : '') +
        (pode('financial.commitments.create') && opCampanhas().length ? btn('novoComp', 'Participante', 'userplus', 'g2f-soft') : '') + '</div>';
      h += '<details class="g-card g2f-help"><summary>' + ic('info') + 'Campanha ou compromisso? Entenda a diferença</summary>' +
        '<p><b>Campanha</b> (ou <b>voto</b>) é o projeto: nome, objetivo, período e meta — por exemplo, a "Reforma do templo".</p>' +
        '<p><b>Compromisso</b> é a promessa de cada pessoa dentro da campanha: quanto vai dar, de que forma e em quais datas. Uma campanha tem vários participantes, cada um com o seu compromisso, e cada pagamento recebido baixa o compromisso daquela pessoa.</p>' +
        '<p>O que já foi pago e o que ainda falta receber aparece aqui e no Livro (como "a receber · previsto"). O participante nunca recebe esses valores.</p></details>';
      h += blocoFila();
      h += CAMPS.length ? CAMPS.map(cardCamp).join('') : '<div class="g-card"><div class="g-empty">Nenhuma campanha ainda.</div></div>';
    return h;
  }
  function formCamp(g) {
    g = g || {};
    form(g.id ? 'Editar campanha' : 'Nova campanha ou voto', [
      { k: 'nome', l: 'Nome', v: g.nome, req: true },
      { k: 'tipo', l: 'Tipo', t: 'select', o: [['campaign', 'Campanha'], ['vow', 'Voto'], ['project', 'Projeto'], ['fundraising', 'Arrecadação'], ['other', 'Outra']], v: g.tipo || 'campaign', vazio: false },
      { k: 'objetivo', l: 'Objetivo / projeto', t: 'textarea', v: g.objetivo, req: true },
      { k: 'responsavelId', l: 'Responsável', t: 'pessoa', v: g.responsavelId || '', nome: g.responsavel || '', h: 'Se vazio, fica você.' },
      { k: 'inicio', l: 'Início da campanha', t: 'date', v: g.inicio ? String(g.inicio).slice(0, 10) : hoje(), h: 'No dia do início, os participantes recebem o resumo do compromisso.' },
      { k: 'fim', l: 'Fim', t: 'date', v: g.fim ? String(g.fim).slice(0, 10) : '' }, { k: 'meta', l: 'Meta da campanha (valor total a arrecadar)', t: 'money', v: g.meta, h: 'Com a meta definida, a tela mostra quanto já foi recebido e quanto ainda falta.' },
      { k: 'status', l: 'Situação', t: 'select', o: [['active', 'Ativa'], ['planned', 'Planejada'], ['completed', 'Concluída'], ['cancelled', 'Cancelada']], v: g.status || 'active', vazio: false },
      { k: 'contaCamp', l: 'Conta contábil dos recebimentos', t: 'select', o: opCatsVoto(), v: g.id ? (CAMPCONTA[g.id] || '') : '', vazio: 'Padrão do sistema (recebimento de campanha ou voto)',
        h: 'Cada recebimento desta campanha/voto já vem com esta conta. Dá para trocar no lançamento.' },
      { k: 'motivo', l: 'Motivo (se cancelar)', t: 'textarea' }, { k: 'obs', l: 'Observação', t: 'textarea', v: g.obs }
    ], 'Salvar', function (v) {
      return rpc('v39_fin_campaign_save', C({ p_id: g.id || null, p: { nome: v.nome, tipo: v.tipo, objetivo: v.objetivo, responsavelId: v.responsavelId || g.responsavelId || null, inicio: v.inicio || null, fim: v.fim || null, meta: v.meta, status: v.status, motivo: v.motivo || null, obs: v.obs || null } })).then(function (rs) {
        var id = (rs && rs.id) || g.id, nova = String(v.contaCamp || ''), ant = String(g.id ? (CAMPCONTA[g.id] || '') : '');
        if (!id || nova === ant) return rs;
        return rpc('v39_fin_campaign_account_set', C({ p_campaign: id, p_category: nova || null })).then(function () { if (nova) CAMPCONTA[id] = nova; else delete CAMPCONTA[id]; return rs; });
      }).then(function () { return visaoInst() ? rpc('v39_fin_campaign_adopt', C({})).catch(function () { return null; }) : null; }).then(function () { return 'Campanha salva' + (temInstituto() ? ' em ' + visaoRot() : '') + '.'; });
    });
  }
  function addMeses(iso, n) {
    var p = String(iso).split('-'), y = +p[0], m = +p[1] - 1 + n, d = +p[2], alvo = new Date(y, m, 1), ult = new Date(alvo.getFullYear(), alvo.getMonth() + 1, 0).getDate();
    return isoD(new Date(alvo.getFullYear(), alvo.getMonth(), Math.min(d, ult)));
  }
  function genParcelas(v) {
    var n = Math.max(0, Math.min(60, parseInt(v.parcelas, 10) || 0)), tot = num(v.total), ini = String(v.primeiroVencimento || '');
    if (!n || !tot || !/^\d{4}-\d{2}-\d{2}$/.test(ini)) return [];
    var base = Math.floor(tot * 100 / n) / 100, out = [], soma = 0;
    for (var i = 0; i < n; i++) { var val = i === n - 1 ? arr2(tot - soma) : base; soma += base; out.push({ n: i + 1, venc: addMeses(ini, i), valor: val }); }
    return out;
  }
  function novoComp(gi) {
    var camps = opCampanhas(); if (!camps.length) return toast('Crie uma campanha primeiro.');
    var pre = gi != null && CAMPS[gi] ? CAMPS[gi].id : '';
    form('Novo participante', [
      { k: 'campanhaId', l: 'Campanha ou voto', t: 'select', o: camps, v: pre, req: true },
      { k: 'pessoaId', l: 'Pessoa', t: 'pessoa', req: true },
      { k: 'total', l: 'Valor com que se comprometeu', t: 'money', req: true },
      { k: 'formaId', l: 'Forma de pagamento prevista', t: 'select', o: opFormas(true), vazio: '— não definida —' },
      { k: 'parcelas', l: 'Número de parcelas (1 = à vista)', t: 'number', v: 1, req: true },
      { k: 'primeiroVencimento', l: 'Data do 1º pagamento', t: 'date', v: hoje(), req: true },
      { k: 'parc', l: 'Datas e valores de cada parcela', t: 'parcelas', deps: ['total', 'parcelas', 'primeiroVencimento'], gen: genParcelas, h: 'Você pode ajustar a data e o valor de cada parcela. A soma precisa ser igual ao valor total.' },
      { k: 'obs', l: 'Observação', t: 'textarea' }
    ], 'Salvar', function (v) {
      var n = Math.max(1, Math.min(60, parseInt(v.parcelas, 10) || 1)), padrao = genParcelas(v), ed = v.parc || [];
      if (ed.length !== n || ed.some(function (p) { return !p.venc || !(p.valor > 0); })) return Promise.reject(new Error('FIN_SCHEDULE_INVALID'));
      if (Math.abs(arr2(ed.reduce(function (s, p) { return s + p.valor; }, 0)) - num(v.total)) > 0.01) return Promise.reject(new Error('FIN_SCHEDULE_SUM'));
      var mudou = ed.some(function (p, i) { return !padrao[i] || p.venc !== padrao[i].venc || arr2(p.valor) !== arr2(padrao[i].valor); });
      var primeira = ed.map(function (p) { return p.venc; }).sort()[0];
      return rpc('v39_fin_commitment_create', C({ p: { campanhaId: v.campanhaId, pessoaId: v.pessoaId, total: v.total, parcelas: n, primeiroVencimento: primeira, formaId: v.formaId || null, obs: v.obs || null, chave: v._chave || uuid() } })).then(function (r) {
        if (!mudou) return 'Participante incluído. O que falta receber já aparece no Livro como previsto.';
        return rpc('v39_fin_commitment_schedule', C({ p_commitment: r.id, p_items: ed })).then(function () { return 'Participante incluído com as datas combinadas.'; })
          .catch(function (e) { return 'Participante incluído, mas as datas personalizadas não foram aplicadas: ' + traduz(e); });
      });
    });
  }
  function editParc(ref) {
    var x = compromisso(ref); if (!x) return;
    var ds = (x.c.datas || []).map(function (d) { return { n: d.n, venc: String(d.venc).slice(0, 10), valor: arr2(d.valor) }; });
    form('Datas de ' + primeiro(x.c.pessoa) + ' · ' + x.g.nome, [
      { t: 'info', l: 'Compromisso de ' + brl(x.c.acordado) + '. Só dá para mudar antes do primeiro recebimento. A soma das parcelas precisa continuar igual.' },
      { k: 'parc', l: 'Datas e valores de cada parcela', t: 'parcelas', deps: [], gen: function () { return ds; } }
    ], 'Salvar datas', function (v) {
      var ed = v.parc || [];
      if (ed.length !== ds.length || ed.some(function (p) { return !p.venc || !(p.valor > 0); })) return Promise.reject(new Error('FIN_SCHEDULE_INVALID'));
      if (Math.abs(arr2(ed.reduce(function (s, p) { return s + p.valor; }, 0)) - num(x.c.acordado)) > 0.01) return Promise.reject(new Error('FIN_SCHEDULE_SUM'));
      return rpc('v39_fin_commitment_schedule', C({ p_commitment: x.c.id, p_items: ed })).then(function () { return 'Datas atualizadas.'; });
    });
  }
  function alvoParcela(c, tipo) {
    var hj = hoje(), l = (c.datas || []).filter(function (d) { return d.status !== 'paid' && d.status !== 'cancelled' && num(d.valor) - num(d.recebido) > 0.004; });
    if (!l.length) return 0;
    if (tipo === 'venc') { var h = l.filter(function (d) { return String(d.venc).slice(0, 10) === hj; })[0]; return (h || l[0]).n; }
    if (tipo === 'atraso') { var a = l.filter(function (d) { return String(d.venc).slice(0, 10) < hj; })[0]; return (a || l[0]).n; }
    return 0;
  }
  function zap(ref) {
    var x = compromisso(ref); if (!x) return;
    return resolverFone(x.c, true).then(function () { abrirZap(x); });
  }
  function abrirZap(x) {
    var agendado = !!(window.G2_AUTO && G2_AUTO.sozinho('financeiro_compromisso'));   // AUTO-TRAVA-2: o lembrete de vencimento sai sozinho
    var padrao = !agendado && SENT && (jaEnviou(x.c.id, 'inicio', 0) || jaEnviou(x.c.id, 'resumo', 0)) ? 'venc' : 'resumo';
    form('WhatsApp · ' + x.c.pessoa, [
      { k: 'tel', l: 'Telefone (com DDD)', v: foneDe(x.c), req: true, h: foneDe(x.c) ? '' : 'Sem WhatsApp no cadastro desta pessoa: digite o número.' },
      { k: 'tipo', l: 'Mensagem', t: 'select', o: [['resumo', 'Resumo do compromisso'], ['venc', 'Lembrete de vencimento'], ['atraso', 'Parcela atrasada (gentil)'], ['recibo', 'Confirmação de recebimento']].filter(function (o) { return !(agendado && o[0] === 'venc'); }), v: padrao, vazio: false },
      { k: 'texto', l: 'Texto', t: 'textarea', req: true, fill: { dep: 'tipo', sempre: true, fn: function (v) { var t = v.tipo || 'resumo'; return msgTexto(t, x.g, x.c, { n: alvoParcela(x.c, t) }); } } },
      { t: 'info', l: 'O WhatsApp abre com a mensagem pronta; você confere e envia. O texto não mostra saldo nem valores em aberto.' + (agendado ? ' O lembrete de vencimento está agendado e sai sozinho.' : '') }
    ], 'Abrir WhatsApp', function (v) {
      var url = waLink(v.tel, v.texto); if (!url) return Promise.reject(new Error('Telefone inválido.'));
      window.open(url, '_blank');
      var n = alvoParcela(x.c, v.tipo);
      return marcarMsg(x.c.id, v.tipo, v.tipo === 'venc' || v.tipo === 'atraso' ? n : 0, v.texto, false).then(function () { return 'Mensagem registrada.'; });
    });
  }
  function receber(ref) {
    var x = compromisso(ref); if (!x) return;
    form('Receber · ' + x.c.pessoa, [
      { t: 'info', l: 'O valor é aplicado nas parcelas mais antigas. Falta receber ' + brl(x.c.saldo) + ' deste participante.' },
      { k: 'data', l: 'Data', t: 'date', v: hoje(), req: true }, { k: 'valor', l: 'Valor recebido', t: 'money', v: x.c.proximoValor || x.c.saldo, req: true },
      { k: 'contaId', l: 'Conta', t: 'select', o: opContas(true), req: true }, { k: 'formaId', l: 'Forma', t: 'select', o: opFormas(true), v: x.c.formaId || '', req: true },
      { k: 'arq', l: 'Comprovante', t: 'file', h: 'Obrigatório em PIX/transferência.' }, { k: 'obs', l: 'Observação', t: 'textarea' }
    ], 'Registrar recebimento', function (v) {
      var tp = formaTipo(v.formaId);
      if ((tp === 'pix' || tp === 'bank_transfer') && !v.arq) return Promise.reject(new Error('FIN_EVIDENCE_REQUIRED'));
      return enviarComprovante(v.arq).then(function (ev) {
        return rpc('v39_fin_commitment_receive', C({ p: { compromissoId: x.c.id, data: v.data, valor: v.valor, contaId: v.contaId, formaId: v.formaId, comprovanteId: ev, obs: v.obs || null, chave: v._chave || uuid() } }));
      }).then(function () { setTimeout(function () { ofertarRecibo(x.g, x.c, v.valor); }, 500); return 'Recebimento lançado no Livro.'; });
    });
  }

  /* ───────────── CADASTROS ───────────── */
  function tCad() {
    var C2 = S.cat || {}, h = '', cs = S.cadSec || 'tudo', ve = function (k) { return cs === 'tudo' || cs === k; };
    var secs = [['tudo', 'Tudo']].concat(pode('financial.accounts.manage') ? [['contas', 'Contas bancárias e caixas']] : []).concat(pode('financial.categories.manage') ? [['plano', 'Plano de contas']] : [])
      .concat(pode('financial.expenses.create') || pode('financial.bills.manage') ? [['fornec', 'Fornecedores']] : []);
    if (secs.length > 2) h += '<div class="chips g2f-noprint" style="margin-bottom:12px">' + secs.map(function (s) { return '<button type="button" data-a="cadSec" data-v="' + s[0] + '" class="' + (cs === s[0] ? 'on' : '') + '">' + esc(s[1]) + '</button>'; }).join('') + '</div>';
    if ((S.ctx.master || !S.ctx.inicio) && ve('contas')) {
      h += '<div class="g-card"><div class="row g2f-mv" style="border:none;padding:0"><span class="g2f-ri pri">' + ic('cal') + '</span><div class="info"><div class="nm">Início do Financeiro</div><div class="sb">' + (S.ctx.inicio ? 'Começou em ' + esc(dataBR(S.ctx.inicio)) + '.' : 'Não definido.') +
        ' É o primeiro dia do Livro. GC e cultos com valores a partir desta data aparecem em "A conferir". Só muda enquanto não houver lançamentos.</div></div>' +
        (S.ctx.master ? '<div class="g2f-acts">' + btn('inicio', 'Definir data', 'cal', 'g2f-soft g2f-sm') + btn('regras', 'Regras de aprovação', 'sliders', 'g2f-soft g2f-sm') + '</div>' : '') + '</div></div>';
    }
    if (pode('financial.accounts.manage') && ve('contas')) {
      h += '<h2 class="g-section-title">Contas bancárias e caixas</h2><div class="g2f-tool g2f-noprint">' + btn('novaConta', 'Conta', 'plus', 'g2f-soft') + '</div><div class="g-card lp">' + ((C2.contas || []).map(function (a) {
        return '<div class="row g2f-mv"><span class="g2f-ri pri">' + ic(a.tipo === 'cash' ? 'cash' : 'bank') + '</span><div class="info"><div class="nm">' + esc(a.nome) + (a.status !== 'active' ? ' ' + pill('inativa', 'cinza') : '') + '</div>' +
          '<div class="sb">' + esc([ROT.conta[a.tipo] || a.tipo, a.banco, a.agencia ? 'ag. ' + a.agencia : '', a.numero ? 'c/c ' + a.numero : ''].filter(Boolean).join(' · ')) + '</div></div>' +
          '<div class="g2f-amt">' + (a.saldoInicial ? '<span class="g2f-mut">saldo inicial ' + esc(brl(a.saldoInicial.valor)) + ' em ' + esc(dataBR(a.saldoInicial.data)) + '</span>' : pill('sem saldo inicial', 'amarelo')) + '</div>' +
          '<div class="g2f-acts">' + bt('editConta', a.id, 'Editar', 'sec') + bt('codConta', a.id, 'Código contábil', 'sec') + (!a.saldoInicial && tes() ? bt('saldoIni', a.id, 'Saldo inicial') : '') + (a.saldoInicial && tes() ? bt('saldoAlt', a.id, 'Alterar saldo inicial', 'sec') : '') + '</div></div>';
      }).join('') || '<div class="g-empty">Nenhuma conta.</div>') + '</div>';
    }
    if (pode('financial.categories.manage') && ve('plano')) {
      // PC-1: em árvore (grupo › conta), com recuo por nível. Sem grupos, a lista fica como antes (um nível só).
      var arv = arvoreCats(null), nFilhos = {};
      (C2.categorias || []).forEach(function (c) { if (c.paiId) nFilhos[c.paiId] = (nFilhos[c.paiId] || 0) + 1; });
      h += '<h2 class="g-section-title">Plano de contas (contas contábeis)</h2>' + (nSemCodigo() ? '<div class="g-alert g-alert--warning">⚠ <b>' + nSemCodigo() + ' conta(s) sem código contábil.</b> Toque em <b>Editar</b> e informe o código do contador. Elas continuam funcionando, mas aparecem sem código nos relatórios.</div>' : '') +
        '<div class="g2f-tool g2f-noprint">' + btn('novaCat', 'Conta contábil', 'plus', 'g2f-soft') + btn('novoGrupoCat', 'Grupo de contas', 'plus', 'g2f-soft') + (temArvore() ? '' : btn('planoModelo', 'Criar plano de contas modelo', 'sliders', 'g2f-soft')) + '</div><div class="g-card lp">' + (arv.map(function (x) {
        var c = x.c, nf = nFilhos[c.id] || 0;
        return '<div class="row g2f-mv"' + (x.nivel ? ' style="padding-left:' + (x.nivel * 18) + 'px"' : '') + '><span class="g2f-ri ' + (c.natureza === 'income' ? 'in' : c.natureza === 'expense' ? 'out' : '') + '">' + ic(c.grupo ? 'sliders' : 'tag') + '</span><div class="info"><div class="nm">' + (c.grupo ? '<b>' + esc(c.nome) + '</b> ' + pill('grupo', 'cinza') : esc(c.nome)) + (c.ativa ? '' : ' ' + pill('inativa', 'cinza')) + (c.sistema ? ' ' + pill('padrão', 'cinza') : '') + '</div>' +
          '<div class="sb">' + esc([c.codigo, ROT.nat[c.natureza] || c.natureza, c.contabil ? 'cód. contábil ' + c.contabil : '⚠ sem código contábil', c.grupo ? nf + ' conta(s) abaixo · não recebe lançamento' : ''].filter(Boolean).join(' · ')) + '</div></div><div class="g2f-acts">' + bt('editCat', c.id, 'Editar', 'sec') + '</div></div>';
      }).join('') || '<div class="g-empty">Nenhuma categoria.</div>') + '</div><div class="g2f-note">O código contábil é o do contador; preencha quando receber a lista. <b>Grupo</b> (ex.: 4.2 Administrativas) só soma as contas que estão dentro dele: o lançamento vai sempre numa conta final (ex.: 4.2.01 Energia). As contas padrão do sistema também podem ser colocadas dentro de um grupo (Editar).' +
        (temArvore() ? '' : ' <b>Criar plano de contas modelo</b> cria os grupos 3 Receitas e 4 Despesas (entidade sem fins lucrativos) e encaixa as contas atuais; depois é só ajustar.') + '</div>';
    }
    if ((pode('financial.expenses.create') || pode('financial.bills.manage')) && ve('fornec')) {
      h += '<h2 class="g-section-title">Fornecedores e beneficiários</h2><div class="g2f-tool g2f-noprint">' + btn('novoFornec', 'Fornecedor', 'plus', 'g2f-soft') + '</div><div class="g-card lp">' + ((C2.fornecedores || []).map(function (f) {
        return '<div class="row g2f-mv"><span class="g2f-ri">' + ic('user') + '</span><div class="info"><div class="nm">' + esc(f.nome) + (f.status === 'inactive' ? ' ' + pill('inativo', 'cinza') : '') + '</div><div class="sb">' + esc([f.documento, f.contato].filter(Boolean).join(' · ')) + '</div></div><div class="g2f-acts">' + bt('editFornec', f.id, 'Editar', 'sec') + '</div></div>';
      }).join('') || '<div class="g-empty">Nenhum fornecedor.</div>') + '</div>';
    }
    corpo(h || '<div class="g-card"><div class="g-empty">Sem cadastros disponíveis para o seu perfil.</div></div>');
    return Promise.resolve();
  }
  function formConta(a) {
    a = a || {};
    form(a.id ? 'Editar conta' : 'Nova conta', [
      { k: 'nome', l: 'Nome', v: a.nome, req: true }, { k: 'tipo', l: 'Tipo', t: 'select', o: Object.keys(ROT.conta).map(function (k) { return [k, ROT.conta[k]]; }), v: a.tipo || 'checking', vazio: false },
      { k: 'banco', l: 'Banco', v: a.banco }, { k: 'agencia', l: 'Agência', v: a.agencia }, { k: 'numero', l: 'Número da conta', v: a.numero }, { k: 'pix', l: 'Chave PIX', v: a.pix },
      { k: 'status', l: 'Situação', t: 'select', o: [['active', 'Ativa'], ['inactive', 'Inativa']], v: a.status || 'active', vazio: false }, { k: 'obs', l: 'Observação', t: 'textarea', v: a.obs }
    ], 'Salvar', function (v) { return rpc('v39_fin_save_account', C({ p_id: a.id || null, p_payload: Object.assign({ abertaEm: a.abertaEm || null }, v) })).then(function () { return 'Conta salva.'; }); });
  }
  /* FIN-EXPORT-1: exportação para o contador (livro caixa em regime de caixa). Depende do sql/FIN_EXPORT_1. */
  function erroExport(e) {
    if (e && (e.code === 'PGRST202' || e.code === '42883')) throw new Error('A exportação para o contador ainda não foi ativada no banco.');
    throw e;
  }
  function numCsv(v) { return num(v).toFixed(2).replace('.', ','); }
  function baixarCsv(nome, lin) {
    var b = new Blob(['\ufeff' + lin.map(function (r) { return r.map(csvTxt).join(';'); }).join('\r\n')], { type: 'text/csv;charset=utf-8' }), a = document.createElement('a');
    a.href = URL.createObjectURL(b); a.download = nome; document.body.appendChild(a); a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  }
  function csvContador(d, arquivo) {
    var ent = d.entidade || {}, per = d.periodo || {}, linhas = d.linhas || [], contas = d.contas || [], nome = (d.previa ? 'previa_' : '') + String(per.de).slice(0, 10) + '_a_' + String(per.ate).slice(0, 10) + '.csv';
    var soma = {}; linhas.forEach(function (x) { soma[x.contaId] = arr2(num(soma[x.contaId]) + num(x.valor)); });
    var abertas = contas.filter(function (k) { return Math.abs(arr2(num(k.saldoAnterior) + num(soma[k.id]) - num(k.saldoFinal))) > 0.004; });
    var caminho = {}; (d.plano || []).forEach(function (x) { caminho[x.id] = x.caminho; });
    if (arquivo === 'plano') {
      var l = [['PLANO DE CONTAS'], ['Codigo no contador', 'Conta no 2Gather', 'Natureza']];
      (d.plano || []).forEach(function (x) { l.push([x.codigo, x.caminho || x.nome, x.natureza === 'income' ? 'Receita' : x.natureza === 'expense' ? 'Despesa' : x.natureza === 'neutral' ? 'Neutra' : x.natureza]); });
      l.push([], ['CONTAS FINANCEIRAS E CONFERENCIA'], ['Codigo no contador', 'Conta', 'Saldo anterior', 'Movimento', 'Saldo final', 'Confere']);
      contas.forEach(function (k) { l.push([k.codigo, k.nome, numCsv(k.saldoAnterior), numCsv(soma[k.id]), numCsv(k.saldoFinal), abertas.indexOf(k) < 0 ? 'sim' : 'NAO']); });
      baixarCsv('plano_e_conferencia_' + nome, l);
    } else {
      baixarCsv('lancamentos_' + nome, [['Identificador', 'Data', 'Entidade', 'CNPJ', 'Tipo', 'Valor', 'Codigo contabil', 'Conta contabil', 'Codigo da conta financeira', 'Conta financeira', 'Historico', 'Favorecido', 'Forma', 'Comprovante', 'Conciliado', 'Estorno de']].concat(linhas.map(function (x) {
        return [x.id, dataBR(x.data), ent.nome, ent.cnpj, x.tipo, numCsv(x.valor), x.codigo, caminho[x.categoriaId] || '', x.codigoConta, x.conta, x.historico, x.favorecido, x.forma, x.comprovante ? 'sim' : 'nao', x.conciliado ? 'sim' : 'nao', x.estornoDe || ''];
      })));
    }
    var avisos = [];
    if (d.previa) avisos.push('há mês aberto no período (prévia)');
    var sc = linhas.filter(function (x) { return x.categoriaId && !x.codigo; }).length; if (sc) avisos.push(sc + ' linha(s) sem código contábil');
    var scc = contas.filter(function (k) { return !k.codigo; }).length; if (scc) avisos.push(scc + ' conta(s) financeira(s) sem código');
    var sd = linhas.filter(function (x) { return x.historico === 'Fatura de cartão sem detalhamento'; }).length; if (sd) avisos.push(sd + ' valor(es) de fatura sem detalhamento');
    if (abertas.length) avisos.push('o saldo NÃO confere em: ' + abertas.map(function (k) { return k.nome; }).join(', '));
    toast(linhas.length + ' lançamento(s) exportado(s)' + (avisos.length ? '. Atenção: ' + avisos.join('; ') : '') + '.', avisos.length ? 9000 : 3500);
  }
  function formContador() {
    var ym = S.ano + '-' + pad(S.mes);
    form('Exportar para o contador', [
      { t: 'info', l: 'Livro caixa em regime de caixa: cada valor entra na data em que o dinheiro se moveu; a compra no cartão entra no pagamento da fatura. Nomes de doadores não saem no arquivo.' },
      { k: 'de', l: 'De', t: 'date', v: S.relMes ? ym + '-01' : S.ano + '-01-01', req: true }, { k: 'ate', l: 'Até', t: 'date', v: S.relMes ? ymFim(ym) : S.ano + '-12-31', req: true },
      { k: 'arquivo', l: 'Arquivo', t: 'select', o: [['lanc', 'Lançamentos'], ['plano', 'Plano de contas e conferência de saldos']], v: 'lanc', vazio: false }
    ], 'Baixar CSV', function (v) {
      if (v.ate < v.de) return Promise.reject(new Error('A data final é anterior à inicial.'));
      return rpc('v39_fin_export_contabil', C({ p_de: v.de, p_ate: v.ate })).catch(erroExport).then(function (d) { csvContador(d || {}, v.arquivo); return false; });
    });
  }
  function formCodigoConta(a) {
    if (!a) return Promise.resolve();
    return rpc('v39_fin_export_contabil', C({ p_de: hoje(), p_ate: hoje() })).catch(erroExport).then(function (d) {
      var k = ((d && d.contas) || []).filter(function (x) { return x.id === a.id; })[0] || {};
      form('Código contábil · ' + a.nome, [{ k: 'codigo', l: 'Código desta conta no sistema do contador', v: k.codigo || '' }], 'Salvar',
        function (v) { return rpc('v39_fin_account_code_set', C({ p_account: a.id, p_code: v.codigo })).then(function () { return 'Código salvo.'; }); });
    }).catch(function (e) { toast(e.message || 'Não foi possível abrir o código da conta.'); });
  }
  function formCat(c, novoGrupo) {
    c = c || {}; var fixa = !!c.sistema, grupo0 = c.id ? !!c.grupo : !!novoGrupo;
    var campoPai = function (natFixa) {
      var nat0 = natFixa || c.natureza || 'expense';
      return { k: 'paiId', l: 'Dentro do grupo', t: 'select', o: opGrupos(nat0, c.id), v: c.paiId || '', vazio: '— nenhum (primeiro nível) —',
        opts: natFixa ? null : function (v) { return opGrupos(v.natureza || 'expense', c.id); },
        h: temArvore() ? 'Macro → micro: escolha o grupo onde esta conta fica (ex.: 4 Despesas › 4.2 Administrativas).' : 'Ainda não há grupos. Crie em “Grupo de contas” ou use “Criar plano de contas modelo”.' };
    };
    var titulo = c.id ? (c.grupo ? 'Editar grupo de contas' : 'Editar conta contábil') : (novoGrupo ? 'Novo grupo de contas' : 'Nova conta contábil');
    form(titulo, (fixa ? [{ t: 'info', l: 'Conta padrão do sistema: o nome não muda. Pode escolher o grupo e o código contábil <b>desta igreja</b> (as outras igrejas não são afetadas).' }, campoPai(c.natureza)] : [
      { k: 'codigo', l: 'Código interno', v: c.codigo, req: true }, { k: 'nome', l: 'Nome', v: c.nome, req: true },
      { k: 'natureza', l: 'Natureza', t: 'select', o: [['income', 'Entrada'], ['expense', 'Saída']], v: c.natureza || 'expense', vazio: false },
      { k: 'grupo', l: 'É um grupo (só soma as contas dentro dele; não recebe lançamento)', t: 'check', v: grupo0 },
      { t: 'info', l: 'Conta que já tem lançamento não vira grupo. Grupo com contas dentro não deixa de ser grupo nem é inativado antes de mover essas contas.', vis: function (v) { return !!v.grupo !== !!c.grupo && !!c.id; } },
      campoPai(null),
      { k: 'descricao', l: 'Descrição', v: c.descricao }, { k: 'ativa', l: 'Ativa', t: 'check', v: c.id ? c.ativa : true }
    ]).concat([{ k: 'contabil', l: 'Código contábil (do contador)', v: c.contabil, req: true, h: 'Obrigatório: é com este código que a conta aparece nos lançamentos e nos relatórios do contador. No grupo, use o código do grupo (ex.: 4.2).' }]), 'Salvar', function (v) {
      var p = fixa ? { codigo: c.codigo, nome: c.nome, natureza: c.natureza, contabil: v.contabil, paiId: v.paiId || null } : Object.assign({}, v, { grupo: !!v.grupo, paiId: v.paiId || null });
      return rpc('v39_fin_save_category', C({ p_id: c.id || null, p_payload: p })).then(function () { return 'Categoria salva.'; });
    });
  }
  function planoModelo() {
    form('Criar plano de contas modelo', [
      { t: 'info', l: 'Cria os grupos de uma entidade sem fins lucrativos (ITG 2002) e coloca dentro deles as contas que já existem:<br>' +
        '<b>3 Receitas</b>: 3.1 Contribuições e doações · 3.2 Cultos e eventos · 3.3 Convênios, termos e subvenções · 3.9 Outras receitas<br>' +
        '<b>4 Despesas</b>: 4.1 Pessoal e encargos · 4.2 Administrativas e operacionais · 4.3 Cultos e eventos · 4.4 Projetos sociais e convênios · 4.5 Despesas financeiras<br>' +
        'Também cria as contas finais que faltam: 3.3.01 Recursos de convênios e termos · 3.3.02 Subvenções e auxílios públicos · 4.1.01 Salários e encargos · 4.1.02 Prebenda e ajuda de custo pastoral · 4.4.01 Despesas de projetos e convênios · 4.5.02 Tarifas bancárias.<br>' +
        'Nada é apagado e nenhum lançamento muda. Conta que já está num grupo fica onde está. Pode clicar de novo: só cria o que falta. Os códigos dos grupos são sugestão: confirme com o contador e ajuste em Editar.' }
    ], 'Criar', function () {
      return rpc('v39_fin_plano_modelo', C({})).then(function (r) { r = r || {}; return 'Plano modelo: ' + num(r.grupos) + ' grupo(s) e ' + num(r.contas) + ' conta(s) nova(s) criados, ' + num(r.posicionadas) + ' conta(s) encaixada(s).'; });
    });
  }
  function formFornec(f) {
    f = f || {};
    form(f.id ? 'Editar fornecedor' : 'Novo fornecedor', [
      { k: 'nome', l: 'Nome / razão social', v: f.nome, req: true }, { k: 'documento', l: 'CPF/CNPJ (opcional)', v: f.documento }, { k: 'contato', l: 'Contato', v: f.contato },
      { k: 'status', l: 'Situação', t: 'select', o: [['active', 'Ativo'], ['inactive', 'Inativo']], v: f.status || 'active', vazio: false }, { k: 'obs', l: 'Observação', t: 'textarea', v: f.obs }
    ], 'Salvar', function (v) { return rpc('v39_fin_payee_save', C({ p_id: f.id || null, p: v })).then(function () { return 'Fornecedor salvo.'; }); });
  }

  /* ───────────── RELATÓRIOS ───────────── */
/* ───────────── FIN-ALL-18: modelo único do período ───────────── */
  var ANO = null;   // { k, em, carregando, meses: [overview|null ×12] }
  function podeAno() { return pode('financial.book.view') || pode('financial.reports.view'); }
  function catCartao() {
    var l = ((S.cat && S.cat.categorias) || []).filter(function (c) { return c.ativa !== false && !c.grupo && c.natureza === 'expense' && norm(c.nome).indexOf('cartao') >= 0 && norm(c.nome).indexOf('juros') < 0; });
    if (!l.length) return null;
    l.sort(function (a, b) { return (norm(b.nome).indexOf('credito') >= 0 ? 1 : 0) - (norm(a.nome).indexOf('credito') >= 0 ? 1 : 0) || (b.contabil ? 1 : 0) - (a.contabil ? 1 : 0); });
    return l[0];
  }
  function catDe(id, nomeFb) {
    var c = id ? achar((S.cat && S.cat.categorias) || [], id) : null;
    return { nome: c ? c.nome : (nomeFb || 'Sem categoria'), cod: c && c.contabil ? c.contabil : '' };
  }
  /* d1..d2 (AAAA-MM-DD), L = lançamentos do Livro do período, saldoIni = caixa inicial (ou null).
     Despesas = pago (caixa, líquido de estornos) + a pagar que vence no período. Receitas = recebido + a receber que vence no período. */
  function modeloPeriodo(d1, d2, L, saldoIni) {
    var hj = hoje(), cc = catCartao(), kCart = cc ? cc.id : '__cartao', nCart = cc ? cc.nome : 'Cartão de crédito', cCart = cc && cc.contabil ? cc.contabil : '';
    var R = { d1: d1, d2: d2, ini: saldoIni == null ? null : arr2(saldoIni), recPago: 0, recAb: 0, despPago: 0, despAb: 0, faturaPaga: 0, faturaAb: 0, nRecAb: 0, nDespAb: 0, net: 0, atraso: 0, atrasoRec: 0, acumRec: 0, acumDesp: 0, cats: { 'in': {}, out: {} } };
    function lin(lado, key, nome, cod) { var o = R.cats[lado]; if (!o[key]) o[key] = { key: key, nome: nome, contabil: cod, qtd: 0, pago: 0, aberto: 0, cartao: false }; return o[key]; }
    (L || []).forEach(function (m) {
      var d = String(m.data || '').slice(0, 10); if (d < d1 || d > d2) return;
      R.net += cashDelta(m);
      var p = parteCaixa(m), k = m.tipo === 'reversal' ? -1 : 1;
      if (p.e) { var ci = catDe(m.categoriaId, m.categoria), o = lin('in', m.categoriaId || ('n:' + ci.nome), ci.nome, ci.cod); o.pago += p.e; o.qtd += k; R.recPago += p.e; }
      if (p.s) {
        var fat = ehFaturaPaga(m), c2 = fat ? { nome: nCart, cod: cCart } : catDe(m.categoriaId, m.categoria);
        var o2 = lin('out', fat ? kCart : (m.categoriaId || ('n:' + c2.nome)), c2.nome, c2.cod); o2.pago += p.s; o2.qtd += k;
        if (fat) { o2.cartao = true; R.faturaPaga += p.s; } R.despPago += p.s;
      }
    });
    despesasPrevistas(null).forEach(function (x) {
      var v = x.vencimento || hj, val = num(x.valor); if (!(val > 0)) return;
      if (v <= d2) R.acumDesp += val;
      if (v < d1) { if (hj >= d1 && hj <= d2 && v < hj) R.atraso += val; return; }
      if (v > d2) return;
      var fat = x.tipo === 'fatura' || x.tipo === 'cartao', e = fat ? null : despesa(x.despesaId);
      var c2 = fat ? { nome: nCart, cod: cCart } : catDe(e && e.categoriaId, e && e.categoria);
      var o = lin('out', fat ? kCart : ((e && e.categoriaId) || ('n:' + c2.nome)), c2.nome, c2.cod); o.aberto += val; o.qtd++;
      if (fat) { o.cartao = true; R.faturaAb += val; } R.despAb += val; R.nDespAb++;
    });
    previstos().forEach(function (p) {
      var v = p.venc || hj, val = num(p.valor); if (!(val > 0)) return;
      if (v <= d2) R.acumRec += val;
      if (v < d1) { if (hj >= d1 && hj <= d2 && v < hj) R.atrasoRec += val; return; }
      if (v > d2) return;
      var o = lin('in', 'camp:' + p.g.id, 'Campanha · ' + p.g.nome, ''); o.aberto += val; o.qtd++; R.recAb += val; R.nRecAb++;
    });
    ['recPago', 'recAb', 'despPago', 'despAb', 'net', 'faturaPaga', 'faturaAb', 'atraso', 'atrasoRec', 'acumRec', 'acumDesp'].forEach(function (k) { R[k] = arr2(R[k]); });
    // FIN-P2A (F12/F13): demonstrativo só com o realizado; o que está em aberto fica no previsto
    R.rec = R.recPago; R.desp = R.despPago; R.resultado = arr2(R.rec - R.desp);
    R.fim = R.ini == null ? null : arr2(R.ini + R.net);
    R.futuro = d1 > hj;
    R.prevFim = R.ini == null || d2 < hj ? null : arr2(R.ini + R.net + R.acumRec - R.acumDesp);   // mês passado não tem previsão
    R.outros = arr2(R.net - (R.recPago - R.despPago));
    return R;
  }
  function listaCats(R, lado) {
    var o = R.cats[lado];
    return Object.keys(o).map(function (k) { o[k].total = arr2(o[k].pago + o[k].aberto); return o[k]; })
      .filter(function (c) { return Math.abs(c.total) > 0.004 || c.qtd > 0; }).sort(function (a, b) { return b.total - a.total; });
  }
  function resumoModelo(R, titulo, rotFim) {
    var h = titulo ? '<div class="g2f-xh" style="margin-top:4px">' + titulo + '</div>' : '';
    var fimSub = [], fut = R.futuro && R.prevFim != null;
    if (R.fim != null) fimSub.push('resultado ' + sgn(R.resultado));
    if (Math.abs(R.outros) > 0.004) fimSub.push(sgn(R.outros) + ' de saldo inicial e transferências');
    h += painelPeriodo({ ini: R.ini, rec: R.rec, desp: R.desp, fim: R.fim == null ? R.resultado : fut ? R.prevFim : R.fim, fimRot: R.fim == null ? 'Resultado' : fut ? 'Saldo previsto' : rotFim,
      subRec: 'já recebidas', subDesp: 'já pagas' + (R.faturaPaga > 0.004 ? '<br>inclui fatura de cartão ' + brl(R.faturaPaga) : ''), sub: fimSub.join('<br>') });
    if (R.recAb > 0.004 || R.despAb > 0.004) h += '<div class="g2f-note"><b>Previsto no período</b> (ainda não recebido nem pago): a receber ' + brl(R.recAb) + ' · a pagar ' + brl(R.despAb) + (R.prevFim == null ? '' : ' · saldo previsto no fim ' + brl(R.prevFim)) + '</div>';
    if (R.atraso > 0.004 || R.atrasoRec > 0.004) h += '<div class="g2f-note">Há ' + (R.atraso > 0.004 ? brl(R.atraso) + ' a pagar' : '') + (R.atraso > 0.004 && R.atrasoRec > 0.004 ? ' e ' : '') + (R.atrasoRec > 0.004 ? brl(R.atrasoRec) + ' a receber' : '') + ' em atraso de meses anteriores: entram no saldo previsto, não nas receitas e despesas deste período.</div>';
    return h;
  }
  function notaModelo() {
    return '<div class="g2f-note">Receitas e despesas = só o que já foi recebido e pago (inclusive fatura de cartão). O que ainda vence aparece como previsto e não muda o resultado. ' +
      'Compra no cartão vale pelo pagamento da fatura, e o cartão aparece numa linha só nas categorias.</div>';
  }
  function htmlCatsModelo(R) {
    function linhaCat(c, nivel) {
      return '<tr><td' + (nivel ? ' style="padding-left:' + (8 + nivel * 16) + 'px"' : '') + '>' + esc(c.nome) + (c.cartao ? ' <span class="g-badge g-badge--neutral">cartão consolidado</span>' : '') + '<div class="g2f-mut">' + (c.contabil ? 'cód. ' + esc(c.contabil) + ' · ' : '') + c.qtd + ' lançamento(s)</div></td><td class="r">' + brl(c.pago) + '</td><td class="r">' + (c.aberto ? brl(c.aberto) : '—') + '</td><td class="r"><b>' + brl(c.total) + '</b></td></tr>';
    }
    /* PC-1: com grupos, cada grupo mostra o subtotal (macro) e, abaixo, as contas dele (micro). O total é o mesmo. */
    function arvoreLinhas(l, lado) {
      var por = {}, sub = {}, usados = {}, out = '';
      l.forEach(function (c) {
        por[c.key] = c;
        ancestrais(c.key).forEach(function (g) { var s = sub[g.id] = sub[g.id] || { pago: 0, aberto: 0, qtd: 0 }; s.pago += c.pago; s.aberto += c.aberto; s.qtd += c.qtd; });
      });
      arvoreCats(lado === 'in' ? 'income' : 'expense').forEach(function (x) {
        if (x.c.grupo) {
          var s = sub[x.c.id]; if (!s) return;
          out += '<tr style="background:var(--bg2)"><td' + (x.nivel ? ' style="padding-left:' + (8 + x.nivel * 16) + 'px"' : '') + '><b>' + esc(x.c.nome) + '</b><div class="g2f-mut">' + (x.c.contabil ? 'cód. ' + esc(x.c.contabil) + ' · ' : '') + 'grupo · ' + s.qtd + ' lançamento(s)</div></td><td class="r"><b>' + brl(arr2(s.pago)) + '</b></td><td class="r"><b>' + (s.aberto ? brl(arr2(s.aberto)) : '—') + '</b></td><td class="r"><b>' + brl(arr2(s.pago + s.aberto)) + '</b></td></tr>';
        } else if (por[x.c.id]) { usados[x.c.id] = 1; out += linhaCat(por[x.c.id], x.nivel); }
      });
      var resto = l.filter(function (c) { return !usados[c.key]; });   // cartão sem conta, campanhas, contas de outra natureza
      if (resto.length) out += '<tr><td colspan="4" class="g2f-mut"><b>Fora dos grupos</b></td></tr>' + resto.map(function (c) { return linhaCat(c, 0); }).join('');
      return out;
    }
    function tab(lado) {
      var l = listaCats(R, lado), tp = 0, ta = 0, tq = 0;
      if (!l.length) return '<tr><td colspan="4">Sem lançamentos.</td></tr>';
      l.forEach(function (c) { tp += c.pago; ta += c.aberto; tq += c.qtd; });
      var linhas = temArvore() ? arvoreLinhas(l, lado) : l.map(function (c) { return linhaCat(c, 0); }).join('');
      return linhas + '<tr><td><b>Total</b><div class="g2f-mut">' + tq + ' lançamento(s)</div></td><td class="r"><b>' + brl(tp) + '</b></td><td class="r"><b>' + brl(ta) + '</b></td><td class="r"><b>' + brl(tp + ta) + '</b></td></tr>';
    }
    var cab = function (a, b) { return '<thead><tr><th>Categoria</th><th class="r">' + a + '</th><th class="r">' + b + '</th><th class="r">Com previsto</th></tr></thead>'; };
    return '<div class="g-card"><h3>Resultado por categoria · Despesas</h3><div class="g2f-tw"><table class="g2f-tbl">' + cab('Pago', 'A pagar') + '<tbody>' + tab('out') + '</tbody></table></div></div>' +
      '<div class="g-card"><h3>Resultado por categoria · Receitas</h3><div class="g2f-tw"><table class="g2f-tbl">' + cab('Recebido', 'A receber') + '<tbody>' + tab('in') + '</tbody></table></div></div>' + notaModelo();
  }
  /* ano: 12 visões do Livro (uma por mês) para o gráfico do painel */
  function carregarAno(forcar) {
    if (!podeAno()) return;
    var k = S.ano + '|' + (S.visao || 'ig');
    if (!forcar && ANO && ANO.k === k && (ANO.carregando || Date.now() - ANO.em < 300000)) return;
    var a = ANO = { k: k, em: Date.now(), carregando: true, meses: [] }, ps = [];
    for (var m = 1; m <= 12; m++) ps.push(rpc('v39_fin_overview', C({ p_year: S.ano, p_month: m })).catch(function () { return null; }));
    Promise.all(ps).then(function (r) {
      if (ANO !== a) return; a.meses = r; a.carregando = false; a.em = Date.now();
      var x = $('g2f-dash'); if (x && !S.aberto) { x.remove(); pintarDash(); }
      if (S.aberto && S.aba === 'painel' && $('g2f-bd') && D.dados) corpo(htmlDash(true));
    });
  }
  function modelosAno() {
    if (!ANO || ANO.carregando || ANO.k !== S.ano + '|' + (S.visao || 'ig') || !ANO.meses.length) return null;
    return ANO.meses.map(function (o, i) { return o ? modeloPeriodo(S.ano + '-' + pad(i + 1) + '-01', ymFim(S.ano + '-' + pad(i + 1)), o.livro, null) : null; });
  }
  function tRel() {
    var hj0 = new Date();
    S.relSeq = (S.relSeq || 0) + 1;   // FIN-P2C (F36): o consolidado de filiais acompanha o relatório
    return Promise.all([rpc('v39_fin_report', C({ p_year: S.ano, p_month: S.relMes ? S.mes : null })),
      rpc('v39_fin_overview', C({ p_year: hj0.getFullYear(), p_month: hj0.getMonth() + 1 })).catch(function () { return null; }),
      carregarAPagar().catch(function () { APAGAR = []; PREV = []; return []; }),
      pode('financial.campaigns.view') ? rpcCamps().catch(function () { return CAMPS || []; }) : Promise.resolve([]),
      Promise.all((S.relMes ? [S.mes] : [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]).map(function (m) { return rpc('v39_fin_overview', C({ p_year: S.ano, p_month: m })).catch(function () { return null; }); }))]).then(function (rr) {
      var x = rr[0], saldoHoje = rr[1] ? saldoDe(rr[1]) : null, ovs = rr[4] || []; CAMPS = rr[3] || [];
      var p = x.periodo || {}, r = x.resultado || {}, f = x.fluxo || {}, tit = (S.relMes ? MESES[S.mes - 1] + '/' : 'Ano ') + S.ano;
      var h = '<div class="g2f-tool g2f-noprint"><select data-c="relMes" style="flex:1 1 180px"><option value="1"' + (S.relMes ? ' selected' : '') + '>Mês selecionado</option><option value="0"' + (!S.relMes ? ' selected' : '') + '>Ano inteiro</option></select>' + btn('imprimir', 'Imprimir / PDF', 'file', 'g2f-soft') + btn('expContador', 'Para o contador', 'dl', 'g2f-soft') + '</div>';
      h += '<div class="g-card"><h3>' + esc(x.entidade || 'Igreja') + ' — Relatório financeiro ' + esc(tit) + '</h3><div class="g2f-mut">' + (x.documento ? 'CNPJ ' + esc(x.documento) + ' · ' : '') + 'Período ' + dataBR(p.inicio) + ' a ' + dataBR(p.fim) + ' · ' + (p.definitivo ? 'meses fechados (definitivo)' : 'PRÉVIA: há mês aberto no período') + ' · gerado em ' + esc(new Date(p.geradoEm || Date.now()).toLocaleString('pt-BR')) + '</div></div>';
      var kP = S.ano + '-' + pad(S.mes), d1 = S.relMes ? kP + '-01' : S.ano + '-01-01', d2 = S.relMes ? ymFim(kP) : S.ano + '-12-31', livroP = [];
      ovs.forEach(function (o) { if (o && o.livro) livroP = livroP.concat(o.livro); });
      var R = modeloPeriodo(d1, d2, livroP, f.caixaInicial != null && String(f.caixaInicial) !== '' ? num(f.caixaInicial) : null);
      h += avisoCorte(ovs) + resumoModelo(R, null, S.relMes ? 'Saldo final do mês' : 'Saldo final do ano');
      if (ovs.some(function (o) { return !o; })) h += '<div class="g-alert g-alert--warning">Não foi possível carregar todos os meses: os totais podem estar incompletos. Atualize a tela.</div>';
      h += saldoHoje == null ? aviso('<b>Não foi possível calcular o saldo previsto</b> (o saldo de hoje não carregou). Atualize a tela.') : blocoFuturo(futuroCalc(saldoHoje));
      h += htmlCatsModelo(R);
      h += '<div class="g-card"><h3>Fluxo de caixa (método direto)</h3><div class="g2f-tw"><table class="g2f-tbl"><tbody><tr><td>Caixa inicial (todas as contas)</td><td class="r">' + brl(f.caixaInicial) + '</td></tr>' +
        (f.recebimentos || []).map(function (y) { return '<tr><td>+ ' + esc(y.nome) + '</td><td class="r g2f-pos">' + brl(y.valor) + '</td></tr>'; }).join('') +
        (f.pagamentos || []).map(function (y) { return '<tr><td>− ' + esc(y.nome) + '</td><td class="r g2f-neg">' + brl(y.valor) + '</td></tr>'; }).join('') +
        '<tr><td>Pagamento de faturas de cartão</td><td class="r">' + brl(f.liquidacaoCartao) + '</td></tr><tr><td>Saldos iniciais lançados no período</td><td class="r">' + brl(f.saldosIniciais) + '</td></tr><tr><td>Transferências (líquido)</td><td class="r">' + brl(f.transferencias) + '</td></tr>' +
        (num(f.ajustes) ? '<tr><td>Ajustes</td><td class="r">' + brl(f.ajustes) + '</td></tr>' : '') + '<tr><td><b>Caixa final</b></td><td class="r"><b>' + brl(f.caixaFinal) + '</b></td></tr></tbody></table></div></div>';
      h += '<div class="g-card"><h3>Contas: saldo e conciliação</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Conta</th><th class="r">Inicial</th><th class="r">Entradas</th><th class="r">Saídas</th><th class="r">Final</th><th class="r">Extrato</th><th class="r">Não conciliado</th></tr></thead><tbody>' +
        (x.contas || []).map(function (a) { return '<tr><td>' + esc(a.nome) + '</td><td class="r">' + brl(a.inicial) + '</td><td class="r">' + brl(a.entradas) + '</td><td class="r">' + brl(-num(a.saidas)) + '</td><td class="r"><b>' + brl(a.final) + '</b></td><td class="r">' + (a.saldoExtrato != null ? brl(a.saldoExtrato) : '—') + '</td><td class="r">' + (a.naoConciliados || 0) + ' (' + brl(a.valorNaoConciliado) + ')</td></tr>'; }).join('') + '</tbody></table></div></div>';
      if (S.relMes) {
        (x.contas || []).forEach(function (a) {
          if (!(a.movimentos || []).length) return;
          h += '<div class="g-card"><h3>Razão · ' + esc(a.nome) + '</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Data</th><th>Descrição</th><th>Categoria</th><th class="r">Valor</th><th>Comp.</th></tr></thead><tbody>' +
            a.movimentos.map(function (m) { return '<tr><td>' + dataBR(m.data) + '</td><td>' + esc(m.descricao) + (m.pessoa ? '<div class="g2f-mut">' + esc(m.pessoa) + '</div>' : '') + '</td><td>' + esc(m.categoria) + (m.contabil ? ' (' + esc(m.contabil) + ')' : '') + '</td><td class="r ' + (num(m.valor) < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(m.valor) + '</td><td>' + (m.comprovante ? '✔' : '—') + '</td></tr>'; }).join('') + '</tbody></table></div></div>';
        });
      } else {
        var trava = {}; (x.mensal || []).forEach(function (m) { trava[m.mes] = m.fechado; });
        var mm = ovs.map(function (o, i) { return o ? modeloPeriodo(S.ano + '-' + pad(i + 1) + '-01', ymFim(S.ano + '-' + pad(i + 1)), o.livro, null) : null; });
        h += '<div class="g-card"><h3>Mês a mês</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Mês</th><th class="r">Receitas</th><th class="r">Despesas</th><th class="r">Resultado</th><th></th></tr></thead><tbody>' +
          mm.map(function (m, i) { return m ? '<tr><td>' + MESES[i] + '</td><td class="r">' + brl(m.rec) + '</td><td class="r">' + brl(m.desp) + '</td><td class="r ' + (m.resultado < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(m.resultado) + '</td><td>' + (trava[i + 1] ? '\uD83D\uDD12' : '') + '</td></tr>' : '<tr><td>' + MESES[i] + '</td><td colspan="4">sem dados</td></tr>'; }).join('') + '</tbody></table></div></div>';
      }
      var cp = x.contasPagar || [], cr = x.compromissos || [];
      h += '<div class="g-card"><h3>Contas a pagar (' + cp.length + ') · posição de hoje</h3>' + (cp.length ? '<div class="g2f-tw"><table class="g2f-tbl"><tbody>' + cp.map(function (e) { return '<tr><td>' + esc(e.descricao) + '<div class="g2f-mut">' + esc(e.fornecedor || '') + '</div></td><td>' + dataBR(e.vencimento) + '</td><td class="r">' + brl(e.saldo) + '</td><td>' + esc(ROT.desp[e.status] || e.status) + '</td></tr>'; }).join('') + '</tbody></table></div>' : '<div class="g-empty">Nada a pagar.</div>') + '</div>';
      h += '<div class="g-card"><h3>Compromissos a receber (' + cr.length + ') · posição de hoje</h3>' + (cr.length ? '<div class="g2f-tw"><table class="g2f-tbl"><tbody>' + cr.map(function (c) { return '<tr><td>' + esc(c.pessoa) + '<div class="g2f-mut">' + esc(c.campanha) + '</div></td><td class="r">' + brl(c.saldo) + '</td><td>' + (c.proximo ? dataBR(c.proximo) : '—') + '</td><td>' + esc(ROT.comp[c.status] || c.status) + '</td></tr>'; }).join('') + '</tbody></table></div>' : '<div class="g-empty">Nada a receber.</div>') + '<div class="g2f-mut">Compromissos não são receita até o recebimento.</div></div>';
      var cv = x.comprovantes || [], sem = cv.filter(function (c) { return /sem comprovante/.test(c.arquivo); }).length;
      h += '<div class="g-card"><h3>Relação de comprovantes (' + cv.length + (sem ? ', ' + sem + ' sem comprovante' : '') + ')</h3>' + (cv.length ? '<div class="g2f-tw"><table class="g2f-tbl"><tbody>' + cv.map(function (c) { return '<tr><td>' + dataBR(c.data) + '</td><td>' + esc(c.descricao) + '<div class="g2f-mut">' + esc(c.conta) + '</div></td><td class="r">' + brl(c.valor) + '</td><td>' + esc(c.arquivo) + '</td></tr>'; }).join('') + '</tbody></table></div>' : '<div class="g-empty">Sem movimentos.</div>') + '</div>';
      corpo(h);
    });
  }

  /* ───────────── CONVÊNIOS: lista, cadastro e prestação de contas (FIN-ALL-20) ───────────── */
  var GRANTS = [], GREP = null;   // GREP = prestação de contas aberta { g, de, ate, d }
  /* PC-2: despesa/entrada com VERBA DE CONVÊNIO. GVINC = { despesas: {id: convenioId}, lancamentos: {id: convenioId} } (sem o SQL PC_2: semSql) */
  var GVINC = null;
  function convPrep() {
    var ps = [];
    if (!GRANTS.length && (pode('financial.book.view') || pode('financial.reports.view'))) ps.push(rpc('v39_fin_grants_list', C({})).then(function (l) { GRANTS = Array.isArray(l) ? l : []; }).catch(function () {}));
    ps.push(rpc('v39_fin_grant_items_map', C({})).then(function (m) { GVINC = { despesas: (m && m.despesas) || {}, lancamentos: (m && m.lancamentos) || {} }; })
      .catch(function () { GVINC = { despesas: {}, lancamentos: {}, semSql: true }; }));
    return Promise.all(ps);
  }
  function convPor(id) { return id ? GRANTS.filter(function (g) { return g.id === id; })[0] || null : null; }
  function convAtivos(atual) { return GRANTS.filter(function (g) { return emAndamento(g) || g.id === atual; }); }
  function convRot(g) { return g.concedente + (g.numero ? ' nº ' + g.numero : '') + (g.disponivel != null ? ' · disponível ' + brl(g.disponivel) : ''); }
  function convDe(tipo, id) { var m = GVINC && GVINC[tipo === 'ent' ? 'lancamentos' : 'despesas']; return (m && id && m[id]) || ''; }
  function catNoConv(catId, g) { var l = (g && g.contasContabeis) || []; if (!l.length || !catId) return true; return l.some(function (k) { return ehDescendente(catId, k); }); }
  // campos do formulário: tipo 'desp' | 'ent'; catDe(v) = conta contábil escolhida; valorDe(v) = valor do lançamento
  function camposConv(atual, tipo, catDe, valorDe, visExtra) {
    var lista = convAtivos(atual), ent = tipo === 'ent';
    var mostra = function (v) { return lista.length > 0 && !(GVINC && GVINC.semSql) && (!visExtra || visExtra(v)); };
    return [
      { k: 'convenioId', l: ent ? 'É recurso de convênio?' : 'A verba sai de um convênio?', t: 'select', o: lista.map(function (g) { return [g.id, convRot(g)]; }), v: atual || '',
        vazio: ent ? '— não, é recurso próprio —' : '— não, é verba própria —', vis: mostra,
        h: ent ? 'Escolha o convênio se este dinheiro é repasse dele. A entrada aparece na prestação de contas.' : 'Escolha o convênio se esta despesa é paga com a verba dele. Ela entra no comprometido do convênio e na prestação de contas.' },
      { t: 'preview', vis: function (v) { return mostra(v) && !!v.convenioId; }, gen: function (v) {
        var g = convPor(v.convenioId); if (!g) return '';
        var out = [], val = num(valorDe ? valorDe(v) : 0);
        if (g.conta) out.push('Conta bancária do convênio: <b>' + esc(g.conta) + '</b>. ' + (ent ? 'Receba nela.' : 'Pague por ela') + ' — outra conta aparece como divergência na prestação de contas.');
        if (!ent && g.disponivel != null) { var sobra = arr2(num(g.disponivel) - (atual === g.id ? 0 : val)); out.push('Disponível no convênio: ' + brl(g.disponivel) + (val > 0 && atual !== g.id ? ' · depois desta despesa: <b class="' + (sobra < 0 ? 'g2f-neg' : '') + '">' + brl(sobra) + '</b>' : '') + (sobra < 0 ? ' ⚠ acima do valor do convênio' : '')); }
        if (!catNoConv(catDe(v), g)) out.push('⚠ A conta contábil escolhida <b>não é uma das contas do convênio</b>. Confira (Convênios › Editar mostra as contas dele).');
        return out.join('<br>'); } },
      { k: 'motivoConv', l: 'Motivo da troca ou retirada do convênio', t: 'textarea', req: true, vis: function (v) { return mostra(v) && !!atual && (v.convenioId || '') !== atual; }, h: 'Fica registrado no histórico (mínimo 5 letras).' }
    ];
  }
  function vincularConv(tipo, id, atual, v, estrito) {
    var novo = v.convenioId || '';
    if (!id || novo === (atual || '') || (GVINC && GVINC.semSql)) return Promise.resolve('');
    var p = { convenioId: novo || null, motivo: v.motivoConv || null }; p[tipo === 'ent' ? 'lancamentoId' : 'despesaId'] = id;
    return rpc('v39_fin_grant_link', C({ p: p })).then(function (r) {
      if (GVINC) { var m = GVINC[tipo === 'ent' ? 'lancamentos' : 'despesas']; if (novo) m[id] = novo; else delete m[id]; }
      var g = convPor(novo); GRANTS = [];   // comprometido mudou: recarrega na próxima vez
      return novo ? ' Vinculada ao convênio ' + (g ? g.concedente : '') + '.' + (r && r.contaForaDoConvenio ? ' Atenção: a conta contábil não é uma das contas do convênio.' : '') : ' Convênio retirado.';
    }, function (er) { if (estrito) throw er; return ' ATENÇÃO: o convênio NÃO foi vinculado (' + traduz(er) + ').' + (tipo === 'ent' ? '' : ' Use o botão "Convênio" na despesa para tentar de novo.'); });
  }
  // botão "Convênio" da lista de despesas: vincula, troca ou retira (também para despesa já aprovada ou paga)
  function formConvDesp(id) {
    var e = despesa(id); if (!e) return;
    return convPrep().then(function () {
      var atual = convDe('desp', id);
      if (!convAtivos(atual).length) return toast(GVINC && GVINC.semSql ? 'Falta rodar o SQL PC_2_convenio_vinculo_aplicar.sql no Supabase.' : 'Nenhum convênio em execução. Cadastre em Convênios.');
      form('Convênio · ' + e.descricao, [{ t: 'info', l: 'Despesa de ' + brl(e.aprovado || e.valor) + (e.categoria ? ' · ' + esc(e.categoria) : '') + '.' }]
        .concat(camposConv(atual, 'desp', function () { return e.categoriaId; }, function () { return e.aprovado || e.valor; })), 'Salvar', function (v) {
        if ((v.convenioId || '') === (atual || '')) return 'Nada mudou.';
        return vincularConv('desp', id, atual, v, true).then(function (m) { return m.trim(); });
      });
    });
  }
  var ROT_CONV = {
    origem: { 'public': 'Recurso público', 'private': 'Recurso privado', 'international': 'Recurso internacional', 'other': 'Outra origem' },
    st: { draft: 'Rascunho', active: 'Em execução', reporting: 'Em prestação de contas', closed: 'Encerrado', cancelled: 'Cancelado' }
  };
  var ORIGENS = [['public', 'Recurso público'], ['private', 'Recurso privado'], ['international', 'Recurso internacional'], ['other', 'Outra origem']];
  var SITUACOES = [['active', 'Em execução'], ['reporting', 'Em prestação de contas'], ['draft', 'Rascunho'], ['closed', 'Encerrado'], ['cancelled', 'Cancelado']];
  var INSTR = [['convenio', 'Convênio'], ['termo_fomento', 'Termo de fomento'], ['termo_colaboracao', 'Termo de colaboração'], ['acordo_cooperacao', 'Acordo de cooperação'],
    ['emenda_parlamentar', 'Emenda parlamentar'], ['contrato_patrocinio', 'Contrato de patrocínio'], ['doacao_vinculada', 'Doação vinculada'], ['outro', 'Outro']];
  function emAndamento(g) { var s = g.status || 'active'; return s === 'active' || s === 'reporting'; }
  function instrRot(c) { for (var i = 0; i < INSTR.length; i++) if (INSTR[i][0] === c) return INSTR[i][1]; return c ? String(c) : ''; }
  function convFim(g) { return g && g.fim ? String(g.fim).slice(0, 10) : ''; }
  function convStPill(g) { var s = g.status || 'active'; return pill((ROT_CONV.st[s] || s).toLowerCase(), s === 'active' ? 'verde' : s === 'reporting' ? 'amarelo' : 'cinza'); }
  function convAlertas(g) {
    var out = [], fim = convFim(g), hj = hoje();
    if (emAndamento(g) && fim) {
      var d = difDias(hj, fim);
      if (d < 0) out.push(pill('vigência encerrada em ' + dataBR(fim), 'vermelho'));
      else if (d <= 60) out.push(pill('vence em ' + d + ' dia(s)', 'amarelo'));
    }
    if (!g.contaId && g.origem === 'public' && emAndamento(g)) out.push(pill('sem conta bancária', 'amarelo'));
    if (num(g.divergencias) > 0) out.push(pill(num(g.divergencias) + ' lançamento(s) com conta divergente', 'amarelo'));
    if (g.contasContabeis && !g.contasContabeis.length && emAndamento(g)) out.push(pill('sem conta contábil ligada', 'cinza'));
    return out.join(' ');
  }
  function cardConv(g, i) {
    var val = num(g.valor), gasto = num(g.gasto), rec = num(g.recebido), pc = val > 0 ? Math.round(gasto / val * 100) : 0, acts = [];
    if (pode('financial.reports.view')) acts.push(bt('relConv', i, 'Prestação de contas'));
    if (pode('financial.accounts.manage')) acts.push(bt('editConv', i, 'Editar', 'sec'));
    if (pode('financial.accounts.manage') && ['closed', 'cancelled'].indexOf(g.status || 'active') < 0) acts.push(bt('fimConv', i, 'Finalizar', 'sec'), bt('excConv', i, 'Excluir', 'sec'));
    var vig = (g.inicio ? dataBR(String(g.inicio).slice(0, 10)) : '—') + ' a ' + (convFim(g) ? dataBR(convFim(g)) : '—');
    var al = convAlertas(g);
    return '<div class="g-card"><div class="row g2f-mv" style="border:none;padding:0 0 8px"><span class="g2f-ri pri">' + ic('bank') + '</span><div class="info"><div class="nm">' + esc(g.concedente) + ' ' + convStPill(g) + '</div>' +
      '<div class="sb">' + esc([instrRot(g.instrumento), g.numero ? 'nº ' + g.numero : '', ROT_CONV.origem[g.origem] || ''].filter(Boolean).join(' · ')) + '</div>' +
      '<div class="sb">' + esc(g.objeto) + '</div><div class="sb">Vigência: ' + esc(vig) + (g.conta ? ' · conta: ' + esc(g.conta) : '') + (g.documento ? ' · CNPJ/CPF do concedente: ' + esc(cnpjFmt(g.documento)) : '') + '</div>' +
      (g.contasContabeis && g.contasContabeis.length ? '<div class="sb">Contas contábeis: ' + esc(g.contasContabeis.map(function (id) { var k = catPor(id); return k ? rotCat(k) : '?'; }).join(', ')) + '</div>' : '') + '</div>' +
      '<div class="g2f-acts g2f-noprint">' + acts.join('') + '</div></div>' +
      '<div class="stats">' + stat('Valor do convênio', val > 0 ? brl(val) : '—', 'pri', 'bank', '', num(g.contrapartida) > 0 ? 'contrapartida ' + brl(g.contrapartida) : '') +
        stat('Recebido', brl(rec), 'in', 'down', 'g2f-pos') + stat('Gasto', brl(gasto), 'out', 'up', 'g2f-neg', val > 0 ? pc + '% do valor' : '') +
        stat('Saldo na conta', brl(g.saldo), 'pri', 'wallet', num(g.saldo) < 0 ? 'g2f-neg' : '') + '</div>' +
      (val > 0 ? '<div class="g2f-prog" role="img" aria-label="' + pc + '% do valor gasto"><i style="width:' + Math.min(100, pc) + '%"></i></div>' : '') +
      (g.comprometido != null && (num(g.despesasVinculadas) > 0 || num(g.comprometido) > 0) ? '<div class="g2f-note" style="margin-top:6px">Despesas vinculadas: <b>' + num(g.despesasVinculadas) + '</b> · comprometido <b>' + brl(g.comprometido) + '</b>' + (g.disponivel != null ? ' · disponível <b class="' + (num(g.disponivel) < 0 ? 'g2f-neg' : '') + '">' + brl(g.disponivel) + '</b>' : '') + '</div>' : '') +
      (al ? '<div style="margin-top:8px">' + al + '</div>' : '') + '</div>';
  }
  function htmlConv() {
    var h = '<div class="g2f-tool g2f-noprint">' + (pode('financial.accounts.manage') ? btn('novoConv', 'Novo convênio', 'plus') : '') + '</div>';
    if (temInstituto()) h += '<div class="g2f-note" style="margin-top:0">Aparecem os convênios do CNPJ escolhido no seletor do topo (<b>' + esc(visaoRot()) + '</b>).</div>';
    if (!GRANTS.length) return h + '<div class="g-card"><div class="g-empty">Nenhum convênio cadastrado' + (temInstituto() ? ' em ' + esc(visaoRot()) : '') + '.' + (pode('financial.accounts.manage') ? ' Toque em “Novo convênio”.' : '') + '</div></div>';
    var ativos = GRANTS.filter(emAndamento), outros = GRANTS.filter(function (g) { return !emAndamento(g); });
    function som(l, k) { return arr2(l.reduce(function (t, g) { return t + num(g[k]); }, 0)); }
    h += '<div class="stats">' + stat('Em andamento', ativos.length, 'pri', 'bank', '', 'convênio(s)') + stat('Valor total', brl(som(ativos, 'valor')), 'pri', 'file') +
      stat('Gasto', brl(som(ativos, 'gasto')), 'out', 'up', 'g2f-neg') + stat('Saldo nas contas', brl(som(ativos, 'saldo')), 'pri', 'wallet') + '</div>';
    ativos.forEach(function (g) { h += cardConv(g, GRANTS.indexOf(g)); });
    if (outros.length) { h += '<h2 class="g-section-title">Rascunhos, encerrados e cancelados</h2>'; outros.forEach(function (g) { h += cardConv(g, GRANTS.indexOf(g)); }); }
    return h + '<div class="g2f-note">Recebido, gasto e saldo vêm da <b>conta bancária do convênio</b> (só lançamentos efetivados). Recurso público exige conta bancária específica (Lei 13.019/14, art. 51). A prestação de contas sai com o cabeçalho e o CNPJ da entidade. ' +
      'As <b>contas contábeis do convênio</b> (um grupo vale para todas as contas dentro dele) organizam a prestação e acusam divergência: despesa ou receita do convênio feita por outra conta bancária, ou lançamento na conta do convênio com conta contábil de fora.</div>';
  }
  function tConv() {
    if (GREP) return Promise.resolve(desenharRelConv());
    return rpc('v39_fin_grants_list', C({})).then(function (l) { GRANTS = Array.isArray(l) ? l : []; corpo(htmlConv()); });
  }
  function formConv(g) {
    g = g || {};
    var ligadas = {}; (g.contasContabeis || []).forEach(function (id) { ligadas[id] = 1; });
    var contas = ((S.cat && S.cat.contas) || []).filter(function (a) { return a.status === 'active' && a.tipo !== 'cash' || a.id === g.contaId; }).map(function (a) { return [a.id, a.nome + ' · ' + (ROT.conta[a.tipo] || a.tipo)]; });
    form(g.id ? 'Editar convênio' : 'Novo convênio', [
      { t: 'info', l: 'Cada convênio usa <b>uma conta bancária própria</b>: o que entra e sai dessa conta forma a prestação de contas. Cadastre a conta antes em <b>Cadastros › Contas</b>. Recurso público <b>em execução</b> exige conta específica.' },
      { k: 'origem', l: 'Origem do recurso', t: 'select', o: ORIGENS, v: g.origem || 'public', vazio: false },
      { k: 'instrumento', l: 'Instrumento', t: 'select', o: INSTR, v: g.instrumento || 'outro', vazio: false },
      { k: 'situacao', l: 'Situação do convênio', t: 'select', o: SITUACOES, v: g.status || 'active', vazio: false, h: 'Em execução: recebendo e gastando. Em prestação de contas: acabou a vigência e falta prestar contas. Encerrado ou cancelado: sai da lista principal.' },
      { k: 'concedente', l: 'Concedente (quem repassa o recurso)', v: g.concedente, req: true },
      { k: 'documento', l: 'CNPJ ou CPF do concedente', v: g.documento ? cnpjFmt(g.documento) : '' },
      { k: 'numero', l: 'Número do instrumento', v: g.numero },
      { k: 'objeto', l: 'Objeto (o que o convênio financia)', t: 'textarea', v: g.objeto, req: true },
      { k: 'inicio', l: 'Início da vigência', t: 'date', v: g.inicio ? String(g.inicio).slice(0, 10) : '' },
      { k: 'fim', l: 'Fim da vigência', t: 'date', v: convFim(g) },
      { k: 'valor', l: 'Valor do convênio', t: 'money', v: g.valor }, { k: 'contrapartida', l: 'Contrapartida da entidade (se houver)', t: 'money', v: g.contrapartida },
      { k: 'contaId', l: 'Conta bancária do convênio', t: 'select', o: contas, v: g.contaId || '', vazio: '— sem conta (só se não for recurso público em execução) —' },
      { t: 'info', l: '<b>Contas contábeis do convênio</b>: marque as contas (ou o grupo inteiro, ex.: 4.4 Projetos sociais e convênios) onde entram e saem os recursos deste convênio. Marcar um grupo vale para todas as contas dentro dele. ' +
        (temArvore() ? '' : 'Dica: organize antes o plano de contas em grupos (Cadastros › Plano de contas).') },
      { k: 'contasContabeis', l: 'Contas contábeis', t: 'checks', o: arvoreCats(null).filter(function (x) { return (x.c.natureza === 'income' || x.c.natureza === 'expense') && (x.c.ativa || ligadas[x.c.id]); })
          .map(function (x) { return [x.c.id, new Array(x.nivel + 1).join('— ') + rotCat(x.c) + (x.c.grupo ? ' (grupo)' : '') + ' · ' + (ROT.nat[x.c.natureza] || x.c.natureza), !!ligadas[x.c.id]]; }) },
      { k: 'obs', l: 'Observações', t: 'textarea', v: g.obs }
    ], 'Salvar', function (v) {
      var conc = String(v.concedente || '').trim(), obj = String(v.objeto || '').trim();
      if (conc.length < 3 || obj.length < 5) return Promise.reject(new Error('Informe o concedente com ao menos 3 letras e o objeto com ao menos 5 letras.'));
      if (v.origem === 'public' && v.situacao === 'active' && !v.contaId) return Promise.reject(new Error('GRANT_ACCOUNT_REQUIRED'));
      if (v.inicio && v.fim && v.fim < v.inicio) return Promise.reject(new Error('A data final da vigência é anterior ao início.'));
      var p = { origem: v.origem, instrumento: v.instrumento, status: v.situacao || 'active', concedente: conc, documento: v.documento || '', numero: v.numero || '', objeto: obj, inicio: v.inicio || '', fim: v.fim || '', valor: v.valor, contrapartida: v.contrapartida, contaId: v.contaId || '', obs: v.obs || '',
        contasContabeis: v.contasContabeis || [] };
      if (g.id) p.id = g.id;
      return rpc('v39_fin_grant_save', C({ p: p })).then(function () { return 'Convênio salvo.'; });
    });
  }
  function formPeriodoConv(g) {
    var hj = hoje(), fim = convFim(g), de0 = g.inicio ? String(g.inicio).slice(0, 10) : '', ate0 = fim && fim < hj ? fim : hj;
    form('Prestação de contas · ' + g.concedente, [
      { t: 'info', l: 'Escolha o período. Em branco, vale a vigência do convênio (do início ao fim, ou até hoje se ainda estiver em andamento).' },
      { k: 'de', l: 'De', t: 'date', v: de0 }, { k: 'ate', l: 'Até', t: 'date', v: ate0 }
    ], 'Gerar prestação', function (v) {
      if (v.de && v.ate && v.ate < v.de) return Promise.reject(new Error('A data final é anterior à inicial.'));
      return rpc('v39_fin_grant_report', C({ p_grant: g.id, p_de: v.de || null, p_ate: v.ate || null })).then(function (d) { GREP = { g: g, de: v.de || '', ate: v.ate || '', d: d || {} }; return false; });
    });
  }
  /* Entradas e saídas do período SEM saldo inicial, transferências e estornos (o estorno abate o que desfez). Saldo final = inicial + entradas − saídas + transferências + saldo lançado no período. */
  function convTotais(R) {
    var mov = R.movimentos || [], ent = 0, sai = 0, tr = 0, ab = 0, sem = 0;
    mov.forEach(function (m) {
      var v = num(m.valor), t = String(m.tipo || '');
      if (t === 'reversal' && /^(opening_balance|transfer_in|transfer_out)$/.test(String(m.origTipo || ''))) t = String(m.origTipo);   // FIN-P2B (F14): vale o tipo do original
      if (t === 'opening_balance') ab += v;
      else if (t === 'transfer_in' || t === 'transfer_out') tr += v;
      else if (t === 'reversal') { if (v > 0) sai -= v; else ent -= -v; }
      else if (v > 0) ent += v; else sai += -v;
      if (!m.comprovante && Math.abs(v) > 0.004 && t !== 'opening_balance' && t !== 'reversal' && t !== 'transfer_in' && t !== 'transfer_out') sem++;
    });
    ent = arr2(ent); sai = arr2(sai); tr = arr2(tr); ab = arr2(ab);
    var calc = arr2(num(R.saldoInicial) + ent - sai + tr + ab);
    return { ent: ent, sai: sai, tr: tr, ab: ab, sem: sem, dif: arr2(num(R.saldoFinal) - calc) };
  }
  function desenharRelConv() {
    var R = GREP.d || {}, c = R.convenio || {}, e = R.entidade || {}, p = R.periodo || {}, mov = (R.movimentos || []).slice(), cats = R.porCategoria || [], T = convTotais(R);
    mov.sort(function (a, b) { return String(a.data).localeCompare(String(b.data)); });
    var codPor = {}; cats.forEach(function (x) { codPor[x.categoria] = x.contabil || ''; });
    var rec = cats.filter(function (x) { return x.natureza === 'income' && Math.abs(num(x.valor)) > 0.004; }), des = cats.filter(function (x) { return x.natureza === 'expense' && Math.abs(num(x.valor)) > 0.004; });
    var semCod = cats.filter(function (x) { return (x.natureza === 'income' || x.natureza === 'expense') && !String(x.contabil || '').trim() && Math.abs(num(x.valor)) > 0.004; }).length;
    function tabCat(l, neg) {
      if (!l.length) return '<tr><td colspan="3">Sem lançamentos no período.</td></tr>';
      var t = 0;
      return l.map(function (x) { var v = neg ? -num(x.valor) : num(x.valor); t += v; return '<tr><td>' + esc(x.contabil || '—') + '</td><td>' + esc(x.caminho || x.categoria) + (x.noConvenio === false ? ' <span class="g-badge g-badge--warning">fora do convênio</span>' : '') + '</td><td class="r">' + brl(v) + '</td></tr>'; }).join('') +
        '<tr><td colspan="2"><b>Total</b></td><td class="r"><b>' + brl(arr2(t)) + '</b></td></tr>';
    }
    var h = '<div class="g2f-tool g2f-noprint">' + btn('convVoltar', 'Convênios', 'chevl', 'g2f-soft') + btn('imprimir', 'Imprimir / PDF', 'file', 'g2f-soft') + btn('csvConv', 'Exportar CSV', 'dl', 'g2f-soft') + btn('relConvAtual', 'Alterar período', 'cal', 'g2f-soft') + '</div>';
    h += '<div class="g-card"><h3>' + esc(e.nome || 'Entidade') + '</h3><div class="g2f-mut">' + (e.cnpj ? 'CNPJ ' + esc(cnpjFmt(e.cnpj)) + ' · ' : '') + (e.presidente ? 'Presidente: ' + esc(e.presidente) : '') + '</div>' +
      '<div style="font-size:16px;font-weight:800;margin-top:10px">Prestação de contas — ' + esc(instrRot(c.instrumento) || 'Convênio') + (c.numero ? ' nº ' + esc(c.numero) : '') + '</div>' +
      '<div class="g2f-mut" style="margin-top:4px">Período: <b>' + dataBR(p.de) + ' a ' + dataBR(p.ate) + '</b> · gerado em ' + esc(new Date().toLocaleString('pt-BR')) + '</div></div>';
    h += '<div class="g-card"><h3>Convênio</h3><div class="g2f-tw"><table class="g2f-tbl"><tbody>' +
      '<tr><td>Concedente</td><td>' + esc(c.concedente) + (c.documento ? ' · ' + esc(cnpjFmt(c.documento)) : '') + '</td></tr>' +
      '<tr><td>Objeto</td><td>' + esc(c.objeto) + '</td></tr>' +
      '<tr><td>Vigência</td><td>' + (c.inicio ? dataBR(String(c.inicio).slice(0, 10)) : '—') + ' a ' + (c.fim ? dataBR(String(c.fim).slice(0, 10)) : '—') + '</td></tr>' +
      '<tr><td>Valor / contrapartida</td><td>' + (num(c.valor) > 0 ? brl(c.valor) : '—') + (num(c.contrapartida) > 0 ? ' / ' + brl(c.contrapartida) : '') + '</td></tr>' +
      '<tr><td>Origem · situação</td><td>' + esc((ROT_CONV.origem[GREP.g.origem] || '') + ' · ' + (ROT_CONV.st[c.status] || c.status || '')) + '</td></tr></tbody></table></div></div>';
    h += '<div class="g2f-ext c4" role="group" aria-label="Resumo do período">' +
      '<div class="c"><small>Saldo inicial</small><b>' + brl(R.saldoInicial) + '</b></div>' +
      '<div class="c"><small>Entradas (recursos recebidos)</small><b class="g2f-pos">' + brl(T.ent) + '</b></div>' +
      '<div class="c"><small>Saídas (despesas pagas)</small><b class="g2f-neg">' + brl(T.sai) + '</b></div>' +
      '<div class="c big"><small>Saldo final</small><b class="' + (num(R.saldoFinal) < 0 ? 'g2f-neg' : '') + '">' + brl(R.saldoFinal) + '</b></div></div>';
    if (Math.abs(T.tr) > 0.004 || Math.abs(T.ab) > 0.004) h += '<div class="g2f-note">Fora das entradas e saídas: ' + (Math.abs(T.ab) > 0.004 ? 'saldo inicial lançado no período ' + brl(T.ab) : '') + (Math.abs(T.ab) > 0.004 && Math.abs(T.tr) > 0.004 ? ' · ' : '') + (Math.abs(T.tr) > 0.004 ? 'transferências entre contas (líquido) ' + brl(T.tr) : '') + '. Elas entram no saldo final, mas não são recurso recebido nem despesa.</div>';
    if (Math.abs(T.dif) > 0.01) h += '<div class="g-alert g-alert--warning">⚠ O saldo final difere em <b>' + brl(T.dif) + '</b> do saldo inicial + entradas − saídas + transferências. Confira os lançamentos antes de entregar.</div>';
    if (T.sem) h += '<div class="g-alert g-alert--warning">⚠ <b>' + T.sem + ' lançamento(s) sem comprovante</b> no período. A prestação de contas exige o comprovante de cada despesa.</div>';
    if (semCod) h += '<div class="g-alert g-alert--warning">⚠ <b>' + semCod + ' conta(s) contábil(eis) sem código.</b> Preencha o código em Cadastros › Plano de contas para o contador.</div>';
    // PC-1: contas contábeis do convênio e divergências (a conta bancária continua sendo a fonte dos totais)
    var CC = R.contasContabeis, DV = R.divergencias || {}, fora = R.foraDaConta || [];
    if (CC) {
      h += '<div class="g-card"><h3>Contas contábeis do convênio</h3>' + (CC.length ? '<div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Código</th><th>Conta</th><th>Natureza</th></tr></thead><tbody>' +
        CC.map(function (x) { return '<tr><td>' + esc(x.contabil || '—') + '</td><td>' + esc(x.caminho || x.nome) + (x.grupo ? ' <span class="g-badge g-badge--neutral">grupo: vale para as contas dentro dele</span>' : '') + '</td><td>' + esc(ROT.nat[x.natureza] || x.natureza) + '</td></tr>'; }).join('') + '</tbody></table></div>'
        : '<div class="g-empty">Nenhuma conta contábil ligada a este convênio. Ligue em Editar para conferir as divergências.</div>') + '</div>';
      if (num(DV.contaForaDoConvenio) > 0) h += '<div class="g-alert g-alert--warning">⚠ <b>' + num(DV.contaForaDoConvenio) + ' lançamento(s) na conta bancária do convênio com conta contábil de fora do convênio</b> (marcados abaixo). Confira se a conta contábil está certa ou se o lançamento é mesmo do convênio.</div>';
      if (num(DV.foraDaConta) > 0) h += '<div class="g-alert g-alert--warning">⚠ <b>' + num(DV.foraDaConta) + ' lançamento(s) com conta contábil do convênio feitos por OUTRA conta bancária.</b> Eles não entram nos totais desta prestação (o recurso do convênio deve passar pela conta própria). Veja a lista abaixo.</div>';
    }
    var RV = R.resumoVinculo, DVL = R.despesasVinculadas || [], EVL = R.entradasVinculadas || [];
    if (RV) {
      if (num(DV.vinculoForaDaConta) > 0) h += '<div class="g-alert g-alert--warning">⚠ <b>' + num(DV.vinculoForaDaConta) + ' pagamento(s)/recebimento(s) de lançamentos vinculados ao convênio passaram por OUTRA conta bancária</b> (listados abaixo, marcados “vinculado”). Transfira para a conta do convênio ou justifique na prestação.</div>';
      h += '<div class="g-card"><h3>Despesas e entradas vinculadas ao convênio</h3><div class="g2f-ext c4" role="group" aria-label="Resumo das despesas vinculadas">' +
        '<div class="c"><small>Valor do convênio</small><b>' + (num(c.valor) > 0 ? brl(c.valor) : '—') + '</b></div>' +
        '<div class="c"><small>Comprometido (despesas vinculadas)</small><b>' + brl(RV.comprometido) + '</b></div>' +
        '<div class="c"><small>Pago · a pagar</small><b>' + brl(RV.pago) + '</b><span class="g2f-mut"> · ' + brl(RV.aPagar) + '</span></div>' +
        '<div class="c big"><small>Disponível</small><b class="' + (num(RV.disponivel) < 0 ? 'g2f-neg' : '') + '">' + (RV.disponivel == null ? '—' : brl(RV.disponivel)) + '</b></div></div>' +
        (DVL.length ? '<div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Vencimento</th><th>Despesa</th><th>Conta contábil</th><th>Situação</th><th class="r">Valor</th><th class="r">Pago</th></tr></thead><tbody>' +
          DVL.map(function (d) { return '<tr><td>' + (d.vencimento ? dataBR(d.vencimento) : '—') + '</td><td>' + esc(d.descricao) + (d.fornecedor ? '<div class="g2f-mut">' + esc(d.fornecedor) + '</div>' : '') + '</td><td>' + esc(d.categoria) + (d.contabil ? ' (' + esc(d.contabil) + ')' : '') + (d.noConvenio === false ? ' <span class="g-badge g-badge--warning">conta fora do convênio</span>' : '') + '</td>' +
            '<td>' + esc((ROT.desp[d.status] || d.status || '').toLowerCase()) + (d.cartao ? ' <span class="g-badge g-badge--neutral">cartão</span>' : '') + (d.foraDaConta ? ' <span class="g-badge g-badge--warning">pago por outra conta' + (d.contas ? ': ' + esc(d.contas) : '') + '</span>' : '') + '</td>' +
            '<td class="r">' + brl(d.valor) + '</td><td class="r">' + brl(d.pago) + '</td></tr>'; }).join('') + '</tbody></table></div>'
          : '<div class="g-empty">Nenhuma despesa vinculada. Ao lançar a despesa, escolha o convênio em “A verba sai de um convênio?” (ou use o botão Convênio na despesa).</div>') +
        (EVL.length ? '<div class="g2f-tw" style="margin-top:8px"><table class="g2f-tbl"><thead><tr><th>Data</th><th>Entrada vinculada</th><th>Conta bancária</th><th class="r">Valor</th></tr></thead><tbody>' +
          EVL.map(function (x) { return '<tr><td>' + dataBR(x.data) + '</td><td>' + esc(x.descricao) + '</td><td>' + esc(x.conta || '—') + (x.foraDaConta ? ' <span class="g-badge g-badge--warning">fora da conta do convênio</span>' : '') + '</td><td class="r">' + brl(x.valor) + '</td></tr>'; }).join('') + '</tbody></table></div>' : '') + '</div>';
    }
    var movFora = function (m) { return m.noConvenio === false && (m.tipo === 'income' || m.tipo === 'expense'); };
    h += '<div class="g-card"><h3>Receitas por conta contábil</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Código</th><th>Conta</th><th class="r">Valor</th></tr></thead><tbody>' + tabCat(rec, false) + '</tbody></table></div></div>';
    h += '<div class="g-card"><h3>Despesas por conta contábil</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Código</th><th>Conta</th><th class="r">Valor</th></tr></thead><tbody>' + tabCat(des, true) + '</tbody></table></div></div>';
    h += '<div class="g-card"><h3>Movimentação da conta (' + mov.length + ')</h3>' + (mov.length ? '<div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Data</th><th>Descrição</th><th>Conta contábil</th><th class="r">Valor</th><th>Comp.</th></tr></thead><tbody>' +
      mov.map(function (m) { var cod = m.contabil || codPor[m.categoria]; return '<tr><td>' + dataBR(m.data) + '</td><td>' + esc(m.descricao) + (m.favorecido ? '<div class="g2f-mut">' + esc(m.favorecido) + '</div>' : '') + '</td><td>' + esc(m.categoria) + (cod ? ' (' + esc(cod) + ')' : '') + (movFora(m) ? ' <span class="g-badge g-badge--warning">⚠ fora do convênio</span>' : '') + (m.vinculado ? ' <span class="g-badge g-badge--success">vinculado</span>' : '') + '</td>' +
        '<td class="r ' + (num(m.valor) < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(m.valor) + '</td><td>' + (m.comprovante ? '✔' : '—') + '</td></tr>'; }).join('') + '</tbody></table></div>' : '<div class="g-empty">Sem movimentos no período.</div>') + '</div>';
    if (fora.length) h += '<div class="g-card"><h3>Lançamentos do convênio feitos por outra conta (' + fora.length + ')</h3><div class="g2f-tw"><table class="g2f-tbl"><thead><tr><th>Data</th><th>Descrição</th><th>Conta contábil</th><th>Conta bancária</th><th class="r">Valor</th><th>Comp.</th></tr></thead><tbody>' +
      fora.map(function (m) { return '<tr><td>' + dataBR(m.data) + '</td><td>' + esc(m.descricao) + (m.vinculado ? ' <span class="g-badge g-badge--success">vinculado</span>' : '') + '</td><td>' + esc(m.categoria) + (m.contabil ? ' (' + esc(m.contabil) + ')' : '') + '</td><td>' + esc(m.conta || '—') + '</td><td class="r ' + (num(m.valor) < 0 ? 'g2f-neg' : 'g2f-pos') + '">' + brl(m.valor) + '</td><td>' + (m.comprovante ? '✔' : '—') + '</td></tr>'; }).join('') +
      '</tbody></table></div><div class="g2f-note">Fora dos totais acima. Para entrar na prestação, o pagamento/recebimento precisa passar pela conta bancária do convênio (ou ser transferido para ela).</div></div>';
    h += '<div class="g-card" style="padding-top:26px"><div style="display:flex;gap:28px;flex-wrap:wrap"><div style="flex:1 1 220px;border-top:1px solid var(--g-ink);padding-top:6px;font-size:12px">' + esc(e.presidente || 'Responsável legal') + '<br><span class="g2f-mut">Assinatura do responsável</span></div>' +
      '<div style="flex:1 1 160px;border-top:1px solid var(--g-ink);padding-top:6px;font-size:12px">Local e data<br><span class="g2f-mut">&nbsp;</span></div></div></div>';
    corpo(h);
  }
  function csvConv() {
    if (!GREP) return; var R = GREP.d || {}, mov = R.movimentos || [];
    if (!mov.length) return toast('Nada para exportar.');
    var cod = {}; (R.porCategoria || []).forEach(function (x) { cod[x.categoria] = x.contabil || ''; });
    var lin = [['Data', 'Descricao', 'Conta contabil', 'Codigo contabil', 'Favorecido', 'Valor', 'Comprovante', 'Conta do convenio']].concat(mov.map(function (m) {
      return [dataBR(m.data), m.descricao, m.categoria, m.contabil || cod[m.categoria] || '', m.favorecido || '', String(num(m.valor).toFixed(2)).replace('.', ','), m.comprovante ? 'sim' : 'nao', m.noConvenio === true ? 'sim' : m.noConvenio === false ? 'nao' : ''];
    }));
    var txt = '\ufeff' + lin.map(function (r) { return r.map(csvTxt).join(';'); }).join('\r\n');
    var b = new Blob([txt], { type: 'text/csv;charset=utf-8' }), a = document.createElement('a');
    a.href = URL.createObjectURL(b); a.download = 'prestacao_convenio_' + String((R.convenio || {}).numero || 'sem-numero').replace(/[^A-Za-z0-9_-]+/g, '_') + '.csv'; document.body.appendChild(a); a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  }

  /* ───────────── eventos do Livro ───────────── */
  function achar(lista, id) { return (lista || []).filter(function (x) { return x.id === id; })[0] || null; }
  function acao(p) { return p.then(function (m) { if (m) toast(m); S.cache = null; recarregar(); dashCarregar(true); }).catch(function (e) { console.warn('[2Gather][fin]', e); toast(traduz(e)); }); }
  function umaVez(b, fn) { if (b.disabled) return; b.disabled = true; return fn().then(function () { b.disabled = false; }); }   // FIN-P2D (F45): duplo clique
  function clique(ev) {
    var b = ev.target.closest && ev.target.closest('[data-a]');
    // atalhos do painel (Visão geral) dentro do Financeiro aberto
    var dd = !b && ev.target.closest && ev.target.closest('[data-d]');
    if (dd && $('g2fin') && $('g2fin').contains(dd)) {
      var da = dd.getAttribute('data-d'), dv = dd.getAttribute('data-v');
      ev.stopPropagation();
      if (da === 'abrir' && dv && abasVisiveis().some(function (x) { return x.id === dv; })) { S.aba = dv; S.cartDet = null; GREP = null; S.cache = null; S.navAberto = false; pintarBase(); return recarregar(); }
      if (da === 'mesAnt') return mover(-1);
      if (da === 'mesProx') return mover(1);
      return;
    }
    if (!b || !$('g2fin') || !$('g2fin').contains(b)) return;
    var a = b.getAttribute('data-a'), v = b.getAttribute('data-v');
    ev.stopPropagation();
    switch (a) {
      case 'fechar': return fechar();
      case 'aba': S.aba = v; S.cartDet = null; GREP = null; S.cache = null; S.navAberto = false; (S.secAba = S.secAba || {})[secaoDe(v).id] = v; pintarBase(); return recarregar();
      case 'secao': return irSecao(v);
      case 'menuNav': { S.navAberto = !S.navAberto; var nv = $('g2f-nav'); if (nv) nv.classList.toggle('aberto', S.navAberto); b.setAttribute('aria-expanded', S.navAberto ? 'true' : 'false'); return; }
      case 'mesSel': S.mes = Math.max(1, Math.min(12, parseInt(v, 10) || S.mes)); S.cache = null; pintarBase(); return recarregar();
      case 'anoAnt': S.ano--; S.cache = null; pintarBase(); return recarregar();
      case 'anoProx': S.ano++; S.cache = null; pintarBase(); return recarregar();
      case 'cadSec': S.cadSec = v; S.cache = null; return recarregar();
      case 'verReaberto': S.ano = +v.split('-')[0]; S.mes = +v.split('-')[1]; S.cache = null; pintarBase(); return recarregar();
      case 'mesAnt': return mover(-1);
      case 'mesProx': return mover(1);
      case 'mesHoje': S.ano = new Date().getFullYear(); S.mes = new Date().getMonth() + 1; S.cache = null; pintarBase(); return recarregar();
      case 'livroFiltro': S.livroFiltro = v; return desenharLivro();
      case 'futTodos': S.futTodos = true; return pintarLista();
      case 'despFiltro': S.despFiltro = v; S.cache = null; return recarregar();
      case 'verComp': return abrirComprovante(v);
      case 'csvLivro': return csvLivro();
      case 'imprimir': return window.print();
      case 'fecharMes':
        return form('Fechar ' + MESES[S.mes - 1] + '/' + S.ano, [{ t: 'info', l: 'Depois de fechado, nada do mês muda até ser reaberto. Precisa estar sem pendências. O fechamento guarda o retrato do mês.' }, { k: 'obs', l: 'Observação', t: 'textarea' }], 'Fechar mês',
          function (x) { return rpc('v39_fin_close_period', C({ p_year: S.ano, p_month: S.mes, p_notes: x.obs || null })).then(function () { return 'Mês fechado.'; }); });
      case 'reabrir': return motivo('Reabrir ' + MESES[S.mes - 1] + '/' + S.ano, function (m) { return rpc('v39_fin_reopen_period', C({ p_year: S.ano, p_month: S.mes, p_reason: m })).then(function () { return 'Mês reaberto.'; }); }, 'Reabrir');
      case 'conc': return umaVez(b, function () { return acao(rpc('v39_fin_reconcile', C({ p_movement_id: v, p_on: true, p_statement_date: null })).then(function () { return 'Conciliado.'; })); });
      case 'desconc': return acao(rpc('v39_fin_reconcile', C({ p_movement_id: v, p_on: false, p_statement_date: null })).then(function () { return 'Conciliação desfeita.'; }));
      case 'editMov': return editMov(v);
      case 'estornar': return motivo('Estornar lançamento', function (m) { return rpc('v39_fin_reverse_movement', C({ p_id: v, p_reason: m })).then(function () { return 'Estornado. O original continua no histórico.'; }); }, 'Estornar');
      case 'lancarLote': return lancarLote(+v);
      case 'dizimistas': return dizimistas(v);
      case 'estLote': return motivo('Estornar lote', function (m) { return rpc('v39_fin_source_reverse', C({ p_batch: v, p_reason: m })).then(function () { return 'Lote estornado. O encontro/culto volta para "A conferir".'; }); }, 'Estornar');
      case 'novaEntrada': return novaEntrada();
      case 'novaDesp': return carregarPlanos().then(function () { formDesp(null); });
      case 'editDesp': return formDesp(despesa(v));
      case 'enviarDesp': return acao(rpc('v39_fin_expense_submit', C({ p_id: v })).then(function () { return 'Enviada para aprovação.'; }));
      case 'aprovarDesp': {
        var e = despesa(v);
        return form('Aprovar · ' + (e ? e.descricao : ''), [{ k: 'valor', l: 'Valor aprovado', t: 'money', v: e && e.valor, req: true, h: (e && (e.cronograma || []).length) ? 'Despesa parcelada: aprove o valor total. Para mudar o valor, peça correção.' : 'Pode ser menor que o pedido. Aprovar não tira dinheiro da conta.' }], 'Aprovar',
          function (x) { return rpc('v39_fin_expense_decide', C({ p_id: v, p_decision: 'approve', p_amount: x.valor, p_reason: null })).then(function (r) { return r && r.aguardandoSegunda ? '1ª aprovação registrada. Falta a 2ª, de outra pessoa.' : 'Despesa aprovada.'; }); });
      }
      case 'corrigirDesp': return motivo('Pedir correção', function (m) { return rpc('v39_fin_expense_decide', C({ p_id: v, p_decision: 'correct', p_amount: null, p_reason: m })).then(function () { return 'Correção pedida.'; }); });
      case 'recusarDesp': return motivo('Recusar despesa', function (m) { return rpc('v39_fin_expense_decide', C({ p_id: v, p_decision: 'reject', p_amount: null, p_reason: m })).then(function () { return 'Despesa recusada.'; }); }, 'Recusar');
      case 'pagarParc': { var qp = String(v).split('|'); return pagarDesp(qp[0], qp[1]); }
      case 'pagarDesp': return pagarDesp(v);
      case 'corrDesp': return carregarPlanos().then(function () { formCorrDesp(v); });
      case 'aprovarCorr': {
        var cr = CORR.filter(function (x) { return x.id === v; })[0] || {};
        return form('Aprovar correção de valor', [{ t: 'info', l: esc(cr.descricao || '') + ': de ' + esc(brl(cr.valorAtual)) + ' para ' + esc(brl(cr.valorNovo)) + '. O lançamento original será estornado e um novo será criado.' }, { k: 'm', l: 'Observação (opcional)', t: 'textarea' }], 'Aprovar',
          function (x) { return rpc('v39_fin_income_correction_decide', C({ p_id: v, p_decision: 'approve', p_reason: x.m || null })).then(function () { return 'Correção aprovada. O lançamento foi refeito com o novo valor.'; }); });
      }
      case 'recusarCorr': return motivo('Recusar correção de valor', function (m) { return rpc('v39_fin_income_correction_decide', C({ p_id: v, p_decision: 'reject', p_reason: m })).then(function () { return 'Correção recusada.'; }); }, 'Recusar');
      case 'cancCorr': return acao(rpc('v39_fin_income_correction_decide', C({ p_id: v, p_decision: 'cancel', p_reason: null })).then(function () { return 'Pedido de correção cancelado.'; }));
      case 'cancDesp': return motivo('Cancelar despesa', function (m) { return rpc('v39_fin_expense_cancel', C({ p_id: v, p_reason: m })).then(function () { return 'Despesa cancelada.'; }); }, 'Cancelar despesa');
      case 'estPag': return motivo('Estornar pagamento', function (m) { return rpc('v39_fin_payment_reverse', C({ p_payment_id: v, p_reason: m })).then(function () { return 'Pagamento estornado.'; }); }, 'Estornar');
      case 'novaRec': return formRec(null);
      case 'editRec': return formRec(achar(RECS, v));
      case 'gerarRec': return umaVez(b, function () { return acao(rpc('v39_fin_recurrence_generate', C({ p_id: v })).then(function () { return 'Despesa gerada (rascunho). Envie para aprovação.'; })); });
      case 'novaTransf':
        return form('Transferir entre contas', [
          { k: 'origemId', l: 'De (sai)', t: 'select', o: opContas(true), req: true }, { k: 'destinoId', l: 'Para (entra)', t: 'select', o: opContas(true), req: true },
          { k: 'valor', l: 'Valor', t: 'money', req: true }, { k: 'data', l: 'Data', t: 'date', v: hoje(), req: true },
          { k: 'descricao', l: 'Descrição', v: 'Depósito do caixa no banco' }, { k: 'arq', l: 'Comprovante', t: 'file' }
        ], 'Transferir', function (x) {
          if (x.origemId === x.destinoId) return Promise.reject(new Error('FIN_ACCOUNT_INVALID'));
          return enviarComprovante(x.arq).then(function (ev2) { return rpc('v39_fin_transfer', C({ p: { origemId: x.origemId, destinoId: x.destinoId, valor: x.valor, data: x.data, descricao: x.descricao, comprovanteId: ev2, chave: x._chave || uuid() } })); }).then(function () { return 'Transferência lançada.'; });
        });
      case 'estTransf': return motivo('Estornar transferência', function (m) { return rpc('v39_fin_transfer_reverse', C({ p_id: v, p_reason: m })).then(function () { return 'Transferência estornada.'; }); }, 'Estornar');
      case 'novoCartao': return formCartao(null);
      case 'editCartao': return formCartao(achar(S.cat.cartoes, v));
      case 'importFatura': return formImportarFatura();
      case 'criarFatLinha': {
        var q = String(v).split('|'), inv = FATIMP[+q[0]]; if (!inv) return;
        var ln = (inv.linhas || []).filter(function (l) { return l.id === q[1]; })[0]; if (!ln) return;
        return formDesp(null, { pre: { descricao: ln.descricao + (ln.parcela ? ' (' + ln.parcela + ')' : ''), valor: ln.valor, cartaoId: inv.cartaoId, dataCompra: String(ln.data || inv.vencimento || hoje()).slice(0, 10), parcelas: 1 },
          aoSalvar: function (id) { return rpc('v39_fin_invoice_line_set', C({ p_line: ln.id, p_status: 'expense', p_expense: id, p_note: null })); } });
      }
      case 'ignFatLinha': {
        var q2 = String(v).split('|');
        return motivo('Ignorar linha da fatura', function (m) { return rpc('v39_fin_invoice_line_set', C({ p_line: q2[1], p_status: 'ignored', p_expense: null, p_note: m })).then(function () { return 'Linha ignorada.'; }); }, 'Ignorar');
      }
      case 'cancFatura': return motivo('Cancelar fatura importada', function (m) { return rpc('v39_fin_invoice_cancel', C({ p_invoice: v, p_reason: m })).then(function () { return 'Fatura importada cancelada.'; }); }, 'Cancelar fatura');
      case 'detCartao': { var kd = cartao(v); if (!kd) return; S.cartDet = { id: v, ym: mesInicialCartao(kd) }; corpo(htmlDetCartao(kd)); return window.scrollTo(0, 0); }
      case 'detMes': {
        var kd2 = S.cartDet && cartao(S.cartDet.id); if (!kd2) return;
        var nx = ymAdd(S.cartDet.ym, +v), cur2 = ym(hoje()); if (nx < ymAdd(cur2, -24) || nx > ymAdd(cur2, 36)) return;
        S.cartDet.ym = nx; return corpo(htmlDetCartao(kd2));
      }
      case 'detHoje': { var kd3 = S.cartDet && cartao(S.cartDet.id); if (!kd3) return; S.cartDet.ym = ym(hoje()); return corpo(htmlDetCartao(kd3)); }
      case 'estFatura': return estornarFatura(+v);
      case 'detVoltar': S.cartDet = null; S.cache = null; return recarregar();
      case 'verFatura': {
        var s = FATS[+v]; if (!s) return;
        return form('Fatura ' + s.cartao + ' ' + pad(s.mes) + '/' + s.ano, [{ t: 'info', l: (s.itens || []).map(function (i) { return esc(dataBR(i.data)) + ' · ' + esc(i.descricao) + ' · ' + esc(i.parcela) + ' · ' + esc(brl(i.valor)); }).join('<br>') || 'Sem compras.' }], 'OK', function () { return false; });
      }
      case 'pagarFaturaId':
        v = String(FATS.map(function (x) { return x.id; }).indexOf(v));
        if (+v < 0) return toast('Fatura não encontrada. Atualize a tela.');
        /* segue para o pagamento da fatura */
        // eslint-disable-next-line no-fallthrough
      case 'pagarFatura': {
        var f = FATS[+v]; if (!f) return;
        if (itensComId(f)) return formPagarFatura(f);
        var ct = (achar(S.cat.cartoes, f.cartaoId) || {}).contaId || '', imp = impDoMes(f.cartaoId, f.ano, f.mes);
        return form('Pagar fatura ' + f.cartao + ' · vence ' + dataBR(f.vencimento), [
          { t: 'info', l: 'Em aberto no sistema: ' + brl(f.aberto) + '. Pagar a fatura não cria despesa nova (as compras já são as despesas).' + (imp ? ' <b>Fatura do banco: ' + esc(brl(imp.total)) + '.</b>' + (Math.abs(ladoSistema(f, imp).dif) >= 0.01 ? ' Há diferença de ' + esc(brl(ladoSistema(f, imp).dif)) + ' entre o banco e o sistema: confira antes de pagar.' : ' Confere com o sistema.') : '') },
          { k: 'data', l: 'Data', t: 'date', v: hoje(), req: true }, { k: 'valor', l: 'Valor pago', t: 'money', v: f.aberto, req: true },
          { k: 'contaId', l: 'Conta', t: 'select', o: opContas(true), v: ct, req: true }, { k: 'formaId', l: 'Forma', t: 'select', o: opFormas(true), req: true },
          { k: 'arq', l: 'Comprovante', t: 'file', req: true }, { k: 'obs', l: 'Observação', t: 'textarea' }
        ], 'Pagar', function (x) {
          return enviarComprovante(x.arq).then(function (ev2) { return rpc('v39_fin_card_statement_pay', C({ p_statement_id: f.id, p: { data: x.data, valor: x.valor, contaId: x.contaId, formaId: x.formaId, comprovanteId: ev2, obs: x.obs || null, chave: x._chave || uuid() } })); }).then(function () { return 'Fatura paga.'; });
        });
      }
      case 'casar': { var pp = String(v).split('|'); return umaVez(b, function () { return acao(rpc('v39_fin_statement_match', C({ p_line: pp[0], p_movement: pp[1] })).then(function () { return 'Linha conciliada.'; })); }); }
      case 'ignLinha': {
        var ln2 = achar(CONC && CONC.linhas, v);
        if (ln2 && ln2.status === 'ignored') return acao(rpc('v39_fin_statement_ignore', C({ p_line: v, p_reason: null })).then(function () { return 'Linha reativada.'; }));
        return motivo('Ignorar linha do extrato', function (m) { return rpc('v39_fin_statement_ignore', C({ p_line: v, p_reason: m })).then(function () { return 'Linha ignorada.'; }); }, 'Ignorar');
      }
      case 'fecharConc':
        return form('Saldo do extrato em ' + MESES[S.mes - 1] + '/' + S.ano, [{ k: 'saldo', l: 'Saldo final do extrato bancário', t: 'money', req: true }], 'Registrar',
          function (x) { return rpc('v39_fin_recon_close', C({ p_account: S.concConta, p_year: S.ano, p_month: S.mes, p_closing: x.saldo })).then(function () { return 'Saldo do extrato registrado.'; }); });
      case 'visao': return trocarVisao(v);
        case 'moverCamp': {
          var gm = CAMPS[+v]; if (!gm) return;
          var opsE = (S.entidades || []).filter(function (e) { return e.tipo === 'church' || e.ativa !== false; }).map(function (e) { return [e.id || '', (e.tipo === 'church' ? 'Igreja' : 'Instituto') + (e.cnpjEfetivo ? ' · CNPJ ' + cnpjFmt(e.cnpjEfetivo) : '')]; });
          return form('Mover campanha · ' + gm.nome, [
            { t: 'info', l: 'Escolha o CNPJ a que esta campanha pertence. Os recebimentos já lançados continuam nas contas em que entraram.' },
            { k: 'ent', l: 'Pertence a', t: 'select', o: opsE, v: S.visao || '', vazio: false, req: false }
          ], 'Mover', function (x) { return rpc('v39_fin_campaign_move', C({ p_campaign: gm.id, p_entity: x.ent || null })).then(function () { return 'Campanha movida. Ela aparece quando o CNPJ dela estiver escolhido no seletor.'; }); });
        }
        case 'novaCamp': return formCamp(null);
      case 'editCamp': return formCamp(CAMPS[+v]);
      case 'fimCamp': case 'excCamp': {
        var gc = CAMPS[+v]; if (!gc) return;
        var cancela = a === 'excCamp';
        var salvaCamp = function (m) {
          return rpc('v39_fin_campaign_save', C({ p_id: gc.id, p: { nome: gc.nome, tipo: gc.tipo, objetivo: gc.objetivo, responsavelId: gc.responsavelId || null, inicio: gc.inicio ? String(gc.inicio).slice(0, 10) : null, fim: gc.fim ? String(gc.fim).slice(0, 10) : null, meta: gc.meta, status: cancela ? 'cancelled' : 'completed', motivo: m || null, obs: gc.obs || null } }))
            .then(function () { return cancela ? 'Campanha excluída (cancelada). O histórico e os recebimentos continuam registrados.' : 'Campanha finalizada.'; });
        };
        if (cancela) return motivo('Excluir campanha ou voto · ' + gc.nome, salvaCamp, 'Excluir');
        return form('Finalizar campanha ou voto · ' + gc.nome, [{ t: 'info', l: 'A campanha passa para <b>Concluída</b>: não recebe novos participantes nem pode mais ser editada. Os compromissos, recebimentos e o histórico continuam registrados.' }], 'Finalizar', function () { return salvaCamp(null); });
      }
      case 'fimConv': case 'excConv': {
        var gv = GRANTS[+v]; if (!gv) return;
        var cancV = a === 'excConv';
        var salvaConv = function (m) {
          var obs = gv.obs || '';
          if (cancV) obs = (obs ? obs + '\n' : '') + 'Cancelado em ' + dataBR(hoje()) + '. Motivo: ' + m;
          return rpc('v39_fin_grant_save', C({ p: { id: gv.id, origem: gv.origem, instrumento: gv.instrumento, status: cancV ? 'cancelled' : 'closed', concedente: gv.concedente, documento: gv.documento || '', numero: gv.numero || '', objeto: gv.objeto, inicio: gv.inicio ? String(gv.inicio).slice(0, 10) : '', fim: convFim(gv), valor: gv.valor, contrapartida: gv.contrapartida, contaId: gv.contaId || '', obs: obs } }))
            .then(function () { return cancV ? 'Convênio excluído (cancelado). Lançamentos e prestação de contas continuam registrados.' : 'Convênio finalizado.'; });
        };
        if (cancV) return motivo('Excluir convênio · ' + gv.concedente, salvaConv, 'Excluir');
        return form('Finalizar convênio · ' + gv.concedente, [{ t: 'info', l: 'O convênio passa para <b>Encerrado</b> e sai da lista principal. A conta bancária fica livre para outro convênio. Lançamentos e prestação de contas continuam disponíveis.' }], 'Finalizar', function () { return salvaConv(null); });
      }
      case 'novoComp': return novoComp(null);
      case 'novoCompCamp': return novoComp(+v);
      case 'editParc': return editParc(v);
      case 'receber': return receber(v);
      case 'zap': return zap(v);
      case 'msgEnv': {
        var qm = FILA[+v]; if (!qm) return;
        var gq = CAMPS[qm.gi], cq = gq.compromissos[qm.ci];
        marcarMsg(cq.id, qm.tipo, qm.n, msgTexto(qm.tipo, gq, cq, { n: qm.n }), false).then(function () { S.cache = null; setTimeout(recarregar, 700); });
        return;                                   // o link do WhatsApp segue o caminho normal (abre em nova aba)
      }
      case 'msgDisp': {
        var q3 = FILA[+v]; if (!q3) return;
        var c2 = CAMPS[q3.gi].compromissos[q3.ci];
        return marcarMsg(c2.id, q3.tipo, q3.n, null, true).then(function () { toast('Mensagem dispensada.'); S.cache = null; recarregar(); });
      }
      case 'cancComp': return motivo('Cancelar participante', function (m) { return rpc('v39_fin_commitment_cancel', C({ p_id: v, p_reason: m })).then(function () { return 'Participante cancelado.'; }); }, 'Cancelar participante');
      case 'estRec': return motivo('Estornar recebimento', function (m) { return rpc('v39_fin_receipt_reverse', C({ p_receipt: v, p_reason: m })).then(function () { return 'Recebimento estornado.'; }); }, 'Estornar');
      case 'inicio':
        return form('Início do Financeiro', [{ k: 'data', l: 'Primeiro dia do Livro', t: 'date', v: (S.ctx && S.ctx.inicio) || (new Date().getFullYear() + '-01-01'), req: true },
          { t: 'info', l: 'Dica: use o 1º dia do mês. Depois cadastre o saldo inicial de cada conta nessa data. Encontros de GC e cultos com valores desde essa data aparecem em "A conferir".' }], 'Salvar',
          function (x) { return rpc('v39_fin_set_start', C({ p_date: x.data })).then(function () { return 'Início definido.'; }); });
      case 'novoConv': return formConv(null);
      case 'editConv': return formConv(GRANTS[+v]);
      case 'relConv': return GRANTS[+v] ? formPeriodoConv(GRANTS[+v]) : undefined;
      case 'relConvAtual': return GREP ? formPeriodoConv(GREP.g) : undefined;
      case 'convVoltar': GREP = null; S.cache = null; return recarregar();
      case 'csvConv': return csvConv();
      case 'regras':   // FIN-P3 (F09): alçada da igreja, só Master
        return rpc('v39_fin_rules_get', C()).then(function (g) {
          form('Regras da igreja', [{ k: 'lim', l: 'Exigir 2 aprovações acima de (R$)', t: 'money', v: g.segundaAcimaDe, h: 'Deixe em branco para uma aprovação só.' },
            { k: 'pag', l: 'Quem aprovou não pode pagar', t: 'check', v: !!g.pagadorNaoAprova }].concat(g.comprovanteContagem == null ? [] : [{ k: 'cmp', l: 'Exigir comprovante da contagem de culto e GC', t: 'check', v: !!g.comprovanteContagem }]), 'Salvar',
            function (x) { return rpc('v39_fin_rules_save', C({ p: { segundaAcimaDe: x.lim || null, pagadorNaoAprova: !!x.pag, comprovanteContagem: x.cmp } })).then(function () { return 'Regras salvas.'; }); });
        }, function (e) { toast(traduz(e)); });
      case 'expContador': return formContador();
      case 'codConta': return umaVez(b, function () { return formCodigoConta(achar(S.cat.contas, v)); });
      case 'novaConta': return formConta(null);
      case 'editConta': return formConta(achar(S.cat.contas, v));
      case 'saldoAlt': {
        var aa = achar(S.cat.contas, v); if (!aa || !aa.saldoInicial) return;
        return form('Alterar saldo inicial · ' + aa.nome, [
          { t: 'info', l: 'Saldo inicial atual: <b>' + esc(brl(aa.saldoInicial.valor)) + '</b> em ' + esc(dataBR(aa.saldoInicial.data)) + '. Nada é apagado: o lançamento antigo é <b>estornado</b> (fica no histórico, com o motivo) e um novo é lançado. O estorno aparece no Livro na data de hoje.' },
          { k: 'valor', l: 'Novo saldo inicial', t: 'money', v: aa.saldoInicial.valor, req: true, h: 'Use 0 para conta zerada.' },
          { k: 'm', l: 'Motivo da alteração', t: 'textarea', req: true, h: 'Mínimo 5 letras. Fica registrado no histórico.' }
        ], 'Alterar saldo', function (x) {
          if (Math.abs(num(x.valor) - num(aa.saldoInicial.valor)) < 0.005) return Promise.reject(new Error('O novo saldo é igual ao atual.'));
          return rpc('v39_fin_opening_balance_change', C({ p: { contaId: v, valor: x.valor, motivo: x.m } })).then(function (r) { return r && r.mudou === false ? 'O saldo já era esse.' : 'Saldo inicial alterado para ' + brl(x.valor) + '.'; });
        });
      }
      case 'saldoIni': {
        var ac = achar(S.cat.contas, v);
        return form('Saldo inicial · ' + (ac ? ac.nome : ''), [
          { t: 'info', l: 'Saldo da conta no dia ' + dataBR(S.ctx.inicio) + ' (início do Financeiro). Use 0 se estava zerada. Só pode ser lançado uma vez.' },
          { k: 'valor', l: 'Saldo', t: 'money', req: true }, { k: 'arq', l: 'Extrato/comprovante', t: 'file' }, { k: 'obs', l: 'Observação', t: 'textarea' }
        ], 'Lançar saldo inicial', function (x) {
          return enviarComprovante(x.arq).then(function (ev2) { return rpc('v39_fin_opening_balance', C({ p: { contaId: v, valor: x.valor, comprovanteId: ev2, obs: x.obs || null } })); }).then(function () { return 'Saldo inicial lançado.'; });
        });
      }
      case 'novaCat': return formCat(null);
      case 'convDesp': return formConvDesp(v);
      case 'novoGrupoCat': return formCat(null, true);
      case 'planoModelo': return planoModelo();
      case 'editCat': return formCat(achar(S.cat.categorias, v));
      case 'novoFornec': return formFornec(null);
      case 'editFornec': return formFornec(achar(S.cat.fornecedores, v));
    }
  }
  function mudanca(ev) {
    var el = ev.target, c = el.getAttribute && el.getAttribute('data-c'); if (!c) return;
    if (c === 'concConta') { S.concConta = el.value; S.cache = null; return recarregar(); }
    if (c === 'resConta') { S.resConta = el.value; return desenharResumo(); }
    if (c === 'relMes') { S.relMes = el.value === '1'; S.cache = null; return recarregar(); }
    if (c === 'extrato') { var f = el.files && el.files[0]; el.value = ''; return importarExtrato(f); }
  }
  function digita(ev) {
    var el = ev.target;
    if (el && el.getAttribute && el.getAttribute('data-c') === 'livroBusca') { S.livroBusca = String(el.value || ''); pintarLista(); }
  }

  /* ───────────── PAINEL na tela Financeiro: dashboard do Livro ───────────── */
  var D = { dados: null, carregando: false, em: 0 };
  function telaFinanceiro() { return /fin/i.test(String(cfg().aba || '')); }
  function tituloFinanceiro(main) {
    var o = main.querySelector('.ini-ola'); if (o && /^\s*financeiro\s*$/i.test(o.textContent || '')) return o;
    var hs = main.querySelectorAll('h1,h2,h3');
    for (var i = 0; i < hs.length; i++) if (/^\s*financeiro\s*$/i.test(hs[i].textContent || '')) return hs[i];
    return null;
  }
  function chaveDash() { return S.ano + '-' + pad(S.mes) + '|' + (S.visao || 'ig'); }
  function tPainel() {
    var k = chaveDash();
    if (D.dados && !D.dados.erro && !D.dados.semAcesso && D.k === k && Date.now() - D.em < 300000) { corpo(htmlDash(true)); carregarAno(false); }
    return dashDados().then(function () {
      D.em = Date.now(); D.k = k;
      if (S.aberto && S.aba === 'painel' && chaveDash() === k) corpo(htmlDash(true));
      carregarAno(false);
    });
  }
  function dashDados() {
    return carregarCtx().then(function () {
      if (!algum()) { D.dados = { semAcesso: true }; return; }
      var vaiAPagar = pode('financial.expenses.view') || pode('financial.book.view') || pode('financial.expenses.pay');   // carregarAPagar já traz as despesas abertas
      var ps = [pode('financial.book.view') || pode('financial.reports.view') ? rpc('v39_fin_overview', C({ p_year: S.ano, p_month: S.mes })).catch(function () { return null; }) : Promise.resolve(null),
        pode('financial.sources.view') ? rpc('v39_fin_source_pending', C({})).catch(function () { return null; }) : Promise.resolve(null),
        (pode('financial.expenses.approve') || pode('financial.expenses.pay')) && !vaiAPagar ? rpc('v39_fin_expenses', C({ p_filter: 'abertas' })).catch(function () { return null; }) : Promise.resolve(null),
        pode('financial.campaigns.view') ? rpcCamps().catch(function () { return null; }) : Promise.resolve(null),
        pode('financial.reports.view') ? rpc('v39_fin_report', C({ p_year: S.ano, p_month: S.mes })).catch(function () { return null; }) : Promise.resolve(null), carregarSent(),
        vaiAPagar ? carregarAPagar().catch(function () { APAGAR = []; PREV = []; DESP_AB = []; return []; }) : Promise.resolve([])];
      return Promise.all(ps.concat([S.cat ? null : carregarCat().catch(function () { return null; })])).then(function (r) { if (r[3]) CAMPS = r[3]; D.dados = { ov: r[0], pend: r[1], desp: vaiAPagar ? DESP_AB : r[2], camps: r[3], rep: r[4] }; });
    });
  }
  function dashCarregar(forcar) {
    if (D.carregando || !igrejaId()) return;
    if (!forcar && D.dados && Date.now() - D.em < 60000) return;
    D.carregando = true;
    dashDados().catch(function (e) { console.warn('[2Gather][fin] ' + traduz(e)); D.dados = { erro: traduz(e) }; })
      .then(function () { D.carregando = false; D.em = Date.now(); var x = $('g2f-dash'); if (x) x.remove(); pintarDash(); carregarAno(false); });
  }
  function grafico(cols, classe) {
    var mx = 0; cols.forEach(function (c) { if (c.a > mx) mx = c.a; if (c.b > mx) mx = c.b; }); if (!(mx > 0)) mx = 1;
    var h = function (v) { return v > 0 ? Math.max(3, Math.round(v / mx * 100)) : 0; };
    return '<div class="g2f-ch' + (classe ? ' ' + classe : '') + '" role="img" aria-label="Receitas e despesas">' + cols.map(function (c) {
      return '<div class="g2f-col' + (c.on ? ' on' : '') + '" title="' + esc(c.tit) + '"><div class="g2f-bars"><i class="in" style="height:' + h(c.a) + '%"></i><i class="out" style="height:' + h(c.b) + '%"></i></div><small>' + esc(c.rot) + '</small></div>'; }).join('') +
      '</div><div class="g2f-leg"><span><i style="background:var(--g-success)"></i>Receitas</span><span><i style="background:var(--g-danger)"></i>Despesas</span></div>';
  }
  function barrasH(itens, cor) {
    if (!itens.length) return '<div class="g-empty">Sem lançamentos neste mês.</div>';
    var tot = itens.reduce(function (s, x) { return s + x.v; }, 0) || 1;
    if (itens.length > 6) itens = itens.slice(0, 6).concat({ n: 'Outras (' + (itens.length - 6) + ')', v: arr2(itens.slice(6).reduce(function (s, x) { return s + x.v; }, 0)) });
    var mx = itens.reduce(function (m, x) { return Math.max(m, x.v); }, 0) || 1;
    return itens.map(function (x) {
      return '<div class="g2f-hb"><div class="t"><span>' + esc(x.n) + '</span><b>' + brl(x.v) + ' <span class="g2f-mut">' + Math.round(x.v / tot * 100) + '%</span></b></div><div class="b"><i style="width:' + Math.max(3, Math.round(x.v / mx * 100)) + '%;background:' + cor + '"></i></div></div>'; }).join('');
  }
  function serieAno() {
    var rep = D.dados && D.dados.rep, mens = rep && rep.mensal; if (!Array.isArray(mens) || !mens.length) return null;
    var out = []; for (var i = 1; i <= 12; i++) { var m = mens.filter(function (x) { return +x.mes === i; })[0]; out.push({ mes: i, r: num(m && m.receitas), d: num(m && m.despesas) }); }
    return out;
  }
  function variacao(atual, anterior) {
    if (!(anterior > 0)) return '';
    var p = Math.round((atual - anterior) / anterior * 100);
    return (p > 0 ? '▲ ' : p < 0 ? '▼ ' : '= ') + Math.abs(p) + '% vs mês anterior';
  }
  function htmlDash(dentro) {   // dentro = Visão geral do Financeiro aberto (mês, seletor e faixa de CNPJ já estão no topo)
    var d = D.dados || {}, ov = d.ov || {}, contas = ov.contas || [], L = ov.livro || [], t = totaisCaixa(L), h = '';
    if (d.erro) return '<div class="g-card">' + esc(d.erro) + '</div>';
    if (!dentro) h += htmlSeletor('dash') + (temInstituto() ? bannerVisao() : '');
    var saldo = contas.reduce(function (s, a) { return s + num(a.saldoAtual); }, 0), prev = d.camps ? previstos() : [];
    var nPend = d.pend && d.pend.itens ? d.pend.itens.length : 0;
    var nAprov = (d.desp || []).filter(function (e) { return e.status === 'pending_approval' && !e.souSolicitante; }).length;
    var nPagar = (d.desp || []).filter(function (e) { return (e.status === 'approved' || e.status === 'partially_paid') && !e.noCartao; }).length;
    var nMsg = d.camps && SENT ? filaMsgs().length : 0;
    if (d.ov) {
      if (!dentro) h += '<div class="g2f-per g2f-dashper"><button type="button" data-d="mesAnt" aria-label="Mês anterior">' + ic('chevl') + '</button><b>' + MESES[S.mes - 1] + ' ' + S.ano + '</b><button type="button" data-d="mesProx" aria-label="Próximo mês">' + ic('chevr') + '</button></div>';
      var kD = S.ano + '-' + pad(S.mes);
      var iniRep = d.rep && d.rep.fluxo && d.rep.fluxo.caixaInicial != null && String(d.rep.fluxo.caixaInicial) !== '' ? num(d.rep.fluxo.caixaInicial) : null;
      var R = modeloPeriodo(kD + '-01', ymFim(kD), L, iniRep != null ? iniRep : saldoIniMes(ov));
      h += avisoCorte([d.ov]) + resumoModelo(R, null, 'Saldo final do mês');
    }
    if (!dentro) h += '<div class="big-cta" data-d="abrir" data-v="livro" role="button" tabindex="0"><div class="bi">' + ic('book', 26) + '</div><div><b>Abrir Livro financeiro</b><span>Lançamentos, despesas, campanhas e relatórios</span></div></div>';
    var pend = [];
    if (nPend && !visaoInst() && pode('financial.sources.view')) pend.push({ n: nPend, txt: 'GC/cultos com valores <b>a conferir</b>', aba: 'conferir', i: 'inbox' });
    if (nAprov && pode('financial.expenses.approve')) pend.push({ n: nAprov, txt: 'despesa(s) <b>aguardando sua aprovação</b>', aba: 'despesas', i: 'receipt' });
    if (nPagar && tes() && pode('financial.expenses.pay')) pend.push({ n: nPagar, txt: 'despesa(s) aprovada(s) <b>a pagar ou lançar na fatura</b>', aba: 'despesas', i: 'cash' });
    if (nMsg) pend.push({ n: nMsg, txt: 'mensagem(ns) de campanha <b>para enviar hoje</b>', aba: 'camp', i: 'chat' });
    if (pend.length) h += '<div class="g-card lp">' + pend.map(function (p) {
      return '<div class="row g2f-mv g2f-click" data-d="abrir" data-v="' + p.aba + '"><span class="g2f-ri amb">' + ic(p.i) + '</span><div class="info"><div class="nm"><b>' + p.n + '</b> ' + p.txt + '</div></div>' + ic('chevr') + '</div>'; }).join('') + '</div>';
    if (d.ov) h += blocoFuturo(futuroCalc(saldoDe(ov)), true);
    else if (pode('financial.book.view') || pode('financial.reports.view')) h += aviso('<b>Não foi possível carregar o mês.</b> Os valores não são zero: atualize a tela.');
    var an = modelosAno();
    if (an) {
      var cols = an.map(function (m, i) { var rr = m || { rec: 0, desp: 0 }; return { rot: MES3[i], a: rr.rec, b: rr.desp, on: i + 1 === S.mes, tit: MESES[i] + ': receitas ' + brl(rr.rec) + ' · despesas ' + brl(rr.desp) }; });
      var tr = an.reduce(function (s0, m) { return s0 + (m ? m.rec : 0); }, 0), td = an.reduce(function (s0, m) { return s0 + (m ? m.desp : 0); }, 0);
      if (an.some(function (m) { return !m; })) h += aviso('<b>Não foi possível carregar todos os meses de ' + S.ano + '.</b> Os meses sem barra não são zero: atualize a tela.');
      h += '<div class="g-card"><div class="g2f-dh"><h3>Receitas × despesas · ' + S.ano + '</h3><span class="g2f-mut">' + brlK(tr) + ' · ' + brlK(td) + '</span></div>' + grafico(cols) + '<div class="g2f-note" style="margin:6px 0 0">Recebido e pago em cada mês, igual ao painel acima.</div></div>';
    } else if (podeAno() && d.ov) h += '<div class="g-card"><div class="g2f-dh"><h3>Receitas × despesas · ' + S.ano + '</h3></div><div class="g-empty">Carregando o ano…</div></div>';
    if (d.ov) {
      var dias = new Date(S.ano, S.mes, 0).getDate(), porDia = []; for (var i = 1; i <= dias; i++) porDia.push({ a: 0, b: 0 });
      var catIn = {};
      L.forEach(function (m) {
        var p = parteCaixa(m), di = parseInt(String(m.data).slice(8, 10), 10);
        if (di >= 1 && di <= dias) { porDia[di - 1].a += Math.max(0, p.e); porDia[di - 1].b += Math.max(0, p.s); }
      });
      var porValor = function (a, b) { return b.v - a.v; };
      var listaIn = listaCats(R, 'in').filter(function (c) { return c.pago > 0.004; }).map(function (c) { return { n: c.nome, v: c.pago }; }).sort(porValor),
        listaOut = listaCats(R, 'out').filter(function (c) { return c.pago > 0.004; }).map(function (c) { return { n: c.nome, v: c.pago }; }).sort(porValor);
      var colsD = porDia.map(function (x, k) { var dia = k + 1; return { rot: (dia === 1 || dia % 5 === 0) ? String(dia) : '', a: x.a, b: x.b, on: false, tit: 'Dia ' + dia + ': entradas ' + brl(x.a) + ' · saídas ' + brl(x.b) }; });
      h += '<div class="g-card"><div class="g2f-dh"><h3>Fluxo do mês, dia a dia</h3><span class="g2f-mut">' + MESES[S.mes - 1] + '</span></div>' + grafico(colsD, 'dia') + '</div>';
      h += '<div class="g2f-two"><div class="g-card"><div class="g2f-dh"><h3>De onde vem</h3><span class="g2f-mut">receitas</span></div>' + barrasH(listaIn, 'var(--g-success)') + '</div>' +
        '<div class="g-card"><div class="g2f-dh"><h3>Para onde vai</h3><span class="g2f-mut">despesas pagas</span></div>' + barrasH(listaOut, 'var(--g-danger)') + '</div></div>';
    }
    if (contas.length) {
      var pos = contas.reduce(function (s, a) { return s + Math.max(0, num(a.saldoAtual)); }, 0) || 1;
      h += '<div class="g-card"><div class="g2f-dh"><h3>Saldo por conta</h3><span class="g2f-mut">' + brl(saldo) + '</span></div>' + contas.map(function (a) {
        var p = Math.max(0, Math.round(num(a.saldoAtual) / pos * 100));
        return '<div class="g2f-hb"><div class="t"><span>' + esc(a.nome) + (a.naoConciliados ? ' <span class="g2f-mut">· ' + a.naoConciliados + ' a conciliar</span>' : '') + '</span><b>' + brl(a.saldoAtual) + '</b></div><div class="b"><i style="width:' + Math.max(2, p) + '%;background:var(--pri)"></i></div></div>'; }).join('') + '</div>';
    } else if (d.ov) h += '<div class="g-card"><div class="g-empty">Nenhuma conta cadastrada. Abra o Livro › Cadastros para cadastrar as contas bancárias, o caixa e o plano de contas.</div></div>';
    var ativas = (d.camps || []).filter(function (g) { return ['active', 'planned'].indexOf(g.status) >= 0; });
    if (ativas.length) {
      h += '<div class="g-card"><div class="g2f-dh"><h3>Campanhas e votos</h3><span class="g2f-mut">a receber ' + brl(somaPrev(prev)) + '</span></div>' + ativas.slice(0, 5).map(function (g) {
        var meta = num(g.meta), rc = num(g.recebido), ac = num(g.acordado), base = meta > 0 ? meta : (ac > 0 ? ac : 1), pr = Math.min(100, Math.round(rc / base * 100)), pa = Math.min(100, Math.round(ac / base * 100));
        return '<div class="g2f-hb g2f-click" data-d="abrir" data-v="camp"><div class="t"><span>' + esc(g.nome) + '</span><b>' + brl(rc) + (meta > 0 ? ' <span class="g2f-mut">de ' + brl(meta) + '</span>' : '') + '</b></div>' +
          '<div class="g2f-pl" style="margin-top:4px"><i class="ac" style="width:' + pa + '%"></i><i class="rc" style="width:' + pr + '%"></i></div>' +
          '<div class="g2f-mut" style="margin-top:3px">' + (meta > 0 ? (rc >= meta ? 'meta atingida 🎉' : 'faltam ' + brl(meta - rc) + ' para a meta') : 'sem meta definida') + ' · acordado ' + brl(ac) + '</div></div>'; }).join('') + '</div>';
    }
    if (d.ov && L.length) {
      var ult = L.slice().sort(function (a, b) { return a.data < b.data ? 1 : a.data > b.data ? -1 : 0; }).slice(0, 6);
      h += '<div class="g-card lp"><div class="g2f-dh" style="padding:12px 14px 0"><h3>Últimos lançamentos</h3><span class="g2f-mut g2f-click" data-d="abrir" data-v="livro">ver todos</span></div>' + ult.map(function (m) {
        var vis = movVis(m), v = num(m.valor) * num(m.efeitoCaixa || m.efeitoResultado || 0);
        return '<div class="row g2f-mv g2f-click" data-d="abrir" data-v="livro"><span class="g2f-ri ' + vis.c + '">' + ic(vis.i) + '</span><div class="info"><div class="nm">' + esc(m.descricao) + '</div><div class="sb">' + esc(dataBR(m.data) + ' · ' + (m.categoria || ROT.mov[m.tipo] || '') + ' · ' + (m.conta || '')) + '</div></div>' +
          '<div class="g2f-amt"><span class="' + (v < 0 ? 'g2f-neg' : v > 0 ? 'g2f-pos' : '') + '">' + (v > 0 ? '+ ' : '') + brl(v) + '</span></div></div>'; }).join('') + '</div>';
    }
    return h;
  }
  function esconderLegado(main, dash) {
    var passou = false;
    Array.prototype.forEach.call(main.children, function (el) {
      if (el === dash) { passou = true; return; }
      if (!passou || el.id === 'g2fin') return;
      if (!el.classList.contains('g2f-oculto')) { el.classList.add('g2f-oculto'); el.setAttribute('data-g2f-leg', '1'); }
    });
  }
  function pintarDash() {
    var main = $('main');
    if (!main || !v39() || !telaFinanceiro() || S.aberto) return;
    var dash = $('g2f-dash');
    if (dash && main.contains(dash)) { esconderLegado(main, dash); return; }
    if (!D.dados) { dashCarregar(false); return; }
    if (D.dados.semAcesso) return;
    css();
    dash = document.createElement('div'); dash.id = 'g2f-dash';
    dash.innerHTML = htmlDash();
    dash.addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-d]'); if (!b) return;
      var k = b.getAttribute('data-d');
      if (k === 'visao') return trocarVisao(b.getAttribute('data-v'));
        if (k === 'abrir') return abrir(b.getAttribute('data-v'));
      if (k === 'mesAnt' || k === 'mesProx') { var m = S.mes + (k === 'mesAnt' ? -1 : 1); if (m < 1) { m = 12; S.ano--; } else if (m > 12) { m = 1; S.ano++; } S.mes = m; dashCarregar(true); }
    });
    dash.addEventListener('keydown', function (ev) { if ((ev.key === 'Enter' || ev.key === ' ') && ev.target.getAttribute && ev.target.getAttribute('data-d') === 'abrir') { ev.preventDefault(); abrir(ev.target.getAttribute('data-v')); } });
    var t = tituloFinanceiro(main), ref = null;
    if (t) {
      ref = t;
      var sub = t.nextElementSibling;
      if (sub && !sub.querySelector('button,select,input') && (sub.textContent || '').trim().length < 160) ref = sub;
      while (ref.parentNode && ref.parentNode !== main) ref = ref.parentNode;
    }
    if (ref && ref.parentNode === main) ref.insertAdjacentElement('afterend', dash); else main.insertAdjacentElement('afterbegin', dash);
    esconderLegado(main, dash);
  }

  /* ───────────── manutenção: usuário, redesenho do app ───────────── */
  var ultimoUsuario = '', ocupado = false;
  function manter() {
    if (ocupado) return; ocupado = true;
    try {
      var f = $('g2f-fab'); if (f) f.remove();
      var av = $('g2f-aviso'); if (av) av.remove();
      var at = $('g2f-atalhos'); if (at) at.remove();
      var u = String(eu().id || eu().usuario || eu().email || '') + '|' + (igrejaId() || '');
      if (u !== ultimoUsuario) {
        ultimoUsuario = u; S.ctx = null; CTX.em = 0; CTX.p = null; S.abrindo = 0; S.cat = null; S.cache = null; D.dados = null; S.aberto = false; CAMPS = []; SENT = null; PLANOS = {}; FATIMP = []; FATS = []; S.entidades = null; S.visao = null; S.entEm = 0; ANO = null; ITENS = {}; PRODS = null; CAMPMAP = {};
        var o = $('g2fin'); if (o) o.remove(); var d = $('g2f-dash'); if (d) d.remove(); fecharMod();
      }
      if (!cfg().usuario || !v39()) return;
      if (!S.ctx && !CTX.p && igrejaId() && Date.now() - (CTX.erro || 0) > 60000) carregarCtx().catch(function () { CTX.erro = Date.now(); /* tenta de novo ao abrir */ });   // FIN-ALL-26: adianta as permissões antes do clique em Financeiro
      if (S.aberto) {
        if (!telaFinanceiro()) { S.aberto = false; S.autoAberto = false; var o2 = $('g2fin'); if (o2) o2.remove(); navAppDevolver(); return; }
        var main = $('main');
        if (main && !$('g2fin')) restaurar();
        else if (main) esconderMain(main, true);
        navApp();
        return;
      }
      if (!telaFinanceiro()) { S.autoAberto = false; if (S.abrindo) { S.abrindo = 0; var sk = $('g2fin'); if (sk) sk.remove(); } navAppDevolver(); return; }
      if (S.abrindo) { var m2 = $('main'); if (m2) { if (!$('g2fin')) esqueleto(); else esconderMain(m2, true); } return; }
      // FIN-ALL-25: a Visão geral do módulo substitui o painel antigo (abre uma vez por entrada na tela Financeiro)
      if (!S.autoAberto) { S.autoAberto = true; return abrir('painel'); }
      if (S.semAcessoFin) pintarDash();
    } finally { ocupado = false; }
  }
  setInterval(manter, 1500);
  (function observar() {
    var main = $('main'); if (!main) { setTimeout(observar, 400); return; }
    try { new MutationObserver(function () { manter(); }).observe(main, { childList: true }); } catch (e) { /* sem observer: o intervalo cobre */ }
  })();

  window.G2_FIN.abrir = abrir;
  window.G2_FIN.fechar = fechar;
  window.G2_FIN._lerExtrato = lerExtrato;
  window.G2_FIN._lerValor = lerValor;
  window.G2_FIN._t = { trocarVisao: trocarVisao, futuroCalc: futuroCalc, blocoFuturo: blocoFuturo, htmlSeletor: htmlSeletor, bannerVisao: bannerVisao, carregarEntidades: carregarEntidades, S: S, tLivro: tLivro, tCamp: tCamp, tDespesas: tDespesas, tConferir: tConferir, tCad: tCad, tTransf: tTransf, tConc: tConc, tRel: tRel, htmlDash: htmlDash, D: D,
    setCamps: function (c) { CAMPS = c; }, setSent: function (s) { SENT = s; }, filaMsgs: filaMsgs, previstos: previstos, novaEntrada: novaEntrada, novoComp: novoComp, editParc: editParc, zap: zap, receber: receber,
    msgTexto: msgTexto, genParcelas: genParcelas, addMeses: addMeses, bt: bt, carregarCtx: function () { return carregarCtx(true); }, carregarCat: carregarCat, pintarBase: pintarBase, restaurar: restaurar, manter: manter, corpo: corpo,
    formDesp: formDesp, pagarDesp: pagarDesp, tPagar: tPagar, previaFatura: previaFatura, linhaDesp: linhaDesp, formCorrDesp: formCorrDesp, editMov: editMov, interceptForm: null, formPagarFatura: formPagarFatura, estornarFatura: estornarFatura, itensAbertos: itensAbertos, proximaFatura: proximaFatura, resolverFone: resolverFone, foneDe: foneDe, htmlCamp: htmlCamp, zap: zap, ofertarRecibo: ofertarRecibo, resolverFonesCamp: resolverFonesCamp, totaisCaixa: totaisCaixa, despesasPrevistas: despesasPrevistas, carregarAPagar: carregarAPagar, desenharLivro: desenharLivro, htmlDetCartao: htmlDetCartao, linhaCartao: linhaCartao, parcelasPrevistas: parcelasPrevistas, formImportarFatura: formImportarFatura, parseFatura: parseFatura, conferirFatura: conferirFatura, mesFechamento: mesFechamento, vencFatura: vencFatura,
    previstasCartao: previstasCartao, setPlanos: function (p) { PLANOS = p; }, setFatimp: function (f) { FATIMP = f; }, setFats: function (f) { FATS = f; }, setDesp: function (d) { DESP = d; DESP_AB = d; }, clique: clique, tConv: tConv, formConv: formConv, setGrants: function (g) { GRANTS = g; }, getGrep: function () { return GREP; },
    navApp: navApp, navAppDevolver: navAppDevolver, irSecao: irSecao, fecharFin: fechar,
    pintarBase: pintarBase, SECOES: SECOES, abasDaSecao: abasDaSecao, htmlMeses: htmlMeses, desenharResumo: desenharResumo, setRes: function (o) { RES.ov = o; }, tEntrada: tEntrada, linhaMov: linhaMov, linhaPagar: linhaPagar,
    arvoreCats: arvoreCats, opCats: opCats, opGrupos: opGrupos, ancestrais: ancestrais, formCat: formCat, htmlCatsModelo: htmlCatsModelo, htmlConv: htmlConv,
    setGrep: function (g) { GREP = g; }, desenharRelConv: desenharRelConv,
    camposConv: camposConv, setGvinc: function (g) { GVINC = g; }, linhaDesp: linhaDesp, formDespBase: formDespBase, pagarDesp: pagarDesp, setDespLista: function (d) { DESP = d; } };
})();
