-- GAB_5A · O Master passa a poder ter agenda pastoral própria sem o nível Pastor.
-- Só muda app.v39_gab_agenda_save: tira a exigência extra criada na GAB_1. Quem não tem a função "atender" continua barrado,
-- e cada um continua vendo e alterando apenas as próprias anotações e a própria agenda.
do $m$
declare v text := pg_get_functiondef('app.v39_gab_agenda_save(uuid,jsonb)'::regprocedure); n text;
begin
  n := regexp_replace(v, '-- Master passa em toda permiss.*?GAB_PASTOR_REQUIRED.*?end if;', '');
  if n = v then raise exception 'GAB_5A: trecho do nivel Pastor nao encontrado'; end if;
  execute n;
end $m$;
