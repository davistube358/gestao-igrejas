-- KIDS_LIGAR_1: ao ligar o módulo Kids numa igreja, cria o ministério "Kids" (até 12 anos) e três salas,
-- somente se a igreja ainda não tiver ministério do tipo kids (nem outro ministério chamado "Kids").
-- Nada é alterado nem apagado em quem já tem Kids. Sem líder definido: o Master já administra.
-- Teste: KIDS_LIGAR_1_teste_rollback.sql. Reverter: KIDS_LIGAR_1_reverter.sql.
create function private.v39_kids_ligar(p_church_id uuid) returns uuid
language plpgsql security definer set search_path = pg_catalog, private, app as $f$
declare v_me uuid := app.current_user_account_id(); m app.ministries;
begin
  -- sem usuário (script manual, rotina) não cria: o ministério precisa registrar quem criou
  if v_me is null or p_church_id is null then return null; end if;
  if not private.v39_lic_modulo(p_church_id, 'kids') or not private.v39_lic_escrita(p_church_id) then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended('2gather.kids_ligar:' || p_church_id::text, 0));
  if exists (select 1 from app.ministries x where x.church_id = p_church_id
              and (x.kind = 'kids' or (x.status <> 'closed' and lower(btrim(x.name)) = 'kids'))) then return null; end if;

  insert into app.ministries (church_id, name, status, starts_on, created_by_user_account_id, updated_by_user_account_id,
                              kind, follows_church_services, max_age_years)
  values (p_church_id, 'Kids', 'active', current_date, v_me, v_me, 'kids', true, 12)
  returning * into m;
  perform private.v39_min_hist(p_church_id, 'ministry', m.id, 'created', null, m.status, 'Módulo Kids ligado',
                               jsonb_build_object('kind', 'kids', 'origem', 'KIDS_LIGAR_1'));
  insert into app.kids_rooms (church_id, ministry_id, name, age_unit, min_age, max_age, sort_order,
                              created_by_user_account_id, updated_by_user_account_id)
  values (p_church_id, m.id, 'Berçário', 'anos', 0, 2, 10, v_me, v_me),
         (p_church_id, m.id, 'Maternal', 'anos', 3, 5, 20, v_me, v_me),
         (p_church_id, m.id, 'Infantil', 'anos', 6, 12, 30, v_me, v_me);
  perform private.v39_min_backfill(m.id);
  return m.id;
end $f$;

create function private.v39_kids_ligar_trg() returns trigger
language plpgsql security definer set search_path = pg_catalog, private as $f$
begin
  perform private.v39_kids_ligar(new.church_id);
  return null;
end $f$;

revoke all on function private.v39_kids_ligar(uuid), private.v39_kids_ligar_trg() from public, anon, authenticated;

create trigger v39_kids_ligar after insert or update on private.plat_license_modules
for each row when (new.enabled and new.module_code in ('kids', 'ministries'))
execute function private.v39_kids_ligar_trg();
