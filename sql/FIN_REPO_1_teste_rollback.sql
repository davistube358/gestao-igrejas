-- TESTE FIN_REPO_1: aplica e confere dentro de uma transacao desfeita pelo erro final (nada e gravado).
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

do $t$
declare v_demo uuid := 'dec0de00-0000-4000-8000-000000000001'; v_me uuid; v_nova uuid; v_file uuid; v_code text; v_n int; v_antes int;
begin
  if (select count(*) from app.file_repositories where church_id = v_demo) <> 2 then raise exception 'T1 falhou: Demo sem os 2 repositorios'; end if;
  if exists (select 1 from app.churches c where (select count(*) from app.file_repositories r where r.church_id = c.id and r.code in ('financial-receipts-primary','person-photos-primary')) <> 2) then raise exception 'T2 falhou: igreja sem repositorio'; end if;
  select count(*) into v_antes from app.file_repositories;
  perform private.v39_church_default_repos(v_demo);
  if (select count(*) from app.file_repositories) <> v_antes then raise exception 'T3 falhou: duplicou'; end if;
  insert into app.churches (name, slug) values ('Teste FIN_REPO', 'teste-fin-repo-' || substr(md5(random()::text), 1, 8)) returning id into v_nova;
  if (select count(*) from app.file_repositories where church_id = v_nova) <> 2 then raise exception 'T4 falhou: igreja nova sem repositorio'; end if;
  select user_account_id into v_me from app.church_user_access where church_id = v_demo limit 1;
  v_file := private.v39_fin_official_file(v_demo, 'teste.pdf', 'application/pdf', 'pdf', 100, v_demo::text || '/teste-fin-repo.pdf', v_me);
  select r.code into v_code from app.files f join app.file_repositories r on r.id = f.repository_id where f.id = v_file;
  if v_code is distinct from 'financial-receipts-primary' then raise exception 'T5 falhou: repositorio %', v_code; end if;
  if has_function_privilege('authenticated', 'private.v39_church_default_repos(uuid)', 'execute') then raise exception 'T6 falhou: exposta'; end if;
  raise exception 'TESTE FIN_REPO_1 CONCLUIDO (nada foi gravado): T1 a T6 OK';
end $t$;

rollback;
