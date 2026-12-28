/* 2Gather v39 P1.4.11 - GC/Culto/Evento: persistencia, leitura autorizada e manutencao master
   P1.4.12 (AGENDA-PERIODO-1): evento da igreja com data de termino (dataFim <- ends_at; ends_at = dataFim + hora de termino).
   P1.4.11 (CAL-1B): evento da igreja traz o local do cadastro de Locais (localId <- location_id) e grava location_id quando o
           formulario manda localId (sem a chave, o banco mantem o local de hoje).
   P1.4.13 (GEO-GC-2): latitude/longitude nao saem mais do formulario do GC (vem do endereco); na edicao, endereco sem mudanca
           nao e reenviado, e complemento/UF ausentes nao sao apagados.
   P1.4.9 (GEO-GC-1): GC traz latitude/longitude e a origem (lat, lng, geoFonte).
   P1.4.8 (VISITA-IGREJA-1): acao visitaIgreja ("E esta pessoa - registrar Na visita ao culto") -> app.v39_registrar_visita_igreja
           (antes: "Acao v39 nao mapeada").
   P1.4.7 (VISITA-JANELA-1): minutos "Abre"/"Fecha" do cadastro de visitantes gravados no evento (visitor_reg_before_min/after_min)
           e lidos de volta em antes/depois; vazio = padrao 60/120. Antes nao iam ao banco e voltavam sempre ao padrao.
   P1.4.6 (GC-ESCALA-1): agenda do GC com vigencia: so grava se mudou; mudanca encerra a agenda atual e abre outra (historico); mantem o horario de termino.
   P1.4.5 (GC_AGENDA_1): dia e horario do GC lidos de growth_group_schedules (v39_gc_agendas) e gravados ao salvar o GC (set_growth_group_schedule).
   P1.4.4 (MIN-1): eventos de ministerio (church_events.ministry_id, ex.: Kids) nao entram na lista de cultos/eventos.
   P1.4.3: perfil sem permissao para list_worship_services deixa de chamar a cada sincronizacao.
   P1.4.2: (1) list_worship_services chamado com os 4 parametros (resolve HTTP 300 / "leitura parcial");
           (2) horario de culto (time sem 'T') exibido; (3) antes/depois = janela de cadastro, nao recados;
           (4) tema, recados, pregador e titulo da palavra do culto lidos/gravados em worship_services;
           (5) sem permissao para Cultos nao gera "leitura parcial". */
(function(){'use strict';
var V=window.G2_V39=window.G2_V39||{},P=V.p1=V.p1||{},M=P.handlers=P.handlers||{},P14=V.p14=V.p14||{};
function fail(c,m){var e=new Error(m);e.code=c;throw e;}
function val(x){return x===undefined||x===null||x===''?null:x;}
function cid(i){var x=(i&&(i.churchId||i.church_id))||(V.runtime&&V.runtime.state&&V.runtime.state.churchId)||(window.__gc&&window.__gc.cfg&&window.__gc.cfg().usuario&&window.__gc.cfg().usuario.igrejaId);if(!x)fail('CHURCH_REQUIRED','Igreja ativa obrigatoria.');return x;}
/* Singleton defensivo: evita criar outro GoTrueClient sob a mesma storage key. */
if(typeof V.init==='function'&&!V._p14InitWrapped){var originalInit=V.init;V.init=function(){if(V.client)return V.client.auth.getSession();if(P14.initPromise)return P14.initPromise;P14.initPromise=Promise.resolve(originalInit.call(V)).finally(function(){P14.initPromise=null;});return P14.initPromise;};V._p14InitWrapped=true;}
async function client(){if(!V.client&&typeof V.init==='function')await V.init();if(!V.client)fail('V39_CLIENT_UNAVAILABLE','Cliente Supabase indisponivel.');return V.client;}
async function rpc(n,a){var c=await client(),r=await c.schema('app').rpc(n,a||{});if(r.error)throw r.error;return r.data;}
async function rows(table,church){var c=await client(),r=await c.schema('app').from(table).select('*').eq('church_id',church);if(r.error)throw r.error;return r.data||[];}
/* GC_AGENDA_1: dia/horario do GC vem de app.growth_group_schedules (leitura por app.v39_gc_agendas; gravacao por app.set_growth_group_schedule) */
var FREQ_IN={weekly:'Semanal',biweekly:'Quinzenal',monthly:'Mensal'},FREQ_OUT={Semanal:'weekly',Quinzenal:'biweekly',Mensal:'monthly'};
function avisar(m){try{if(window.__gc&&window.__gc.gMsg)return window.__gc.gMsg(m,false,6000);var t=document.getElementById('toast');if(!t)return;t.textContent=m;t.style.display='block';clearTimeout(avisar._t);avisar._t=setTimeout(function(){t.style.display='none';},6000);}catch(e){}}
function agendaNoGC(g,a){if(!g||!a)return g;g.diaSemana=String(a.diaSemana);g.horario=a.horario||'';g.frequencia=FREQ_IN[a.frequencia]||g.frequencia||'';g._agendaId=a.id||'';g._agendaDesde=a.desde||'';
 /* GC-ESCALA-1: guarda a agenda como veio do banco para saber se o usuario mudou e para nao perder o fim nem a frequencia propria */
 g._agendaOrig={diaSemana:String(a.diaSemana),horario:String(a.horario||'').slice(0,5),frequencia:g.frequencia,freqBanco:a.frequencia||'weekly',fim:a.fim||'',desde:a.desde||''};return g;}
function hojeISO(){var d=new Date();return d.getFullYear()+'-'+('0'+(d.getMonth()+1)).slice(-2)+'-'+('0'+d.getDate()).slice(-2);}
function ontemISO(){var d=new Date();d.setDate(d.getDate()-1);return d.getFullYear()+'-'+('0'+(d.getMonth()+1)).slice(-2)+'-'+('0'+d.getDate()).slice(-2);}
async function aplicarAgendas(gcs,church){var l=await rpc('v39_gc_agendas',{p_church_id:church}),m={};(l||[]).forEach(function(a){m[a.gcId]=a;});gcs.forEach(function(g){agendaNoGC(g,m[g.id]);});}
/* GC-ESCALA-1: a agenda tem vigencia (valid_from/valid_until). Sem mudanca: nao grava. Mudou dia, horario ou frequencia:
   a agenda atual e ENCERRADA ontem e uma nova comeca hoje (o historico de quando o GC se reunia fica); se a atual comecou hoje,
   so e corrigida. O horario de termino gravado e mantido. */
async function salvarAgenda(gcId,d){if(!gcId||d.diaSemana===''||d.diaSemana==null||!d.horario)return null;
 var o=d._agendaOrig||null,hor=String(d.horario).slice(0,5),freqOut=FREQ_OUT[d.frequencia]||'weekly';
 var mesmo=o&&d._agendaId&&String(d.diaSemana)===o.diaSemana&&hor===o.horario&&(d.frequencia||'')===(o.frequencia||'');
 if(mesmo)return {id:d._agendaId,diaSemana:+o.diaSemana,horario:o.horario,frequencia:o.freqBanco,fim:o.fim,desde:o.desde};
 var hoje=hojeISO(),novo={weekday:+d.diaSemana,start_time:hor,frequency_type:freqOut,is_active:true},r;
 if(d._agendaId&&o&&o.desde&&o.desde<hoje){
  var antigo={id:d._agendaId,weekday:+o.diaSemana,start_time:o.horario,end_time:o.fim||null,frequency_type:o.freqBanco,valid_from:o.desde,is_active:true};
  await rpc('set_growth_group_schedule',{p_growth_group_id:gcId,p_schedule:Object.assign({},antigo,{valid_until:ontemISO()})});
  try{r=await rpc('set_growth_group_schedule',{p_growth_group_id:gcId,p_schedule:Object.assign({id:null,valid_from:hoje},novo)});}
  catch(e){try{await rpc('set_growth_group_schedule',{p_growth_group_id:gcId,p_schedule:Object.assign({},antigo,{valid_until:null})});}catch(e2){}throw e;}   /* nao deixa o GC sem agenda */
  return {id:r&&r.schedule_id,diaSemana:+d.diaSemana,horario:hor,frequencia:freqOut,fim:'',desde:hoje};}
 r=await rpc('set_growth_group_schedule',{p_growth_group_id:gcId,p_schedule:Object.assign({id:d._agendaId||null,valid_from:d._agendaDesde||null,end_time:(o&&o.fim)||null},novo)});
 return {id:r&&r.schedule_id,diaSemana:+d.diaSemana,horario:hor,frequencia:freqOut,fim:(o&&o.fim)||'',desde:d._agendaDesde||hoje};}
function semPermissao(e){var t=String((e&&(e.message||e.details||e.code))||'');return /PERMISSION_DENIED|Sem permissao/i.test(t);}
function statusGC(v){v=String(v||'').trim().toLowerCase();if(!v)return'active';if(['ativo','ativa','aberto','aberta','active'].indexOf(v)>=0)return'active';if(['inativo','inativa','fechado','fechada','inactive'].indexOf(v)>=0)return'inactive';if(['multiplicado','multiplicada','multiplied'].indexOf(v)>=0)return'multiplied';return v;}
function backStatusGC(v){return v==='active'?'Ativo':v==='inactive'?'Inativo':v==='multiplied'?'Multiplicado':(v||'Ativo');}
function statusEvent(v,del,rel){v=String(v||'').trim().toLowerCase();if(del)return'cancelled';if(rel&&!v)return'open';var m={rascunho:'draft',planejado:'planned',planejada:'planned',aberto:'open',aberta:'open',realizado:'completed',realizada:'completed',concluido:'completed',concluida:'completed',cancelado:'cancelled',cancelada:'cancelled'};return m[v]||v||'planned';}
/* aceita timestamp (2026-11-04T20:00:00) e time puro (20:00:00) */
function hh(ts){if(!ts)return'';var s=String(ts),m=s.match(/T(\d\d:\d\d)/);if(m)return m[1];m=s.match(/^(\d\d:\d\d)/);return m?m[1]:'';}
function dt(ts){return ts?String(ts).slice(0,10):'';}
function gcLegacy(x){return{id:x.id,nome:x.name||'',status:backStatusGC(x.status),tipoGC:x.group_type||'',publico:x.audience||'',idadeMin:x.age_range_min,idadeMax:x.age_range_max,fone:x.phone||'',telefone:x.phone||'',cep:x.postal_code||'',endereco:[x.street,x.street_number].filter(Boolean).join(', '),bairro:x.district||'',cidade:x.city||'',uf:x.state_code||'',referencia:x.reference_point||'',inicio:x.started_at||'',obs:x.notes||'',observacoes:x.notes||'',lat:x.latitude==null?null:+x.latitude,lng:x.longitude==null?null:+x.longitude,geoFonte:x.geocoding_source||'',_supabase:true};}
function eventLegacy(x,kind){var culto=kind==='culto';var o={id:x.id,titulo:(culto?(x.title||x.theme):x.name)||'',tipo:culto?'Culto':(x.event_type||'Evento'),data:(culto?x.service_date:dt(x.starts_at))||'',inicio:hh(x.starts_at),fim:hh(x.ends_at),local:x.location_text||'',obs:x.notes||'',liberado:x.status==='open'||x.status==='completed',deleted:x.status==='cancelled',status:x.status||'planned',_source:culto?'worship_services':'church_events',_supabase:true};
 if(!culto){var df=dt(x.ends_at);o.dataFim=df&&df>o.data?df:'';if(o.inicio==='00:00'&&(!o.fim||o.fim==='23:59')){o.inicio='';o.fim='';}}   /* AGENDA-PERIODO-1: evento de varios dias (o banco ja guarda o fim com data) */
 if(!culto&&x.location_id!==undefined)o.localId=x.location_id||'';   /* CAL-1B */
 if(!culto){o.cor=x.color||'';o.lembretes=x.reminder_minutes||[];o.feitoEm=x.done_at||'';o.ver=x.view_person_ids||null;}   /* AGENDA-ACOES-1 */
 if(x.visitor_reg_before_min!=null)o.antes=x.visitor_reg_before_min;if(x.visitor_reg_after_min!=null)o.depois=x.visitor_reg_after_min;   /* VISITA-JANELA-1 */
 if(culto){o.tema=x.theme||'';o.recados=x.announcements||'';o.pregador=x.preacher_name_text||'';o.tituloPalavra=x.scripture_reference||'';o.resumo=x.message_summary||'';if(x.present_count!=null)o.presentesChamada=x.present_count;if(x.visitor_count!=null)o.nVisitantes=x.visitor_count;}
 return o;}
function gcp(d,includeStatus){d=d||{};var p={name:val(d.name||d.nome),group_type:val(d.group_type||d.tipoGC||d.tipo),audience:val(d.audience||d.publico),age_range_min:val(d.age_range_min!=null?d.age_range_min:d.idadeMin),age_range_max:val(d.age_range_max!=null?d.age_range_max:d.idadeMax),phone:val(d.phone||d.fone||d.telefone),postal_code:val(d.postal_code||d.cep),street:val(d.street||d.logradouro||d.endereco),street_number:val(d.street_number||d.numero),complement:val(d.complement||d.complemento),district:val(d.district||d.bairro),city:val(d.city||d.cidade),state_code:val(d.state_code||d.uf),reference_point:val(d.reference_point||d.referencia||d.pontoReferencia),started_at:val(d.started_at||d.inicio||d.dataInicio),notes:val(d.notes||d.obs||d.observacoes)};if(!includeStatus){if(d._semEndereco)['postal_code','street','street_number','complement','district','city','state_code'].forEach(function(k){delete p[k];});else{if(d.complement===undefined&&d.complemento===undefined)delete p.complement;if(d.state_code===undefined&&d.uf===undefined)delete p.state_code;}}if(includeStatus)p.status=statusGC(d.status);if(!p.name)fail('GC_NAME_REQUIRED','Nome do GC e obrigatorio.');return p;}
/* antes/depois no app = minutos da janela de cadastro (NAO sao recados) */
function wp(d){d=d||{};var tipo=val(d.service_type||d.tipoCulto||d.tipo)||'culto',p={service_type:tipo,title:val(d.title||d.titulo||d.nome)||tipo,service_date:val(d.service_date||d.data),starts_at:val(d.starts_at||d.inicio||d.horaInicio),ends_at:val(d.ends_at||d.fim||d.horaFim),preacher_person_id:val(d.preacher_person_id||d.pregadorPessoaId),preacher_name_text:val(d.preacher_name_text||d.pregador),scripture_reference:val(d.scripture_reference||d.referenciaBiblica||d.tituloPalavra),theme:val(d.theme||d.tema),message_summary:val(d.message_summary||d.resumoMensagem||d.resumo),announcements:val(d.announcements||d.avisos||d.recados),notes:val(d.notes||d.obs),location_text:val(d.location_text||d.local),status:statusEvent(d.status,d.deleted,d.liberado),attendance_opens_at:val(d.attendance_opens_at),attendance_closes_at:val(d.attendance_closes_at),financial_entry_opens_at:val(d.financial_entry_opens_at),financial_entry_closes_at:val(d.financial_entry_closes_at)};if(!p.service_date)fail('WORSHIP_REQUIRED_FIELD','Data do culto e obrigatoria.');return p;}
function minJanela(v){if(v===undefined)return undefined;var t=String(v==null?'':v).trim();if(t===''||isNaN(+t))return null;var n=Math.round(+t);if(n<0||n>1440)fail('EVENT_WINDOW_INVALID','Abre/Fecha do cadastro: de 0 a 1440 minutos.');return n;}   /* VISITA-JANELA-1 */
/* AGENDA-PERIODO-1: termino = data de termino (ou a data do evento) + hora de termino; periodo sem hora de termino vai ate 23:59 do ultimo dia */
function fimEv(day,dayFim,fim){if(!day)return null;var df=dayFim&&dayFim>day?dayFim:'';if(dayFim&&dayFim<day)fail('EVENT_DATES_INVALID','A data de termino e anterior a data de inicio.');if(df)return df+'T'+(fim||'23:59');return fim?(day+'T'+fim):null;}
function ep(d){d=d||{};var day=val(d.data||d.event_date),ini=val(d.inicio||d.start_time),fim=val(d.fim||d.end_time),o={name:val(d.name||d.titulo||d.title),event_type:val(d.event_type||d.tipo)||'event',description:val(d.description||d.descricao),responsible_person_id:val(d.responsible_person_id||d.responsavelPessoaId),starts_at:val(d.starts_at)||(day?(day+(ini?'T'+ini:'T00:00:00')):null),ends_at:val(d.ends_at)||fimEv(day,val(d.dataFim||d.end_date),fim),location_text:val(d.location_text||d.local),capacity:val(d.capacity||d.capacidade),status:statusEvent(d.status,d.deleted,d.liberado),notes:val(d.notes||d.obs),reason:val(d.reason||d.motivo||d.cancellation_reason),visitor_reg_before_min:minJanela(d.antes),visitor_reg_after_min:minJanela(d.depois)};if('localId' in d)o.location_id=val(d.localId);return o;}   /* CAL-1B: so com a chave */
M.salvarGC=async function(i){var d=(i&&i.gc)||i||{},id=d.id||d.growth_group_id||null;if(d.deleted===true){if(!id)fail('GC_ID_REQUIRED','GC obrigatorio para exclusao.');await rpc('delete_growth_group',{p_church_id:cid(i),p_growth_group_id:id,p_reason:val(d.motivo||d.reason)||'Manutencao administrativa pelo perfil master'});return{ok:true,deleted:true,gc:Object.assign({},d,{deleted:true})};}var x=id?await rpc('update_growth_group',{p_growth_group_id:id,p_patch:gcp(d,false)}):await rpc('create_growth_group',{p_church_id:cid(i),p_payload:gcp(d,true)});var gcOut=gcLegacy(x);try{var ag=await salvarAgenda(gcOut.id||id,d);if(ag)agendaNoGC(gcOut,ag);}catch(e){console.warn('[2Gather][GC_AGENDA_1] agenda nao salva',e);avisar('Os dados do GC foram salvos, mas o dia e o horario nao. Tente salvar de novo.');}return{ok:true,data:x,gc:gcOut};};
M.salvarCulto=async function(i){var d=(i&&i.culto)||i||{},x=await rpc('save_worship_service',{p_church_id:cid(i),p_worship_service_id:d.id||d.worship_service_id||null,p_payload:wp(d),p_reason:val(d.reason||d.motivo)});return{ok:true,data:x,culto:eventLegacy(x,'culto'),evento:eventLegacy(x,'culto')};};
M.visitaIgreja=async function(i){var d=i||{};if(!d.pessoaId)fail('PERSON_ID_REQUIRED','Pessoa obrigatoria.');var ev=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(d.eventoId||''))?d.eventoId:null;var x=await rpc('v39_registrar_visita_igreja',{p_church_id:cid(i),p_person_id:d.pessoaId,p_event_id:ev});return Object.assign({},x||{},{ok:true});};
M.salvarEvento=async function(i){var d=(i&&i.evento)||i||{},p=ep(d);if(!p.name)fail('EVENT_TITLE_REQUIRED','Titulo do evento e obrigatorio.');if(!p.starts_at)fail('EVENT_START_REQUIRED','Data/inicio do evento e obrigatorio.');var x=await rpc('v39_save_church_event',{p_church_id:cid(i),p_event_id:d.id||d.event_id||null,p_payload:p});return{ok:true,data:x,evento:eventLegacy(x,'evento')};};
P14.hydrate=async function(church){church=church||cid();var out={gcs:null,eventos:null,errors:[]};
 try{out.gcs=(await rows('growth_groups',church)).filter(function(x){return x.status!=='closed';}).map(gcLegacy)/*GC-ENCERRAR-1: GC excluido (encerrado) sai das telas*/;}catch(e){out.errors.push({source:'growth_groups',message:e.message});}
 try{if(out.gcs&&out.gcs.length)await aplicarAgendas(out.gcs,church);}catch(e){console.warn('[2Gather][GC_AGENDA_1] agenda dos GCs indisponivel',e);}   /* GC_AGENDA_1: sem a funcao no banco, o GC segue sem dia (como antes) */
 var ev=[],ws=[];
 try{ev=(await rows('church_events',church)).filter(function(x){return !x.ministry_id;}).map(function(x){return eventLegacy(x,'evento');});}   /* MIN-1: eventos de ministerio (ex.: Kids) ficam so no modulo Ministerios */catch(e){out.errors.push({source:'church_events',message:e.message});}
 if(!P14._semCultos)try{ /* 4 parametros: escolhe a versao jsonb sem ambiguidade (evita HTTP 300 / PGRST203) */
  var lw=await rpc('list_worship_services',{p_church_id:church,p_date_from:null,p_date_to:null,p_status:null});
  var itens=Array.isArray(lw)?lw:((lw&&lw.items)||[]);
  ws=itens.map(function(x){return eventLegacy(x,'culto');});
 }catch(e){if(semPermissao(e))P14._semCultos=true;else out.errors.push({source:'list_worship_services',message:e.message});}   /* P1.4.3: perfil sem permissao (ex.: profissional de saude) nao chama de novo ate recarregar */
 out.eventos=ev.concat(ws);out.ok=out.errors.length===0;return out;};
/* compatibilidade com app.js P1.3 */
V.p13=P14;P14.version='P1.4.12';P.contracts=P.contracts||{};P.contracts.gc=gcp;P.contracts.culto=wp;P.contracts.evento=ep;
})();
