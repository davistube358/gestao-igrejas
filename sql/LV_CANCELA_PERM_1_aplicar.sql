-- LV_CANCELA_PERM_1: tirar casa da fila do Lar de Vida exige permissao (depois de LV_LIDER_GC_1)
begin;
insert into private.lvgc1_backup (nome, def)
select 'v39_save_life_home_antes_cancela', pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure)
on conflict (nome) do nothing;

do $m$
declare
  d text := pg_get_functiondef('app.v39_save_life_home(uuid,jsonb)'::regprocedure);
  a text := $a$if v_st = '' then$a$;
begin
  if position('LV_CANCELA_PERM_1' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) <> length(a) then raise exception 'v39_save_life_home mudou: trecho esperado nao encontrado'; end if;
  d := replace(d, a, a || $b$
      /* LV_CANCELA_PERM_1: tirar da fila exige quem pode editar o cadastro, mudar a situacao no GC, o lider da casa, supervisor, pastor ou master.
         Sem permissao, nada muda (sem erro, para o app nao ficar reenviando). */
      if v_j.id is not null and v_j.status in ('waiting_assignment','assigned')
         and not (v_admin or v_lider or app.v39_pode_editar_pessoa(p_church_id, v_pid)
                  or exists (select 1 from app.growth_group_memberships m join app.growth_groups g on g.id = m.growth_group_id
                              where g.church_id = p_church_id and m.person_id = v_pid and m.role_type = 'participant' and m.status = 'active'
                                and m.ended_at is null and private.v39_gc_pode(g.id, 'gcs.manage_memberships'))) then
        return jsonb_build_object('ok', true, 'lvStatus', 'pendente', 'journeyId', v_j.id, 'ignorado', true);
      end if;$b$);
  execute d;
end $m$;
notify pgrst, 'reload schema';
commit;
