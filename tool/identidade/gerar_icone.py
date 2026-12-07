#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gera o ícone do aplicativo (marcador de localização sobre degradê azul),
no estilo da logo já usada nos e-mails (backend/app/static/email/expogo_logo.png).

Saídas em android/app/src/main/res: ícone adaptativo (fundo + primeiro plano)
e ícone legado quadrado arredondado, em todas as densidades."""
import math, os, sys
from PIL import Image, ImageDraw

RES = sys.argv[1] if len(sys.argv) > 1 else "android/app/src/main/res"
S = 1024
C1, C2 = (27, 181, 227), (28, 102, 245)  # ciano -> azul


def degrade(size):
    im = Image.new("RGB", (size, size))
    px = im.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(C1, C2))
    return im


def pino(size, escala):
    """Marcador branco com furo, centrado; `escala` = largura do pino / lado."""
    k = 4
    big = Image.new("L", (size * k, size * k), 0)
    d = ImageDraw.Draw(big)
    cx, cy = size * k / 2, size * k * 0.46
    r = size * k * escala / 2
    # cabeça circular + ponta (triângulo tangente)
    ty = cy + r * 2.05
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    ang = math.asin(r / (ty - cy))
    lx = cx - r * math.cos(ang); ly = cy + r * math.sin(ang)
    d.polygon([(lx, ly), (cx + (cx - lx), ly), (cx, ty)], fill=255)
    h = r * 0.42
    d.ellipse([cx - h, cy - h, cx + h, cy + h], fill=0)
    mask = big.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.paste((255, 255, 255, 255), mask=mask)
    return out


def arredondado(img, raio):
    k = 4
    m = Image.new("L", (img.width * k, img.height * k), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, img.width * k - 1, img.height * k - 1], raio * k, fill=255)
    m = m.resize(img.size, Image.LANCZOS)
    out = img.convert("RGBA"); out.putalpha(m)
    return out


fundo = degrade(S)
# primeiro plano adaptativo: o pino dentro da zona segura (66/108 do lado)
frente = pino(S, 0.30)
legado = fundo.copy().convert("RGBA")
legado.alpha_composite(pino(S, 0.40))
legado = arredondado(legado, int(S * 0.22))

dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for nome, f in dens.items():
    pasta = os.path.join(RES, f"mipmap-{nome}")
    ad = round(108 * f); lg = round(48 * f)
    fundo.resize((ad, ad), Image.LANCZOS).save(os.path.join(pasta, "ic_launcher_background.png"))
    frente.resize((ad, ad), Image.LANCZOS).save(os.path.join(pasta, "ic_launcher_foreground.png"))
    legado.resize((lg, lg), Image.LANCZOS).save(os.path.join(pasta, "ic_launcher.png"))
os.makedirs(os.path.join(RES, "mipmap-anydpi-v26"), exist_ok=True)
xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
for n in ("ic_launcher.xml", "ic_launcher_round.xml"):
    open(os.path.join(RES, "mipmap-anydpi-v26", n), "w", encoding="utf-8").write(xml)
legado.resize((512, 512), Image.LANCZOS).save(os.path.join(os.path.dirname(__file__), "icone_preview.png"))
print("ok")
