/* PALAVRA-FAIXA-1: versículo da semana para quando não há mensagem do pastor (app e página pública).
   Texto da tradução de João Ferreira de Almeida. */
(function () {
  'use strict';
  var V = [
    ['Eclesiastes 4:9', 'Melhor é serem dois do que um, porque têm melhor paga do seu trabalho.'],
    ['Hebreus 10:24', 'E consideremo-nos uns aos outros, para nos estimularmos ao amor e às boas obras.'],
    ['Salmos 133:1', 'Oh! Quão bom e quão suave é que os irmãos vivam em união!'],
    ['Atos 2:42', 'E perseveravam na doutrina dos apóstolos, e na comunhão, e no partir do pão, e nas orações.'],
    ['Gálatas 6:2', 'Levai as cargas uns dos outros e assim cumprireis a lei de Cristo.'],
    ['João 13:35', 'Nisto todos conhecerão que sois meus discípulos, se vos amardes uns aos outros.'],
    ['Mateus 18:20', 'Porque onde estiverem dois ou três reunidos em meu nome, aí estou eu no meio deles.'],
    ['Salmos 23:1', 'O Senhor é o meu pastor; nada me faltará.'],
    ['Mateus 11:28', 'Vinde a mim, todos os que estais cansados e oprimidos, e eu vos aliviarei.'],
    ['Josué 1:9', 'Esforça-te e tem bom ânimo; não pasmes, nem te espantes, porque o Senhor, teu Deus, é contigo, por onde quer que andares.'],
    ['Romanos 8:28', 'E sabemos que todas as coisas contribuem juntamente para o bem daqueles que amam a Deus.'],
    ['Isaías 40:31', 'Mas os que esperam no Senhor renovarão as suas forças.'],
    ['Lamentações 3:22-23', 'As misericórdias do Senhor são a causa de não sermos consumidos; porque as suas misericórdias não têm fim. Novas são cada manhã.'],
    ['Provérbios 3:5', 'Confia no Senhor de todo o teu coração e não te estribes no teu próprio entendimento.'],
    ['João 15:5', 'Eu sou a videira, vós, as varas; quem está em mim, e eu nele, esse dá muito fruto.'],
    ['1 Pedro 5:7', 'Lançando sobre ele toda a vossa ansiedade, porque ele tem cuidado de vós.']
  ];
  window.G2_VERSICULO = function () {
    var d = new Date(), i = new Date(d.getFullYear(), 0, 1), x = V[Math.floor(((d - i) / 864e5 + i.getDay()) / 7) % V.length];
    return { ref: x[0], texto: x[1] };
  };
})();
