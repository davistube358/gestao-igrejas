-- NOME_REP_1_reverter: volta os cadastros de pessoa ao comportamento anterior (nenhum dado é alterado).
begin;
do $r$
declare d text; f text;
begin
  foreach f in array array['app.v39_kids_member_save', 'app.v39_kids_child_register', 'app.create_person', 'app.v39_save_person'] loop
    d := pg_get_functiondef(f::regproc);
    d := regexp_replace(d, 'if coalesce\(p->>''confirmaNovaPessoa''.*?end if;\s*(?=insert into app\.people)', '');
    d := regexp_replace(d, 'if nullif\(btrim\(pe\.sex\).*?end if;\s*(?=if v_fone is not null and \(cp\.source)', '');
    d := replace(d, '''confirmaNovaPessoa'', p->>''confirmaNovaPessoa'', ', '');
    d := regexp_replace(d, 'if p_payload->>''check_same_name''.*?end if;\s*(?=if v_inviter is not null and not exists)', '');
    d := replace(d, ', ''check_same_name'', nullif(coalesce(p_person->>''confirmaNovaPessoa'', '''') <> ''true'', false)', '');
    execute d;
  end loop;
  drop function if exists private.v39_pessoas_mesmo_nome(uuid, text, date);
end $r$;
commit;
