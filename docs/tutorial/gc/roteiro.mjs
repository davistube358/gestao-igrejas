// Roteiro único do tutorial do GC: gera as capturas, os PDFs, os vídeos e a página de Ajuda.
// capítulo: ponte = o fio da história que liga ao tópico anterior; quem = tela usada na prévia (lider | disc | pastor | fora); quando = situação; fim = deu certo; senao = se não der
// passo: { pre: js antes da foto, alvo: seletor ou 'txt:Rótulo', txt: texto curto, fala: narração (vazio = txt), nao: não toca, toca: toca mesmo com nao }
const PES = `#g2-bar [data-v="pessoas"]`, AGE = `#g2-bar [data-v="chamada"]`, MENU = `[data-g2n="menu"]`;
const AVISOS = `K('#g2-sino');K('txt:Mural e alertas da igreja')`, CONFIG = `K('${MENU}');K('txt:Configurações')`;
const abrirMenu = { alvo: MENU, txt: 'Na barra de baixo, tocar em Menu.' };
const irConfig = { alvo: 'txt:Configurações', txt: 'Tocar em Configurações.' };

export const VIDEOS = [
  { id: 'L1', publico: 'lider', nome: 'lider-1-preparar', t: 'Preparar o GC', sub: 'Para o líder. Feito uma vez, e sempre que algo mudar.' },
  { id: 'L2', publico: 'lider', nome: 'lider-2-encontro', t: 'O dia do encontro', sub: 'Para o líder. O que fazer toda semana.' },
  { id: 'L3', publico: 'lider', nome: 'lider-3-cuidado', t: 'Depois do encontro', sub: 'Para o líder. Cuidar das pessoas e manter os dados em dia.' },
  { id: 'D1', publico: 'disc', nome: 'discipulo-1-app', t: 'Usar o app no GC', sub: 'Para o discípulo ou voluntário do GC.' },
  { id: 'D2', publico: 'disc', nome: 'discipulo-2-encontro', t: 'No dia do encontro', sub: 'Para o discípulo ou voluntário do GC.' },
];

export const CAPITULOS = [
  // ───────── L1
  { v: 'L1', t: 'Conheça sua tela', ponte: 'Rafael lidera o GC Esperança. O Daniel, seu discípulo, anda junto com ele. Vamos acompanhar os dois por uma semana, e tudo começa na tela do Rafael.', quem: 'lider', quando: 'No primeiro acesso.', fim: 'Você sabe onde fica cada coisa.', senao: 'Não vê o GC? Fale com o pastor ou o supervisor: falta vincular você como líder.',
    passos: [
    { nao: true, alvo: '.g-hero, .hero, [data-a="encChamada"]', txt: 'O app abre direto no seu GC. No alto fica o encontro, com a chamada e o botão para abrir.' },
    { nao: true, alvo: 'txt:Fila de atenção', txt: 'A Fila de atenção mostra quem precisa de você: faltas, visitante e aniversário.' },
    { nao: true, alvo: '#g2-bar', txt: 'Na barra: Início, Agenda, Pessoas, Menu e a lupa. O sino, no alto, abre os Avisos.' },
    abrirMenu,
    { alvo: 'txt:Configurações', txt: 'Em Configurações ficam os dados do GC, o histórico, a exportação e a sua conta.' },
  ] },
  { v: 'L1', t: 'Como o GC nasce', ponte: 'Antes de o Rafael ver essa tela, alguém precisou criar o GC e colocar o nome dele como líder. Voltamos um passo, para a tela da pastora Ana.', quem: 'pastor', quando: 'Antes de tudo: o GC é criado pelo pastor ou pelo supervisor.', fim: 'O GC existe, com líder e setor definidos.', senao: 'O líder não cria GC. Peça ao pastor ou ao supervisor.',
    passos: [
    { alvo: '[data-a="modulo"][data-v="gcs"]', txt: 'Na tela do pastor, abrir GCs.' },
    { alvo: '.g-fab[data-v="novo"]', txt: 'Na lista de GCs, tocar no botão de mais.' },
    { nao: true, alvo: '#g-nome', txt: 'Preencher nome, endereço, tipo, dia e horário.' },
    { nao: true, alvo: '#g-lider, #g-colider', txt: 'Definir o líder e os discípulos com acesso, e salvar.' },
  ] },
  { v: 'L1', t: 'Conferir os dados do GC', ponte: 'O GC nasceu e já está com o Rafael. A primeira coisa dele: conferir se o endereço e o dia estão certos, porque é por eles que as pessoas chegam.', quem: 'lider', quando: 'Mudou o endereço, o dia ou o horário.', fim: 'Os dados novos aparecem na tela do GC.', senao: 'Líder, status, tipo e discípulos só o pastor ou o supervisor mudam.',
    passos: [
    abrirMenu, irConfig,
    { alvo: '[data-a="editarGC"]', txt: 'Tocar em Editar dados do GC.' },
    { nao: true, alvo: '#g-cidade', pos: 'end', txt: 'Conferir o endereço: CEP, rua e número, bairro e cidade.' },
    { nao: true, alvo: '#g-dia', pos: 'start', txt: 'Conferir dia, horário e frequência dos encontros.' },
    { nao: true, alvo: '[data-a="salvarGCmodal"]', txt: 'Tocar em Salvar alterações.' },
  ] },
  { v: 'L1', t: 'Sua equipe', ponte: 'Com a casa certa, Rafael pensa em quem vai ajudar. Ele não precisa fazer tudo sozinho: o Daniel está ali.', quem: 'lider', quando: 'Um discípulo vai ajudar você.', fim: 'O discípulo vê no app só o que você liberou.', senao: 'Não aparece Acesso da equipe? A liberação precisa ser ligada pelo Master da igreja. A pessoa não aparece? Ela precisa ter acesso ao app e estar neste GC.',
    passos: [
    abrirMenu, irConfig,
    { alvo: 'txt:Abrir', pre: `var b=[].find.call(document.querySelectorAll('#main button'),function(x){return x.innerText.trim()==='Abrir'});b.scrollIntoView({block:'center'})`, txt: 'Se o Master ligou essa liberação, aparece Acesso da equipe: tocar em Abrir.' },
    { nao: true, alvo: '.g-modal', txt: 'Escolher, para cada discípulo, o que ele pode fazer. Ver o GC, fazer a chamada e editar o encontro no horário já vêm liberados. Os dados do GC ele não altera.' },
  ] },
  { v: 'L1', t: 'Cadastrar quem já participa', ponte: 'Líder e discípulo prontos. Falta o mais importante: as pessoas que já frequentam o GC precisam estar na lista.', quem: 'lider', quando: 'Para montar a lista do seu GC.', fim: 'A pessoa aparece em Pessoas e na chamada.', senao: 'Se o app perguntar se a pessoa já está na base, escolha a pessoa. Não cadastre de novo.',
    passos: [
    { alvo: PES, txt: 'Abrir Pessoas.' },
    { alvo: '.fab[data-a="novaPessoa"]', txt: 'Tocar no botão de mais.' },
    { nao: true, alvo: '#f-fone', txt: 'Começar pelo WhatsApp: se a pessoa já tem cadastro, o app mostra.' },
    { nao: true, alvo: '#f-nome', pre: `V('#f-fone','16990000010');V('#f-nome','João Pereira')`, txt: 'Preencher o nome e dizer se já vai aos cultos da igreja.' },
    { nao: true, alvo: '#cad-salvar', txt: 'Salvar. Cadastrar no GC não dá acesso ao app.' },
  ] },
  { v: 'L1', t: 'Criar o encontro e a escala', ponte: 'Com a lista pronta, Rafael marca o próximo encontro e reparte as funções. É aqui que o Daniel fica sabendo que vai cuidar do louvor.', quem: 'lider', quando: 'Antes de cada encontro.', fim: 'O encontro aparece na Agenda e cada escalado recebe o aviso no app.', senao: 'Já existe encontro nesta data? Abra o que existe.',
    passos: [
    { alvo: AGE, txt: 'Abrir a Agenda.' },
    { alvo: '[data-a="encAgendar"]', txt: 'Tocar em Novo encontro.' },
    { nao: true, alvo: '#ag-tema', pre: `V('#ag-tema','Amizade que edifica');V('#ag-local','Casa do Carlos')`, txt: 'Informar data, horário, tema e casa.' },
    { nao: true, alvo: '[data-a="encSalvarAgenda"]', pre: `var s=document.querySelectorAll('#modal select');for(var i=0;i<s.length;i++){if(/Louvor/.test(s[i].parentElement.innerText)){s[i].selectedIndex=2;break}}`, txt: 'Montar a escala (todas as funções são opcionais) e tocar em Agendar.' },
  ] },
  // ───────── L2
  { v: 'L2', t: 'Abrir o encontro', ponte: 'Chegou o dia que o Rafael agendou. A casa do Carlos vai se encher, e ele abre o encontro para ver o que foi combinado.', quem: 'lider', quando: 'No dia do encontro.', fim: 'Você está na tela do encontro.', senao: 'Sem encontro na data? Crie pela Agenda.',
    passos: [
    { alvo: '[data-a="encAbrir"]', txt: 'No Início, tocar em Abrir encontro.' },
    { nao: true, alvo: 'txt:Tema e pregador', txt: 'Aqui ficam o tema, a escala, os recados e os valores.' },
    { nao: true, alvo: 'txt:Escala', txt: 'Com o envio automático ligado, o lembrete da escala sai sozinho pelo WhatsApp: não há botão para avisar.' },
  ] },
  { v: 'L2', t: 'Fazer a chamada', ponte: 'Tema e escala conferidos, as pessoas chegam. A chamada é o que mostra quem veio e, principalmente, quem faltou.', quem: 'lider', quando: 'Durante o encontro. A chamada abre 1 hora antes e vai até 2 horas depois.', fim: 'O encontro mostra quantos estiveram presentes.', senao: 'Sem internet a chamada fica guardada no aparelho. Sincronize depois.',
    passos: [
    { alvo: '[data-a="encChamada"]', txt: 'No Início, tocar em Fazer chamada.' },
    { alvo: '[data-a="marcar"]', txt: 'Marcar P para presente, F para falta ou J para falta justificada.' },
    { alvo: '[data-a="chTodosP"]', txt: 'Para ir mais rápido: marcar todos sem registro como presentes e corrigir as exceções.' },
    { alvo: 'txt:Salvar chamada', txt: 'Tocar em Salvar chamada.' },
  ] },
  { v: 'L2', t: 'Receber um visitante', ponte: 'No meio da chamada aparece um rosto novo. Ele não está na lista, e não pode sair sem ser conhecido.', quem: 'lider', quando: 'Chegou alguém no encontro.', fim: 'O visitante fica na chamada, já presente, e as boas-vindas saem sozinhas.', senao: 'Visitante só entra no horário do encontro ou dentro de um evento do GC.',
    passos: [
    { pre: `K('[data-a="encChamada"]')`, alvo: 'txt:Adicionar visitante ou pessoa', txt: 'Na chamada, tocar em Adicionar visitante ou pessoa.' },
    { alvo: '[data-a="novoVisitanteChamada"]', txt: 'Quem já esteve aparece na lista. Quem veio pela primeira vez: Cadastrar visitante novo.' },
    { nao: true, alvo: '#f-fone', txt: 'Preencher WhatsApp e nome.' },
    { nao: true, alvo: 'txt:Ainda não', txt: 'Informar se já vai aos cultos e se aceita receber visita.' },
    { nao: true, alvo: '#cad-salvar', txt: 'Salvar. Com 3 presenças, o visitante passa a Ativo.' },
  ] },
  { v: 'L2', t: 'Encerrar e reabrir', ponte: 'Todos marcados e o visitante acolhido. Terminado o encontro, Rafael fecha o registro daquela noite.', quem: 'lider', quando: 'Acabou o encontro.', fim: 'Aparece Encerrado. Você tem 48 horas para ajustar.', senao: 'Travou? Peça ao supervisor do setor ou ao pastor para reabrir, explicando o motivo.',
    passos: [
    { pre: `K('[data-a="encAbrir"]')`, nao: true, alvo: '[data-a="agValSalvar"]', txt: 'Se a sua igreja lança dízimos e ofertas no GC, registrar e salvar os valores.' },
    { nao: true, alvo: '[data-a="trvEncerrar"]', txt: 'Tocar em Encerrar encontro. Com a chamada feita, o app também encerra sozinho 2 horas depois do início.' },
    { nao: true, alvo: '.trv', txt: 'Depois de 48 horas a edição trava. Quem reabre: supervisor do setor, pastor, Pastor Presidente ou Master.' },
  ] },
  { v: 'L2', t: 'Evento do GC', ponte: 'Nem todo momento do GC é o encontro da semana. Para continuar perto do visitante, Rafael combina um churrasco.', quem: 'lider', quando: 'Evangelismo, confraternização ou ação social, fora do encontro.', fim: 'O evento aparece na Agenda do GC.', senao: 'Evento não tem chamada nem conta falta.',
    passos: [
    { alvo: AGE, txt: 'Abrir a Agenda.' },
    { alvo: '[data-a="evtNovo"]', txt: 'Tocar em Novo evento.' },
    { nao: true, alvo: '#et-tit', pre: `V('#et-tit','Churrasco do GC')`, txt: 'Escolher o tipo e dar um nome.' },
    { nao: true, alvo: '#et-antes', txt: 'O cadastro de visitantes abre 60 minutos antes e fecha 120 minutos depois.' },
    { nao: true, alvo: '[data-a="evtSalvar"]', txt: 'Salvar o evento.' },
  ] },
  // ───────── L3
  { v: 'L3', t: 'Quem faltou', ponte: 'A semana seguinte começa olhando para quem não veio. O Bruno faltou duas vezes seguidas, e a chamada que Rafael fez é que mostra isso.', quem: 'lider', quando: 'Alguém faltou 2 vezes seguidas.', fim: 'O contato fica registrado no acompanhamento.', senao: 'Falta justificada não conta. Se a pessoa voltar, marque Voltou ao GC.',
    passos: [
    { nao: true, alvo: 'txt:Fila de atenção', txt: 'No Início, a Fila de atenção mostra quem precisa de contato.' },
    { pre: AVISOS, nao: true, alvo: '[data-a="faltaEnviar"]', txt: 'Nos Avisos, em Quem precisa de contato, tocar em Enviar e mandar a mensagem.' },
    { nao: true, alvo: '[data-a="faltaEnviar"]', txt: 'Depois, registrar se a pessoa justificou ou voltou ao GC.' },
  ] },
  { v: 'L3', t: 'A ponte para o Lar de Vida', ponte: 'Quando a mensagem não basta, ou quando um visitante aceita ser visitado, o cuidado sai do encontro e vai até a casa da pessoa.', quem: 'lider', quando: '21 dias sem voltar, ou um visitante que aceita visita.', fim: 'A casa aparece no Lar de Vida do seu GC.', senao: 'Sem a mensagem de falta registrada, o app não encaminha.',
    passos: [
    { alvo: '[data-a="modulo"][data-v="lar"]', txt: 'No Início, abrir Lar de Vida.' },
    { nao: true, alvo: 'txt:Aguardando liberação', txt: 'Aqui aparece quem espera a sua liberação e quem já está sendo acompanhado.' },
    { nao: true, alvo: 'txt:Casas por discípulo', txt: 'Cada discípulo acompanha até 5 casas, por 7 semanas. Como visitar está no tutorial do Lar de Vida.' },
  ] },
  { v: 'L3', t: 'Manter os dados em dia', ponte: 'Para procurar alguém, o telefone e o endereço precisam estar certos. Rafael confere o cadastro de quem está acompanhando.', quem: 'lider', quando: 'Mudou telefone, endereço ou a situação da pessoa.', fim: 'O cadastro fica certo. Nada é apagado.', senao: 'Campos apagados (cinza)? Só a secretaria ou o pastor alteram. Quem cadastrou a pessoa tem 48 horas para corrigir.',
    passos: [
    { alvo: '[data-a="abrirPessoa"]', txt: 'No Início, tocar na pessoa na Fila de atenção.' },
    { nao: true, alvo: '#f-status', txt: 'Confira os dados e a situação. Se estiverem cinza, peça a correção à secretaria ou ao pastor.' },
    { pre: `K('[data-a="fechar"]');${AVISOS}`, nao: true, alvo: 'txt:Aniversários da semana', txt: 'Aniversários: com o envio agendado, o parabéns sai sozinho.' },
  ] },
  { v: 'L3', t: 'Acompanhar o GC', ponte: 'Passadas algumas semanas, Rafael olha o conjunto: o GC está crescendo, parado ou perdendo gente? Dali sai a próxima conversa com o supervisor.', quem: 'lider', quando: 'Uma vez por mês.', fim: 'Você sabe como o GC está indo.', senao: 'Os números vêm das chamadas. Sem chamada, não há número.',
    passos: [
    { alvo: '[data-a="aba"][data-v="gcind"]', txt: 'No Início, tocar em Ver indicadores do GC.' },
    { nao: true, alvo: 'txt:Média de presentes', txt: 'Ver pessoas ativas, presença, novos e quem tem 2 faltas ou mais.' },
    { pre: CONFIG, nao: true, alvo: 'txt:Histórico de encontros', txt: 'Em Menu, Configurações: o histórico de encontros e a exportação da lista de pessoas.' },
  ] },
  // ───────── D1
  { v: 'D1', t: 'Entrar no app', ponte: 'Daniel caminha com o Rafael no GC Esperança. Para ajudar de verdade, o primeiro passo é entrar no app.', quem: 'fora', quando: 'Você ainda não tem acesso.', fim: 'Depois que a igreja aprovar, o app abre no seu GC.', senao: 'Demorou? Fale com o líder do GC.',
    passos: [
    { alvo: 'txt:Criar conta', txt: 'Abrir o link da igreja e tocar em Criar conta.' },
    { nao: true, alvo: 'txt:Solicitar acesso', txt: 'Preencher os dados, escolher o seu GC e enviar o pedido.' },
  ] },
  { v: 'D1', t: 'Sua tela inicial', ponte: 'Acesso aprovado. Daniel abre o app e já descobre que o líder conta com ele nesta semana.', quem: 'disc', quando: 'Ao abrir o app.', fim: 'Você sabe o que o GC espera de você.', senao: 'Não vê o GC? Fale com o líder.',
    passos: [
    { nao: true, alvo: 'txt:SUA ESCALA', txt: 'No alto, a sua escala: o dia e a função.' },
    { nao: true, alvo: 'txt:Minha presença', txt: 'Abaixo, o próximo encontro e a sua presença.' },
    { nao: true, alvo: '#g2-bar', txt: 'Na barra: Início, Agenda, Pessoas, Menu e a lupa. O sino, no alto, abre os Avisos.' },
  ] },
  { v: 'D1', t: 'Sua escala', ponte: 'A tela inicial avisou: tem louvor. Daniel quer ver o dia, o tema e o que mais está com o nome dele.', quem: 'disc', quando: 'Você vai servir no encontro.', fim: 'Você sabe o dia, a hora e a função.', senao: 'Não poderá ir? Avise o líder. A escala do GC não tem botão de confirmar.',
    passos: [
    { alvo: AGE, txt: 'Abrir a Agenda.' },
    { nao: true, alvo: 'txt:Minhas escalas', txt: 'Em Minhas escalas aparecem todas as suas funções, com data e tema.' },
  ] },
  { v: 'D1', t: 'Consultar o GC', ponte: 'Sabendo o que vai fazer, Daniel aproveita para conhecer quem vai encontrar lá.', quem: 'disc', quando: 'No dia a dia.', fim: 'Você acha pessoas, encontros e dados do GC.', senao: 'O que não aparece para você é do líder.',
    passos: [
    { alvo: PES, txt: 'Em Pessoas: buscar e ver quem é do GC.' },
    { alvo: '[data-a="fichaPessoa"]', txt: 'Tocar em uma pessoa.' },
    { nao: true, alvo: 'txt:WhatsApp', txt: 'A ficha mostra WhatsApp, ligar, mapa e a presença no GC.' },
    { pre: `K('[data-a="fechar"]')`, alvo: MENU, txt: 'Fechar a ficha e tocar em Menu.' },
    { alvo: 'txt:Configurações', txt: 'Em Configurações: dados do GC, histórico de encontros e a sua conta.' },
  ] },
  // ───────── D2
  { v: 'D2', t: 'Ajudar na chamada', ponte: 'Chegou o dia. Daniel cuida do louvor e, enquanto o Rafael recebe as pessoas, ajuda com a chamada.', quem: 'disc', quando: 'O líder pediu ajuda. Vale de 1 hora antes a 2 horas depois.', fim: 'A chamada fica salva.', senao: 'Fora do horário o app não deixa. Fale com o líder.',
    passos: [
    { alvo: '[data-a="encChamada"]', txt: 'No Início, tocar em Fazer chamada.' },
    { alvo: '[data-a="marcar"]', txt: 'Marcar P, F ou J para cada pessoa.' },
    { nao: true, alvo: 'txt:Salvar chamada', txt: 'Tocar em Salvar chamada.' },
  ] },
  { v: 'D2', t: 'Receber um visitante', ponte: 'Marcando presença, Daniel percebe alguém que ainda não está na lista.', quem: 'disc', quando: 'Chegou alguém no encontro.', fim: 'O visitante fica presente na chamada.', senao: 'Visitante do culto da igreja é outro caminho: botão Cultos, com o culto aberto.',
    passos: [
    { pre: `K('[data-a="encChamada"]')`, alvo: 'txt:Adicionar visitante ou pessoa', txt: 'Na chamada, tocar em Adicionar visitante ou pessoa.' },
    { alvo: '[data-a="novoVisitanteChamada"]', txt: 'Primeira vez: Cadastrar visitante novo.' },
    { nao: true, alvo: '#f-fone', txt: 'Preencher WhatsApp e nome, e salvar.' },
  ] },
  { v: 'D2', t: 'Ajudar quem faltou', ponte: 'Depois do encontro, Daniel nota uma cadeira vazia: o Bruno não veio de novo.', quem: 'disc', quando: 'Alguém sumiu do GC.', fim: 'A pessoa foi procurada.', senao: 'Não vê o botão? Avise o líder.',
    passos: [
    { pre: AVISOS, nao: true, alvo: '[data-a="faltaEnviar"]', txt: 'Nos Avisos, em Quem precisa de contato, mandar a mensagem.' },
  ] },
  { v: 'D2', t: 'Sua casa no Lar de Vida', ponte: 'E o cuidado não para na mensagem. O Rafael confia ao Daniel uma casa para visitar. É daqui que parte o tutorial do Lar de Vida.', quem: 'disc', quando: 'O líder liberou uma casa para você.', fim: 'Você sabe quem vai acompanhar.', senao: 'Como visitar e registrar está no tutorial do Lar de Vida.',
    passos: [
    { alvo: '[data-a="modulo"][data-v="lar"]', txt: 'No Início, abrir Lar de Vida.' },
    { nao: true, alvo: 'txt:Minhas casas', txt: 'Em Minhas casas aparece quem você acompanha.' },
  ] },
];

export const PROBLEMAS = {
  lider: [
    ['"... já está no GC ..."', 'Cada pessoa participa de um GC só. Peça ao supervisor para retirar do outro GC.'],
    ['"Já existe um encontro deste GC nesta data."', 'Abra o encontro que já existe.'],
    ['Encontro travado (mais de 48 horas)', 'Peça ao supervisor do setor ou ao pastor para reabrir, com o motivo.'],
    ['Sumiu o botão de WhatsApp', 'O envio automático está ligado: a mensagem sai sozinha.'],
    ['Não acho o discípulo em Editar GC', 'Ele precisa ter acesso ao app, não estar em outro GC e ser do público do GC.'],
  ],
  disc: [
    ['Posso alterar os dados do GC?', 'Não. Quem altera é o líder, o supervisor ou o pastor. Só se o Master ligar essa liberação o líder pode passá-la a você.'],
    ['Não aparece "+ Novo encontro"', 'Abrir encontro depende do que a igreja liberou. Peça ao líder.'],
    ['"Você pode editar este encontro só no horário dele"', 'Faça no horário do encontro ou peça ao líder.'],
    ['"Visitante novo do GC só no horário do encontro"', 'Cadastre pela chamada ou dentro de um evento do GC.'],
    ['Não vejo o GC no app', 'Falta acesso ou liberação. Fale com o líder.'],
  ],
};
