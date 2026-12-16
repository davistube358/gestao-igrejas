-- Versão pública (repositório aberto): pessoas só por UUID e rótulo.
-- LIMPEZA_VIS_13DEZ · APLICAR (grava de verdade; rodar só depois do teste PASS e com aprovação do Diogo)
-- Cadastros do culto de 13/12/2026 na Viver (diagnóstico de 16/12):
--   * a esposa (rótulo ESPOSA) entrou 3 vezes: DUP_SOBRENOME (só o sobrenome, 19:38) e ESPOSA_2 (toque duplo, 19:48:49);
--     fica ESPOSA (19:48:47). As duplicadas viram 'merged' no cadastro que fica, com o vínculo à igreja encerrado,
--     a presença no culto cancelada, a ligação de família encerrada e a participação no GC encerrada (tudo com motivo).
--     O WhatsApp da DUP_SOBRENOME (telefone da casa) é copiado para o cadastro que fica.
--   * regra VISITA_SEMVISITA_1 (decisão do Diogo 16/12): quem visitou e não aceitou visita não vai a GC.
--     MARIDO e ESPOSA foram direcionados ao GC em 15/12 antes da regra: a participação no GC é encerrada, com motivo.
--     Continuam como visitantes (status 'visiting') e aparecem na lista "Visitou, sem visita".
-- Nada é apagado. Cada passo confere o estado antes e pula o que já estiver feito.
do $t$
declare
  c_teste    constant boolean := false;                                    -- o _teste_rollback usa true
  c_church   constant uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426';      -- Viver Church Matao
  c_diogo    constant uuid := '9c04ce1b-6107-469d-b9d5-16a67858ba1d';      -- auth do Diogo (master)
  c_actor    constant uuid := '59486bd2-df4f-4a29-92ac-f72a3f307d4f';      -- user_account do Diogo
  c_marido   constant uuid := 'fc4bc431-b170-4795-b637-33478db7a897';
  c_keep     constant uuid := '154fbc7c-debf-4c2c-b764-65ae9ab5bafe';      -- ESPOSA (fica)
  c_dups     constant uuid[] := array['5dfb8f64-5002-4d62-ac0f-f738f4c47e3a',  -- DUP_SOBRENOME
                                      'ce9d9154-71d7-4e8d-a7f7-dbe9f8ea7a30']; -- ESPOSA_2
  c_motivo_dup constant text := 'LIMPEZA_VIS_13DEZ: cadastro duplicado da mesma pessoa (13/12); juntado no cadastro que fica';
  c_motivo_gc  constant text := 'VISITA_SEMVISITA_1: visitou e nao aceitou visita; nao vai a GC (decisao do Diogo 16/12)';
  v_dup uuid; v_c record; v_m record; v_log text := ''; v_n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', c_diogo, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', c_diogo::text, true);
  if app.current_user_account_id() is distinct from c_actor then raise exception 'LIMPEZA: usuario simulado nao e o Diogo'; end if;
  if (select status from app.people where id = c_keep) <> 'active' then raise exception 'LIMPEZA: cadastro que fica nao esta ativo'; end if;

  /* 1) duplicadas */
  foreach v_dup in array c_dups loop
    if (select status from app.people where id = v_dup) = 'merged' then v_log := v_log || ' 1:' || left(v_dup::text, 8) || ':ja'; continue; end if;
    if exists (select 1 from app.user_accounts where person_id = v_dup) or (select cpf from app.people where id = v_dup) is not null then
      raise exception 'LIMPEZA: % tem conta ou CPF; revisar', v_dup; end if;
    -- contatos para o cadastro que fica
    for v_c in select * from app.person_contacts pc where pc.person_id = v_dup and pc.valid_until is null loop
      if not exists (select 1 from app.person_contacts x where x.person_id = c_keep and x.contact_type = v_c.contact_type
                        and x.normalized_value is not distinct from v_c.normalized_value and x.valid_until is null) then
        insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary, created_by, updated_by)
        values (c_keep, v_c.contact_type, v_c.contact_value, v_c.normalized_value,
                not exists (select 1 from app.person_contacts y where y.person_id = c_keep and y.contact_type = v_c.contact_type
                              and y.is_primary and y.valid_until is null), c_actor, c_actor);
      end if;
    end loop;
    -- GC
    for v_m in select m.growth_group_id from app.growth_group_memberships m
                where m.person_id = v_dup and m.role_type = 'participant' and m.ended_at is null loop
      perform app.set_growth_group_membership(v_m.growth_group_id, v_dup, 'participant', 'ended', c_motivo_dup);
    end loop;
    -- presença no culto (a do cadastro que fica continua)
    update app.church_event_participants set registration_status = 'cancelled'
     where person_id = v_dup and registration_status <> 'cancelled';
    -- família
    update app.family_members set status = 'ended', ended_at = now(), end_reason = c_motivo_dup,
           updated_at = now(), updated_by_user_account_id = c_actor
     where person_id = v_dup and status = 'active';
    -- vínculo com a igreja
    update app.church_people set status = 'closed', ended_at = current_date, end_reason = c_motivo_dup, updated_by = c_actor, updated_at = now()
     where church_id = c_church and person_id = v_dup and ended_at is null;
    -- pessoa
    update app.people set status = 'merged', merged_into_person_id = c_keep, merged_at = now(),
           merged_by_user_account_id = c_actor, updated_by = c_actor, updated_at = now() where id = v_dup;
    v_log := v_log || ' 1:' || left(v_dup::text, 8) || ':ok';
  end loop;

  /* 2) regra nova: MARIDO e ESPOSA saem do GC (continuam visitantes) */
  v_n := 0;
  for v_m in select m.growth_group_id, m.person_id from app.growth_group_memberships m
              where m.person_id in (c_marido, c_keep) and m.role_type = 'participant' and m.ended_at is null loop
    perform app.set_growth_group_membership(v_m.growth_group_id, v_m.person_id, 'participant', 'ended', c_motivo_gc);
    v_n := v_n + 1;
  end loop;
  v_log := v_log || ' 2:' || v_n || ' encerrada(s)';

  /* ===== conferências ===== */
  if (select count(*) from app.people where id = any(c_dups) and status = 'merged' and merged_into_person_id = c_keep) <> 2 then raise exception 'C1 falhou: duplicadas nao juntadas'; end if;
  if exists (select 1 from app.church_people where person_id = any(c_dups) and ended_at is null) then raise exception 'C1 falhou: vinculo da duplicada aberto'; end if;
  if exists (select 1 from app.family_members where person_id = any(c_dups) and status = 'active') then raise exception 'C1 falhou: familia da duplicada ativa'; end if;
  if exists (select 1 from app.growth_group_memberships where (person_id in (c_marido, c_keep) or person_id = any(c_dups))
              and ended_at is null and role_type = 'participant') then raise exception 'C2 falhou: ainda participa de GC'; end if;
  if not exists (select 1 from app.person_contacts where person_id = c_keep and valid_until is null and contact_type = 'whatsapp') then raise exception 'C3 falhou: cadastro que fica sem WhatsApp'; end if;
  if (select status from app.church_people where church_id = c_church and person_id = c_keep and ended_at is null) <> 'visiting'
     or (select status from app.church_people where church_id = c_church and person_id = c_marido and ended_at is null) <> 'visiting' then raise exception 'C4 falhou: casal deixou de ser visitante'; end if;
  if (select count(*) from app.family_members where person_id in (c_marido, c_keep) and status = 'active') <> 2 then raise exception 'C5 falhou: familia do casal mudou'; end if;
  if (select count(*) from app.church_event_participants where person_id in (c_marido, c_keep) and registration_status <> 'cancelled' and attendance_status = 'present') <> 2 then raise exception 'C6 falhou: presenca do casal no culto mudou'; end if;
  v_log := v_log || ' conferencias ok';

  if c_teste then raise exception 'TESTE LIMPEZA_VIS_13DEZ CONCLUIDO (nada foi gravado):%', v_log; end if;
  raise notice 'LIMPEZA_VIS_13DEZ aplicada:%', v_log;
end $t$;
