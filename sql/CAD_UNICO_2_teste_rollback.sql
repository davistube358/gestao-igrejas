-- =====================================================================
-- CAD_UNICO_2 · TESTE COM ROLLBACK — CAD_UNICO_2_aplicar.sql + testes (Igreja Demonstração). NAO GRAVA NADA: o raise final desfaz tudo.
-- Rodar o arquivo INTEIRO de uma vez. Esperado: erro 'TESTE CAD_UNICO_2 CONCLUIDO (nada foi gravado): T1 ok ... T12 ok'.
-- =====================================================================
-- =====================================================================
-- CAD_UNICO_2 · APLICAR — "Já participa de algum GC?" no cadastro (decisões do Diogo em 12/12/2026)
--   1) Lista de GCs para o cadastro: o banco devolve só os GCs COMPATÍVEIS por sexo e idade (mesma regra do
--      direcionamento do supervisor, private.v39_gc_route_opcoes), com nome, bairro e tipo. Nada de membros.
--      Pastor e master recebem também os outros GCs marcados como exceção.
--   2) Cadastro novo com "gcInformado" (a pessoa diz que participa daquele GC): o encaminhamento vai para o
--      LÍDER do GC (fila 'lider'), não para o supervisor. GC fora da regra de sexo/idade é ignorado (segue o
--      fluxo normal), salvo se quem cadastra for pastor ou master. GC sem líder com acesso ao app: vai ao
--      supervisor do setor (ou pastor) já com o GC informado.
--   3) O líder confirma (a pessoa entra como participante do GC) ou recusa com motivo (vai ao supervisor,
--      pelo fluxo de hoje). Sem resposta em 7 dias: vai ao supervisor [CONFIRMAR prazo].
--   4) A fila do supervisor mostra "aguardando o líder" (comLider); o recálculo por distância não mexe no GC informado.
-- Nada é apagado. Colunas novas: person_gc_routing.declared_growth_group_id e declared_by.
-- Rodar ANTES o CAD_UNICO_2_teste_rollback.sql. Não aplicar sem aprovação do Diogo. Reverter: CAD_UNICO_2_reverter.sql
-- =====================================================================
create or replace function pg_temp.cu2_troca(p_fn regprocedure, p_anc text[], p_new text[]) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  if position('CAD_UNICO_2' in d) > 0 then return p_fn::text || ': já tinha CAD_UNICO_2'; end if;
  for i in 1 .. array_length(p_anc, 1) loop
    n := (length(d) - length(replace(d, p_anc[i], ''))) / length(p_anc[i]);
    if n <> 1 then raise exception 'CAD_UNICO_2: âncora % de % encontrada % vez(es)', i, p_fn, n; end if;
    d := replace(d, p_anc[i], p_new[i]);
  end loop;
  execute d;
  return p_fn::text || ': ok';
end $tr$;

create or replace function pg_temp.cu2_aplicar() returns text language plpgsql as $cu2$
declare v_out text := '';
begin
  -- 0) estrutura -------------------------------------------------------------------------------------
  alter table app.person_gc_routing add column if not exists declared_growth_group_id uuid
    references app.growth_groups(id) on update restrict on delete restrict;
  alter table app.person_gc_routing add column if not exists declared_by uuid
    references app.user_accounts(id) on update restrict on delete restrict;
  comment on column app.person_gc_routing.declared_growth_group_id is 'CAD_UNICO_2: GC que a pessoa disse participar no cadastro (o líder confirma)';
  alter table app.person_gc_routing drop constraint if exists person_gc_routing_queue_check;
  alter table app.person_gc_routing add constraint person_gc_routing_queue_check check (queue = any (array['supervisor', 'pastor', 'lider']));
  v_out := v_out || 'colunas e fila lider ok; ';

  -- 1) perfil (sexo/jovem) a partir do que foi digitado, antes de a pessoa existir -------------------
  execute $f$
  create or replace function private.v39_gc_perfil_dados(p_church_id uuid, p_sexo text, p_idade int)
   returns table(sexo text, idade integer, jovem boolean)
   language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_jovem boolean;
  begin
    /* CAD_UNICO_2: a mesma regra de private.v39_gc_route_perfil, com sexo e idade digitados */
    if p_idade is null then v_jovem := false;
    elsif exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens') then
      v_jovem := exists (select 1 from app.growth_groups x where x.church_id = p_church_id and x.status = 'active' and private.v39_gc_tipo(x.group_type) = 'Jovens'
                          and (coalesce(x.age_range_min, x.age_range_max) is null and p_idade <= 25
                               or coalesce(x.age_range_min, x.age_range_max) is not null
                                  and (x.age_range_min is null or p_idade >= x.age_range_min) and (x.age_range_max is null or p_idade <= x.age_range_max)));
    else v_jovem := p_idade <= 25;
    end if;
    return query select coalesce(private.v39_sexo(p_sexo), ''), p_idade, v_jovem;
  end $q$;
  $f$;
  revoke all on function private.v39_gc_perfil_dados(uuid, text, int) from public, anon, authenticated;

  -- 2) GC compatível? (mesma regra do private.v39_gc_route_opcoes) -----------------------------------
  execute $f$
  create or replace function private.v39_gc_compat(p_gc app.growth_groups, p_sexo text, p_idade int, p_jovem boolean)
   returns boolean language sql stable set search_path to 'pg_catalog', 'app', 'private'
  as $q$
    select /* CAD_UNICO_2 */
      (case private.v39_gc_tipo(p_gc.group_type) when 'Homens' then p_sexo = 'Masculino' and not p_jovem
                                                 when 'Mulheres' then p_sexo = 'Feminino' and not p_jovem
                                                 when 'Jovens' then p_jovem and (private.v39_sexo(p_gc.audience) = '' or private.v39_sexo(p_gc.audience) = p_sexo)
                                                 else false end)
      and (p_gc.age_range_min is null or (p_idade is not null and p_idade >= p_gc.age_range_min))
      and (case when private.v39_gc_tipo(p_gc.group_type) = 'Jovens' and p_gc.age_range_min is null and p_gc.age_range_max is null then p_idade is not null and p_idade <= 25
                else p_gc.age_range_max is null or (p_idade is not null and p_idade <= p_gc.age_range_max) end)
  $q$;
  $f$;
  revoke all on function private.v39_gc_compat(app.growth_groups, text, int, boolean) from public, anon, authenticated;

  -- 3) lista para a tela de cadastro -------------------------------------------------------------------
  execute $f$
  create or replace function app.v39_gc_compativeis(p_church_id uuid, p_sexo text, p_nasc date, p_bairro text default null, p_cidade text default null)
   returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id(); pf record; v_dec boolean; v_idade int; v_b text; v_c text;
  begin
    /* CAD_UNICO_2: só nome, bairro e tipo; quem não é pastor/master vê só os compatíveis */
    if v_actor is null or not private.has_active_church_access(p_church_id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    v_idade := case when p_nasc is null or p_nasc > current_date then null else extract(year from age(current_date, p_nasc))::int end;
    select * into pf from private.v39_gc_perfil_dados(p_church_id, p_sexo, v_idade);
    v_dec := private.has_active_profile_in_church(p_church_id, array['master', 'pastor']);
    v_b := lower(btrim(coalesce(p_bairro, ''))); v_c := private.v39_cidade_chave(p_cidade);
    return jsonb_build_object('sexo', pf.sexo, 'idade', pf.idade, 'jovem', pf.jovem,
      'gcs', coalesce((
        select jsonb_agg(jsonb_build_object('gcId', x.id, 'nome', x.name, 'bairro', x.district, 'tipo', private.v39_gc_tipo(x.group_type),
                                            'faixaMin', x.age_range_min, 'faixaMax', x.age_range_max, 'excecao', not x.ok)
                         order by (not x.ok), (v_b <> '' and lower(btrim(coalesce(x.district, ''))) = v_b) desc,
                                  (coalesce(v_c, '') <> '' and private.v39_cidade_chave(x.city) = v_c) desc, x.name)
          from (select g.*, (pf.sexo <> '' or pf.jovem) and private.v39_gc_compat(g, pf.sexo, pf.idade, pf.jovem) as ok
                  from app.growth_groups g where g.church_id = p_church_id and g.status = 'active') x
         where x.ok or v_dec), '[]'::jsonb));
  end $q$;
  $f$;
  revoke all on function app.v39_gc_compativeis(uuid, text, date, text, text) from public, anon;
  grant execute on function app.v39_gc_compativeis(uuid, text, date, text, text) to authenticated;
  v_out := v_out || 'v39_gc_compativeis ok; ';

  -- 4) cadastro novo com GC informado -> líder do GC ---------------------------------------------------
  execute $f$
  create or replace function private.v39_gc_informado(p_church_id uuid, p_person_id uuid, p jsonb)
   returns text language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id(); v_gc app.growth_groups; v_txt text := btrim(coalesce(p->>'gcInformado', ''));
          pf record; v_lp uuid; v_lua uuid; v_sp uuid; v_sua uuid; v_nome text;
  begin
    /* CAD_UNICO_2: quem cadastra diz que a pessoa já participa do GC; o líder confirma. Nunca derruba o cadastro. */
    if v_txt !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or v_actor is null then return null; end if;
    select * into v_gc from app.growth_groups g where g.id = v_txt::uuid and g.church_id = p_church_id and g.status = 'active';
    if v_gc.id is null then return 'gc_invalido'; end if;
    if exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                where m.person_id = p_person_id and m.status = 'active' and m.ended_at is null and g.church_id = p_church_id) then
      return 'ja_tem_gc';
    end if;
    select * into pf from private.v39_gc_route_perfil(p_church_id, p_person_id);
    if not ((pf.sexo <> '' or pf.jovem) and private.v39_gc_compat(v_gc, pf.sexo, pf.idade, pf.jovem))
       and not private.has_active_profile_in_church(p_church_id, array['master', 'pastor']) then
      return 'incompativel';
    end if;
    select m.person_id, ua.id into v_lp, v_lua
      from app.growth_group_memberships m
      join app.user_accounts ua on ua.person_id = m.person_id and ua.status = 'active'
      join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id and cua.status = 'active'
                                     and (cua.ended_at is null or cua.ended_at > now())
     where m.growth_group_id = v_gc.id and m.role_type = 'leader' and m.status = 'active' and m.ended_at is null
     order by m.started_at desc nulls last limit 1;
    if v_lua is null then
      select s.person_id into v_sp from app.growth_group_sector_supervisors s
       where s.sector_id = v_gc.sector_id and (s.ended_at is null or s.ended_at > now()) order by s.started_at desc nulls last, s.created_at desc limit 1;
      if v_sp is not null then
        select ua.id into v_sua from app.user_accounts ua join app.church_user_access cua on cua.user_account_id = ua.id and cua.church_id = p_church_id
         where ua.person_id = v_sp and ua.status = 'active' and cua.status = 'active' and (cua.ended_at is null or cua.ended_at > now())
         order by ua.created_at limit 1;
      end if;
    end if;
    update app.person_gc_routing set status = 'rerouted', decided_at = now(), decided_by = v_actor,
           decision_note = left('Cadastro informou o GC ' || v_gc.name, 500)
     where church_id = p_church_id and person_id = p_person_id and status = 'pending';
    insert into app.person_gc_routing (church_id, person_id, suggested_growth_group_id, declared_growth_group_id, declared_by,
                                       supervisor_person_id, supervisor_user_account_id, queue, reason, created_by)
    values (p_church_id, p_person_id, v_gc.id, v_gc.id, v_actor,
            coalesce(v_lp, v_sp), coalesce(v_lua, v_sua),
            case when v_lua is not null then 'lider' when v_sua is not null then 'supervisor' else 'pastor' end,
            left('Informado no cadastro: participa do ' || v_gc.name ||
                 case when v_lua is null then ' (GC sem líder com acesso ao app)' else '' end, 500), v_actor);
    if v_lp is not null then
      select coalesce(nullif(btrim(pp.preferred_name), ''), pp.full_name) into v_nome from app.people pp where pp.id = p_person_id;
      perform private.v39_notify(p_church_id, v_lp, 'gc_informado', 'Confirme um participante do seu GC',
                coalesce(v_nome, 'Uma pessoa') || ' foi cadastrado(a) dizendo que participa do ' || v_gc.name || '. Confirme no painel do GC.',
                'person', p_person_id, jsonb_build_object('gc_id', v_gc.id));
    end if;
    return case when v_lua is not null then 'lider' when v_sua is not null then 'supervisor' else 'pastor' end;
  end $q$;
  $f$;
  revoke all on function private.v39_gc_informado(uuid, uuid, jsonb) from public, anon, authenticated;

  v_out := v_out || pg_temp.cu2_troca('app.v39_save_person(uuid,jsonb)'::regprocedure,
    array[$a$perform private.v39_cad_vis_origem(p_church_id, v_id, p_person); /* CAD_VIS_1 */$a$],
    array[$b$perform private.v39_cad_vis_origem(p_church_id, v_id, p_person); /* CAD_VIS_1 */ perform private.v39_gc_informado(p_church_id, v_id, p_person); /* CAD_UNICO_2 */$b$]) || '; ';

  -- 5) líder: lista e decisão ---------------------------------------------------------------------------
  execute $f$
  create or replace function app.v39_gc_informados(p_church_id uuid)
   returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id(); v_dec boolean;
  begin
    /* CAD_UNICO_2: o líder vê só quem disseram que participa do GC dele (nome, idade, bairro, quem cadastrou) */
    if v_actor is null or not private.has_active_church_access(p_church_id) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    v_dec := private.has_active_profile_in_church(p_church_id, array['master', 'pastor']);
    return coalesce((
      select jsonb_agg(jsonb_build_object(
               'personId', r.person_id, 'nome', coalesce(nullif(btrim(p.preferred_name), ''), p.full_name),
               'idade', case when p.birth_date is null then null else extract(year from age(current_date, p.birth_date))::int end,
               'bairro', (select a.district from app.person_addresses a where a.person_id = r.person_id and (a.valid_until is null or a.valid_until > current_date)
                           order by a.is_primary desc, a.created_at desc limit 1),
               'gcId', r.declared_growth_group_id, 'gcNome', g.name, 'desde', r.created_at,
               'cadastradoPor', (select coalesce(nullif(btrim(pp.preferred_name), ''), pp.full_name) from app.user_accounts ua join app.people pp on pp.id = ua.person_id where ua.id = r.declared_by))
             order by r.created_at)
        from app.person_gc_routing r join app.people p on p.id = r.person_id join app.growth_groups g on g.id = r.declared_growth_group_id
       where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'lider'
         and (r.supervisor_user_account_id = v_actor or v_dec)), '[]'::jsonb);
  end $q$;
  $f$;
  revoke all on function app.v39_gc_informados(uuid) from public, anon;
  grant execute on function app.v39_gc_informados(uuid) to authenticated;

  execute $f$
  create or replace function app.v39_gc_informado_decidir(p_church_id uuid, p_person_id uuid, p_confirma boolean, p_motivo text default null)
   returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'app', 'private'
  as $q$
  declare v_actor uuid := app.current_user_account_id(); r app.person_gc_routing; v_gcnome text;
  begin
    /* CAD_UNICO_2: líder confirma (entra como participante) ou recusa com motivo (vai ao supervisor) */
    select * into r from app.person_gc_routing where church_id = p_church_id and person_id = p_person_id and status = 'pending' and queue = 'lider' for update;
    if v_actor is null or r.id is null
       or not (r.supervisor_user_account_id = v_actor or private.has_active_profile_in_church(p_church_id, array['master', 'pastor'])) then
      perform app.raise_domain_error('PERMISSION_DENIED', 'Sem permissao');
    end if;
    if p_confirma then
      perform app.set_growth_group_membership(r.declared_growth_group_id, p_person_id, 'participant', 'active', 'Confirmado pelo líder (informado no cadastro)');
      return jsonb_build_object('ok', true, 'confirmado', true);
    end if;
    if length(btrim(coalesce(p_motivo, ''))) < 3 then
      perform app.raise_domain_error('REASON_REQUIRED', 'Informe o motivo');
    end if;
    select g.name into v_gcnome from app.growth_groups g where g.id = r.declared_growth_group_id;
    update app.person_gc_routing set status = 'returned', decided_at = now(), decided_by = v_actor, decision_note = left(btrim(p_motivo), 500) where id = r.id;
    perform private.v39_gc_route_open(p_church_id, p_person_id, v_actor,
              left('Líder do ' || coalesce(v_gcnome, 'GC') || ' não confirmou: ' || btrim(p_motivo), 300));
    return jsonb_build_object('ok', true, 'confirmado', false);
  end $q$;
  $f$;
  revoke all on function app.v39_gc_informado_decidir(uuid, uuid, boolean, text) from public, anon;
  grant execute on function app.v39_gc_informado_decidir(uuid, uuid, boolean, text) to authenticated;
  v_out := v_out || 'lista e decisão do líder ok; ';

  -- 6) ajustes nas funções do encaminhamento --------------------------------------------------------------
  -- 6a) sem resposta do líder em 7 dias -> supervisor (roda junto com o v39_gc_route_pending da sincronização)
  v_out := v_out || pg_temp.cu2_troca('app.v39_gc_route_pending(uuid)'::regprocedure,
    array[$a$  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x$a$],
    array[$b$  /* CAD_UNICO_2: informado no cadastro e sem resposta do líder em 7 dias vai ao supervisor */
  for c in select r.id, r.person_id, g.name as gc from app.person_gc_routing r join app.growth_groups g on g.id = r.declared_growth_group_id
            where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'lider' and r.created_at < now() - interval '7 days' loop
    update app.person_gc_routing set status = 'rerouted', decided_at = now(), decided_by = v_actor, decision_note = 'Sem resposta do líder em 7 dias' where id = c.id;
    perform private.v39_gc_route_open(p_church_id, c.person_id, v_actor, left('Informado no cadastro: ' || c.gc || ' · líder não respondeu em 7 dias', 300));
  end loop;
  for c in select x.person_id from private.v39_gc_route_candidates(p_church_id) x$b$]) || '; ';
  -- 6b) recálculo por distância não troca o GC informado
  v_out := v_out || pg_temp.cu2_troca('private.v39_gc_routing_recalc(uuid,uuid,uuid)'::regprocedure,
    array[$a$if r.id is null or r.reason like 'Devolvido por%' then return false; end if;$a$],
    array[$b$if r.id is null or r.reason like 'Devolvido por%' or r.declared_growth_group_id is not null /* CAD_UNICO_2 */ then return false; end if;$b$]) || '; ';
  -- 6c) a fila do supervisor mostra que a pessoa está aguardando o líder (comLider + GC informado)
  v_out := v_out || pg_temp.cu2_troca('app.v39_gc_routing_list(uuid)'::regprocedure,
    array[$a$'filaMotivo', r.reason, 'desde', r.created_at,$a$],
    array[$b$'filaMotivo', r.reason, 'desde', r.created_at, 'comLider', (r.queue = 'lider'), 'gcInformadoId', r.declared_growth_group_id, /* CAD_UNICO_2 */$b$]) || '; ';
  return v_out;
end $cu2$;

select pg_temp.cu2_aplicar() as resultado;

-- ===================== TESTES (Igreja Demonstração 2Gather) =====================
do $t$
declare
  v_ch    uuid := 'dec0de00-0000-4000-8000-000000000001';
  v_master uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- Diogo (master)
  v_vol   uuid := '25618f0d-c1e6-4d29-b7fb-4f85154ee5af';   -- Camila (voluntário + discípulo)
  v_lider uuid := '7874f74a-4f32-4068-bce0-885c2020ee20';   -- Marcos, líder do GC Homens Jardim
  v_lua   uuid := 'cd6682a2-6c3a-4211-a56c-42d140df0d33';   -- conta do Marcos
  v_lpes  uuid := 'fcb22265-6056-414b-9525-ebd3d8936344';   -- pessoa do Marcos
  v_outro uuid := 'edc3ab82-90c4-448e-a980-ea379c35a976';   -- Lucas, líder do GC Jovens Centro
  v_sup   uuid := '93d0a138-871e-46d2-ba10-aca286851114';   -- Paulo (supervisor)
  v_hj    uuid := '6484d1c1-3a4e-4835-9696-74b493970b45';   -- GC Homens Jardim (18-99)
  v_jc    uuid := 'd54fc841-f01a-4fe5-a712-a62e55b8c3df';   -- GC Jovens Centro (18-35)
  r jsonb; v_id uuid; v_id2 uuid; v_id3 uuid; v_id4 uuid; v_res text := ''; v_n int; v_txt text; rr record;
begin
  execute $h$ create or replace function pg_temp.cu2_como(p_auth uuid) returns void language plpgsql as $x$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p_auth, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', p_auth::text, true); end $x$ $h$;
  execute $h$ create or replace function pg_temp.cu2_rpc(p_sql text) returns jsonb language plpgsql as $x$ declare r jsonb; begin
    set local role authenticated; execute p_sql into r; reset role; return r;
  exception when others then reset role; return jsonb_build_object('erro', sqlerrm); end $x$ $h$;
  execute $h$ create or replace function pg_temp.cu2_salvar(p_ch uuid, p jsonb) returns jsonb language plpgsql as $x$ declare r jsonb; begin
    set local role authenticated; r := app.v39_save_person(p_ch, p); reset role; return r; end $x$ $h$;

  -- T1 voluntário: homem de 40 anos vê só o GC de Homens; mulher de 25 só o de Jovens; nada de exceção
  perform pg_temp.cu2_como(v_vol);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_compativeis(%L, %L, %L)', v_ch, 'M', (current_date - interval '40 years')::date));
  if r ? 'erro' then raise exception 'FALHOU T1a: %', r->>'erro'; end if;
  if jsonb_array_length(r->'gcs') <> 1 or (r->'gcs'->0->>'gcId')::uuid <> v_hj or (r->'gcs'->0->>'excecao')::boolean then raise exception 'FALHOU T1b: %', r; end if;
  r := pg_temp.cu2_rpc(format('select app.v39_gc_compativeis(%L, %L, %L)', v_ch, 'Feminino', (current_date - interval '25 years')::date));
  if jsonb_array_length(r->'gcs') <> 1 or (r->'gcs'->0->>'gcId')::uuid <> v_jc then raise exception 'FALHOU T1c: %', r; end if;
  v_res := v_res || 'T1 ok (voluntário vê só compatíveis); ';

  -- T2 sem sexo: lista vazia para o voluntário; master vê os 3 como exceção
  r := pg_temp.cu2_rpc(format('select app.v39_gc_compativeis(%L, %L, %L)', v_ch, '', null));
  if jsonb_array_length(r->'gcs') <> 0 then raise exception 'FALHOU T2a: %', r; end if;
  perform pg_temp.cu2_como(v_master);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_compativeis(%L, %L, %L)', v_ch, 'M', (current_date - interval '40 years')::date));
  select count(*) into v_n from jsonb_array_elements(r->'gcs') e where (e->>'excecao')::boolean;
  if jsonb_array_length(r->'gcs') <> 3 or v_n <> 2 or (r->'gcs'->0->>'excecao')::boolean then raise exception 'FALHOU T2b: %', r; end if;
  v_res := v_res || 'T2 ok (sem sexo vazio; master com exceções no fim); ';

  -- T3 sem login: recusado
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_compativeis(%L, %L, %L)', v_ch, 'M', null));
  if not (r ? 'erro') then raise exception 'FALHOU T3: anônimo recebeu lista %', r; end if;
  v_res := v_res || 'T3 ok (anônimo recusado); ';

  -- T4 voluntário cadastra membro sem GC dizendo que participa do Homens Jardim: vai para o líder Marcos + aviso
  perform pg_temp.cu2_como(v_vol);
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T4 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'M', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro', 'gcInformado', v_hj));
  v_id := (r->>'id')::uuid;
  select * into rr from app.person_gc_routing where church_id = v_ch and person_id = v_id and status = 'pending';
  if rr.id is null or rr.queue <> 'lider' or rr.declared_growth_group_id <> v_hj or rr.supervisor_user_account_id <> v_lua then
    raise exception 'FALHOU T4a: fila=% gc=% resp=%', rr.queue, rr.declared_growth_group_id, rr.supervisor_user_account_id; end if;
  select count(*) into v_n from app.notifications n join app.user_accounts ua on ua.id = n.user_account_id
   where ua.person_id = v_lpes and n.source_id = v_id and n.notification_type = 'gc_informado';
  if v_n <> 1 then raise exception 'FALHOU T4b: avisos ao líder = %', v_n; end if;
  v_res := v_res || 'T4 ok (fila do líder + aviso); ';

  -- T5 supervisor vê a pessoa como "aguardando o líder"
  perform pg_temp.cu2_como(v_sup);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_routing_list(%L)', v_ch));
  if r ? 'erro' or (r->v_id::text->>'comLider')::boolean is not true or (r->v_id::text->>'gcInformadoId')::uuid <> v_hj then raise exception 'FALHOU T5: %', r->v_id::text; end if;
  v_res := v_res || 'T5 ok (supervisor vê aguardando o líder); ';

  -- T6 Marcos vê a pessoa; Lucas (outro GC) não vê e não decide
  perform pg_temp.cu2_como(v_lider);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informados(%L)', v_ch));
  select count(*) into v_n from jsonb_array_elements(r) e where (e->>'personId')::uuid = v_id;
  if v_n <> 1 then raise exception 'FALHOU T6a: %', r; end if;
  perform pg_temp.cu2_como(v_outro);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informados(%L)', v_ch));
  select count(*) into v_n from jsonb_array_elements(r) e where (e->>'personId')::uuid = v_id;
  if v_n <> 0 then raise exception 'FALHOU T6b: outro líder viu %', r; end if;
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informado_decidir(%L, %L, true)', v_ch, v_id));
  if not (r ? 'erro') then raise exception 'FALHOU T6c: outro líder confirmou'; end if;
  v_res := v_res || 'T6 ok (só o líder do GC vê e decide); ';

  -- T7 Marcos confirma: participante ativo do Homens Jardim, encaminhamento liberado
  perform pg_temp.cu2_como(v_lider);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informado_decidir(%L, %L, true)', v_ch, v_id));
  if r ? 'erro' then raise exception 'FALHOU T7a: %', r->>'erro'; end if;
  if not exists (select 1 from app.growth_group_memberships where growth_group_id = v_hj and person_id = v_id and role_type = 'participant' and status = 'active' and ended_at is null) then
    raise exception 'FALHOU T7b: não entrou no GC'; end if;
  select status into v_txt from app.person_gc_routing where person_id = v_id and declared_growth_group_id = v_hj;
  if v_txt <> 'released' then raise exception 'FALHOU T7c: status %', v_txt; end if;
  v_res := v_res || 'T7 ok (confirmado: entrou no GC); ';

  -- T8 mulher informada no GC de Homens pelo voluntário: ignorado (fluxo normal), cadastro gravado
  perform pg_temp.cu2_como(v_vol);
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T8 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'F', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro', 'gcInformado', v_hj));
  v_id2 := (r->>'id')::uuid;
  if v_id2 is null then raise exception 'FALHOU T8a: cadastro não gravou'; end if;
  if exists (select 1 from app.person_gc_routing where person_id = v_id2 and declared_growth_group_id is not null) then raise exception 'FALHOU T8b: GC incompatível aceito'; end if;
  v_res := v_res || 'T8 ok (GC fora da regra ignorado, cadastro salvo); ';

  -- T9 Marcos recusa: sem motivo é recusado; com motivo vai ao supervisor/pastor
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T9 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'M', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro', 'gcInformado', v_hj));
  v_id3 := (r->>'id')::uuid;
  perform pg_temp.cu2_como(v_lider);
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informado_decidir(%L, %L, false, %L)', v_ch, v_id3, ''));
  if not (r ? 'erro') or r->>'erro' not like '%REASON_REQUIRED%' then raise exception 'FALHOU T9a: %', r; end if;
  r := pg_temp.cu2_rpc(format('select app.v39_gc_informado_decidir(%L, %L, false, %L)', v_ch, v_id3, 'Não conheço'));
  if r ? 'erro' then raise exception 'FALHOU T9b: %', r->>'erro'; end if;
  select * into rr from app.person_gc_routing where person_id = v_id3 and status = 'pending';
  if rr.id is null or rr.queue = 'lider' or rr.declared_growth_group_id is not null or rr.reason not like '%não confirmou: Não conheço%' then
    raise exception 'FALHOU T9c: fila=% motivo=%', rr.queue, rr.reason; end if;
  if not exists (select 1 from app.person_gc_routing where person_id = v_id3 and status = 'returned' and decision_note = 'Não conheço') then raise exception 'FALHOU T9d'; end if;
  v_res := v_res || 'T9 ok (recusa com motivo vai ao ' || rr.queue || '); ';

  -- T10 recálculo por distância não troca o GC informado; 7 dias sem resposta vai ao supervisor
  perform pg_temp.cu2_como(v_vol);
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T10 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'M', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro', 'gcInformado', v_hj));
  v_id4 := (r->>'id')::uuid;
  if private.v39_gc_routing_recalc(v_ch, v_id4, null) then raise exception 'FALHOU T10a: recálculo mexeu no informado'; end if;
  update app.person_gc_routing set created_at = now() - interval '8 days' where person_id = v_id4 and status = 'pending';
  perform pg_temp.cu2_como(v_master);
  r := pg_temp.cu2_rpc(format('select to_jsonb(app.v39_gc_route_pending(%L))', v_ch));
  if r ? 'erro' then raise exception 'FALHOU T10b: %', r->>'erro'; end if;
  select * into rr from app.person_gc_routing where person_id = v_id4 and status = 'pending';
  if rr.id is null or rr.queue = 'lider' or rr.reason not like '%não respondeu em 7 dias%' then raise exception 'FALHOU T10c: fila=% motivo=%', rr.queue, rr.reason; end if;
  v_res := v_res || 'T10 ok (recálculo não mexe; 7 dias → ' || rr.queue || '); ';

  -- T11 regressão: cadastro sem gcInformado não cria encaminhamento no save (fica para o v39_gc_route_pending, como hoje)
  perform pg_temp.cu2_como(v_vol);
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T11 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'M', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro'));
  if exists (select 1 from app.person_gc_routing where person_id = (r->>'id')::uuid) then raise exception 'FALHOU T11'; end if;
  v_res := v_res || 'T11 ok (sem GC informado: como hoje); ';

  -- T12 master informa GC fora da regra: aceito (exceção do pastor/master)
  perform pg_temp.cu2_como(v_master);
  r := pg_temp.cu2_salvar(v_ch, jsonb_build_object('nome', 'Teste CU2 T12 ' || gen_random_uuid(), 'tipo', 'Membro', 'status', 'Ativo', 'origem', 'membro igreja',
         'sexo', 'F', 'nasc', (current_date - interval '40 years')::date, 'bairro', 'Centro', 'gcInformado', v_hj));
  if not exists (select 1 from app.person_gc_routing where person_id = (r->>'id')::uuid and declared_growth_group_id = v_hj and status = 'pending' and queue = 'lider') then
    raise exception 'FALHOU T12'; end if;
  v_res := v_res || 'T12 ok (exceção do master aceita); ';

  raise exception 'TESTE CAD_UNICO_2 CONCLUIDO (nada foi gravado): %', v_res;
end $t$;
