"""Monta docs/tutorial/gc/_previa.html: o app REAL (app/index.html inteiro) com o Supabase trocado por um banco
simulado (mock.js) e pessoas fictícias. Nenhum servidor é chamado. Uso: python docs/tutorial/gc/previa.py
"""
import pathlib
import re

AQUI = pathlib.Path(__file__).resolve().parent
idx = (AQUI.parents[2] / "app" / "index.html").read_text(encoding="utf-8")
idx, n = re.subn(r'<script src="https://cdn\.jsdelivr\.net/npm/@supabase[^"]*"[^>]*></script>',
                 '<script src="/docs/tutorial/gc/mock.js"></script>', idx)
assert n == 1, "script do Supabase não encontrado"
idx = re.sub(r'<script src="\./publico_porta\.js[^"]*"[^>]*></script>', "", idx)
# o app só abre no endereço oficial: cópia do app.js sem essa trava, só para a prévia
js = (AQUI.parents[2] / "app" / "app.js").read_text(encoding="utf-8")
alvo = "if (EXIGE_HOSPEDADO && !MODO_SCRIPT && !pwaOrigemOk())"
assert js.count(alvo) == 1
(AQUI / "_app.js").write_text(js.replace(alvo, "if (false)"), encoding="utf-8")
idx, n = re.subn(r'<script src="\./app\.js[^"]*"', '<script src="/docs/tutorial/gc/_app.js"', idx)
assert n == 1, "app.js não encontrado"
idx = idx.replace("<head>", '<head><base href="/app/">', 1)
(AQUI / "_previa.html").write_text(idx, encoding="utf-8")
print("ok", len(idx))
