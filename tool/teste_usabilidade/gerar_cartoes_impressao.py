#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gera o .docx para impressão com SÓ a parte "Para o participante" de cada cenário."""
import re, sys
from docx import Document
from docx.shared import Pt

md = open(sys.argv[1], encoding="utf-8").read()
doc = Document()
doc.styles["Normal"].font.size = Pt(14)
blocos = re.split(r"\n## Cenário ", md)[1:]
for i, b in enumerate(blocos):
    nome = "C" + b.split("\n", 1)[0].lstrip("C").strip()
    parte = b.split("**Para o participante**")[1].split("**Para o avaliador**")[0]
    doc.add_heading(f"Cenário {nome}", level=1)
    doc.add_paragraph("Participante: ____    Data: ____/____/2026")
    for linha in parte.strip().splitlines():
        linha = linha.strip()
        if not linha.startswith("- "):
            continue
        txt = linha[2:]
        if txt.startswith("**T4:**"):
            continue  # o T4 é lido pelo avaliador no momento certo
        p = doc.add_paragraph()
        for k, trecho in enumerate(re.split(r"\*\*", txt)):
            p.add_run(trecho).bold = (k % 2 == 1)
    if i < len(blocos) - 1:
        doc.add_page_break()
doc.save(sys.argv[2])
print("ok", len(blocos), "cenarios")
