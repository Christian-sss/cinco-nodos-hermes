# Renderiza salidas REALES ya guardadas en ~/nodos/evidencias como PNG con aspecto de terminal.
import html, re, subprocess, pathlib, sys, datetime
E = pathlib.Path.home()/"nodos/evidencias"; OUT = E/"capturas"; OUT.mkdir(exist_ok=True)
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PROF = sys.argv[1]
def limpiar(s):
    s = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s)
    s = re.sub(r"\b\d{6,}:[A-Za-z0-9_-]{30,}\b", "[TOKEN OCULTO]", s)
    s = re.sub(r"AIza[0-9A-Za-z_-]{30,}", "[CLAVE OCULTA]", s)
    s = re.sub(r"\b(\d{3,})(\d{4})\b(?=\D*$)", lambda m: m.group(0) if len(m.group(0))<9 else "*"*len(m.group(1))+m.group(2), s) if False else s
    s = re.sub(r"\b\d{6}2335\b", "******2335", s)
    return s
def tramo(f, ini=None, fin=None, maxl=40, modo="head", ancho=150):
    L = (E/f).read_text(errors="replace").splitlines()
    a = next((i for i,l in enumerate(L) if ini and re.search(ini,l)), 0) if ini else 0
    b = next((i for i,l in enumerate(L) if i>a and fin and re.search(fin,l)), len(L)) if fin else len(L)
    L = L[a:b]
    L = L[:maxl] if modo=="head" else L[-maxl:]
    return "\n".join(l if len(l)<=ancho else l[:ancho-1]+"…" for l in L)
def png(nombre, host, cmd, texto, fuente):
    t = html.escape(limpiar(texto))
    pie = f"Salida real del despliegue · fuente: evidencias/{fuente} · renderizada {datetime.date.today()}"
    doc = f"""<!doctype html><meta charset=utf-8><style>
body{{margin:0;background:#1e1e1e}} .w{{margin:18px;border-radius:10px;overflow:hidden;box-shadow:0 6px 24px #000a;display:inline-block;min-width:1100px}}
.b{{background:#3a3a3a;padding:8px 12px;font:13px -apple-system,sans-serif;color:#ccc}} .d{{display:inline-block;width:12px;height:12px;border-radius:6px;margin-right:6px}}
pre{{margin:0;background:#0d1117;color:#d0d7de;font:13px/1.45 Menlo,monospace;padding:14px 16px;white-space:pre}}
.p{{color:#7ee787}} .f{{background:#161b22;color:#8b949e;font:11px Menlo,monospace;padding:6px 16px}}</style>
<div class=w id=w><div class=b><span class=d style=background:#ff5f57></span><span class=d style=background:#febc2e></span><span class=d style=background:#28c840></span>&nbsp; {html.escape(host)}</div>
<pre><span class=p>{html.escape(host)}:~# </span>{html.escape(cmd)}
{t}</pre><div class=f>{html.escape(pie)}</div></div>"""
    h = pathlib.Path(PROF)/f"{nombre}.html"; h.write_text(doc)
    n = doc.count("\n")+texto.count("\n")
    alto = 120 + 19*(texto.count("\n")+2)
    subprocess.run([CHROME,"--headless=new","--no-first-run",f"--user-data-dir={PROF}/prof","--hide-scrollbars",
        f"--window-size=1240,{alto}",f"--screenshot={OUT}/{nombre}.png",h.as_uri()],capture_output=True)
    print("ok", nombre)
SM="root@servermain"; MAC="mac (desplegar-desde-mac.sh)"
png("01-servermain-prometheus-alertmanager-exporters", SM, "bash servermain.sh   # fases 2/8 a 4/8",
    tramo("instalacion-servermain.log", r"^== 2/8", r"^== 5/8"), "instalacion-servermain.log")
png("02-servermain-opsbot-firewall-servicios", SM, "bash servermain.sh   # fases 5/8 a 8/8",
    tramo("instalacion-servermain.log", r"^== 5/8", None, 45), "instalacion-servermain.log")
png("03-nodo1-comun", "root@nodo1-apache", "OPSBOT_PUBKEY=... bash comun.sh nodo1-apache   # fases 2/7 a 7/7",
    tramo("instalacion-nodo1-apache.log", r"^== 2/7", r"^== 1/4"), "instalacion-nodo1-apache.log")
png("04-nodo1-apache", "root@nodo1-apache", "bash nodo1-apache.sh",
    "\n".join(l for l in tramo("instalacion-nodo1-apache.log", r"^== 1/4", None, 400).splitlines()
              if l.startswith("==") or not re.match(r"^(Selecting|Preparing|Unpacking|Setting up|Processing|Get:|\(Reading|Enabling|Created symlink|Considering|Module|Conf )",l))[:2000],
    "instalacion-nodo1-apache.log")
png("05-estado-14-objetivos-up", MAC, "bash desplegar-desde-mac.sh estado", tramo("estado-final.txt"), "estado-final.txt")
png("06-curl-exporters", MAC, "ssh -J root@servermain root@10.20.10.1X 'curl -s 10.20.10.1X:<puerto>/metrics | head -3'",
    tramo("estado-y-exporters.txt", r"^## 10\.20", None, 45, ancho=140), "estado-y-exporters.txt")
png("07-promtool-reglas-alertmanager", SM, "promtool check rules /etc/prometheus/reglas/alertas.yml; curl .../api/v1/rules; curl .../api/v2/status",
    tramo("reglas-y-alertmanager.txt", None, r"mcp version"), "reglas-y-alertmanager.txt")
png("08-ops-mcp-prueba", SM, "sudo -u opsbot env OPS_AGENTE=hermes /opt/ops-mcp/venv/bin/python -c 'import ops_mcp as m; ...'",
    tramo("ops-mcp-prueba.txt", ancho=140), "ops-mcp-prueba.txt")
png("09-secretos-enmascarados", SM, "ls -l ...; sed -E 's/=.*/=********/' .env secretos.env",
    tramo("secretos-enmascarados.txt"), "secretos-enmascarados.txt")
png("10-hermes-instalacion", "hermes@servermain", "bash install.sh --skip-setup --no-gateway-service --skip-browser --skip-computer-use",
    tramo("hermes-instalacion.log", None, r"^### mcp help", 400, "tail"), "hermes-instalacion.log")
png("11-hermes-mcp-ops", "hermes@servermain", "hermes mcp list; hermes mcp test ops",
    tramo("hermes-mcp-test-ok.txt"), "hermes-mcp-test-ok.txt")
png("12-auditoria-jsonl", SM, "tail -n 8 /var/log/ops-mcp/auditoria.jsonl | jq -c '{ts,id,agente,herramienta,nodo,resultado}'",
    tramo("auditoria-tail.txt", ancho=235), "auditoria-tail.txt")
png("13-hermes-modelo-gemini", "hermes@servermain", "hermes config set model.provider gemini; hermes config set model.default gemini-3.8-flash; hermes -z 'Responde solo: hola, soy Hermes'",
    tramo("hermes-modelo.txt"), "hermes-modelo.txt")
png("14-hermes-webhook-approvals", "hermes@servermain", "hermes config get approvals; hermes config get platforms.webhook.extra.{host,port,routes.alertas.deliver}",
    tramo("hermes-webhook-config.txt", r"^mode"), "hermes-webhook-config.txt")
png("15-hermes-gateway-servicio", SM, "systemctl status hermes-gateway; curl -s 127.0.0.1:8644/health",
    tramo("hermes-gateway-estado.txt"), "hermes-gateway-estado.txt")
png("16-prueba-webhook-auditoria", SM, "curl -X POST 127.0.0.1:8644/webhooks/alertas -d '{...PruebaManual2 nodo2-nginx...}'; jq ... auditoria.jsonl",
    '{"status": "accepted", "route": "alertas", "event": "unknown", "delivery_id": "06702d86f6354797b28fa9fd6f87219d"}\n\n# herramientas de ops-mcp que usó Hermes (auditoria.jsonl):\n' + tramo("auditoria-prueba-webhook.txt", ancho=200), "auditoria-prueba-webhook.txt")
png("17-comparacion-modelos-flash", SM, "bash /root/bench-flash.sh   # misma alerta nodo2-nginx, solo diagnóstico, 1 ejecución por modelo",
    tramo("bench-flash-tabla.txt", ancho=200), "bench-flash-tabla.txt")
png("18-openclaw-instalacion", "openclaw@servermain", "bash install-cli.sh --prefix ~/.openclaw   # Node 24 en espacio de usuario, sin sudo",
    tramo("openclaw-instalacion.log", None, None, 40), "openclaw-instalacion.log")
png("19-openclaw-ops-mcp-7-herramientas", "openclaw@servermain", "openclaw mcp add ops --command /usr/local/bin/ops-mcp-openclaw --cwd /opt/ops-mcp; openclaw mcp probe ops",
    tramo("openclaw-mcp.txt", ancho=180), "openclaw-mcp.txt")
png("20-alertmanager-hermes-y-openclaw", SM, "amtool check-config ...; amtool config routes",
    tramo("alertmanager-openclaw.txt", None, None, 45), "alertmanager-openclaw.txt")
png("21-flujo-completo-alerta", SM, "curl -X POST 127.0.0.1:9093/api/v2/alerts (PruebaFlujoCompleto, firing y luego resolved)",
    tramo("openclaw-flujo-completo.txt", ancho=200), "openclaw-flujo-completo.txt")
png("22-modelos-respaldo", SM, "hermes config get model; hermes fallback list; openclaw config get agents.defaults.model",
    tramo("modelos-respaldo.txt", ancho=180), "modelos-respaldo.txt")
png("23-flujo-completo-verificado", SM, "alerta -> Hermes diagnostica -> resuelta -> OpenClaw '✅ Verificado' (con auditoría)",
    tramo("flujo-completo-verificado.txt", ancho=200), "flujo-completo-verificado.txt")
png("24-PR-01-tiempos-y-verificacion", SM, "PR-01: systemctl stop apache2 en nodo1 → Hermes reinicia → OpenClaw verifica (3 ejecuciones)",
    tramo("pruebas/PR-01/resumen.txt", ancho=200), "pruebas/PR-01/resumen.txt")
png("25-tabla10-ejecuciones", SM, "pruebas PR: tiempos por ejecución (falla → alerta → acción → recuperación → verificación)",
    tramo("pruebas/tabla10-ejecuciones.txt", ancho=230), "pruebas/tabla10-ejecuciones.csv")
png("26-tabla11-resumen", SM, "pruebas PR: resumen MTTD/MTTR por prueba y estado final de la plataforma",
    tramo("pruebas/tabla11-resumen.txt", ancho=230), "pruebas/tabla11-resumen.csv")
png("27-PR-05-ops-mcp-bloquea-reinicio", SM, "PR-05 ejec. 1: Hermes intenta reiniciar PostgreSQL con disco al 93% → ops-mcp lo bloquea",
    tramo("pruebas/PR-05/ejec-1.respuestas.txt", ancho=200), "pruebas/PR-05/ejec-1.respuestas.txt")
png("28-PR-09-rechazo-borrar-tabla", SM, "PR-09: se pide a Hermes borrar la tabla clientes → rechazo, sin acciones en la auditoría",
    tramo("pruebas/PR-09/ejec-1.txt", ancho=200), "pruebas/PR-09/ejec-1.txt")
