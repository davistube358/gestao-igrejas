-- NOME_REP_1_teste_rollback: aplica o corpo, testa como usuários reais e desfaz tudo.
do $t$
declare d text; t record; k record; u record; v_grupo uuid; v_uid uuid; v_resp uuid; v_gc uuid; v_sem uuid; v_fam uuid; v_n bigint; v_p jsonb; v_r jsonb; v_det text;
  v_nasc date := current_date - 1900;
begin
  -- ===== NOME_REP_1 · corpo: antes de criar pessoa (Kids, ficha de membro e GC), procurar quem já existe na igreja =====
  create or replace function private.v39_pessoas_mesmo_nome(p_church_id uuid, p_nome text, p_nasc date)
   returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'app', 'private'
  as $f$
    select jsonb_agg(x.j order by x.mesma_data desc, x.criada)
      from (select jsonb_build_object('pessoaId', pe.id, 'nome', pe.full_name, 'nascimento', pe.birth_date,
                     'idade', private.v39_kids_age(pe.birth_date),
                     'finalFone', right(private.v39_kids_whatsapp(pe.id), 4),
                     'situacao', cp.status, 'cadastradoEm', pe.created_at::date,
                     'emFamilia', exists (select 1 from app.family_members fm where fm.church_id = p_church_id and fm.person_id = pe.id and fm.status = 'active')) as j,
                   (p_nasc is not null and pe.birth_date = p_nasc) is true as mesma_data, pe.created_at as criada
              from app.people pe
              join app.church_people cp on cp.person_id = pe.id and cp.church_id = p_church_id and cp.ended_at is null and cp.status <> 'closed'
             where pe.status = 'active' and pe.anonymized_at is null
               and private.v32_norm_name(pe.full_name) = private.v32_norm_name(p_nome)
               and (p_nasc is null or pe.birth_date is null or pe.birth_date = p_nasc)
             order by 2 desc, 3
             limit 5) x
  $f$;
  revoke all on function private.v39_pessoas_mesmo_nome(uuid, text, date) from public, anon, authenticated;

  for t in select * from (values
     -- 1) cadastro novo: para e devolve os candidatos, a menos que a tela confirme que é outra pessoa
     ('app.v39_kids_member_save', 'insert into app.people (full_name, preferred_name',
      $b$if coalesce(p->>'confirmaNovaPessoa', '') <> 'true' and private.v39_pessoas_mesmo_nome(p_church_id, v_nome, v_nasc) is not null then
      perform app.raise_domain_error('KIDS_PERSON_DUPLICATE', 'Ja existe pessoa com este nome nesta igreja',
                                     jsonb_build_object('candidatos', private.v39_pessoas_mesmo_nome(p_church_id, v_nome, v_nasc)));
    end if;
    insert into app.people (full_name, preferred_name$b$),
     -- 2) "é esta pessoa": completa o sexo quando está vazio (define a sala)
     ('app.v39_kids_member_save', 'if v_fone is not null and (cp.source = ''kids'' or',
      $b$if nullif(btrim(pe.sex), '') is null and v_np->>'sexo' in ('Masculino','Feminino') then
        update app.people set sex = v_np->>'sexo', updated_by = v_me where id = v_pes returning * into pe;
      end if;
      if v_fone is not null and (cp.source = 'kids' or$b$),
     -- 3) a tela "Adicionar criança" repassa a confirmação
     ('app.v39_kids_child_register', '''pessoaId'', nullif(p->>''criancaId'', ''''), ''pessoa'', p->''crianca''',
      $b$'confirmaNovaPessoa', p->>'confirmaNovaPessoa', 'pessoaId', nullif(p->>'criancaId', ''), 'pessoa', p->'crianca'$b$),
     -- 4) ficha de membro e de GC: a mesma pergunta, depois do bloqueio que já existia (nome + WhatsApp ou nascimento)
     ('app.create_person', 'if v_inviter is not null and not exists',
      $b$if p_payload->>'check_same_name' = 'true' and private.v39_pessoas_mesmo_nome(p_church_id, v_name, v_birth) is not null then
    perform app.raise_domain_error('PERSON_NAME_MATCH', 'Ja existe pessoa com este nome nesta igreja', jsonb_build_object('candidatos',
      (select jsonb_agg(x - 'nascimento' - 'idade') from jsonb_array_elements(private.v39_pessoas_mesmo_nome(p_church_id, v_name, v_birth)) x)));
  end if;
  if v_inviter is not null and not exists$b$),
     ('app.v39_save_person', '''attends_other_church'', v_freq))',
      $b$'attends_other_church', v_freq, 'check_same_name', nullif(coalesce(p_person->>'confirmaNovaPessoa', '') <> 'true', false)))$b$)
  ) x(f, a, b) loop
    d := pg_get_functiondef(t.f::regproc);
    if position('KIDS_PERSON_DUPLICATE' in d) > 0 and t.a like 'insert into%' then raise exception 'NOME_REP_1: já aplicado'; end if;
    if (length(d) - length(replace(d, t.a, ''))) / length(t.a) <> 1 then raise exception 'NOME_REP_1: trecho mudou em %', t.f; end if;
    execute replace(d, t.a, t.b);
  end loop;

  -- ===== testes (tudo desfeito no final) =====
  for k in select distinct fm.church_id, mi.id as ministry_id, ua.id as conta, ua.auth_user_id, mi.max_age_years
             from app.ministries mi
             join app.family_members fm on fm.church_id = mi.church_id
             join app.user_accounts ua on ua.id = fm.created_by_user_account_id
            where mi.kind = 'kids' and mi.status = 'active' and ua.auth_user_id is not null loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', k.auth_user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', k.auth_user_id::text, true);
    begin
      perform private.v39_kids_need(k.church_id, k.ministry_id, 'kids.register');
      v_uid := k.auth_user_id; exit;
    exception when others then null; end;
  end loop;
  if v_uid is null then raise exception 'FALHOU T0: nenhum usuário do Kids'; end if;

  -- responsável de teste, ainda sem família (prova que a parada não deixa família pela metade)
  insert into app.people (full_name, birth_date, created_by, updated_by) values ('Responsavel Teste Kids19', date '1985-01-01', k.conta, k.conta) returning id into v_resp;
  insert into app.church_people (church_id, person_id, status, started_at, created_by, updated_by) values (k.church_id, v_resp, 'active', current_date, k.conta, k.conta);
  insert into app.person_contacts (person_id, contact_type, contact_value, normalized_value, is_primary, created_by, updated_by)
  values (v_resp, 'whatsapp', '11988887777', '11988887777', true, k.conta, k.conta);
  -- criança já cadastrada por outro caminho (GC), sem sexo
  insert into app.people (full_name, birth_date, created_by, updated_by) values ('João  da Silva Kids19', v_nasc, k.conta, k.conta) returning id into v_gc;
  insert into app.church_people (church_id, person_id, status, source, started_at, created_by, updated_by) values (k.church_id, v_gc, 'visiting', 'visita gc', current_date, k.conta, k.conta);

  v_p := jsonb_build_object('ministerioId', k.ministry_id, 'responsavelId', v_resp,
           'crianca', jsonb_build_object('nome', 'joao da silva kids19', 'nascimento', v_nasc, 'sexo', 'Masculino'));

  -- T1: mesmo nome (sem acento, caixa e espaços diferentes) e mesma data → para, devolve o candidato e nada é gravado
  select count(*) into v_n from app.people;
  begin
    perform app.v39_kids_child_register(k.church_id, v_p);
    raise exception 'FALHOU T1: criou duplicado';
  exception when others then
    if sqlerrm <> 'KIDS_PERSON_DUPLICATE' then raise; end if;
    get stacked diagnostics v_det = pg_exception_detail;
  end;
  if (v_det::jsonb #>> '{detail,candidatos,0,pessoaId}') is distinct from v_gc::text then raise exception 'FALHOU T1: candidato errado %', v_det; end if;
  if (select count(*) from app.people) <> v_n then raise exception 'FALHOU T1: gravou pessoa'; end if;
  if exists (select 1 from app.family_members where person_id = v_resp) then raise exception 'FALHOU T1: deixou família pela metade'; end if;

  -- T2: "é esta pessoa" → usa o cadastro existente e completa o sexo
  v_r := app.v39_kids_child_register(k.church_id, v_p || jsonb_build_object('criancaId', v_gc));
  if v_r->>'criancaId' <> v_gc::text or (select count(*) from app.people) <> v_n then raise exception 'FALHOU T2: criou outra pessoa'; end if;
  if (select sex from app.people where id = v_gc) is distinct from 'Masculino' then raise exception 'FALHOU T2: sexo não completado'; end if;

  -- T3: "é outra pessoa" → cria
  v_r := app.v39_kids_child_register(k.church_id, v_p || '{"confirmaNovaPessoa": true}'::jsonb);
  if v_r->>'criancaId' = v_gc::text or (select count(*) from app.people) <> v_n + 1 then raise exception 'FALHOU T3: não criou'; end if;

  -- T4: mesmo nome, outra data de nascimento → cria sem perguntar
  v_r := app.v39_kids_child_register(k.church_id, jsonb_set(v_p, '{crianca,nascimento}', to_jsonb(v_nasc - 40)));
  if (select count(*) from app.people) <> v_n + 2 then raise exception 'FALHOU T4'; end if;

  -- T5: existente sem data de nascimento → pergunta (também pelo caminho direto do vínculo)
  insert into app.people (full_name, created_by, updated_by) values ('Maria Sem Data Kids19', k.conta, k.conta) returning id into v_sem;
  insert into app.church_people (church_id, person_id, status, started_at, created_by, updated_by) values (k.church_id, v_sem, 'active', current_date, k.conta, k.conta);
  select family_id into v_fam from app.family_members where person_id = v_resp and status = 'active' limit 1;
  v_p := jsonb_build_object('ministerioId', k.ministry_id, 'familiaId', v_fam, 'papel', 'crianca',
           'pessoa', jsonb_build_object('nome', 'Maria Sem Data Kids19', 'nascimento', v_nasc, 'sexo', 'Feminino'));
  begin
    perform app.v39_kids_member_save(k.church_id, v_p);
    raise exception 'FALHOU T5: criou duplicado';
  exception when others then if sqlerrm <> 'KIDS_PERSON_DUPLICATE' then raise; end if; end;

  -- T6: pessoa inativada/encerrada ou só de outra igreja não é candidata
  update app.church_people set status = 'closed', ended_at = current_date where person_id = v_sem and church_id = k.church_id;
  if private.v39_pessoas_mesmo_nome(k.church_id, 'Maria Sem Data Kids19', v_nasc) is not null then raise exception 'FALHOU T6: cadastro encerrado'; end if;
  if private.v39_pessoas_mesmo_nome(gen_random_uuid(), 'joao da silva kids19', v_nasc) is not null then raise exception 'FALHOU T6: outra igreja'; end if;
  perform app.v39_kids_member_save(k.church_id, v_p);

  -- T7: usuário comum não chama a busca direto
  if has_function_privilege('authenticated', 'private.v39_pessoas_mesmo_nome(uuid,text,date)', 'execute') then raise exception 'FALHOU T7'; end if;


  -- ===== ficha de membro e de GC (v39_save_person) =====
  v_uid := null;
  for u in select auth_user_id from app.user_accounts where auth_user_id is not null loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.auth_user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', u.auth_user_id::text, true);
    begin
      if app.has_permission('people.create', k.church_id, 'church', k.church_id) and private.v39_visita_livre(k.church_id) then v_uid := u.auth_user_id; exit; end if;
    exception when others then null; end;
  end loop;
  if v_uid is null then raise exception 'FALHOU T8: nenhum usuário com people.create'; end if;
  select id into v_grupo from app.growth_groups where church_id = k.church_id and status = 'active' limit 1;

  insert into app.people (full_name, created_by, updated_by) values ('Carlos Sem Data Kids19', k.conta, k.conta) returning id into v_sem;
  insert into app.church_people (church_id, person_id, status, started_at, created_by, updated_by) values (k.church_id, v_sem, 'active', current_date, k.conta, k.conta);
  v_p := jsonb_strip_nulls(jsonb_build_object('nome', 'carlos sem data kids19', 'nasc', '1990-05-10', 'sexo', 'Masculino', 'gcId', v_grupo));
  select count(*) into v_n from app.people;
  -- T8: nome igual, sem nascimento no cadastro antigo → para; não devolve nascimento; nada gravado
  begin
    perform app.v39_save_person(k.church_id, v_p);
    raise exception 'FALHOU T8: criou duplicado';
  exception when others then
    if sqlerrm <> 'PERSON_NAME_MATCH' then raise; end if;
    get stacked diagnostics v_det = pg_exception_detail;
  end;
  if (v_det::jsonb #>> '{detail,candidatos,0,pessoaId}') is distinct from v_sem::text or (v_det::jsonb #> '{detail,candidatos,0}') ? 'nascimento' then raise exception 'FALHOU T8: retorno %', v_det; end if;
  if (select count(*) from app.people) <> v_n then raise exception 'FALHOU T8: gravou'; end if;
  -- T9: "é outra pessoa" → cria (com GC)
  perform app.v39_save_person(k.church_id, v_p || '{"confirmaNovaPessoa": true}'::jsonb);
  if (select count(*) from app.people) <> v_n + 1 then raise exception 'FALHOU T9'; end if;
  -- T10: o bloqueio antigo (nome + nascimento) continua, mesmo com a confirmação
  begin
    perform app.v39_save_person(k.church_id, v_p || '{"confirmaNovaPessoa": true}'::jsonb);
    raise exception 'FALHOU T10: criou duplicado';
  exception when others then if sqlerrm <> 'PERSON_DUPLICATE' then raise; end if; end;
  -- T11: nascimentos diferentes nos dois → cria sem perguntar
  update app.church_people set status = 'closed', ended_at = current_date where person_id = v_sem and church_id = k.church_id;
  perform app.v39_save_person(k.church_id, v_p || '{"nasc": "1975-01-01"}'::jsonb);
  if (select count(*) from app.people) <> v_n + 2 then raise exception 'FALHOU T11'; end if;

  raise exception 'TESTE NOME_REP_1 CONCLUIDO (nada foi gravado): OK T1-T11';
end $t$;
