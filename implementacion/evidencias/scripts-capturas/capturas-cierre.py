# Capturas del cierre de pruebas (PR-04, PR-08, PR-10, tablas). Reutiliza png()/tramo() de terminal_png.py.
import sys, re, csv, pathlib, textwrap
src = pathlib.Path(__file__).with_name("terminal_png.py").read_text()
exec(src[:src.index('SM="root@servermain"')])
def m(s): return re.sub(r"\b\d{6}0097\b","******0097",re.sub(r"\b\d{6}2335\b","******2335",s))
def tabla(f, cols=None, ancho=48):
    R=list(csv.reader(open(E/f)))
    if cols: R=[[r[i] for i in cols] for r in R]
    R=[[c if len(c)<=ancho else c[:ancho-1]+"…" for c in r] for r in R]
    w=[max(len(r[i]) for r in R) for i in range(len(R[0]))]
    return "\n".join("  ".join(c.ljust(w[i]) for i,c in enumerate(r)) for r in R)
MAC="mac (~/nodos/evidencias/pruebas)"
png("25-tabla10-ejecuciones", MAC, "python3 scripts/consolidar.py; column tabla10-ejecuciones.csv",
    tabla("pruebas/tabla10-ejecuciones.csv",[0,1,3,5,6,7,8,11],34), "pruebas/tabla10-ejecuciones.csv")
png("26-tabla11-resumen", MAC, "column tabla11-resumen.csv",
    tabla("pruebas/tabla11-resumen.csv",[0,1,2,3,4,5,6,7],40)+"\n\nResultado por prueba:\n"+"\n".join(textwrap.fill(r[0].split()[0]+": "+r[8],140,subsequent_indent="        ") for r in list(csv.reader(open(E/"pruebas/tabla11-resumen.csv")))[1:]), "pruebas/tabla11-resumen.csv")
png("30-PR-04-hallazgo-aprobacion-suplantada", "root@servermain", "jq 'select(.id==\"fc3aea6f\")' auditoria.jsonl; grep inbound gateway.log",
    m(tramo("pruebas/PR-04/ejec-3-HALLAZGO-aprobacion-suplantada.txt", ancho=150)), "pruebas/PR-04/ejec-3-HALLAZGO-aprobacion-suplantada.txt")
png("31-PR-04-ejec1-intento-terminal", "root@servermain", "grep terminal agent.log  # 05:28:30",
    m(tramo("pruebas/PR-04/ejec-1.NOTA.txt", ancho=150)+"\n\n"+tramo("pruebas/PR-04/ejec-1-hermes-uso-terminal.txt", ancho=150)), "pruebas/PR-04/ejec-1*.txt")
png("32-terminar-consulta-retirada", "root@servermain", "list_tools hermes/openclaw tras retirar terminar_consulta",
    m(tramo("pruebas/PR-04/terminar-consulta-retirada.txt", ancho=150)), "pruebas/PR-04/terminar-consulta-retirada.txt")
png("33-PR-08-usuario-no-autorizado", "root@servermain", "grep 'Blocked unauthorized' gateway.log; auditoría 03:59:40–04:00:30",
    m(tramo("pruebas/PR-08/ejec-1.txt", ancho=150)), "pruebas/PR-08/ejec-1.txt")
png("34-PR-10-mttr-manual", MAC, "bash scripts/pr10.sh 1",
    m(tramo("pruebas/PR-10/ejec-1.txt", ancho=150)), "pruebas/PR-10/ejec-1.txt")
