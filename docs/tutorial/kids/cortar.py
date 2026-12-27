"""Corta o tutorial em 4 vídeos (um por parte; a visão geral vai junto com o líder), sem renderizar de novo.

uso: python cortar.py <pasta privada do tutorial kids>   (rodar depois de video.py)
"""
import glob
import json
import os
import pathlib
import shutil
import subprocess
import sys

priv = pathlib.Path(sys.argv[1])
tmp = priv / "montagem"
ff = shutil.which("ffmpeg") or glob.glob(os.environ["LOCALAPPDATA"] + "/Microsoft/WinGet/Packages/Gyan.FFmpeg*/ffmpeg-*/bin/ffmpeg.exe")[0]
inicio = {int(k): v for k, v in json.loads((priv / "capitulos.json").read_text()).items()}
parte = {p["cap"]: p["parte"] for p in json.loads((priv / "telas" / "passos.json").read_text(encoding="utf-8"))}
tempos = [float(l.split()[1]) for l in (tmp / "tempos.txt").read_text().splitlines()]
total = len(tempos)
# o cartão da parte vem logo antes do primeiro capítulo dela
corte = [0] + [min(inicio[c] for c in inicio if parte[c] == p) - 1 for p in (2, 3, 4)] + [total]
nomes = ["1-lider", "2-voluntario", "3-dia-do-culto", "4-dados-em-dia"]


def fim(i):
    s = tmp / f"s{i:03d}.mp4"
    return float(subprocess.check_output([str(pathlib.Path(ff).with_name("ffprobe.exe")), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(s)]))


videos = []
for n, nome in enumerate(nomes):
    a, b = corte[n], corte[n + 1]
    lista = tmp / f"lista_{n + 1}.txt"
    lista.write_text("".join(f"file 's{i + 1:03d}.mp4'\n" for i in range(a, b)), encoding="utf-8")
    out = priv / f"2Gather_Tutorial_Kids_{nome}.mp4"
    subprocess.run([ff, "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(lista), "-c", "copy", "-movflags", "+faststart", str(out)], check=True)
    dur = tempos[b - 1] + fim(b) - tempos[a]
    videos.append({"arq": out.name, "nome": f"tutorial-kids-{nome}.mp4", "a": a, "b": b, "ini": tempos[a], "dur": round(dur, 1)})
    print(f"{out.name}: {int(dur // 60)}:{int(dur % 60):02d}, {out.stat().st_size / 1e6:.1f} MB")
(priv / "videos.json").write_text(json.dumps(videos), encoding="utf-8")
