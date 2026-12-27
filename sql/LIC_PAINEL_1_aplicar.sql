-- LIC_PAINEL_1: leitura única para o painel do administrador (função nova; não altera nada existente).
-- APLICADA em 27/12/2026.
begin;
create or replace function app.v39_plat_painel()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $f$
begin
  perform private.v39_plat_need();   -- só o administrador da plataforma, com 2 etapas
  return jsonb_build_object(
    'modulos', (select jsonb_agg(jsonb_build_object('codigo', m.code, 'nome', m.name, 'base', m.is_base,
                  'exige', coalesce((select jsonb_agg(d.requires_code) from private.plat_module_deps d where d.module_code = m.code), '[]'::jsonb)) order by m.sort)
                from private.plat_modules m),
    'planos', (select jsonb_agg(jsonb_build_object('codigo', p.code, 'nome', p.name,
                  'modulos', coalesce((select jsonb_agg(pm.module_code) from private.plat_plan_modules pm where pm.plan_code = p.code), '[]'::jsonb)) order by p.code)
               from private.plat_plans p where p.active),
    'licencas', coalesce((select jsonb_agg(jsonb_build_object(
                  'igrejaId', c.id, 'igreja', c.name, 'desde', c.created_at,
                  'plano', l.plan_code, 'situacao', l.status, 'estado', private.v39_lic_estado(c.id),
                  'valeAte', l.valid_until, 'carenciaDias', l.grace_days, 'leituraDias', l.read_only_days,
                  'contratados', coalesce((select jsonb_agg(x.module_code) from private.plat_license_modules x where x.church_id = c.id and x.enabled), '[]'::jsonb),
                  'usuarios', (select count(*) from app.church_user_access a where a.church_id = c.id and a.status = 'active' and (a.ended_at is null or a.ended_at > now()))
                ) order by c.name)
                from app.churches c left join private.plat_licenses l on l.church_id = c.id where c.status = 'active'), '[]'::jsonb),
    'compras', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'email', q.buyer_email, 'plano', q.plan_code, 'modulos', to_jsonb(q.modules),
                  'situacao', q.status, 'meses', q.period_months, 'criada', q.created_at, 'igreja', c.name) order by q.created_at desc)
                from private.plat_purchases q left join app.churches c on c.id = q.church_id), '[]'::jsonb),
    'eventos', coalesce((select jsonb_agg(jsonb_build_object('quando', e.at, 'acao', e.action, 'motivo', e.reason, 'igreja', e.igreja) order by e.at desc)
                from (select ev.at, ev.action, ev.reason, c.name as igreja from private.plat_events ev
                        left join app.churches c on c.id = ev.church_id order by ev.at desc limit 30) e), '[]'::jsonb));
end
$f$;
revoke all on function app.v39_plat_painel() from public, anon;
grant execute on function app.v39_plat_painel() to authenticated;
commit;
