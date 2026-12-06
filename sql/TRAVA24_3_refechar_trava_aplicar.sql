-- =====================================================================
-- TRAVA24_3 · encerrar de novo depois de reaberto trava NA HORA · APLICAR
-- APLICADO em 06/12/2026 pelo conector Supabase (aprovado pelo Diogo no chat).
-- Problema (06/12/2026): o pastor reabre o encontro/culto, alguém corrige e clica em "Encerrar" de novo;
--   o banco gravava completed_at = agora e a trava virava agora + 24h, então a edição seguia liberada
--   (no banco: 2 encontros reabertos em 05/12 e encerrados 20 s depois, editáveis até 06/12 18:22).
-- Regra nova:
--   1. Encerrado sem reabertura: continua com 24 h de ajustes (sem mudança).
--   2. Encerrado DEPOIS de uma reabertura (completed_at >= reopened_at): trava no momento do encerramento.
--   3. Registro encerrado não volta a "aberto/planejado" por um salvar comum: só o v39_registro_reabrir
--      (pastor/master, com motivo e auditoria) reabre. Antes o culto/evento voltava a aberto em silêncio
--      se o app mandasse status 'open'/'planned'. Cancelar continua como antes.
--   4. O ciclo automático do GC (finaliza 2 h depois) não encerra encontro reaberto pelo pastor:
--      senão a regra 2 travaria a correção na hora. O reaberto trava sozinho 24 h depois da reabertura,
--      ou na hora em que alguém clicar em "Encerrar".
-- Efeito imediato: os 2 encontros reabertos e já encerrados de novo ficam travados ao aplicar.
-- Não muda tabela, coluna, permissão nem grant.
-- =====================================================================
begin;

do $g$
begin
  if (select md5(prosrc) from pg_proc where oid = 'private.v39_trava_gc(app.growth_group_meetings)'::regprocedure) is distinct from 'cd1f8846bb012ab5bbe19faeb1358797'
     or (select md5(prosrc) from pg_proc where oid = 'private.v39_trava_evento(app.church_events)'::regprocedure) is distinct from '43e576deef291e8a111d855cd568c98a'
     or (select md5(prosrc) from pg_proc where oid = 'private.v39_trava_guard_gc_meeting()'::regprocedure) is distinct from 'c885e6702d78178f5f8f1d1dfb1297d8'
     or (select md5(prosrc) from pg_proc where oid = 'private.v39_trava_guard_evento()'::regprocedure) is distinct from 'feddb1074bae0edb6d1c13986f08168b'
     or (select md5(prosrc) from pg_proc where oid = 'private.v39_gc_ciclo()'::regprocedure) is distinct from 'bdd3570e8f5eb38002aa7e2e9ade42aa' then
    raise exception 'TRAVA24_3 ABORTADO: alguma função difere da versão conferida em 06/12/2026. Nada foi alterado.';
  end if;
end $g$;

--@@CORPO_INICIO
create or replace function private.v39_trava_gc(m app.growth_group_meetings) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case
           when m.completed_at is not null and m.reopened_at is not null and m.completed_at >= m.reopened_at
             then m.completed_at                                   -- TRAVA24_3: encerrado de novo após reabrir trava na hora
           else coalesce(m.completed_at,
                         greatest(private.v39_trava_fim_dia(m.church_id, m.meeting_date), m.created_at, coalesce(m.reopened_at, '-infinity'::timestamptz)))
                + interval '24 hours'
         end
$f$;

create or replace function private.v39_trava_evento(e app.church_events) returns timestamptz
language sql stable security definer set search_path = pg_catalog, app, private as $f$
  select case
           when e.completed_at is not null and e.reopened_at is not null and e.completed_at >= e.reopened_at
             then e.completed_at                                   -- TRAVA24_3: encerrado de novo após reabrir trava na hora
           else coalesce(e.completed_at,
                         greatest(private.v39_trava_fim_dia(e.church_id,
                                    (coalesce(e.ends_at, e.starts_at) at time zone coalesce(nullif((select timezone from app.churches where id = e.church_id), ''), 'America/Sao_Paulo'))::date),
                                  e.created_at, coalesce(e.reopened_at, '-infinity'::timestamptz)))
                + interval '24 hours'
         end
$f$;

create or replace function private.v39_trava_guard_gc_meeting() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_gc(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Encontro encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  -- TRAVA24_3: encerrado não volta a aberto/planejado por um salvar comum; só o v39_registro_reabrir reabre
  if old.status = 'completed' and new.status not in ('completed', 'cancelled') and not private.v39_trava_liberada(old.id) then
    new.status := old.status; new.completed_at := old.completed_at;
  end if;
  return new;
end $f$;

create or replace function private.v39_trava_guard_evento() returns trigger
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
begin
  if now() > private.v39_trava_evento(old) and not private.v39_trava_liberada(old.id) then
    perform app.raise_domain_error('REGISTRO_TRAVADO', 'Culto/evento encerrado ha mais de 24h: edicao travada. Peça ao pastor para reabrir.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  -- TRAVA24_3: encerrado não volta a aberto/planejado por um salvar comum; só o v39_registro_reabrir reabre
  if old.status = 'completed' and new.status not in ('completed', 'cancelled') and not private.v39_trava_liberada(old.id) then
    new.status := old.status; new.completed_at := old.completed_at;
  end if;
  return new;
end $f$;

create or replace function private.v39_gc_ciclo() returns jsonb
language plpgsql security definer set search_path = pg_catalog, app, private as $f$
  declare v_m app.growth_group_meetings%rowtype; v_ini time; v_fin integer := 0; v_av integer := 0; v_err integer := 0; v_id uuid;
  begin
    for v_m in
      select m.* from app.growth_group_meetings m
       where m.status in ('planned','open') and m.meeting_date between current_date - 2 and current_date
         and m.reopened_at is null   -- TRAVA24_3: reaberto pelo pastor não é encerrado pelo ciclo (travaria a correção na hora)
         and exists (select 1 from app.growth_group_attendance a where a.meeting_id = m.id and a.attendance_status <> 'not_recorded')
    loop
      v_ini := coalesce(v_m.starts_at,
                 (select s.start_time from app.growth_group_schedules s
                   where s.growth_group_id = v_m.growth_group_id and coalesce(s.is_active, true)
                     and s.weekday = extract(dow from v_m.meeting_date)::int
                     and (s.valid_from is null or s.valid_from <= v_m.meeting_date)
                     and (s.valid_until is null or s.valid_until >= v_m.meeting_date)
                   order by s.start_time limit 1),
                 time '23:59');
      if localtimestamp >= v_m.meeting_date + v_ini + interval '2 hours' and now() <= private.v39_trava_gc(v_m) then
        begin
          update app.growth_group_meetings set status = 'completed', completed_at = now()
           where id = v_m.id and status in ('planned','open');
          v_fin := v_fin + 1;
        exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] encontro %: %', v_m.id, sqlerrm;
        end;
      end if;
    end loop;
    for v_id in select id from app.gc_absence_followups where status in ('contacting','life_home') loop
      begin
        perform private.v39_gc_falta_avaliar(v_id); v_av := v_av + 1;
      exception when others then v_err := v_err + 1; raise warning '[GC_FALTAS_LV_1] acompanhamento %: %', v_id, sqlerrm;
      end;
    end loop;
    return jsonb_build_object('finalizados', v_fin, 'avaliados', v_av, 'erros', v_err);
  end $f$;
--@@CORPO_FIM

notify pgrst, 'reload schema';
commit;
