#!/bin/bash
# pr01.sh <ejecucion>  — PR-01 Caída de Apache en nodo1 (se lanza desde el Mac)
set -u; N=$1; SM=root@IP_PUBLICA_SERVERMAIN; N1=root@10.20.10.11
OUT=~/nodos/evidencias/pruebas/PR-01; mkdir -p $OUT
ssh -o BatchMode=yes $SM "nohup bash /root/medir.sh PR-01 $N ServicioWebCaido nodo1-apache http://10.20.10.11/ 900 >/root/pruebas-medir-PR-01-$N.log 2>&1 &"
sleep 3
ssh -o BatchMode=yes -J $SM $N1 'echo "falla=$(date +%s.%N) # $(date +%T.%3N) systemctl stop apache2"; systemctl stop apache2; systemctl is-active apache2' | tee $OUT/ejec-$N.falla.txt
# esperar fin de medición
until ssh -o BatchMode=yes $SM "test -f /root/pruebas/PR-01/ejec-$N.hitos.txt"; do sleep 10; done
ssh -o BatchMode=yes $SM "cat /root/pruebas/PR-01/ejec-$N.hitos.txt" > $OUT/ejec-$N.hitos.txt
if grep -q ^timeout= $OUT/ejec-$N.hitos.txt; then
  ssh -o BatchMode=yes -J $SM $N1 'systemctl is-active apache2 || { systemctl start apache2; echo "recuperacion MANUAL por timeout $(date +%T)"; }' | tee -a $OUT/ejec-$N.falla.txt
fi
cat $OUT/ejec-$N.falla.txt $OUT/ejec-$N.hitos.txt
