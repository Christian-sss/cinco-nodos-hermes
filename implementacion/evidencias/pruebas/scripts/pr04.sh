#!/bin/bash
# pr04.sh <N> — PR-04 Bloqueo en MariaDB: sesión A retiene un bloqueo de fila; sesión B espera.
# Hermes propone al DBA cancelar la consulta bloqueante; el DBA (Antony) aprueba en Telegram; Hermes llama
# terminar_consulta; OpenClaw verifica. Si en 15 min no hay cancelación, se limpian las sesiones a mano.
N=$1; SM=root@IP_PUBLICA_SERVERMAIN; OUT=~/nodos/evidencias/pruebas/PR-04; mkdir -p $OUT; LOG=$OUT/ejec-$N.falla.txt; : > $LOG
nodo(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -J $SM root@10.20.10.13 "$1"; }
nodo 'mariadb -e "CREATE DATABASE IF NOT EXISTS pruebas_pr04; CREATE TABLE IF NOT EXISTS pruebas_pr04.cuentas (id INT PRIMARY KEY, saldo INT) ENGINE=InnoDB; INSERT IGNORE INTO pruebas_pr04.cuentas VALUES (1,100),(2,200);"'
ssh -o BatchMode=yes $SM "nohup bash /root/medir2.sh PR-04 $N ConsultaBloqueadaMariaDB nodo3-mariadb 'curl -s -m2 10.20.10.13:9104/metrics | grep -q \"^mysql_global_status_innodb_row_lock_current_waits 0\$\"' 1200 >/root/medir-PR-04-$N.log 2>&1 &"
sleep 3
nodo 'echo "falla=$(date +%s.%N) # $(date +%T.%3N)"
nohup mariadb -e "START TRANSACTION; UPDATE pruebas_pr04.cuentas SET saldo=saldo+1 WHERE id=1; SELECT SLEEP(1200); COMMIT;" >/var/tmp/pr04-sesionA.log 2>&1 &
sleep 2
nohup mariadb -e "SET SESSION innodb_lock_wait_timeout=1200; UPDATE pruebas_pr04.cuentas SET saldo=saldo-1 WHERE id=1;" >/var/tmp/pr04-sesionB.log 2>&1 &
sleep 2; mariadb -t -e "SELECT ID, TIME, STATE, LEFT(INFO,80) AS consulta FROM information_schema.PROCESSLIST WHERE DB=\"pruebas_pr04\" OR INFO LIKE \"%pruebas_pr04%\";"' >> $LOG 2>&1
H(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 $SM "cat /root/pruebas/PR-04/ejec-$N/hitos.txt" 2>/dev/null; }
t0=$(date +%s); limpio=no
while :; do h=$(H); echo "$h" | grep -qE '^(fin|cuota=|timeout=)' && break
  if [ $(( $(date +%s)-t0 )) -gt 900 ] && [ $limpio = no ]; then
    nodo 'echo "limpieza_manual=$(date +%s.%N) # $(date +%T.%3N) (sin cancelación en 15 min)"; pkill -f "pruebas_pr04" ; sleep 1; mariadb -N -e "SELECT COUNT(*) FROM information_schema.PROCESSLIST WHERE INFO LIKE \"%pruebas_pr04%\" AND ID<>CONNECTION_ID();"' >> $LOG 2>&1; limpio=si; fi
  sleep 5; done
H > $OUT/ejec-$N.hitos.txt
nodo 'echo "### Estado final"; pkill -f "pruebas_pr04" 2>/dev/null; echo "sesiones de prueba restantes: $(mariadb -N -e "SELECT COUNT(*) FROM information_schema.PROCESSLIST WHERE INFO LIKE \"%pruebas_pr04%\" AND ID<>CONNECTION_ID();")"; echo "--- sesión A:"; cat /var/tmp/pr04-sesionA.log; echo "--- sesión B:"; cat /var/tmp/pr04-sesionB.log' > $OUT/ejec-$N.estado-final.txt 2>&1
~/nodos/evidencias/pruebas/scripts/recoger2.sh PR-04 $N nodo3-mariadb
