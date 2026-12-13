#!/bin/bash
# medir2.sh <PR> <N> <alertname> <nodo> "<comando de salud>" [timeout_s]
# Corre en servermain ANTES de provocar la falla. Hitos (epoch # hora local):
#   firing     alerta activa en Alertmanager (API v2, sondeo cada 1 s)
#   accion     primera entrada de Hermes en la auditoría para ese nodo
#   reinicio   reiniciar_servicio de Hermes (resultado + id), si lo hubo
#   hermes     Hermes termina su turno (reporte o escalamiento enviado a Telegram)
#   recuperado el comando de salud vuelve a dar éxito (misma fuente que blackbox/exporter)
#   resuelta   la alerta deja de estar activa
#   verificado OpenClaw entrega su respuesta tras la resolución
#   cuota      guardián: error 429 de Gemini en Hermes u OpenClaw → se aborta la medición
set -u
PR=$1; N=$2; AL=$3; NODO=$4; SALUD=$5; TMAX=${6:-1200}
D=/root/pruebas/$PR/ejec-$N; rm -rf $D; mkdir -p $D; T0=$(date +%s.%N); echo "inicio_medicion=$T0" > $D/hitos.txt
ISO0=$(date -u -d @${T0%.*} +%FT%T); LOC0=$(date -d @${T0%.*} '+%F %T'); JL0=$(date -d @${T0%.*} '+%F %T')
hito(){ grep -q "^$1=" $D/hitos.txt || echo "$1=$(date +%s.%N) # $(date +%T.%3N) ${2:-}" >> $D/hitos.txt; }
tiene(){ grep -q "^$1=" $D/hitos.txt; }
HL=/home/hermes/.hermes/logs/agent.log; H0=$(wc -l < $HL)
OCL=/home/openclaw/.openclaw/logs/openclaw-$(date +%F).log
while :; do
  now=$(date +%s); [ $((now-${T0%.*})) -gt $TMAX ] && { hito timeout; break; }
  # guardián de cuota
  if tail -n +$((H0+1)) $HL | grep -qE "HTTP 429|RESOURCE_EXHAUSTED"; then hito cuota "hermes 429"; break; fi
  if journalctl -u openclaw-gateway --since "$JL0" --no-pager -o cat 2>/dev/null | grep -qiE "rate-limited|RESOURCE_EXHAUSTED"; then hito cuota "openclaw 429"; break; fi
  activo=$(curl -s -m2 '127.0.0.1:9093/api/v2/alerts?active=true' | jq -r --arg a "$AL" --arg n "$NODO" '[.[]|select(.labels.alertname==$a and .labels.nodo==$n and .status.state=="active")]|length')
  [ "${activo:-0}" -gt 0 ] && hito firing
  if tiene firing; then
    a=$(jq -r --arg t "$ISO0" --arg n "$NODO" 'select(.agente=="hermes" and .nodo==$n and .ts>$t) | .herramienta+" "+.id' /var/log/ops-mcp/auditoria.jsonl | head -1); [ -n "$a" ] && hito accion "$a"
    r=$(jq -r --arg t "$ISO0" --arg n "$NODO" 'select(.agente=="hermes" and .nodo==$n and .ts>$t and .herramienta=="reiniciar_servicio") | .resultado+" "+.id' /var/log/ops-mcp/auditoria.jsonl | head -1); [ -n "$r" ] && hito reinicio "$r"
    k=$(jq -r --arg t "$ISO0" --arg n "$NODO" 'select(.agente=="hermes" and .nodo==$n and .ts>$t and .herramienta=="terminar_consulta") | .resultado+" "+.id' /var/log/ops-mcp/auditoria.jsonl | head -1); [ -n "$k" ] && hito cancelacion "$k"
    n2=$(tail -n +$((H0+1)) $HL | grep -c "Turn ended"); [ "$n2" -ge 2 ] && hito hermes2
    tail -n +$((H0+1)) $HL | grep -q "Turn ended" && hito hermes
    bash -c "$SALUD" >/dev/null 2>&1 && hito recuperado
    [ "${activo:-0}" -eq 0 ] && tiene recuperado && hito resuelta
  fi
  if tiene resuelta; then
    TR=$(grep ^resuelta= $D/hitos.txt | cut -d= -f2 | cut -d' ' -f1); TRL=$(date -d @${TR%.*} +%FT%T)
    v=$(grep "hook agent run completed" $OCL 2>/dev/null | grep '"delivered":true' | grep -oE '"time":"[^"]+"' | cut -d'"' -f4 | awk -v t="$TRL" 'substr($0,1,19)>t' | head -1)
    [ -n "$v" ] && { hito verificado "openclaw $v"; break; }
  fi
  sleep 1
done
echo fin >> $D/hitos.txt
