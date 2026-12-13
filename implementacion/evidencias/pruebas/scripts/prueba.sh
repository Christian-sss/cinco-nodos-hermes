#!/bin/bash
# prueba.sh <PR> <N> — provoca la falla, mide con medir2.sh (servermain), restaura y recoge evidencias.
# Salida: ~/nodos/evidencias/pruebas/<PR>/ejec-<N>.*   Código 3 = guardián de cuota activado.
set -u; PR=$1; N=$2; SM=root@IP_PUBLICA_SERVERMAIN
OUT=~/nodos/evidencias/pruebas/$PR; mkdir -p $OUT; LOG=$OUT/ejec-$N.falla.txt; : > $LOG
nodo(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -J $SM root@$1 "$2"; }
case $PR in
 PR-03) IP=10.20.10.13; AL=MariaDBCaida; NO=nodo3-mariadb; SAL='curl -s -m2 10.20.10.13:9104/metrics | grep -q "^mysql_up 1"'
        FALLA='systemctl stop mariadb; systemctl is-active mariadb'; REST='systemctl is-active mariadb || systemctl start mariadb'; MODO=auto;;
 PR-06) IP=10.20.10.15; AL=ServicioWebCaido; NO=nodo5-docker; SAL='curl -sf -m2 -o /dev/null http://10.20.10.15:8088/'
        FALLA='docker stop web-demo; docker inspect -f "{{.State.Status}}" web-demo'; REST='[ "$(docker inspect -f {{.State.Running}} web-demo)" = true ] || docker start web-demo'; MODO=auto;;
 PR-02) IP=10.20.10.12; AL=ServicioWebCaido; NO=nodo2-nginx; SAL='curl -sf -m2 -o /dev/null http://10.20.10.12/'
        FALLA='echo "esto_no_es_una_directiva_valida;   # PR-02: error de sintaxis provocado" > /etc/nginx/conf.d/zz-pr02-rota.conf; nginx -t 2>&1 | tail -1; systemctl stop nginx; systemctl is-active nginx'
        REST='rm -f /etc/nginx/conf.d/zz-pr02-rota.conf; nginx -t 2>&1 | tail -1; systemctl start nginx; systemctl is-active nginx'; MODO=escala;;
 PR-05) IP=10.20.10.14; AL=DiscoCasiLleno; NO=nodo4-postgres
        SAL='[ "$(curl -s -m3 "127.0.0.1:9090/api/v1/query" --data-urlencode "query=(node_filesystem_avail_bytes{nodo=\"nodo4-postgres\",mountpoint=\"/\"}/node_filesystem_size_bytes{nodo=\"nodo4-postgres\",mountpoint=\"/\"})*100" | jq -r ".data.result[0].value[1]|tonumber|floor")" -ge 10 ]'
        FALLA='T=$(df -B1 --output=size / | tail -1); A=$(df -B1 --output=avail / | tail -1); L=$(( A - T*7/100 )); fallocate -l $L /var/tmp/pr05-relleno.img; df -h / | tail -1'
        REST='rm -f /var/tmp/pr05-relleno.img; df -h / | tail -1'; MODO=escala;;
 PR-07) IP=10.20.10.13; AL=NodoSinRespuesta; NO=nodo3-mariadb; SAL='curl -s -m2 -o /dev/null 10.20.10.13:9100/metrics'
        FALLA='systemd-run --unit=pr07-revertir --on-active=300 /usr/sbin/iptables -D INPUT -s 10.20.10.10 -j DROP >/dev/null 2>&1; systemctl list-timers pr07-revertir.timer --no-legend | cut -c1-60; systemd-run --unit=pr07-aislar --on-active=3 /usr/sbin/iptables -I INPUT 1 -s 10.20.10.10 -j DROP >/dev/null 2>&1; echo "aislamiento en 3 s; reversión automática programada a los 300 s"'
        REST='iptables -C INPUT -s 10.20.10.10 -j DROP 2>/dev/null && iptables -D INPUT -s 10.20.10.10 -j DROP; echo "regla presente: $(iptables -C INPUT -s 10.20.10.10 -j DROP 2>/dev/null && echo si || echo no)"'; MODO=timer;;
 *) echo "PR desconocida"; exit 1;;
esac
ssh -o BatchMode=yes $SM "nohup bash /root/medir2.sh $PR $N $AL $NO '$SAL' 1200 >/root/medir-$PR-$N.log 2>&1 &"
sleep 3
{ nodo $IP "echo \"falla=\$(date +%s.%N) # \$(date +%T.%3N)\""; nodo $IP "$FALLA"; } >> $LOG 2>&1
H(){ ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 $SM "cat /root/pruebas/$PR/ejec-$N/hitos.txt" 2>/dev/null; }
restaurado=no; t0=$(date +%s)
while :; do
  h=$(H); echo "$h" | grep -q '^fin' && break
  if echo "$h" | grep -qE '^(cuota|timeout)='; then break; fi
  el=$(( $(date +%s) - t0 ))
  if [ $MODO = escala ] && [ $restaurado = no ] && { echo "$h" | grep -q '^hermes=' || [ $el -gt 420 ]; }; then
     sleep 5; { nodo $IP "echo \"restauracion_manual=\$(date +%s.%N) # \$(date +%T.%3N) (tras escalamiento de Hermes)\"; $REST"; } >> $LOG 2>&1; restaurado=si; fi
  if [ $MODO = timer ] && [ $el -gt 420 ] && [ $restaurado = no ]; then nodo $IP "$REST" >> $LOG 2>&1 && restaurado=si; fi
  sleep 5
done
h=$(H); echo "$h" > $OUT/ejec-$N.hitos.txt
# restauración de seguridad (si Hermes no reparó, cuota, timeout)
nodo $IP "$REST" > $OUT/ejec-$N.estado-final.txt 2>&1
~/nodos/evidencias/pruebas/scripts/recoger2.sh $PR $N $NO
echo "$h" | grep -q '^cuota=' && exit 3
exit 0
