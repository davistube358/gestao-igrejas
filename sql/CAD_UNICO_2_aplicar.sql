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
