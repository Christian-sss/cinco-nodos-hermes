#!/bin/bash
# Ejecuciones 2 y 3 de PR-01, cada una ≥16 min después del último reinicio (ventana de ops-mcp de 15 min)
S=~/nodos/evidencias/pruebas/scripts
for N in 2 3; do
  P=$((N-1)); R=$(grep ^reinicio= ~/nodos/evidencias/pruebas/PR-01/ejec-$P.hitos.txt | cut -d= -f2 | cut -d. -f1)
  [ -z "$R" ] && R=$(date +%s)
  objetivo=$((R + 16*60)); while [ $(date +%s) -lt $objetivo ]; do sleep 15; done
  $S/pr01.sh $N > ~/nodos/evidencias/pruebas/pr01-ejec$N.out 2>&1
  $S/recoger.sh PR-01 $N nodo1-apache
done
