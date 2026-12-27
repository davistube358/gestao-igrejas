"""Monta docs/tutorial/kids/_previa.html: a casca real do app (app/index.html) com os módulos reais do
Kids/Ministérios/Escala e um banco simulado (mock.js) com dados fictícios da Igreja Demonstração.
Nenhum servidor é chamado. Uso: python docs/tutorial/kids/previa.py
"""
import pathlib
import re

AQUI = pathlib.Path(__file__).resolve().parent
RAIZ = AQUI.parents[2]
idx = (RAIZ / "app" / "index.html").read_text(encoding="utf-8")
app = (RAIZ / "app" / "app.js").read_text(encoding="utf-8").split("\n")

css = "".join(re.findall(r'<link rel="stylesheet" href="(?:\.\./design/|\./login)[^>]+>', idx))
css = css.replace('href="../design/', 'href="/design/').replace('href="./', 'href="/app/')
fontes = "".join(re.findall(r'<link[^>]+fonts\.googleapis\.com/css[^>]+>', idx))

shell = idx[idx.index('<section id="s-app"'):]
shell = shell[: shell.index("</section>") + len("</section>")].replace('class="hide"', "", 1)


def trecho(inicio: str, fim: str) -> str:
    a = next(i for i, l in enumerate(app) if l.startswith(inicio))
    b = next(i for i, l in enumerate(app) if i > a and l.startswith(fim))
    return "\n".join(app[a:b])


helpers = "\n".join([
    trecho("function gBadgeCls", "window.gBadgeCls"),
    trecho("var toastT;", "function carregando("),
])

# mesma ordem do app/index.html; sem o min_inicio a aba "Início" do ministério não aparece
mods = ["app_v39_campos.js", "app_v39_ministerios.js", "app_v39_vaquinha.js", "app_v39_min_escala.js",
        "app_v39_min_inicio.js", "app_v39_evento.js", "app_v39_kids.js", "app_v39_esc_auto.js", "app_v39_escala.js"]
# cópia da prévia do módulo Início com "limpar": o app guarda os dados por 60 s e a prévia troca de pessoa na hora
mini = (RAIZ / "app" / "app_v39_min_inicio.js").read_text(encoding="utf-8")
alvo = "window.G2_MINI = { versao: VERSAO, tela: tela };"
assert alvo in mini
(AQUI / "_mini.js").write_text(mini.replace(alvo, "window.G2_MINI = { versao: VERSAO, tela: tela, limpar: function () { S.home = {}; S.quando = {}; S.aberto = {}; } };"), encoding="utf-8")
scripts = "".join(f'<script src="{"_mini.js" if m == "app_v39_min_inicio.js" else "/app/" + m}"></script>' for m in mods)

html = f"""<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">{fontes}{css}
<style>#toast{{display:none}}</style></head><body>
<div id="toast" role="status"></div>
{shell}
<div class="modal" id="modal"><div class="sheet" id="modal-sheet" role="dialog" aria-modal="true"></div></div>
<script>
var $=function(i){{return document.getElementById(i)}};
function esc(s){{return String(s==null?'':s).replace(/[&<>"']/g,function(c){{return{{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}}[c]}})}}
function pri(n){{return String(n||'').trim().split(/\\s+/)[0]||''}}
{helpers}
window.gMsg=gMsg;window.gConfirmar=gConfirmar;window.gPerguntar=gPerguntar;
</script>
<script src="mock.js"></script>
{scripts}
<script src="boot.js"></script>
</body></html>"""
(AQUI / "_previa.html").write_text(html, encoding="utf-8")
print("ok", len(html))
