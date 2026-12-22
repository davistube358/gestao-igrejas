-- FIN_REPO_1: toda igreja nasce com repositorio de comprovantes e de fotos (sem eles nao se paga despesa: FIN_EVIDENCE_SETUP).
-- Rodar o _teste_rollback antes.
begin;

create or replace function private.v39_church_default_repos(p_church uuid)
returns void language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  insert into app.file_repositories (church_id, code, name, provider, repository_role, storage_reference, base_path, is_private, accepts_new_uploads)
  select p_church, x.code, x.name, 'supabase_storage', 'primary', x.ref, x.base, true, true
    from (values ('financial-receipts-primary', 'Comprovantes Financeiros - Primario', 'financial-receipts', 'financial-receipts'),
                 ('person-photos-primary', 'Fotos de pessoas', 'person-photos', null::text)) as x(code, name, ref, base)
   where not exists (select 1 from app.file_repositories r where r.church_id = p_church and r.code = x.code);
end $f$;

create or replace function private.v39_church_default_repos_trg()
returns trigger language plpgsql security definer set search_path to 'pg_catalog', 'app' as $f$
begin
  perform private.v39_church_default_repos(new.id);
  return new;
end $f$;

revoke all on function private.v39_church_default_repos(uuid) from public, anon, authenticated;
revoke all on function private.v39_church_default_repos_trg() from public, anon, authenticated;

drop trigger if exists churches_default_repos on app.churches;
create trigger churches_default_repos after insert on app.churches
  for each row execute function private.v39_church_default_repos_trg();

-- igrejas que já existem
select private.v39_church_default_repos(c.id) from app.churches c;

-- o comprovante vai primeiro para o repositório financeiro (antes podia cair no de fotos)
do $m$
declare v_def text; v_novo text;
begin
  v_def := pg_get_functiondef('private.v39_fin_official_file(uuid,text,text,text,bigint,text,uuid)'::regprocedure);
  if v_def like '%financial-receipts-primary%' then return; end if;
  v_novo := replace(v_def, 'order by case when', 'order by case when fr.code = ''financial-receipts-primary'' then 0 else 1 end, case when');
  if v_novo = v_def then raise exception 'FIN_REPO_1: trecho nao encontrado em v39_fin_official_file'; end if;
  execute v_novo;
end $m$;

commit;
