# Gera as imagens do 2Gather Kids (app/kids/img e app/kids/icons) a partir das artes oficiais.
# Uso: python scripts/gera-kids-artes.py <pasta das artes (docs/privado/kids-marca)>
import os, sys
from PIL import Image, ImageDraw, ImageChops, ImageFilter

AQUI = os.path.dirname(os.path.abspath(__file__))

def atalho():
    """Cartão "Kids" do Início, a partir de docs/privado/kids/icone-kids-nome.jpg; fundo igualado a --g-kids-coral."""
    im = Image.open(os.path.join(AQUI, '..', 'docs', 'privado', 'kids', 'icone-kids-nome.jpg')).convert('RGB')
    coral = (255, 129, 104)  # ds-exception: valor de --g-kids-coral dentro da imagem
    dif = ImageChops.difference(im, Image.new('RGB', im.size, im.getpixel((5, 5)))).convert('L')
    im.paste(coral, (0, 0), dif.point(lambda v: 255 if v <= 12 else 0))
    e, t, d, b = dif.point(lambda v: 255 if v > 30 else 0).getbbox()
    h = round((b - t) * 1.12); w = round(h * 0.75); cx, cy = (e + d) // 2, (t + b) // 2
    q = Image.new('RGB', (w, h), coral); q.paste(im, (w // 2 - cx, h // 2 - cy))
    destino = os.path.join(AQUI, '..', 'app', 'kids', 'img')
    os.makedirs(destino, exist_ok=True)
    q.resize((288, 384), Image.LANCZOS).save(os.path.join(destino, 'atalho-kids.webp'), 'WEBP', lossless=True, method=6)

def carregando():
    """Mascote do carregando do Kids: recorte do "Carregando" de docs/privado/kids/expressoes.jpg, sem os pontos (animados no CSS)."""
    exp = Image.open(os.path.join(AQUI, '..', 'docs', 'privado', 'kids', 'expressoes.jpg')).convert('RGB')
    w, h = exp.size
    rec = exp.crop((round(w * .150), round(h * .595), round(w * .310), round(h * .868)))
    mask = rec.copy(); chave = (255, 0, 255)  # ds-exception: cor-chave só para recortar o fundo
    for p in [(0, 0), (rec.width - 1, 0), (0, rec.height - 1), (rec.width - 1, rec.height - 1)]:
        if mask.getpixel(p) != chave: ImageDraw.floodfill(mask, p, chave, thresh=28)
    a = Image.new('L', rec.size, 255)
    a.putdata([0 if mask.getpixel((x, y)) == chave else 255 for y in range(rec.height) for x in range(rec.width)])
    a = a.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.6))
    px, resto = a.load(), {(x, y) for x in range(rec.width) for y in range(rec.height) if a.getpixel((x, y))}
    while resto:   # apaga pedaços soltos pequenos (sobra dos pontos da folha de expressões)
        ilha, fila = [], [resto.pop()]
        while fila:
            x, y = fila.pop(); ilha.append((x, y))
            for v in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if v in resto: resto.remove(v); fila.append(v)
        if len(ilha) < 400:
            for x, y in ilha: px[x, y] = 0
    out = rec.convert('RGBA'); out.putalpha(a)
    out = out.crop(a.point(lambda v: 255 if v > 8 else 0).getbbox())
    out.save(os.path.join(AQUI, '..', 'app', 'kids', 'img', 'carregando.webp'), 'WEBP', quality=92, method=6)

def enfeites(arte):
    """Cada nuvem, estrela e ponto da arte, inteiro (componente solto), sem a marca nem os pontos do meio: [(imagem, cx, cy)]."""
    a = arte.getchannel('A'); w, h = a.size; px = a.load()
    visto, fora = bytearray(w * h), []
    for y0 in range(h):
        for x0 in range(w):
            if visto[y0 * w + x0] or px[x0, y0] < 40: continue
            fila, ilha = [(x0, y0)], []; visto[y0 * w + x0] = 1
            while fila:
                x, y = fila.pop(); ilha.append((x, y))
                for i, j in ((x + 3, y), (x - 3, y), (x, y + 3), (x, y - 3), (x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= i < w and 0 <= j < h and not visto[j * w + i] and px[i, j] >= 40: visto[j * w + i] = 1; fila.append((i, j))
            xs, ys = [p[0] for p in ilha], [p[1] for p in ilha]
            cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
            if len(ilha) < 12 or (440 < cx < 905 and 190 < cy < 700): continue
            mask = Image.new('L', (w, h), 0); m = mask.load()
            for x, y in ilha: m[x, y] = 255
            caixa = (max(0, min(xs) - 2), max(0, min(ys) - 2), min(w, max(xs) + 3), min(h, max(ys) + 3))
            p = arte.crop(caixa); p.putalpha(ImageChops.multiply(p.getchannel('A'), mask.filter(ImageFilter.MaxFilter(3)).crop(caixa)))
            fora.append((p, cx, cy))
    return fora

def aberturas():
    """Splash e fundo do login (deitado e em pé), marca solta e topo do cadastro, das artes
    docs/privado/kids/splash-{coral,lavanda}.jpg (1344x756). O fundo da arte é trocado pela cor do token, para não aparecer emenda."""
    pasta = os.path.join(AQUI, '..', 'app', 'kids', 'img')
    for cor, tok in [('coral', (255, 129, 104)), ('lavanda', (203, 196, 235))]:   # ds-exception: valores de --g-kids-coral e --g-kids-lavanda dentro da imagem
        s = Image.open(os.path.join(AQUI, '..', 'docs', 'privado', 'kids', 'splash-%s.jpg' % cor)).convert('RGB')
        dif = ImageChops.difference(s, Image.new('RGB', s.size, s.getpixel((5, 5)))).convert('L')
        arte = s.convert('RGBA'); arte.putalpha(dif.point(lambda v: 0 if v < 7 else min(255, v * 9)))
        soltos = enfeites(arte)
        meio, pontos = arte.crop((495, 200, 850, 545)), arte.crop((615, 660, 730, 688))
        def por(base, p, escala, cx, cy):
            p = p.resize((round(p.width * escala), round(p.height * escala)), Image.LANCZOS)
            base.paste(p, (round(cx - p.width / 2), round(cy - p.height / 2)), p)
        def tela(w, h): return Image.new('RGB', (w, h), tok)
        def lados(base, escala, faixa, ky, recuo=0):   # os enfeites de cada lado, apertados numa faixa junto da borda
            for p, cx, cy in soltos:
                x = recuo + cx / 360 * faixa if cx < 672 else base.width - recuo - (1344 - cx) / 360 * faixa
                por(base, p, escala, x, cy * ky)
        def salvar(im, n): im.save(os.path.join(pasta, n), 'WEBP', quality=88, method=6)
        inteira = tela(1344, 756); inteira.paste(arte, (0, 0), arte); salvar(inteira, 'abertura-%s-largo.webp' % cor)
        fundo = tela(1344, 756)
        for p, cx, cy in soltos: por(fundo, p, 1, cx, cy)
        salvar(fundo, 'fundo-%s-largo.webp' % cor)
        emPe = tela(864, 1536); lados(emPe, 1.05, 270, 1536 / 756); # no login em pé a marca ocupa o meio e o 'cover' corta as bordas: os enfeites ficam numa faixa estreita, um pouco para dentro
        estreito = tela(864, 1536); lados(estreito, .9, 85, 1536 / 756, 75); salvar(estreito, 'fundo-%s.webp' % cor)
        por(emPe, meio, 1.75, 432, 720); por(emPe, pontos, 1.75, 432, 1385); salvar(emPe, 'abertura-%s.webp' % cor)
        salvar(meio, 'marca-%s.webp' % cor)
        topo = tela(864, 520); lados(topo, .6, 215, 520 / 756); por(topo, meio, 1.4, 432, 262); salvar(topo, 'topo-%s.webp' % cor)

atalho()
carregando()
aberturas()
if len(sys.argv) < 2: sys.exit(0)   # sem a pasta das artes: gera só o atalho, o carregando e a abertura

ORIG = sys.argv[1]
RAIZ = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'app', 'kids')
IMG, ICO = os.path.join(RAIZ, 'img'), os.path.join(RAIZ, 'icons')
os.makedirs(IMG, exist_ok=True); os.makedirs(ICO, exist_ok=True)

def abrir(n): return Image.open(os.path.join(ORIG, n)).convert('RGB')
def webp(im, n, q=86): im.save(os.path.join(IMG, n), 'WEBP', quality=q, method=6)

def sem_fundo(im):
    """Fundo branco (de fora e de dentro das letras) vira transparente."""
    r, g, b = im.split()
    mn = ImageChops.darker(ImageChops.darker(r, g), b)
    m = mn.point(lambda v: 255 if v >= 238 else 0)
    w, h = m.size
    for p in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if m.getpixel(p) == 255: ImageDraw.floodfill(m, p, 128)
    px, pm = m.load(), mn.load()
    for y in range(h):
        for x in range(w):
            if px[x, y] != 255: continue
            ImageDraw.floodfill(m, (x, y), 64)
            box = m.point(lambda v: 255 if v == 64 else 0).getbbox()
            reg = [(i, j) for j in range(box[1], box[3]) for i in range(box[0], box[2]) if px[i, j] == 64]
            vazado = len(reg) > 60 and sum(pm[i, j] for i, j in reg) / len(reg) >= 249
            for i, j in reg: px[i, j] = 128 if vazado else 32
    a = m.point(lambda v: 0 if v == 128 else 255).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.6))
    out = im.convert('RGBA'); out.putalpha(a)
    return out.crop(a.point(lambda v: 255 if v > 8 else 0).getbbox())

# logos oficiais, sem o fundo branco
hor = sem_fundo(abrir('logo-horizontal.jpg')); hor.thumbnail((900, 300)); webp(hor, 'logo-horizontal.webp', 90)
ver = sem_fundo(abrir('logo-vertical.jpg')); ver.thumbnail((500, 640)); webp(ver, 'logo-vertical.webp', 90)

# ícones: a versão CORAL de icones-app.jpg (e a lavanda como alternativa), fundo sólido sem cantos brancos
folha = abrir('icones-app.jpg')
def quadrado(metade):
    x0 = 0 if metade == 0 else folha.width // 2
    meia = folha.crop((x0, 0, x0 + folha.width // 2, folha.height))
    dif = ImageChops.difference(meia, Image.new('RGB', meia.size, (255, 255, 255))).convert('L').point(lambda v: 255 if v > 30 else 0)
    q = meia.crop(dif.getbbox())
    lado = min(q.size); q = q.crop((0, 0, lado, lado))
    cor = q.getpixel((lado // 2, 12))
    q = q.resize((1024, 1024), Image.LANCZOS)
    mask = Image.new('L', (1024, 1024), 0)
    ImageDraw.Draw(mask).rounded_rectangle((14, 14, 1009, 1009), 210, fill=255)
    base = Image.new('RGB', (1024, 1024), cor)
    base.paste(q, (0, 0), mask.filter(ImageFilter.GaussianBlur(6)))
    return base, cor
for metade, suf in [(0, ''), (1, '-lavanda')]:
    q, cor = quadrado(metade)
    mk = Image.new('RGB', (1024, 1024), cor)   # maskable: desenho dentro da área segura (círculo de 80%)
    p = q.resize((880, 880), Image.LANCZOS)
    m = Image.new('L', (880, 880), 0); ImageDraw.Draw(m).rectangle((40, 40, 839, 839), fill=255)
    mk.paste(p, (72, 72), m.filter(ImageFilter.GaussianBlur(14)))
    for nome, base, t in [('apple-touch-icon', q, 180), ('icon-192', q, 192), ('icon-512', q, 512), ('maskable-512', mk, 512), ('favicon-32', q, 32)]:
        base.resize((t, t), Image.LANCZOS).save(os.path.join(ICO, nome + suf + '.png'), optimize=True)

# mascote sozinho (telas vazias e "Ops!"): topo do logo vertical
mas = sem_fundo(abrir('logo-vertical.jpg').crop((0, 0, 864, 590))); mas.thumbnail((360, 360)); webp(mas, 'mascote.webp', 90)
