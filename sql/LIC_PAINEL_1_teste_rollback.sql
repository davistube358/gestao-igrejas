-- LIC_PAINEL_1: leitura única para o painel do administrador (função nova; não altera nada existente).
-- Teste: cria a função, confere e desfaz tudo (nada é gravado).
do $t$
declare v_uid uuid; v jsonb; v_err text; v_ok int := 0;
begin
  execute $d$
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
  $d$;
  execute 'revoke all on function app.v39_plat_painel() from public, anon';
  execute 'grant execute on function app.v39_plat_painel() to authenticated';
  if has_function_privilege('anon', 'app.v39_plat_painel()', 'execute') then raise exception 'FALHA anon executa'; end if; v_ok := v_ok + 1;
  begin perform app.v39_plat_painel(); raise exception 'FALHA sem usuario';
  exception when others then if sqlerrm <> 'NOT_PLATFORM_ADMIN' then raise; end if; v_ok := v_ok + 1; end;
  select ua.auth_user_id into v_uid from private.plat_admins a join app.user_accounts ua on ua.id = a.user_account_id where a.active limit 1;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform set_config('request.jwt.claim.sub', v_uid::text, true);
  begin perform app.v39_plat_painel(); raise exception 'FALHA sem 2 etapas';
  exception when others then if sqlerrm <> 'MFA_REQUIRED' then raise; end if; v_ok := v_ok + 1; end;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v := app.v39_plat_painel();
  if jsonb_array_length(v->'licencas') <> (select count(*) from app.churches where status = 'active') then raise exception 'FALHA licencas'; end if; v_ok := v_ok + 1;
  if jsonb_array_length(v->'modulos') <> 9 or jsonb_array_length(v->'planos') <> 2 then raise exception 'FALHA catalogo'; end if; v_ok := v_ok + 1;
  raise exception 'TESTE LIC_PAINEL_1 CONCLUIDO (nada foi gravado): % verificacoes ok; % igrejas, % compras, % eventos',
    v_ok, jsonb_array_length(v->'licencas'), jsonb_array_length(v->'compras'), jsonb_array_length(v->'eventos');
end
$t$;
