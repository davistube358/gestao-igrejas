-- =====================================================================
-- VISITA_JANELA_1 · cadastro de visitante só com culto/evento liberado e dentro da janela · APLICAR
-- Problema 1: app.v39_save_person (e app.create_person) gravavam visitante do culto a qualquer hora.
--   A janela existia só no front, e o front deixava passar quem tem o GC (discípulo, líder),
--   que desde o ACESSO_MOD_2 também recebem "visitantes" (worship.attendance.manage).
-- Problema 2: os minutos "Abre (min antes do início)" e "Fecha (min após o término)" do culto/evento
--   não eram gravados no banco: depois de sincronizar, a janela voltava sempre para 60/120.
-- Regra (a mesma do front, eventoAbertoAgora/janelaEvento, e da v38):
--   * vale para pessoa NOVA com origem "visita igreja" (tela Visitante da igreja e Kids);
--   * precisa de culto/evento da igreja LIBERADO (status open ou completed; eventos de ministério não contam);
--   * janela: de "Abre" min antes do início até "Fecha" min depois do término (sem término: início + 120 min);
--     sem valor gravado: 60 e 120 (o padrão de sempre);
--   * cadastro feito sem sinal dentro da janela e enviado depois: aceito até 6 h após o fim da janela,
--     desde que o aparelho mande o eventoId do culto em que foi feito;
--   * fora da trava (como na v38): master, pastor e supervisor;
--   * não muda: Membro sem GC ("membro igreja"), visitante do GC ("visita GC"), edição de cadastro existente.
-- O que muda no banco:
--   * app.church_events ganha visitor_reg_before_min e visitor_reg_after_min (inteiros, 0 a 1440, vazios = padrão);
--   * app.v39_save_church_event grava esses minutos (chave ausente no payload = mantém o gravado);
--   * private.v39_visita_janela_aberta (nova) diz se a janela está aberta;
--   * private.v39_visita_livre (nova) é a regra ÚNICA de quem fica fora da trava; app.v39_visita_livre deixa o app
--     perguntar ao banco, para app e banco nunca divergirem;
--   * app.v39_save_person recusa o visitante do culto fora da janela.
--   As duas funções existentes recebem só trechos marcados com VISITA_JANELA_1; o resto do corpo vivo é preservado.
--   Se algum ponto de inserção não for encontrado exatamente 1 vez, NADA é alterado.
-- Erros novos: VISITOR_REGISTRATION_CLOSED, EVENT_WINDOW_INVALID.
-- Rodar ANTES: VISITA_JANELA_1_teste_rollback.sql. Desfazer: VISITA_JANELA_1_reverter.sql.
-- =====================================================================
begin;

create or replace function pg_temp.vj1_aplicar() returns text language plpgsql as $vj1$
declare
  d text; n int; k int; v_out text := '';
  -- app.v39_save_person
  p_anc text[] := array[
    'if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then'];
  p_new text[] := array[
    $blk$/* VISITA_JANELA_1 inicio: visitante do culto só com culto/evento liberado e dentro da janela; master, pastor e supervisor fora da trava (regra da v38) */
  if not v_del
     and coalesce(p_person->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and lower(btrim(coalesce(p_person->>'origem', ''))) = 'visita igreja'
     and not private.v39_visita_livre(p_church_id)
     and not private.v39_visita_janela_aberta(p_church_id, nullif(btrim(coalesce(p_person->>'eventoId', '')), '')) then
    perform app.raise_domain_error('VISITOR_REGISTRATION_CLOSED',
      'Novos cadastros de visitantes so no dia e dentro do horario do culto ou evento liberado');
  end if;
  /* VISITA_JANELA_1 fim */
  if v_gc is not null and not exists (select 1 from app.growth_groups where id = v_gc and church_id = p_church_id) then$blk$];
  -- app.v39_save_church_event
  e_anc text[] := array[
    'v_released boolean := false;',
    $a$if p_payload ? 'starts_at' then$a$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id',
    'v_notes,v_actor,v_actor',
    'notes=v_notes,updated_by_user_account_id=v_actor'];
  e_new text[] := array[
    'v_released boolean := false; v_antes integer; v_depois integer; /* VISITA_JANELA_1 */',
    $b$/* VISITA_JANELA_1 inicio: minutos da janela de cadastro de visitantes (Abre/Fecha); vazio = padrão 60/120 */
  v_antes := nullif(btrim(coalesce(p_payload->>'visitor_reg_before_min', '')), '')::integer;
  v_depois := nullif(btrim(coalesce(p_payload->>'visitor_reg_after_min', '')), '')::integer;
  if (v_antes is not null and (v_antes < 0 or v_antes > 1440)) or (v_depois is not null and (v_depois < 0 or v_depois > 1440)) then
    raise exception 'EVENT_WINDOW_INVALID';
  end if;
  /* VISITA_JANELA_1 fim */
  if p_payload ? 'starts_at' then$b$,
    'completed_at,cancelled_at,cancellation_reason,notes,created_by_user_account_id,updated_by_user_account_id,visitor_reg_before_min,visitor_reg_after_min',
    'v_notes,v_actor,v_actor,v_antes,v_depois',
    $c$notes=v_notes,updated_by_user_account_id=v_actor,visitor_reg_before_min=case when p_payload ? 'visitor_reg_before_min' then v_antes else visitor_reg_before_min end,visitor_reg_after_min=case when p_payload ? 'visitor_reg_after_min' then v_depois else visitor_reg_after_min end$c$];
begin
  -- 1) colunas da janela no culto/evento
  alter table app.church_events
    add column if not exists visitor_reg_before_min integer,
    add column if not exists visitor_reg_after_min integer;
  if not exists (select 1 from pg_constraint where conname = 'church_events_visitor_reg_min_chk' and conrelid = 'app.church_events'::regclass) then
    alter table app.church_events add constraint church_events_visitor_reg_min_chk
      check ((visitor_reg_before_min is null or visitor_reg_before_min between 0 and 1440)
         and (visitor_reg_after_min is null or visitor_reg_after_min between 0 and 1440));
  end if;
  comment on column app.church_events.visitor_reg_before_min is 'VISITA_JANELA_1: cadastro de visitantes abre N min antes do início (vazio = 60).';
  comment on column app.church_events.visitor_reg_after_min is 'VISITA_JANELA_1: cadastro de visitantes fecha N min após o término (vazio = 120).';

  -- 2) janela aberta agora?
  execute $f$
  create or replace function private.v39_visita_janela_aberta(p_church_id uuid, p_evento_id text default null)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    with ev as (
      select e.id::text as id,
             e.starts_at - make_interval(mins => coalesce(e.visitor_reg_before_min, 60)) as abre,
             coalesce(e.ends_at, e.starts_at + interval '120 minutes') + make_interval(mins => coalesce(e.visitor_reg_after_min, 120)) as fecha
        from app.church_events e
       where e.church_id = p_church_id and e.ministry_id is null and e.status in ('open', 'completed')
      union all
      select w.id::text,
             coalesce(w.attendance_opens_at,
                      ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') - interval '60 minutes'),
             coalesce(w.attendance_closes_at,
                      case when w.ends_at is not null
                           then ((w.service_date + w.ends_at) at time zone 'America/Sao_Paulo')
                           else ((w.service_date + coalesce(w.starts_at, time '00:00')) at time zone 'America/Sao_Paulo') + interval '120 minutes' end
                      + interval '120 minutes')
        from app.worship_services w
       where w.church_id = p_church_id and w.status in ('open', 'completed')
    )
    select exists (select 1 from ev where now() between ev.abre and ev.fecha)
        or (p_evento_id is not null
            and exists (select 1 from ev where ev.id = p_evento_id and now() between ev.abre and ev.fecha + interval '6 hours'));
  $q$ $f$;
  revoke all on function private.v39_visita_janela_aberta(uuid, text) from public, anon, authenticated;
  comment on function private.v39_visita_janela_aberta(uuid, text) is
    'VISITA_JANELA_1: há culto/evento liberado com a janela de cadastro de visitantes aberta agora (Abre/Fecha do evento, padrão 60/120; eventoId informado: até 6 h a mais para envio feito sem sinal).';

  -- 2b) quem fica fora da trava: regra ÚNICA, usada pela trava e consultada pelo app (app.v39_visita_livre)
  execute $f$
  create or replace function private.v39_visita_livre(p_church_id uuid)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$ select private.has_active_profile_in_church(p_church_id, array['master', 'pastor', 'supervisor']) $q$ $f$;
  revoke all on function private.v39_visita_livre(uuid) from public, anon, authenticated;
  comment on function private.v39_visita_livre(uuid) is
    'VISITA_JANELA_1: quem cadastra visitante do culto fora da janela (regra da v38: master, pastor e supervisor).';
  execute $f$
  create or replace function app.v39_visita_livre(p_church_id uuid)
  returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$ select case when app.current_user_account_id() is null or app.current_church_user_access_id(p_church_id) is null then false
                     else private.v39_visita_livre(p_church_id) end $q$ $f$;
  revoke all on function app.v39_visita_livre(uuid) from public, anon;
  grant execute on function app.v39_visita_livre(uuid) to authenticated;
  comment on function app.v39_visita_livre(uuid) is
    'VISITA_JANELA_1: o app pergunta ao banco se o usuário logado fica fora da trava do cadastro de visitantes (mesma regra da trava).';

  -- 3) trava no app.v39_save_person
  d := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) > 0 then
    v_out := v_out || 'v39_save_person ja tinha a trava; ';
  else
    for k in 1 .. array_length(p_anc, 1) loop
      n := (length(d) - length(replace(d, p_anc[k], ''))) / length(p_anc[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 ABORTADO: ponto % do v39_save_person encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, p_anc[k], p_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_person com trava; ';
  end if;

  -- 4) Abre/Fecha gravados pelo app.v39_save_church_event
  d := pg_get_functiondef('app.v39_save_church_event(uuid,uuid,jsonb)'::regprocedure);
  if position('VISITA_JANELA_1' in d) > 0 then
    v_out := v_out || 'v39_save_church_event ja gravava a janela';
  else
    for k in 1 .. array_length(e_anc, 1) loop
      n := (length(d) - length(replace(d, e_anc[k], ''))) / length(e_anc[k]);
      if n <> 1 then raise exception 'VISITA_JANELA_1 ABORTADO: ponto % do v39_save_church_event encontrado % vez(es). Nada foi alterado.', k, n; end if;
      d := replace(d, e_anc[k], e_new[k]);
    end loop;
    execute d;
    v_out := v_out || 'v39_save_church_event grava a janela';
  end if;
  return v_out;
end $vj1$;

select pg_temp.vj1_aplicar() as resultado;
drop function pg_temp.vj1_aplicar();

commit;

notify pgrst, 'reload schema';
