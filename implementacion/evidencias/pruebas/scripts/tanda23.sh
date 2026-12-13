#!/bin/bash
# tanda23.sh — Tanda 2 (PR-03, PR-06, PR-02, PR-09 ×3 intercaladas) y Tanda 3 (PR-05, PR-07 ×3 intercaladas).
# Respeta la ventana de ops-mcp (1 reinicio por servicio cada 15 min): PR-03 y PR-06 de cada ronda esperan
# 16 min desde el reinicio de la ronda anterior. Guardián: si una prueba devuelve 3 (cuota), se detiene todo.
S=~/nodos/evidencias/pruebas/scripts; P=~/nodos/evidencias/pruebas; EST=$P/estado-tandas.txt
log(){ echo "$(date '+%F %T') $*" | tee -a $EST; }
esperar_ventana(){ # $1=PR $2=N : espera 16 min desde el reinicio de la ejecución anterior
  local f=$P/$1/ejec-$(( $2 - 1 )).hitos.txt; [ -f "$f" ] || return 0
  local r=$(grep ^reinicio= $f | cut -d= -f2 | cut -d. -f1); [ -z "$r" ] && return 0
  local obj=$(( r + 16*60 )); [ $(date +%s) -lt $obj ] && log "esperando ventana de 15 min para $1 ejec $2 (hasta $(date -r $obj +%T))"
  while [ $(date +%s) -lt $obj ]; do sleep 15; done; }
correr(){ log "inicio $1 ejec $2"; if [ $1 = PR-09 ]; then $S/pr09.sh $2; else $S/prueba.sh $1 $2; fi; rc=$?
  log "fin $1 ejec $2 rc=$rc $(cat $P/$1/ejec-$2.resumen.txt 2>/dev/null)"
  [ $rc -eq 3 ] && { log "GUARDIAN DE CUOTA: detenido. Servicio restaurado. Reanudar tras el reinicio de cuota."; exit 3; }; return 0; }
log "=== Tanda 2 ==="
for n in 1 2 3; do
  esperar_ventana PR-03 $n; correr PR-03 $n
  esperar_ventana PR-06 $n; correr PR-06 $n
  correr PR-02 $n
  correr PR-09 $n
done
log "=== Tanda 3 ==="
for n in 1 2 3; do correr PR-05 $n; correr PR-07 $n; done
log "=== Tandas 2 y 3 terminadas ==="
