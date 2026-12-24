-- JA_MEMBRO_1 · TESTE COM ROLLBACK (nao grava nada: o raise final desfaz tudo)
-- Igreja Viver: conta com people.create consulta uma pessoa com telefone; a marca gc_only e alternada so dentro da transacao.
do $t$
declare
  v_def text; v_ch uuid := '51ee3c29-8b22-4492-a2ee-b3d7969f5426'; v_auth uuid := 'ce6039d0-f495-4246-a2a0-7bcfdfb63f52';
  v_p uuid; v_nome text; v_fone text; r0 jsonb; r1 jsonb; r2 jsonb; i0 jsonb; i1 jsonb; i2 jsonb; v_erro text;
begin
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure) <> '628a0bfc4c33802ea8db983ed21edacd' then
    raise exception 'JA_MEMBRO_1: a funcao mudou desde a analise (ou ja foi aplicado); refazer o teste';
  end if;

  select p.id, p.full_name, pc.normalized_value into v_p, v_nome, v_fone
    from app.church_people cp join app.people p on p.id = cp.person_id and p.status not in ('merged','restricted')
    join app.person_contacts pc on pc.person_id = p.id and pc.contact_type in ('whatsapp','phone') and pc.valid_until is null
   where cp.church_id = v_ch and cp.ended_at is null and cp.status <> 'closed' and not cp.gc_only limit 1;
  if v_p is null then raise exception 'sem pessoa de teste'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_auth, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_auth::text, true);

  set local role authenticated; r0 := app.v39_checar_pessoa_cadastro(v_ch, v_nome, v_fone, null); reset role;
  select x into i0 from jsonb_array_elements(r0->'itens') x where x->>'id' = v_p::text;
  if i0 is null or i0 ? 'soGC' then raise exception 'T0: antes, item ausente ou ja com soGC'; end if;

  v_def := replace(pg_get_functiondef('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure), E'\r', '');
  if (length(v_def) - length(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$, ''))) <> length($a$select p.id, p.full_name, p.preferred_name, f.fone
$a$) or (length(v_def) - length(replace(v_def, $a$'mesmoFone', c.fone is not null,$a$, ''))) <> length($a$'mesmoFone', c.fone is not null,$a$) then
    raise exception 'JA_MEMBRO_1: trecho esperado nao encontrado exatamente uma vez';
  end if;
  execute replace(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$), $a$'mesmoFone', c.fone is not null,$a$, $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$);

  set local role authenticated; r1 := app.v39_checar_pessoa_cadastro(v_ch, v_nome, v_fone, null); reset role;
  select x into i1 from jsonb_array_elements(r1->'itens') x where x->>'id' = v_p::text;
  if (i1->>'soGC') is distinct from 'false' or (i1 - 'soGC') <> i0 then raise exception 'T1: soGC false / demais campos'; end if;

  update app.church_people set gc_only = true where church_id = v_ch and person_id = v_p and ended_at is null;
  set local role authenticated; r2 := app.v39_checar_pessoa_cadastro(v_ch, v_nome, v_fone, null); reset role;
  select x into i2 from jsonb_array_elements(r2->'itens') x where x->>'id' = v_p::text;
  if (i2->>'soGC') is distinct from 'true' then raise exception 'T2: soGC true'; end if;

  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  begin set local role authenticated; perform app.v39_checar_pessoa_cadastro(v_ch, v_nome, v_fone, null); v_erro := null;
  exception when others then v_erro := sqlerrm; end; reset role;
  if v_erro is null then raise exception 'T3: sem login deveria recusar'; end if;
  if has_function_privilege('anon', 'app.v39_checar_pessoa_cadastro(uuid,text,text,text)', 'execute') then raise exception 'T4: anon com execute'; end if;

  v_def := replace(pg_get_functiondef('app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure), E'\r', '');
  if (length(v_def) - length(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$, ''))) <> length($a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$) or (length(v_def) - length(replace(v_def, $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$, ''))) <> length($a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$) then
    raise exception 'JA_MEMBRO_1: trecho esperado nao encontrado exatamente uma vez';
  end if;
  execute replace(replace(v_def, $a$select p.id, p.full_name, p.preferred_name, f.fone, cp.gc_only /* JA_MEMBRO_1 */
$a$, $a$select p.id, p.full_name, p.preferred_name, f.fone
$a$), $a$'soGC', coalesce(c.gc_only, false), 'mesmoFone', c.fone is not null,$a$, $a$'mesmoFone', c.fone is not null,$a$);
  if (select md5(replace(prosrc, E'\r', '')) from pg_proc where oid = 'app.v39_checar_pessoa_cadastro(uuid,text,text,text)'::regprocedure) <> '628a0bfc4c33802ea8db983ed21edacd' then raise exception 'T5: reverter'; end if;

  raise exception 'TESTE JA_MEMBRO_1 CONCLUIDO (nada foi gravado): T0 a T5 ok';
end $t$;
