-- LIDER_DUP_1: a lideranca do GC Jardim do Bosque - Homens esta na ficha duplicada encerrada de um lider; passa para a ficha ativa.
do $t$
declare
  c_diogo constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';
  c_velho constant uuid := '857093db-4e45-483a-af1c-9a955eb28386';  -- ficha encerrada em 13/12 (sem usuario)
  c_novo  constant uuid := '5691ca92-664d-4031-a000-484a9aef5206';  -- ficha ativa (com usuario)
  v_gc uuid; v_n int; v_antes int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);
  select growth_group_id into v_gc from app.growth_group_memberships
   where person_id = c_velho and role_type = 'leader' and ended_at is null and status = 'active';
  if v_gc is null then raise exception 'ABORTADO: a ficha antiga nao e mais lider (ja corrigido?)'; end if;
  if not exists (select 1 from app.growth_group_memberships where person_id = c_novo and growth_group_id = v_gc and role_type = 'participant' and ended_at is null) then
    raise exception 'ABORTADO: a ficha ativa nao e participante do mesmo GC'; end if;
  select count(*) into v_antes from app.growth_group_memberships where growth_group_id = v_gc and ended_at is null and person_id not in (c_velho, c_novo);

  -- ficha encerrada: a funcao do app recusa pessoa fora da igreja, por isso update direto (nada e apagado)
  update app.growth_group_memberships set status = 'ended', ended_at = current_date, updated_at = now(),
         end_reason = 'LIDER_DUP_1: ficha duplicada, lideranca passa para a ficha ativa', updated_by = app.current_user_account_id()
   where person_id = c_velho and growth_group_id = v_gc and role_type = 'leader' and ended_at is null;
  perform app.set_growth_group_membership(v_gc, c_novo, 'participant', 'ended', 'LIDER_DUP_1: lider nao e participante do proprio GC');
  perform app.set_growth_group_membership(v_gc, c_novo, 'leader', 'active', 'LIDER_DUP_1: lider do GC na ficha ativa');

  select count(*) into v_n from app.growth_group_memberships where growth_group_id = v_gc and role_type = 'leader' and ended_at is null;
  if v_n <> 1 then raise exception 'C1 falhou: % lideres', v_n; end if;
  select count(*) into v_n from app.growth_group_memberships where person_id = c_novo and ended_at is null and role_type = 'leader' and status = 'active' and growth_group_id = v_gc;
  if v_n <> 1 then raise exception 'C2 falhou: ficha ativa sem lideranca'; end if;
  if exists (select 1 from app.growth_group_memberships where person_id in (c_velho, c_novo) and ended_at is null and role_type = 'participant') then raise exception 'C3 falhou: participacao aberta'; end if;
  if exists (select 1 from app.growth_group_memberships where person_id = c_velho and ended_at is null) then raise exception 'C4 falhou: ficha antiga com vinculo'; end if;
  select count(*) into v_n from app.growth_group_memberships where growth_group_id = v_gc and ended_at is null and person_id not in (c_velho, c_novo);
  if v_n <> v_antes then raise exception 'C5 falhou: outros vinculos mudaram'; end if;
  raise exception 'TESTE LIDER_DUP_1 CONCLUIDO (nada foi gravado): C1 a C5 ok';
end $t$;
