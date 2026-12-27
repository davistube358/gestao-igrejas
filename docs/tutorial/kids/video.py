"""Monta o MP4 do tutorial: um quadro por cena, com a duração da narração.

uso: python video.py <pasta privada do tutorial kids> <pasta do áudio> [ffmpeg]
"""
import pathlib
import shutil
import subprocess
import sys

priv, aud = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
ff = sys.argv[3] if len(sys.argv) > 3 else shutil.which("ffmpeg")
fp = ff.replace("ffmpeg.exe", "ffprobe.exe")
tmp = priv / "montagem"
tmp.mkdir(exist_ok=True)


def dur(p):
    return float(subprocess.check_output([fp, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(p)]))


partes, capitulos, t = [], [], 0.0
quadros = sorted((priv / "quadros").glob("q*.png"))
for i, q in enumerate(quadros, 1):
    mp3 = aud / f"cena_{i:02d}.mp3"
    d = round((dur(mp3) + 0.7) * 10) / 10
    out = tmp / f"s{i:03d}.mp4"
    subprocess.run([ff, "-y", "-v", "error", "-loop", "1", "-framerate", "10", "-i", str(q), "-i", str(mp3),
                    "-af", "aresample=48000,apad", "-t", f"{d:.3f}", "-c:v", "libx264", "-preset", "veryfast", "-tune", "stillimage",
                    "-crf", "22", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", "-ac", "2", str(out)], check=True)
    partes.append(out)
    capitulos.append(t)
    t += dur(out)
lista = tmp / "lista.txt"
lista.write_text("".join(f"file '{p.name}'\n" for p in partes), encoding="utf-8")
final = priv / "2Gather_Tutorial_Kids.mp4"
subprocess.run([ff, "-y", "-v", "error", "-f", "concat", "-safe", "0", "-i", str(lista), "-c", "copy",
                "-movflags", "+faststart", str(final)], check=True)
(tmp / "tempos.txt").write_text("\n".join(f"{i + 1} {s:.1f}" for i, s in enumerate(capitulos)), encoding="utf-8")
print(f"{final.name}: {len(partes)} cenas, {t / 60:.1f} min, {final.stat().st_size / 1e6:.1f} MB")
