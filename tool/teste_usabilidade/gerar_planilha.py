#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gera a planilha de tabulação do teste de usabilidade (n=4, bancada).

Campos em branco: preenchidos pela equipe com dados reais das sessões.
As fórmulas calculam SUS, médias e intervalos apenas sobre as células preenchidas.
"""
import sys
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill

wb = Workbook()
negrito = Font(bold=True)
entrada = PatternFill("solid", fgColor="FFF2CC")
P = ["P01", "P02", "P03", "P04"]

# --- Sessões -------------------------------------------------------------
ws = wb.active; ws.title = "Sessoes"
cab = ["Participante", "Cenário", "Data", "Dispositivo", "T1 sucesso (1/0)", "T1 tempo (s)",
       "T2 sucesso (1/0)", "T2 tempo (s)", "T3 sucesso (1/0)", "T3 tempo (s)",
       "T4 sucesso (1/0)", "T4 tempo (s)", "Checkpoints do cenário",
       "Checkpoints com localização indicada corretamente", "Erros de interpretação", "Observações"]
ws.append(cab)
for c in ws[1]: c.font = negrito
for i, p in enumerate(P, 2):
    ws.cell(i, 1, p)
    ws.cell(i, 2, f"C{i-1}")
    for col in range(3, len(cab) + 1): ws.cell(i, col).fill = entrada
ws.cell(7, 1, "Taxa de sucesso por tarefa").font = negrito
ws.cell(8, 1, "Média do tempo (s)").font = negrito
ws.cell(9, 1, "Desvio-padrão do tempo (s)").font = negrito
for col in (5, 7, 9, 11):
    L = ws.cell(1, col).column_letter
    ws.cell(7, col, f'=IF(COUNT({L}2:{L}5)=0,"",SUM({L}2:{L}5)&"/"&COUNT({L}2:{L}5))')
    T = ws.cell(1, col + 1).column_letter
    ws.cell(8, col + 1, f'=IF(COUNT({T}2:{T}5)=0,"",AVERAGE({T}2:{T}5))')
    ws.cell(9, col + 1, f'=IF(COUNT({T}2:{T}5)<2,"",STDEV({T}2:{T}5))')
ws.cell(11, 1, "Checkpoints com localização correta (%)").font = negrito
ws.cell(11, 14, '=IF(SUM(M2:M5)=0,"",SUM(N2:N5)/SUM(M2:M5))'); ws.cell(11, 14).number_format = "0.0%"
ws.cell(12, 1, "Limite inferior Agresti-Coull (95%)").font = negrito
ws.cell(12, 14, '=IF(SUM(M2:M5)=0,"",MAX(0,((SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))-1.96*SQRT(((SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))*(1-(SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))/(SUM(M2:M5)+3.84))))')
ws.cell(13, 1, "Limite superior Agresti-Coull (95%)").font = negrito
ws.cell(13, 14, '=IF(SUM(M2:M5)=0,"",MIN(1,((SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))+1.96*SQRT(((SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))*(1-(SUM(N2:N5)+1.92)/(SUM(M2:M5)+3.84))/(SUM(M2:M5)+3.84))))')
for r in (12, 13): ws.cell(r, 14).number_format = "0.0%"
ws.cell(14, 1, "z = 1,96; z²/2 = 1,92; z² = 3,84 (Agresti-Coull, 95%).")

# --- Referência (M3.2) e razão tempo/referência -------------------------
ref = wb.create_sheet("Referencia")
ref.append(["Cenário", "T1+T2 do usuário experiente (s)", "Observação"])
for c in ref[1]: c.font = negrito
medidos = {"C1": 30, "C2": 31, "C3": 32, "C4": 32}
for i, (c, v) in enumerate(medidos.items(), 2):
    ref.cell(i, 1, c); ref.cell(i, 2, v)
    ref.cell(i, 3, "1 execução, T1 e T2 cronometrados juntos (informado pelo autor, 2026-12-07)")
ref.column_dimensions["A"].width = 12; ref.column_dimensions["B"].width = 34
for r in range(2, 6):
    ws.cell(r, 17, f'=IF(AND(COUNT(F{r})=1,COUNT(H{r})=1),F{r}+H{r},"")')
    ws.cell(r, 18, f'=IFERROR(INDEX(Referencia!$B$2:$B$5,MATCH(B{r},Referencia!$A$2:$A$5,0)),"")')
    ws.cell(r, 19, f'=IF(AND(COUNT(Q{r})=1,COUNT(R{r})=1),Q{r}/R{r},"")')
ws.cell(1, 17, "T1+T2 (s)"); ws.cell(1, 18, "Referência do cenário (s)"); ws.cell(1, 19, "Razão tempo/referência")
for c in (17, 18, 19): ws.cell(1, c).font = negrito
ws.cell(8, 19, '=IF(COUNT(S2:S5)=0,"",AVERAGE(S2:S5))')
ws.cell(9, 19, '=IF(COUNT(S2:S5)=0,"",IF(MAX(S2:S5)<=2,"todas ≤ 2","há razão > 2"))')
ws.cell(10, 1, "M3.2: média da razão na coluna S (linha 8); critério ≤ 2 (cada participante).")

# --- SUS -----------------------------------------------------------------
sus = wb.create_sheet("SUS")
sus.append(["Participante"] + [f"Q{i}" for i in range(1, 11)] + ["Pontuação SUS (0-100)"])
for c in sus[1]: c.font = negrito
for i, p in enumerate(P, 2):
    sus.cell(i, 1, p)
    for col in range(2, 12): sus.cell(i, col).fill = entrada
    # ímpares: resposta-1; pares: 5-resposta; soma*2,5
    imp = "+".join(f"({sus.cell(i,c).coordinate}-1)" for c in (2, 4, 6, 8, 10))
    par = "+".join(f"(5-{sus.cell(i,c).coordinate})" for c in (3, 5, 7, 9, 11))
    sus.cell(i, 12, f'=IF(COUNT(B{i}:K{i})<10,"",({imp}+{par})*2.5)')
sus.cell(7, 1, "Média SUS").font = negrito
sus.cell(7, 12, '=IF(COUNT(L2:L5)=0,"",AVERAGE(L2:L5))')
sus.cell(8, 1, "Desvio-padrão").font = negrito
sus.cell(8, 12, '=IF(COUNT(L2:L5)<2,"",STDEV(L2:L5))')
sus.cell(9, 1, "IC 95% (t, gl=n-1) inferior").font = negrito
sus.cell(9, 12, '=IF(COUNT(L2:L5)<2,"",L7-TINV(0.05,COUNT(L2:L5)-1)*L8/SQRT(COUNT(L2:L5)))')
sus.cell(10, 1, "IC 95% (t, gl=n-1) superior").font = negrito
sus.cell(10, 12, '=IF(COUNT(L2:L5)<2,"",L7+TINV(0.05,COUNT(L2:L5)-1)*L8/SQRT(COUNT(L2:L5)))')
sus.cell(11, 1, "Escala 1 (discordo totalmente) a 5 (concordo totalmente). Itens conforme Brooke (1996).")

# --- E1-E6 ---------------------------------------------------------------
q = wb.create_sheet("E1-E6")
q.append(["Participante"] + [f"E{i}" for i in range(1, 7)] + ["Comentário livre"])
for c in q[1]: c.font = negrito
for i, p in enumerate(P, 2):
    q.cell(i, 1, p)
    for col in range(2, 9): q.cell(i, col).fill = entrada
q.cell(7, 1, "Média").font = negrito
q.cell(8, 1, "Desvio-padrão").font = negrito
for col in range(2, 8):
    L = q.cell(1, col).column_letter
    q.cell(7, col, f'=IF(COUNT({L}2:{L}5)=0,"",AVERAGE({L}2:{L}5))')
    q.cell(8, col, f'=IF(COUNT({L}2:{L}5)<2,"",STDEV({L}2:{L}5))')
q.cell(10, 1, "Enunciados E1-E6: transcrever do protocolo (seção 3.6.3) sem alteração.")

for w in (ws, sus, q):
    w.column_dimensions["A"].width = 38
wb.save(sys.argv[1])
print("ok", sys.argv[1])
