-- PERFIS_FIM_C_reverter (04/12/2026): desfaz a PERFIS_FIM_C (reativa "Líder de ministério" e tira a anotação da descrição).
-- Rodar antes de qualquer reverter da PERFIS_FIM_B.

begin;

do $r$
begin
  if not exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and not is_active
                  and description like '%[Inativado na PERFIS_FIM_C%') then
    raise exception 'PERFIS_FIM_C não está aplicado';
  end if;
  update app.access_profiles set is_active = true,
         description = nullif(replace(description, ' [Inativado na PERFIS_FIM_C (04/12/2026): quem manda no ministério é o líder/auxiliar do cadastro e a equipe.]', ''), '')
   where church_id is null and code = 'ministry_leader';
end $r$;

commit;

-- VERIFICACAO (deve dar true)
select exists (select 1 from app.access_profiles where church_id is null and code = 'ministry_leader' and is_active
                and description not like '%PERFIS_FIM_C%') as lider_ministerio_ativo;
