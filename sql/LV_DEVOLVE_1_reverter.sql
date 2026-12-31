-- LV_DEVOLVE_1: desfaz (casas já devolvidas continuam devolvidas)
drop trigger if exists lv_bloqueio_override on app.user_permission_overrides;
drop trigger if exists lv_bloqueio_acesso on app.church_user_access;
drop trigger if exists lv_bloqueio_conta on app.user_accounts;
drop function if exists private.v39_lv_tg_bloqueio();
drop function if exists private.v39_lv_devolver(uuid, uuid, text);

create or replace function private.v39_lv_apto(p_church_id uuid, p_person_id uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
as $f$
  select exists (select 1 from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id
                  where ua.person_id = p_person_id and cua.church_id = p_church_id and coalesce(cua.status, 'active') = 'active'
                    and (cua.ended_at is null or cua.ended_at > now()) and app.v39_lv_elegivel(cua.id));
$f$;

do $m$
declare v text := pg_get_functiondef('private.v39_lv_avisar_distribuicao(uuid)'::regprocedure);
begin
  if position('v_dias := v_hoje - greatest((r.created_at at time zone ''America/Sao_Paulo'')::date, (select max(x.ended_at) from app.life_home_assignments x where x.journey_id = r.id)); /* LV_DEVOLVE_1 */' in v) = 0 then raise exception 'LV_DEVOLVE_1: trecho não encontrado'; end if;
  execute replace(v, 'v_dias := v_hoje - greatest((r.created_at at time zone ''America/Sao_Paulo'')::date, (select max(x.ended_at) from app.life_home_assignments x where x.journey_id = r.id)); /* LV_DEVOLVE_1 */', 'v_dias := v_hoje - (r.created_at at time zone ''America/Sao_Paulo'')::date;');
end $m$;
