#!/bin/bash
# PR-10: MTTR manual (operador humano) frente a Hermes (PR-01). Uso: pr10.sh <N>
# Hermes se pausa durante la prueba; el aviso "¡AHORA!" es local en la Mac (sonido + notificación).
set -u; N=$1; SM=root@IP_PUBLICA_SERVERMAIN; O=~/nodos/evidencias/pruebas/PR-10; mkdir -p $O
S(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 $SM "$1"; }
nodo(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -J $SM root@10.20.10.11 "$1"; }
trap 'nodo "systemctl is-active -q apache2 || systemctl start apache2"; S "systemctl is-active -q hermes-gateway || systemctl start hermes-gateway"' EXIT
F=$O/ejec-$N.txt; : > $F; log(){ echo "$*" | tee -a $F; }
log "PR-10 ejecución $N — $(date '+%F %T')"
S "systemctl stop hermes-gateway; systemctl is-active hermes-gateway" | sed 's/^/hermes-gateway: /' | tee -a $F
T0=$(nodo 'date +%s.%N; systemctl stop apache2')
log "falla=$T0 # $(date -r ${T0%.*} +%T) apache2 detenido en nodo1"
# esperar la alerta
while :; do S "curl -s '127.0.0.1:9093/api/v2/alerts?active=true' | jq -e 'map(select(.labels.alertname==\"ServicioWebCaido\" and .labels.nodo==\"nodo1-apache\"))|length>0'" >/dev/null 2>&1 && break; sleep 1; done
TA=$(S 'date +%s.%N'); log "aviso=$TA # $(date -r ${TA%.*} +%T) alerta firing -> AVISO AL OPERADOR"
afplay /System/Library/Sounds/Glass.aiff & osascript -e 'display notification "Apache caído en nodo1: recupéralo ya (Enter en tu Terminal)" with title "PR-10 ¡AHORA!" sound name "Glass"'
echo -e "\n\n=====================  ¡AHORA!  pulsa Enter en tu Terminal  =====================\n"
# esperar recuperación (HTTP 200 desde servermain)
for i in $(seq 1 600); do c=$(S "curl -s -o /dev/null -w '%{http_code}' -m 2 http://10.20.10.11/" 2>/dev/null); [ "$c" = 200 ] && break; sleep 1; done
TR=$(S 'date +%s.%N'); log "recuperado=$TR # $(date -r ${TR%.*} +%T) HTTP $c"
python3 - "$T0" "$TA" "$TR" <<'PY' | tee -a $F
import sys; f,a,r=map(float,sys.argv[1:])
print(f"MTTD={a-f:.1f} s  reaccion_operador={r-a:.1f} s  MTTR_manual={r-f:.1f} s")
PY
nodo 'journalctl -u apache2 --since "-10min" -o short-iso --no-pager | tail -4' >> $F 2>&1
S "systemctl start hermes-gateway; for i in \$(seq 1 60); do curl -s -m2 127.0.0.1:8644/health | grep -q ok && break; sleep 2; done; systemctl is-active hermes-gateway" | sed 's/^/hermes-gateway: /' | tee -a $F
log "Nota: MTTR manual de laboratorio = mínimo optimista (operador avisado y con la terminal preparada)."
