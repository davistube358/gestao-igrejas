-- NOME_REP_1_aplicar: pergunta antes de criar pessoa com nome que já existe (rodar o teste antes).
begin;
do $a$
declare d text; t record;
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
end $a$;
commit;
