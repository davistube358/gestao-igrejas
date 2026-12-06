-- Versão pública (repositório aberto): nomes de pessoas trocados por rótulos e conferências por nome trocadas por status/UUID.
-- A versão exata que rodou no banco, com os nomes, fica em docs/privado/CAD_FIX_1/ (fora do Git).
-- CAD_FIX_1 — REVERTER (só se for preciso desfazer o _aplicar; NÃO foi testado com rollback)
-- Desfaz: correção do v39_save_person, junção das 3 pessoas (nomes e contatos copiados), nível da Pessoa A e do Pessoa B,
-- liderança do Pessoa B, linhas de participante encerradas e entrada da Pessoa C no Mídia.
-- NÃO desfaz: os 3 pedidos recusados (a pessoa pode pedir acesso de novo). Nada é apagado: tudo volta por status/validade.

do $t$
declare
  c_church   constant uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';
  c_diogo    constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  c_actor    constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';
  c_midia    constant uuid := '15962486-386e-4de9-823a-6cb9c4c45e94';
  c_gc_vf2h  constant uuid := '1779c9a9-f57c-433d-a085-33cc36bc7a5d';
  c_pa_ua constant uuid := '8f0479c3-ed10-469b-a70e-bf13d8a00996';
  c_pb_ua constant uuid := 'a2702c9d-bb0f-495d-960d-d0dd4dfd9295';
  c_pb   constant uuid := '1db8b93f-e63a-4e10-8949-5a45751e921d';
  c_pc   constant uuid := 'fa4cbb8c-da27-4afd-8f30-b77ac013e028';
  -- pessoa duplicada | pessoa que ficou | nome original da que ficou
  c_dups constant jsonb := '[
    {"dup":"fb84dcb4-c649-4f34-8035-ca9e48fa8d27","keep":"80d9bf61-7417-4a1c-9feb-5b0df14e5ee2","nome":"<nome original 1: ver docs/privado/CAD_FIX_1>"},
    {"dup":"7a90d137-65ad-4343-a223-c9dd1f22c6b9","keep":"59ffed10-23e4-4e08-a3d6-20e3f8ed298a","nome":"<nome original 2: ver docs/privado/CAD_FIX_1>"},
    {"dup":"ae9fd3d8-1ea1-46b3-9c9d-ee8bd7461eed","keep":"5ba4981b-168e-402a-bcd0-6a7101374d38","nome":"<nome original 3: ver docs/privado/CAD_FIX_1>"}]';
  c_needle constant text := 'and ended_at is null and status = v_mst) then';
  c_patch  constant text := 'and ended_at is null and status = v_mst)'
    || ' and not exists (select 1 from app.growth_group_memberships x_cf where x_cf.person_id = v_id and x_cf.growth_group_id = v_gc'
    || ' and x_cf.role_type <> ''participant'' and x_cf.ended_at is null and x_cf.status in (''pending'',''active'',''inactive'')) /* CAD_FIX_1 */ then';
  d jsonb; v_def text; v_m record;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);

  -- 1) v39_save_person volta ao texto anterior
  v_def := pg_get_functiondef('app.v39_save_person(uuid,jsonb)'::regprocedure);
  if position(c_patch in v_def) > 0 then execute replace(v_def, c_patch, c_needle); end if;

  -- 2) pessoas juntadas voltam a ser independentes; contatos copiados ficam encerrados; nome original volta
  for d in select * from jsonb_array_elements(c_dups) loop
    update app.person_contacts k set valid_until = current_date, updated_by = c_actor, updated_at = now()
     where k.person_id = (d->>'keep')::uuid and k.valid_until is null and k.created_by = c_actor and k.created_at >= date '2026-12-06'
       and exists (select 1 from app.person_contacts s where s.person_id = (d->>'dup')::uuid and s.normalized_value = k.normalized_value and s.contact_type = k.contact_type)
       and exists (select 1 from app.person_contacts o where o.person_id = (d->>'keep')::uuid and o.id <> k.id and o.contact_type = k.contact_type and o.valid_until is null);
    update app.people set full_name = d->>'nome', updated_by = c_actor, updated_at = now() where id = (d->>'keep')::uuid and full_name <> d->>'nome';
    update app.people set status = 'active', merged_into_person_id = null, merged_at = null, merged_by_user_account_id = null,
           updated_by = c_actor, updated_at = now() where id = (d->>'dup')::uuid and status = 'merged';
  end loop;

  -- 3) Pessoa A volta ao nível Líder
  begin perform app.change_user_profile(c_pa_ua, c_church, 'leader', 'CAD_FIX_1 revertido');
  exception when others then raise notice 'Pessoa A: %', sqlerrm; end;

  -- 4) Pessoa B: deixa a liderança, volta a participante e ao nível Voluntário
  begin perform app.set_growth_group_membership(c_gc_vf2h, c_pb, 'leader', 'ended', 'CAD_FIX_1 revertido');
  exception when others then raise notice 'Pessoa B lider: %', sqlerrm; end;
  begin perform app.change_user_profile(c_pb_ua, c_church, 'volunteer_level', 'CAD_FIX_1 revertido');
  exception when others then raise notice 'Pessoa B nivel: %', sqlerrm; end;

  -- 5) linhas de participante encerradas pelo CAD_FIX_1 voltam a ativas (sem passar pela troca de GC)
  update app.growth_group_memberships set status = 'active', ended_at = null, end_reason = null, updated_by = c_actor, updated_at = now()
   where end_reason = 'CAD_FIX_1: lider nao e participante do proprio GC';

  -- 6) Pessoa C sai do Mídia
  begin perform app.v39_min_member_set(c_church, jsonb_build_object('ministerioId', c_midia, 'pessoaId', c_pc, 'tipo', 'volunteer',
          'status', 'ended', 'motivo', 'CAD_FIX_1 revertido'));
  exception when others then raise notice 'Pessoa C: %', sqlerrm; end;

  raise notice 'CAD_FIX_1 REVERTIDO (pedidos recusados continuam recusados)';
end
$t$;
