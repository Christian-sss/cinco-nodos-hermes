#!/bin/bash
# medir.sh <PR> <ejecucion> <alertname> <nodo> <url_salud> [timeout_s]
# Corre en servermain ANTES de provocar la falla. Registra (epoch, hora local) cada hito:
#   firing    = primera vez que la alerta aparece activa en Alertmanager (API v2)
#   accion    = primera entrada de Hermes en auditoria.jsonl para ese nodo tras el inicio
#   recuperado= primera respuesta HTTP 2xx/3xx de la misma URL que sondea blackbox
#   resuelta  = la alerta deja de estar activa en Alertmanager
#   verificado= OpenClaw termina una corrida de hook con entrega a Telegram tras la resolución
set -u
PR=$1; N=$2; AL=$3; NODO=$4; URL=$5; TMAX=${6:-900}
D=/root/pruebas/$PR/ejec-$N; mkdir -p $D; T0=$(date +%s.%N); echo "inicio_medicion=$T0" > $D/hitos.txt
ISO0=$(date -u -d @${T0%.*} +%FT%T); LOC0=$(date -d @${T0%.*} +%T)
hito(){ grep -q "^$1=" $D/hitos.txt || echo "$1=$(date +%s.%N) # $(date +%T.%3N) ${2:-}" >> $D/hitos.txt; }
OCL=/home/openclaw/.openclaw/logs/openclaw-$(date +%F).log
while :; do
  now=$(date +%s); [ $((now-${T0%.*})) -gt $TMAX ] && { hito timeout; break; }
  activo=$(curl -s -m2 127.0.0.1:9093/api/v2/alerts?active=true | jq -r --arg a "$AL" --arg n "$NODO" '[.[]|select(.labels.alertname==$a and .labels.nodo==$n and .status.state=="active")]|length')
  [ "${activo:-0}" -gt 0 ] && hito firing
  if grep -q "^firing=" $D/hitos.txt; then
    a=$(jq -r --arg t "$ISO0" --arg n "$NODO" 'select(.agente=="hermes" and .nodo==$n and .ts>$t) | .herramienta+" "+.id' /var/log/ops-mcp/auditoria.jsonl | head -1)
    [ -n "$a" ] && hito accion "$a"
    r=$(jq -r --arg t "$ISO0" --arg n "$NODO" 'select(.agente=="hermes" and .nodo==$n and .ts>$t and .herramienta=="reiniciar_servicio") | .resultado+" "+.id' /var/log/ops-mcp/auditoria.jsonl | head -1)
    [ -n "$r" ] && hito reinicio "$r"
    c=$(curl -s -o /dev/null -m2 -w %{http_code} "$URL"); [[ "$c" =~ ^[23] ]] && hito recuperado "HTTP $c"
    [ "${activo:-0}" -eq 0 ] && grep -q "^recuperado=" $D/hitos.txt && hito resuelta
  fi
  if grep -q "^resuelta=" $D/hitos.txt; then
    TR=$(grep ^resuelta= $D/hitos.txt | cut -d= -f2 | cut -d' ' -f1); TRL=$(date -d @${TR%.*} +%FT%T)
    v=$(grep "hook agent run completed" $OCL 2>/dev/null | grep '"delivered":true' | grep -oE '"time":"[^"]+"' | cut -d'"' -f4 | awk -v t="$TRL" 'substr($0,1,19)>t' | head -1)
    [ -n "$v" ] && { hito verificado "openclaw $v"; break; }
  fi
  sleep 1
done
cp $D/hitos.txt /root/pruebas/$PR/ejec-$N.hitos.txt
