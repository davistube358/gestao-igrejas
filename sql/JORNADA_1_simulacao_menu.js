// JORNADA_1 · simulação do menu do app (pode()) antes x depois, com o código real das duas versões.
// Uso: git show origin/main:v39/app.js > /tmp/app_old.js; node sql/JORNADA_1_simulacao_menu.js /tmp/app_old.js v39/app.js
// Módulos por perfil: banco real em 29/11/2026 (sem exceções por usuário). Esperado: FALHAS: 0.
// Decisão do Diogo (29/11): supervisor ganha o que o líder tem (mais rede e direcionar); secretaria ganha eventos, recados e visitantes.
const fs=require('fs'), vm=require('vm');
function pegar(src, inicio){ const i=src.indexOf(inicio); if(i<0) return ''; const fn=inicio.startsWith('function'); let d=0, j=i, viuChave=false;
  while(j<src.length){ const c=src[j], n=src[j+1];
    if(c==='/'&&n==='/'){ while(j<src.length&&src[j]!=='\n')j++; continue; }
    if(c==='/'&&n==='*'){ j=src.indexOf('*/',j+2)+2; continue; }
    if(c==="'"||c==='"'){ const q=c; j++; while(j<src.length&&src[j]!==q){ if(src[j]==='\\')j++; j++; } j++; continue; }
    if('{[('.includes(c)){ d++; if(c==='{')viuChave=true; } else if('}])'.includes(c)) d--;
    j++;
    if(d===0 && ((fn&&viuChave&&c==='}') || (!fn&&c===';'))) return src.slice(i,j)+'\n';
  } return ''; }
function montar(arq){ const s=fs.readFileSync(arq,'utf8');
  const partes=['var PAPEL_V39_V38','function v39PapelLegado','var TODAS_C','var PERM_PADRAO_C','var SEM_MASTER_C','var V39_PADRAO_PERMS','var V39_MODULOS',
    'function v39AplicarModulos','var V39_PERMS_POR_NOME','function v39PermsDoPapel','var V39_FUNCOES_LEGADO','var V39_LIDERANCA_GC','function v39AplicarJornada','function pode('].map(p=>pegar(s,p)).join('');
  const ctx={cfg:{usuario:null}, salvarCfg(){}, eu(){return ctx.cfg.usuario;}, console};
  vm.createContext(ctx); vm.runInContext(partes+'\nthis.__ok=true;',ctx); return ctx; }
const OLD=montar(process.argv[2]), NEW=montar(process.argv[3]);
const MODS=['access','audit','auth','communication','events','files','financial','gcs','general_meetings','institute','life_home','ministries','people','pharmacy','privacy','reports','security','solidarity_inventory','solidarity_market','worship'];
const POR_PERFIL={leader:[],master:MODS,pastor:["access","auth","financial","institute","ministries","people","pharmacy","solidarity_inventory","solidarity_market"],disciple:[],treasury:["financial"],secretary:["financial","institute","people","pharmacy","solidarity_inventory","solidarity_market"],volunteer:[],supervisor:[],health_professional:["institute","pharmacy","solidarity_inventory"],institute_volunteer:["institute","solidarity_inventory","solidarity_market"],life_home_volunteer:[]};
function mods(perfis, exc){ const on=new Set(perfis.flatMap(p=>POR_PERFIL[p]||[])); return MODS.map(m=>({modulo:m,doPerfil:on.has(m),doMinisterio:false,excecao:(exc||{})[m]||null})); }
const UNIV=[...new Set(Object.values(OLD.PERM_PADRAO_C).flat().concat(['prontuario','pacienteNomes','instFarmacia','lvVisitas']))].sort();
function efetivo(ctx, papel, ms, fun){ ctx.cfg.usuario={papel, perms:{}, funcoes:fun}; ctx.v39AplicarModulos(ms); return UNIV.filter(c=>ctx.pode(c)); }
const jorn={disciple:1,leader:1,supervisor:1,pastor:1};
function fun(prim, extras, gc){ return {ok:true, jornada:prim, jornadaGrupo: prim==='master'?'master':(jorn[prim]?'jornada':'funcao'), gcArea:!!gc, gcAuto:false, funcoes:[...(extras||[]), ...(gc?['gc_area']:[])]}; }
let falhas=0; const linhas=[];
function caso(nome, papel, perfisBanco, f, esperado, exc){
  const a=efetivo(OLD,papel,mods([papel],exc),undefined), b=efetivo(NEW,papel,mods(perfisBanco,exc),f);
  const mais=b.filter(x=>!a.includes(x)), menos=a.filter(x=>!b.includes(x));
  const ok = esperado ? JSON.stringify(mais)===JSON.stringify(esperado.mais||[]) && JSON.stringify(menos)===JSON.stringify(esperado.menos||[]) : (!mais.length&&!menos.length);
  if(!ok) falhas++;
  linhas.push((ok?'OK   ':'FALHA')+' | '+nome.padEnd(58)+' | antes: '+a.join(',')+(mais.length?' | GANHA: '+mais.join(','):'')+(menos.length?' | PERDE: '+menos.join(','):''));
}
// A) usuários de hoje, depois da migração (líder/supervisor com gc_area): tem que ser IGUAL
const MUDA={supervisor:{mais:['gc','gcEvento','lvDirecionar','lvLiberar','visitantes']}, secretary:{mais:['eventos','recados','visitantes']}};   // decisão do Diogo; o resto IGUAL
for (const p of Object.keys(POR_PERFIL)) caso('HOJE: '+p+(p==='leader'||p==='supervisor'?' (+GC e Lar de Vida da migração)':''), p, [p], fun(p,[],p==='leader'||p==='supervisor'), MUDA[p]);
// A2) banco ainda sem JORNADA_1 (front novo, banco antigo): IGUAL
// (só a secretaria muda: o banco já deixa a secretaria gravar culto/evento; o supervisor espera o item 7 do JORNADA_1)
for (const p of ['leader','supervisor','disciple','secretary','health_professional']) { const a=efetivo(OLD,p,mods([p]),undefined), b=efetivo(NEW,p,mods([p]),null);
  const mais=b.filter(x=>!a.includes(x)), menos=a.filter(x=>!b.includes(x)), esp=p==='secretary'?['eventos','recados','visitantes']:[];
  const ok=JSON.stringify(mais)===JSON.stringify(esp)&&!menos.length; if(!ok) falhas++; linhas.push((ok?'OK   ':'FALHA')+' | '+('BANCO SEM JORNADA_1: '+p).padEnd(58)+' | '+b.join(',')+(mais.length?' | GANHA: '+mais.join(','):'')+(menos.length?' | PERDE: '+menos.join(','):'')); }
// B) novo modelo
caso('NOVO: líder SÓ do Kids (sem GC e Lar de Vida)', 'leader', ['leader'], fun('leader',[],false), {menos:['gcEvento','lvLiberar']});
caso('NOVO: supervisor sem GC e Lar de Vida', 'supervisor', ['supervisor'], fun('supervisor',[],false), {mais:['gc','visitantes'], menos:['rede']});
caso('NOVO: supervisor com GC BLOQUEADO na ficha', 'supervisor', ['supervisor'], fun('supervisor',[],true), {mais:['lvDirecionar','lvLiberar','visitantes']}, {gcs:'deny'});
caso('NOVO: secretaria com Cultos BLOQUEADO na ficha', 'secretary', ['secretary'], fun('secretary',[],false), {}, {worship:'deny', events:'deny'});
caso('NOVO: líder + GC + Tesouraria', 'leader', ['leader','treasury'], fun('leader',['treasury'],true), {mais:['financeiro','relFin']});
caso('NOVO: discípulo + Secretaria', 'disciple', ['disciple','secretary'], fun('disciple',['secretary'],false), {mais:['agendaPastoral','consulta','eventos','instMercado','instituto','institutoAdmin','institutoCursos','recados','visitantes']});
caso('NOVO: discípulo + GC e Lar de Vida (não vira líder)', 'disciple', ['disciple'], fun('disciple',[],true));
caso('NOVO: líder + Tesouraria com Financeiro BLOQUEADO', 'leader', ['leader','treasury'], fun('leader',['treasury'],true), {}, {financial:'deny'});
caso('NOVO: líder + Profissional de saúde', 'leader', ['leader','health_professional'], fun('leader',['health_professional'],true), {mais:['instituto','prontuario']});
caso('HOJE: pastor/master não mudam', 'pastor', ['pastor'], fun('pastor',['treasury'],false));
console.log(linhas.join('\n')); console.log('\nFALHAS: '+falhas); process.exit(falhas?1:0);
