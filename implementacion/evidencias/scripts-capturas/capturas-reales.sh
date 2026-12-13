#!/usr/bin/env bash
# Muestra, una pantalla a la vez, las verificaciones REALES en los servidores para capturarlas con Cmd+Shift+4, espacio, clic en la ventana.
SM=root@IP_PUBLICA_SERVERMAIN; J="-J $SM"
p(){ clear; echo "### $1"; echo; }
s(){ printf '\033[32m%s:~#\033[0m %s\n' "$1" "$2"; }
espera(){ echo; read -rp "[Captura esta ventana y pulsa Enter para la siguiente] " _; }
p "13 · Prometheus y Alertmanager instalados y validados (servermain)"
ssh -q $SM 'for c in "prometheus --version 2>&1 | head -1" "alertmanager --version 2>&1 | head -1" "promtool check config /etc/prometheus/prometheus.yml" "amtool check-config /etc/alertmanager/alertmanager.yml" "systemctl is-active prometheus alertmanager blackbox_exporter node_exporter" "ss -ltn | grep -E \":(9090|9093|9115|9100) \""; do printf "\033[32mroot@servermain:~#\033[0m %s\n" "$c"; bash -c "$c"; echo; done'; espera
p "14 · Objetivos de Prometheus (estado)"
s mac "bash desplegar-desde-mac.sh estado"; (cd ~/nodos/implementacion/scripts && bash desplegar-desde-mac.sh estado); espera
p "15 · Reglas de alerta"
ssh -q $SM 'printf "\033[32mroot@servermain:~#\033[0m promtool check rules /etc/prometheus/reglas/alertas.yml\n"; promtool check rules /etc/prometheus/reglas/alertas.yml; echo; printf "\033[32mroot@servermain:~#\033[0m curl -s 127.0.0.1:9090/api/v1/rules | jq ...\n"; curl -s 127.0.0.1:9090/api/v1/rules | jq -r ".data.groups[].rules[] | \"\(.name)  \(.health)  \(.state)\""'; espera
for n in "11 nodo1-apache 9117 apache2" "12 nodo2-nginx 9113 nginx" "13 nodo3-mariadb 9104 mariadb" "14 nodo4-postgres 9187 docker" "15 nodo5-docker 8080 docker"; do set -- $n
p "16 · $2: servicio y exporters"
ssh -q $J root@10.20.10.$1 "printf '\033[32mroot@$2:~#\033[0m systemctl is-active node_exporter $4\n'; systemctl is-active node_exporter $4; echo; printf '\033[32mroot@$2:~#\033[0m curl -s 10.20.10.$1:9100/metrics | grep -v ^# | head -3\n'; curl -s 10.20.10.$1:9100/metrics | grep -v '^#' | head -3; echo; printf '\033[32mroot@$2:~#\033[0m curl -s 10.20.10.$1:$3/metrics | grep -v ^# | head -3\n'; curl -s 10.20.10.$1:$3/metrics | grep -v '^#' | head -3 | cut -c1-150; echo; printf '\033[32mroot@$2:~#\033[0m ufw status | head -8\n'; ufw status | head -8"; espera; done
p "17 · ops-mcp: auditoría"
ssh -q $SM 'printf "\033[32mroot@servermain:~#\033[0m tail -n 8 /var/log/ops-mcp/auditoria.jsonl | jq -c ...\n"; tail -n 8 /var/log/ops-mcp/auditoria.jsonl | jq -c "{ts,agente,herramienta,nodo,resultado}"'; espera
p "18 · Hermes conectado a ops-mcp"
ssh -q $SM 'printf "\033[32mhermes@servermain:~\$\033[0m hermes --version; hermes mcp test ops\n"; cd /tmp; sudo -iu hermes /home/hermes/.local/bin/hermes --version | head -1; sudo -iu hermes /home/hermes/.local/bin/hermes mcp test ops </dev/null'; espera
clear; echo "Listo."
