"""Monta os MP4 do GC: um trecho por cena (quadro + narração) e junta por vídeo e no completo.

uso: python montar.py <pasta privada> <pasta do áudio> <faixas em JSON>   (chamado por video.mjs)
"""
import glob
import json
import os
import pathlib
import shutil
import subprocess
import sys

priv, aud, faixas = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), json.loads(sys.argv[3])
ff = shutil.which("ffmpeg") or glob.glob(os.environ["LOCALAPPDATA"] + "/Microsoft/WinGet/Packages/Gyan.FFmpeg*/ffmpeg-*/bin/ffmpeg.exe")[0]
fp = str(pathlib.Path(ff).with_name("ffprobe.exe"))
tmp = priv / "montagem"
tmp.mkdir(exist_ok=True)


def dur(p):
    return float(subprocess.check_output([fp, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(p)]))


partes = []
for i, q in enumerate(sorted((priv / "quadros").glob("q*.png")), 1):
    mp3 = aud / f"cena_{i:02d}.mp3"
    out = tmp / f"s{i:03d}.mp4"
    subprocess.run([ff, "-y", "-v", "error", "-loop", "1", "-framerate", "10", "-i", str(q), "-i", str(mp3),
                    "-af", "aresample=48000,apad", "-t", f"{round((dur(mp3) + 0.7) * 10) / 10:.3f}", "-c:v", "libx264",
                    "-preset", "veryfast", "-tune", "stillimage", "-crf", "22", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "128k", "-ac", "2", str(out)], check=True)
    partes.append(out)


def juntar(nome, trechos):
    lista = tmp / f"lista_{nome}.txt"
    lista.write_text("".join(f"file '{p.name}'\n" for p in trechos), encoding="utf-8")
    final = priv / f"2Gather_Tutorial_GC_{nome}.mp4"
    subprocess.run([ff, "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(lista), "-c", "copy",
                    "-movflags", "+faststart", str(final)], check=True)
    d = dur(final)
    print(f"{final.name}: {int(d // 60)}:{int(d % 60):02d}, {final.stat().st_size / 1e6:.1f} MB", flush=True)


for f in faixas:
    juntar(f["nome"], partes[f["a"]:f["b"]])
juntar("completo", partes)
