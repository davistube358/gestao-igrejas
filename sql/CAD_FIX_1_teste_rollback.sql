-- Versão pública (repositório aberto): nomes de pessoas trocados por rótulos e conferências por nome trocadas por status/UUID.
-- A versão exata que rodou no banco, com os nomes, fica em docs/privado/CAD_FIX_1/ (fora do Git).
-- CAD_FIX_1 — correções dos cadastros de 06/12/2026 (TESTE COM ROLLBACK: nada é gravado)
-- Decisões do Diogo no chat (06/12/2026):
--   * duplicados: ficar com o cadastro mais completo (o aprovado, que tem conta, perfis e GC), trazendo o nome completo e o contato do outro
--   * Pessoa A: só líder do ministério Voluntários -> nível Voluntário (continua na liderança do ministério)
--   * Pessoa B: líder do GC Vila Flórida 2 - Homens -> nível Líder
--   * coordenador do Kids (já ajustado no app às 10:49, nada a fazer)
--   * Pessoa C: entra no ministério Mídia
--   * líder não fica também como participante do próprio GC (encerra a linha de participante, com motivo)
--   * causa: app.v39_save_person recriava o participante ao salvar a ficha do líder -> não recria mais
-- Nada é apagado: pedidos recusados com motivo, pessoas duplicadas ficam como 'merged', vínculos encerrados com motivo.
-- Cada passo confere o estado antes e pula o que já estiver feito.

do $t$
declare
  c_church   constant uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';   -- Viver Church Matao
  c_diogo    constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';   -- auth do Diogo (master)
  c_actor    constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';   -- user_account do Diogo
  c_midia    constant uuid := '15962486-386e-4de9-823a-6cb9c4c45e94';
  c_gc_vf2h  constant uuid := '1779c9a9-f57c-433d-a085-33cc36bc7a5d';   -- GC Vila Flórida 2 - Homens
  c_pa_ua constant uuid := '8f0479c3-ed10-469b-a70e-bf13d8a00996';
  c_pb_ua constant uuid := 'a2702c9d-bb0f-495d-960d-d0dd4dfd9295';
  c_pb   constant uuid := '1db8b93f-e63a-4e10-8949-5a45751e921d';
  c_pc   constant uuid := 'fa4cbb8c-da27-4afd-8f30-b77ac013e028';
  c_fn_md5   constant text := 'ae0794757d977d2ea813fd3569db1fe6';       -- v39_save_person lido em 06/12 11:05
  -- pedido pendente duplicado | pessoa duplicada | pessoa que fica
  c_dups constant jsonb := '[
    {"req":"2191afe5-6efd-449e-8b41-a4e150b93925","dup":"fb84dcb4-c649-4f34-8035-ca9e48fa8d27","keep":"80d9bf61-7417-4a1c-9feb-5b0df14e5ee2","quem":"duplicado 1"},
    {"req":"4037f5a5-db00-47e2-8906-14c534dcbc9d","dup":"7a90d137-65ad-4343-a223-c9dd1f22c6b9","keep":"59ffed10-23e4-4e08-a3d6-20e3f8ed298a","quem":"duplicado 2"},
    {"req":"d2d959c7-fa7f-40d1-9023-52f3f4c6616b","dup":"ae9fd3d8-1ea1-46b3-9c9d-ee8bd7461eed","keep":"5ba4981b-168e-402a-bcd0-6a7101374d38","quem":"duplicado 3"}]';
  c_needle constant text := 'and ended_at is null and status = v_mst) then';
  c_patch  constant text := 'and ended_at is null and status = v_mst)'
    || ' and not exists (select 1 from app.growth_group_memberships x_cf where x_cf.person_id = v_id and x_cf.growth_group_id = v_gc'
    || ' and x_cf.role_type <> ''participant'' and x_cf.ended_at is null and x_cf.status in (''pending'',''active'',''inactive'')) /* CAD_FIX_1 */ then';
  d jsonb; v_def text; v_n int; v_c record; v_m record; v_dup app.people; v_keep app.people;
  v_log text := ''; v_cnt int; v_lider uuid; v_lider_gc uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);
  if app.current_user_account_id() is distinct from c_actor then raise exception 'CAD_FIX_1: usuario simulado nao e o Diogo'; end if;

  /* 1) causa: v39_save_person não recria o líder como participante */
  v_def := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position('/* CAD_FIX_1 */' in v_def) > 0 then
    v_log := v_log || ' 1:ja';
  else
    if md5(v_def) <> c_fn_md5 then raise exception 'CAD_FIX_1: v39_save_person mudou desde a leitura (md5 %); revisar', md5(v_def); end if;
    v_n := (length(v_def) - length(replace(v_def, c_needle, ''))) / length(c_needle);
    if v_n <> 1 then raise exception 'CAD_FIX_1: trecho do v39_save_person encontrado % vezes', v_n; end if;
    execute replace(v_def, c_needle, c_patch);
    v_log := v_log || ' 1:ok';
  end if;

  /* 2) duplicados: recusa o pedido pendente e junta a pessoa no cadastro que fica */
  for d in select * from jsonb_array_elements(c_dups) loop
    if exists (select 1 from app.access_requests where id = (d->>'req')::uuid and status in ('pending','under_review','correction_requested')) then
      perform app.reject_access_request((d->>'req')::uuid,
        'CAD_FIX_1: cadastro duplicado; a pessoa ja tem acesso aprovado e os dados foram juntados no cadastro existente');
    end if;
    select * into v_dup  from app.people where id = (d->>'dup')::uuid;
    select * into v_keep from app.people where id = (d->>'keep')::uuid;
    if v_dup.status = 'merged' then v_log := v_log || ' 2:' || (d->>'quem') || ':ja'; continue; end if;
    if v_keep.status <> 'active' or exists (select 1 from app.church_people where person_id = v_dup.id)
       or exists (select 1 from app.user_accounts where person_id = v_dup.id) or v_dup.cpf is not null then
      raise exception 'CAD_FIX_1: % nao pode ser juntado (pessoa duplicada ja tem vinculo, conta ou CPF)', d->>'quem';
    end if;
    for v_c in select * from app.person_contacts pc where pc.person_id = v_dup.id and pc.valid_until is null loop
      if not exists (select 1 from app.person_contacts x where x.person_id = v_keep.id and x.contact_type = v_c.contact_type
                        and x.normalized_value is not distinct from v_c.normalized_value and x.valid_until is null) then
        insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary, created_by, updated_by)
        values (v_keep.id, v_c.contact_type, v_c.contact_value, v_c.normalized_value,
                not exists (select 1 from app.person_contacts y where y.person_id = v_keep.id and y.contact_type = v_c.contact_type
                              and y.is_primary and y.valid_until is null), c_actor, c_actor);
      end if;
    end loop;
    -- nome mais completo (o do pedido duplicado tem o sobrenome)
    if length(btrim(v_dup.full_name)) > length(btrim(v_keep.full_name)) then
      update app.people set full_name = btrim(v_dup.full_name), updated_by = c_actor, updated_at = now() where id = v_keep.id;
    end if;
    update app.people set status = 'merged', merged_into_person_id = v_keep.id, merged_at = now(),
           merged_by_user_account_id = c_actor, updated_by = c_actor, updated_at = now() where id = v_dup.id;
    v_log := v_log || ' 2:' || (d->>'quem') || ':ok';
  end loop;

  /* 3) Pessoa A: nível Voluntário (segue na liderança do ministério Voluntários) */
  if exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
              join app.access_profiles ap on ap.id = upa.profile_id
             where cua.user_account_id = c_pa_ua and cua.church_id = c_church and upa.is_primary and upa.valid_until is null and ap.code = 'leader') then
    perform app.change_user_profile(c_pa_ua, c_church, 'volunteer_level',
      'CAD_FIX_1: lider do ministerio Voluntarios, nao lidera GC (decisao do Diogo 06/12)');
    v_log := v_log || ' 3:ok';
  else v_log := v_log || ' 3:pulado'; end if;

  /* 4) Pessoa B: líder do GC Vila Flórida 2 - Homens + nível Líder */
  if not exists (select 1 from app.growth_group_memberships where growth_group_id = c_gc_vf2h and person_id = c_pb
                  and role_type = 'leader' and ended_at is null and status = 'active') then
    perform app.set_growth_group_membership(c_gc_vf2h, c_pb, 'leader', 'active', 'CAD_FIX_1: lider do GC (decisao do Diogo 06/12)');
  end if;
  if not exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id
                  join app.access_profiles ap on ap.id = upa.profile_id
                 where cua.user_account_id = c_pb_ua and cua.church_id = c_church and upa.is_primary and upa.valid_until is null and ap.code = 'leader') then
    perform app.change_user_profile(c_pb_ua, c_church, 'leader', 'CAD_FIX_1: lider do GC Vila Florida 2 - Homens (decisao do Diogo 06/12)');
  end if;
  v_log := v_log || ' 4:ok';

  /* 5) líder/co-líder não fica também como participante do próprio GC (igreja Viver) */
  v_cnt := 0;
  for v_m in
    select distinct m.growth_group_id, m.person_id
      from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
     where g.church_id = c_church and m.role_type = 'participant' and m.ended_at is null
       and exists (select 1 from app.growth_group_memberships l where l.growth_group_id = m.growth_group_id and l.person_id = m.person_id
                    and l.role_type in ('leader','co_leader') and l.ended_at is null and l.status in ('pending','active','inactive'))
  loop
    perform app.set_growth_group_membership(v_m.growth_group_id, v_m.person_id, 'participant', 'ended',
      'CAD_FIX_1: lider nao e participante do proprio GC');
    v_cnt := v_cnt + 1;
  end loop;
  v_log := v_log || ' 5:' || v_cnt || ' encerrados';

  /* 6) Pessoa C no ministério Mídia */
  if not exists (select 1 from app.ministry_memberships where ministry_id = c_midia and person_id = c_pc and status in ('requested','active','paused')) then
    perform app.v39_min_member_set(c_church, jsonb_build_object('ministerioId', c_midia, 'pessoaId', c_pc, 'tipo', 'volunteer', 'status', 'active',
      'motivo', 'CAD_FIX_1: informou Midia no pedido de acesso'));
    v_log := v_log || ' 6:ok';
  else v_log := v_log || ' 6:ja'; end if;

  /* ===== conferências ===== */
  -- C1 pedidos recusados e pessoas juntadas
  for d in select * from jsonb_array_elements(c_dups) loop
    if not exists (select 1 from app.access_requests where id = (d->>'req')::uuid and status = 'rejected') then raise exception 'C1 falhou: pedido % nao recusado', d->>'quem'; end if;
    if not exists (select 1 from app.people where id = (d->>'dup')::uuid and status = 'merged' and merged_into_person_id = (d->>'keep')::uuid) then
      raise exception 'C1 falhou: % nao juntado', d->>'quem'; end if;
  end loop;
  -- C2 nomes e contatos
  if (select status from app.people where id = '59ffed10-23e4-4e08-a3d6-20e3f8ed298a') <> 'active' then raise exception 'C2 falhou: cadastro mantido 2'; end if;
  if (select status from app.people where id = '5ba4981b-168e-402a-bcd0-6a7101374d38') <> 'active' then raise exception 'C2 falhou: cadastro mantido 3'; end if;
  if (select count(*) from app.person_contacts where person_id = '5ba4981b-168e-402a-bcd0-6a7101374d38' and valid_until is null and contact_type = 'whatsapp') <> 2 then
    raise exception 'C2 falhou: cadastro mantido 3 deveria ter 2 WhatsApp'; end if;
  -- C3 Pessoa A
  if not exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.user_account_id = c_pa_ua and upa.is_primary and upa.valid_until is null and ap.code = 'volunteer_level') then raise exception 'C3 falhou: nivel Pessoa A'; end if;
  if not exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.user_account_id = c_pa_ua and not upa.is_primary and upa.valid_until is null and ap.code = 'volunteer') then raise exception 'C3 falhou: perfil base Pessoa A'; end if;
  if not exists (select 1 from app.ministry_memberships mm join app.people p on p.id = mm.person_id join app.user_accounts ua on ua.person_id = p.id
                  where ua.id = c_pa_ua and mm.membership_type in ('leader','assistant','coordinator') and mm.status = 'active') then raise exception 'C3 falhou: Pessoa A perdeu a lideranca do ministerio'; end if;
  -- C4 Pessoa B
  if not exists (select 1 from app.growth_group_memberships where growth_group_id = c_gc_vf2h and person_id = c_pb and role_type = 'leader' and ended_at is null) then raise exception 'C4 falhou: Pessoa B lider'; end if;
  if exists (select 1 from app.growth_group_memberships where growth_group_id = c_gc_vf2h and person_id = c_pb and role_type = 'participant' and ended_at is null) then raise exception 'C4 falhou: Pessoa B ainda participante'; end if;
  if not exists (select 1 from app.user_profile_assignments upa join app.church_user_access cua on cua.id = upa.church_user_access_id join app.access_profiles ap on ap.id = upa.profile_id
                  where cua.user_account_id = c_pb_ua and upa.is_primary and upa.valid_until is null and ap.code = 'leader') then raise exception 'C4 falhou: nivel Pessoa B'; end if;
  -- C5 nenhum líder como participante do próprio GC
  select count(*) into v_cnt from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
   where g.church_id = c_church and m.role_type = 'participant' and m.ended_at is null
     and exists (select 1 from app.growth_group_memberships l where l.growth_group_id = m.growth_group_id and l.person_id = m.person_id
                  and l.role_type in ('leader','co_leader') and l.ended_at is null);
  if v_cnt <> 0 then raise exception 'C5 falhou: % lideres ainda como participante', v_cnt; end if;
  -- C6 Pessoa C
  if not exists (select 1 from app.ministry_memberships where ministry_id = c_midia and person_id = c_pc and status = 'active') then raise exception 'C6 falhou: Pessoa C Midia'; end if;
  -- C7 salvar a ficha do líder pelo app não recria o participante
  select m.person_id, m.growth_group_id into v_lider, v_lider_gc from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
   where g.church_id = c_church and m.role_type = 'leader' and m.ended_at is null limit 1;
  perform app.v39_save_person(c_church, app.v39_person_legacy(c_church, v_lider) || jsonb_build_object('gcId', v_lider_gc));
  if exists (select 1 from app.growth_group_memberships where person_id = v_lider and growth_group_id = v_lider_gc and role_type = 'participant' and ended_at is null) then
    raise exception 'C7 falhou: salvar a ficha recriou o participante';
  end if;
  if not exists (select 1 from app.growth_group_memberships where person_id = v_lider and growth_group_id = v_lider_gc and role_type = 'leader' and ended_at is null) then
    raise exception 'C7 falhou: salvar a ficha tirou o lider';
  end if;

  raise exception 'TESTE CAD_FIX_1 CONCLUIDO (nada foi gravado):%', v_log;
end
$t$;
