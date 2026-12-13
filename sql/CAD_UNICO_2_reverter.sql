-- =====================================================================
-- CAD_UNICO_2 · REVERTER — desfaz o CAD_UNICO_2 sem apagar registro.
--   * Volta o v39_save_person, v39_gc_route_pending, v39_gc_routing_recalc e v39_gc_routing_list ao que eram.
--   * Quem está aguardando o líder (fila 'lider') vai para o fluxo normal (supervisor/pastor), com nota.
--   * Tira as funções novas (lista de compatíveis, informado, lista e decisão do líder).
--   * MANTÉM as colunas declared_growth_group_id/declared_by e a fila 'lider' no check: são histórico.
-- =====================================================================
create or replace function pg_temp.cu2r_troca(p_fn regprocedure, p_anc text, p_new text) returns text
language plpgsql as $tr$
declare d text; n int;
begin
  d := pg_get_functiondef(p_fn);
  n := (length(d) - length(replace(d, p_anc, ''))) / length(p_anc);
  if n = 0 then return p_fn::text || ': já estava sem CAD_UNICO_2'; end if;
  if n <> 1 then raise exception 'CAD_UNICO_2 reverter: trecho de % encontrado % vezes', p_fn, n; end if;
  execute replace(d, p_anc, p_new);
  return p_fn::text || ': revertido';
end $tr$;

create or replace function pg_temp.cu2_reverter() returns text language plpgsql as $r$
declare v_out text := ''; c record;
begin
  for c in select id, church_id, person_id from app.person_gc_routing where status = 'pending' and queue = 'lider' loop
    update app.person_gc_routing set status = 'rerouted', decided_at = now(), decision_note = 'CAD_UNICO_2 revertido' where id = c.id;
    perform private.v39_gc_route_open(c.church_id, c.person_id, null, 'CAD_UNICO_2 revertido');
  end loop;

  v_out := v_out || pg_temp.cu2r_troca('app.v39_save_person(uuid,jsonb)'::regprocedure,
    $a$ perform private.v39_gc_informado(p_church_id, v_id, p_person); /* CAD_UNICO_2 */$a$, '') || '; ';
  v_out := v_out || pg_temp.cu2r_troca('private.v39_gc_routing_recalc(uuid,uuid,uuid)'::regprocedure,
    $a$ or r.declared_growth_group_id is not null /* CAD_UNICO_2 */$a$, '') || '; ';
  v_out := v_out || pg_temp.cu2r_troca('app.v39_gc_routing_list(uuid)'::regprocedure,
    $a$ 'comLider', (r.queue = 'lider'), 'gcInformadoId', r.declared_growth_group_id, /* CAD_UNICO_2 */$a$, '') || '; ';
  v_out := v_out || pg_temp.cu2r_troca('app.v39_gc_route_pending(uuid)'::regprocedure,
    $a$  /* CAD_UNICO_2: informado no cadastro e sem resposta do líder em 7 dias vai ao supervisor */
  for c in select r.id, r.person_id, g.name as gc from app.person_gc_routing r join app.growth_groups g on g.id = r.declared_growth_group_id
            where r.church_id = p_church_id and r.status = 'pending' and r.queue = 'lider' and r.created_at < now() - interval '7 days' loop
    update app.person_gc_routing set status = 'rerouted', decided_at = now(), decided_by = v_actor, decision_note = 'Sem resposta do líder em 7 dias' where id = c.id;
    perform private.v39_gc_route_open(p_church_id, c.person_id, v_actor, left('Informado no cadastro: ' || c.gc || ' · líder não respondeu em 7 dias', 300));
  end loop;
$a$, '') || '; ';

  drop function if exists app.v39_gc_informado_decidir(uuid, uuid, boolean, text);
  drop function if exists app.v39_gc_informados(uuid);
  drop function if exists private.v39_gc_informado(uuid, uuid, jsonb);
  drop function if exists app.v39_gc_compativeis(uuid, text, date, text, text);
  drop function if exists private.v39_gc_compat(app.growth_groups, text, int, boolean);
  drop function if exists private.v39_gc_perfil_dados(uuid, text, int);
  return v_out || 'funções novas retiradas';
end $r$;

select pg_temp.cu2_reverter() as resultado;
