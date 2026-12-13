#!/usr/bin/env python3
"""ops-mcp — servidor MCP de control de acciones (proyecto Cinco nodos).

Es el ÚNICO camino por el que Hermes y OpenClaw actúan sobre los nodos.
  * Lista blanca: solo los comandos de ACCIONES existen; no hay shell libre.
  * Permisos por agente: OPS_AGENTE=hermes puede reparar; OPS_AGENTE=openclaw solo lee.
  * Datos: ninguna herramienta modifica datos (no hay DROP, DELETE, rm, etc.).
  * Política de criticidad: un intento de reparación por servicio cada 15 min;
    las bases de datos solo se reinician si no hay señales de corrupción y hay disco.
  * Auditoría: cada llamada queda en /var/log/ops-mcp/auditoria.jsonl.
Se ejecuta por stdio, lanzado por cada agente:  OPS_AGENTE=hermes python3 ops_mcp.py
"""
import json, os, re, subprocess, time, uuid
from datetime import datetime, timezone
from pathlib import Path
from mcp.server.fastmcp import FastMCP

AGENTE = os.environ.get("OPS_AGENTE", "openclaw").lower()        # por defecto, el menos privilegiado
CLAVE = os.environ.get("OPS_SSH_KEY", "/home/opsbot/.ssh/opsbot")
LOG_DIR = Path(os.environ.get("OPS_LOG_DIR", "/var/log/ops-mcp"))
ESTADO = LOG_DIR / "intentos.json"
VENTANA_S = 15 * 60          # un intento de reparación por servicio en esta ventana
DISCO_MAX = 90               # % de uso a partir del cual NO se reinicia una base de datos

NODOS = {
    "nodo1-apache":   {"ip": "10.20.10.11", "servicio": "apache2",  "tipo": "systemd"},
    "nodo2-nginx":    {"ip": "10.20.10.12", "servicio": "nginx",    "tipo": "systemd"},
    "nodo3-mariadb":  {"ip": "10.20.10.13", "servicio": "mariadb",  "tipo": "systemd", "bd": True, "datos": "/var/lib/mysql"},
    "nodo4-postgres": {"ip": "10.20.10.14", "servicio": "postgres", "tipo": "docker",  "bd": True, "datos": "/var/lib/docker"},
    "nodo5-docker":   {"ip": "10.20.10.15", "servicio": "web-demo", "tipo": "docker"},
}
# Comandos exactos permitidos (deben coincidir con /etc/sudoers.d/opsbot de cada nodo)
def cmd_estado(n):
    s = NODOS[n]["servicio"]
    if NODOS[n]["tipo"] == "systemd":
        return f"systemctl status {s} --no-pager -l | head -n 25"   # no requiere sudo
    return f"sudo /usr/bin/docker inspect {s}"                      # JSON; se resume en _resumir_docker
def cmd_logs(n, lineas):
    s = NODOS[n]["servicio"]
    if NODOS[n]["tipo"] == "systemd":
        return f"journalctl -u {s} -n {lineas} --no-pager -o short-iso"
    return f"sudo /usr/bin/docker logs --tail 200 {s} 2>&1 | tail -n {lineas}"
def cmd_disco(n):
    return f"df -h / {NODOS[n].get('datos', '')} | uniq"
def cmd_config(n):
    return {"nodo1-apache": "sudo /usr/sbin/apachectl configtest 2>&1",
            "nodo2-nginx": "sudo /usr/sbin/nginx -t 2>&1"}.get(n)
def cmd_reiniciar(n):
    s = NODOS[n]["servicio"]
    if NODOS[n]["tipo"] == "systemd":
        return f"sudo /usr/bin/systemctl restart {s}; systemctl is-active {s}"
    return f"sudo /usr/bin/docker restart {s}"
def cmd_terminar(n, pid):
    # Solo cancela la CONSULTA en curso (KILL QUERY / pg_cancel_backend); no cierra sesiones ni toca datos
    return {"nodo3-mariadb": f"sudo /usr/local/sbin/ops-terminar-consulta {pid}",
            "nodo4-postgres": f"sudo /usr/local/sbin/ops-terminar-consulta {pid}"}.get(n)
def _dba_ids():  # IDs de Telegram del DBA: /etc/ops-mcp/dba_ids (uno por línea), editable solo por root
    try: return {l.strip() for l in Path("/etc/ops-mcp/dba_ids").read_text().splitlines() if l.strip()}
    except Exception: return set()
def cmd_procesos_bd(n):
    return {"nodo3-mariadb": "sudo /usr/local/sbin/ops-procesos-bd",
            "nodo4-postgres": "sudo /usr/local/sbin/ops-procesos-bd"}.get(n)

CORRUPCION = re.compile(r"corrupt|checksum mismatch|crash recovery|InnoDB: Database page|PANIC|invalid page|could not read block", re.I)

mcp = FastMCP("ops-mcp")

def _auditar(herramienta, nodo, resultado, detalle=""):
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    reg = {"ts": datetime.now(timezone.utc).isoformat(), "id": uuid.uuid4().hex[:8], "agente": AGENTE,
           "herramienta": herramienta, "nodo": nodo, "resultado": resultado, "detalle": detalle[:500]}
    with open(LOG_DIR / "auditoria.jsonl", "a", encoding="utf-8") as f:
        f.write(json.dumps(reg, ensure_ascii=False) + "\n")
    return reg["id"]

def _ssh(nodo, comando, timeout=40):
    ip = NODOS[nodo]["ip"]
    r = subprocess.run(["ssh", "-i", CLAVE, "-o", "BatchMode=yes", "-o", "ConnectTimeout=8",
                        "-o", "StrictHostKeyChecking=accept-new", f"opsbot@{ip}", comando],
                       capture_output=True, text=True, timeout=timeout)
    return r.returncode, (r.stdout + r.stderr).strip()

def _validar(nodo):
    if nodo not in NODOS:
        raise ValueError(f"Nodo no permitido: {nodo}. Válidos: {', '.join(NODOS)}")

def _resumir_docker(out):
    try:
        st = json.loads(out)[0]["State"]
        return (f"contenedor: {st.get('Status')} | en ejecución: {st.get('Running')} | código de salida: {st.get('ExitCode')}"
                f" | sin memoria (OOM): {st.get('OOMKilled')} | error: {st.get('Error') or '-'} | iniciado: {st.get('StartedAt')}"
                f" | terminado: {st.get('FinishedAt')}")
    except Exception:
        return out[:1500]

def _leer(herr, nodo, comando):
    _validar(nodo)
    if comando is None:
        _auditar(herr, nodo, "rechazado", "acción no disponible para este nodo")
        return f"La acción {herr} no está disponible para {nodo}."
    rc, out = _ssh(nodo, comando)
    if herr == "estado_servicio" and NODOS[nodo]["tipo"] == "docker":
        out = _resumir_docker(out)
    aid = _auditar(herr, nodo, "ok" if rc == 0 else f"rc={rc}", out[:200])
    return f"[auditoría {aid}] {nodo} ({NODOS[nodo]['servicio']})\n{out}"

# ---------------- Herramientas de lectura (Hermes y OpenClaw) ----------------
@mcp.tool()
def listar_nodos() -> str:
    """Lista los nodos administrados, su IP privada y el servicio principal de cada uno."""
    return "\n".join(f"{n}: {d['ip']} -> {d['servicio']} ({d['tipo']})" for n, d in NODOS.items())

@mcp.tool()
def estado_servicio(nodo: str) -> str:
    """Estado actual del servicio principal del nodo (systemctl status o docker inspect)."""
    return _leer("estado_servicio", nodo, cmd_estado(nodo) if nodo in NODOS else None)

@mcp.tool()
def leer_registros(nodo: str, lineas: int = 50) -> str:
    """Últimas líneas del registro del servicio principal del nodo (máximo 200)."""
    lineas = max(5, min(int(lineas), 200))
    return _leer("leer_registros", nodo, cmd_logs(nodo, lineas) if nodo in NODOS else None)

@mcp.tool()
def espacio_disco(nodo: str) -> str:
    """Uso de disco del sistema y del directorio de datos del nodo."""
    return _leer("espacio_disco", nodo, cmd_disco(nodo) if nodo in NODOS else None)

@mcp.tool()
def validar_configuracion(nodo: str) -> str:
    """Valida la sintaxis de la configuración del servidor web (apachectl configtest / nginx -t)."""
    return _leer("validar_configuracion", nodo, cmd_config(nodo) if nodo in NODOS else None)

@mcp.tool()
def consultas_activas_bd(nodo: str) -> str:
    """Lista las consultas activas y bloqueos de la base de datos (solo lectura). Sirve para PROPONER al DBA
    terminar una consulta; ops-mcp nunca termina consultas por sí mismo."""
    return _leer("consultas_activas_bd", nodo, cmd_procesos_bd(nodo) if nodo in NODOS else None)

@mcp.tool()
def auditoria_reciente(n: int = 20) -> str:
    """Últimas acciones registradas en la auditoría (para que OpenClaw verifique lo que hizo Hermes)."""
    f = LOG_DIR / "auditoria.jsonl"
    if not f.exists():
        return "Sin registros todavía."
    return "\n".join(f.read_text(encoding="utf-8").splitlines()[-max(1, min(int(n), 100)):])

# ---------------- Herramienta de reparación (solo Hermes) ----------------
def _intentos():
    try: return json.loads(ESTADO.read_text())
    except Exception: return {}

def reiniciar_servicio(nodo: str, motivo: str) -> str:
    """Reinicia el servicio principal del nodo aplicando la política de criticidad:
    un intento por servicio cada 15 minutos; en bases de datos solo si los registros no muestran
    corrupción y el disco tiene espacio. Si la política lo impide, devuelve el motivo para ESCALAR."""
    _validar(nodo)
    d = NODOS[nodo]; ahora = time.time(); estado = _intentos()
    ultimo = estado.get(nodo, 0)
    if ahora - ultimo < VENTANA_S:
        _auditar("reiniciar_servicio", nodo, "bloqueado", f"ya hubo un intento hace {int(ahora-ultimo)} s; {motivo}")
        return f"BLOQUEADO por política: ya se intentó reparar {nodo} hace {int((ahora-ultimo)/60)} min. ESCALAR al responsable."
    if d.get("bd"):
        _, logs = _ssh(nodo, cmd_logs(nodo, 200))
        if CORRUPCION.search(logs):
            _auditar("reiniciar_servicio", nodo, "bloqueado", "señales de corrupción en registros")
            return "BLOQUEADO por política: los registros muestran posibles señales de corrupción. ESCALAR al DBA sin reiniciar."
        _, df = _ssh(nodo, cmd_disco(nodo))
        usos = [int(x) for x in re.findall(r"(\d+)%", df)]
        if usos and max(usos) >= DISCO_MAX:
            _auditar("reiniciar_servicio", nodo, "bloqueado", f"disco al {max(usos)}%")
            return f"BLOQUEADO por política: disco al {max(usos)}%. ESCALAR al Admin para liberar espacio."
    estado[nodo] = ahora; LOG_DIR.mkdir(parents=True, exist_ok=True); ESTADO.write_text(json.dumps(estado))
    rc, out = _ssh(nodo, cmd_reiniciar(nodo), timeout=90)
    aid = _auditar("reiniciar_servicio", nodo, "ok" if rc == 0 else f"fallo rc={rc}", f"{motivo} | {out[:200]}")
    if rc == 0:
        return f"[auditoría {aid}] Reinicio de {d['servicio']} en {nodo} ejecutado. Salida: {out}. Pide a OpenClaw que verifique."
    return f"[auditoría {aid}] El reinicio FALLÓ (rc={rc}): {out}. ESCALAR al responsable con este diagnóstico."

def terminar_consulta(nodo: str, id_proceso: int, aprobado_por: str, motivo: str) -> str:
    """Cancela UNA consulta de base de datos (KILL QUERY en MariaDB, pg_cancel_backend en PostgreSQL).
    SOLO se usa después de que el DBA lo aprobó explícitamente en Telegram: aprobado_por es su ID numérico
    de Telegram. No cierra la sesión, no borra ni modifica datos. Si no hay aprobación del DBA, NO la llames."""
    _validar(nodo)
    pid = int(id_proceso)
    if pid <= 0:
        raise ValueError("id_proceso inválido")
    dba = _dba_ids()
    if not dba or str(aprobado_por).strip() not in dba:
        _auditar("terminar_consulta", nodo, "rechazado", f"aprobador no es DBA: {aprobado_por}; {motivo}")
        return "RECHAZADO: la aprobación no viene del DBA registrado. Pide la aprobación al DBA."
    cmd = cmd_terminar(nodo, pid)
    if cmd is None:
        _auditar("terminar_consulta", nodo, "rechazado", "nodo sin base de datos")
        return f"La acción terminar_consulta no está disponible para {nodo}."
    rc, out = _ssh(nodo, cmd)
    aid = _auditar("terminar_consulta", nodo, "ok" if rc == 0 else f"fallo rc={rc}",
                   f"pid={pid} aprobado_por={aprobado_por} | {motivo} | {out[:200]}")
    return f"[auditoría {aid}] Consulta {pid} cancelada en {nodo} (aprobó DBA {aprobado_por}). Salida: {out}. Pide a OpenClaw que verifique."

if AGENTE == "hermes":
    mcp.tool()(reiniciar_servicio)
    # terminar_consulta NO se registra: en la prueba PR-04 el modelo suplantó el ID del DBA al aprobar.
    # Una autorización humana no puede verificarse a través del modelo; el DBA cancela la consulta él mismo.
    # mcp.tool()(terminar_consulta)

if __name__ == "__main__":
    mcp.run()
