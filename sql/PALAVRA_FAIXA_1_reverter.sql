-- Reverte PALAVRA_FAIXA_1 (a faixa passa a mostrar so o versiculo).
drop function if exists app.v39_word_list(uuid);
notify pgrst, 'reload schema';
