-- MURAL_REACAO_1_reverter: volta a lista do mural ao corpo anterior e retira a RPC de reação.
-- A tabela app.wall_reactions fica (nada é apagado); sem a RPC ninguém grava nela.
create or replace function private.v39_mural_list__d5raw(p_church_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'pg_catalog', 'app', 'private'
as $function$
  declare me record;
  begin
    select * into me from private.v39_mural_me(p_church_id);
    if me.account_id is null then perform app.raise_domain_error('PERMISSION_DENIED', 'Sem acesso a esta igreja'); end if;
    return coalesce((select jsonb_agg(x order by x->>'criadoEm' desc) from (
      select jsonb_build_object('id', 'w:' || w.id, 'tipo', 'recado', 'texto', w.body,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', coalesce(w.published_at, w.created_at),
               'meu', w.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or w.created_by_user_account_id = me.account_id, 'oracoes', 0, 'oreiEu', false) x
        from app.wall_posts w left join app.people p on p.id = w.author_person_id
       where w.church_id = p_church_id and w.status = 'published' and w.hidden_at is null and w.cancelled_at is null
         and coalesce(w.published_at, w.created_at) >= now() - interval '15 days'
      union all
      select jsonb_build_object('id', 'p:' || r.id, 'tipo', 'oracao', 'texto', r.request_text,
               'autorNome', coalesce(nullif(btrim(p.full_name), ''), 'Membro'), 'criadoEm', r.created_at,
               'meu', r.created_by_user_account_id = me.account_id,
               'podeApagar', me.gestor or r.created_by_user_account_id = me.account_id,
               'oracoes', (select count(*) from app.prayer_request_intercessions i where i.prayer_request_id = r.id),
               'oreiEu', exists (select 1 from app.prayer_request_intercessions i where i.prayer_request_id = r.id and i.user_account_id = me.account_id)) x
        from app.prayer_requests r left join app.people p on p.id = r.requester_person_id
       where r.church_id = p_church_id and r.status = 'open' and r.visibility = 'church' and r.closed_at is null
         and r.created_at >= now() - interval '15 days'
    ) t), '[]'::jsonb);
  end $function$;

drop function if exists app.v39_mural_react(uuid, text, text);
drop function if exists private.v39_mural_reacoes(text, uuid, uuid);
