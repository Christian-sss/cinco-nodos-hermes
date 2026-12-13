#!/usr/bin/env bash
# servermain.sh — servidor central: Prometheus, Alertmanager, blackbox_exporter, node_exporter y ops-mcp.
# Ejecutar como root en servermain (10.20.10.10), desde la raíz del repositorio clonado:
#   bash implementacion/scripts/servermain.sh
# Hermes y OpenClaw se instalan después con servermain-agentes.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CONF="$REPO/implementacion/configuraciones"
ARCH="$(dpkg --print-architecture)"
PROM_VER="3.4.1"; AM_VER="0.28.1"; BB_VER="0.26.0"; NODE_EXP_VER="1.8.2"
export DEBIAN_FRONTEND=noninteractive

VPC_IFACE="$(ip -4 -o addr show | awk '$4 ~ /^10\.20\.10\./ {print $2; exit}')"
[ -n "$VPC_IFACE" ] || { echo "No hay IP 10.20.10.x. Habilita la VPC primero."; exit 1; }

echo "== 1/8 Sistema y paquetes"
# grub-pc: apuntar al disco raíz real (la imagen de Clouding trae un disco que no existe); solo BIOS
fijar_grub() {
  if dpkg -s grub-pc >/dev/null 2>&1 && [ ! -d /sys/firmware/efi ]; then
    local d; d="$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" | head -n1)"
    [ -n "$d" ] && echo "grub-pc grub-pc/install_devices multiselect /dev/$d" | debconf-set-selections && echo "grub-pc -> /dev/$d"
  fi
}
fijar_grub
apt-get update && apt-get -y -o Dpkg::Options::=--force-confold -o Dpkg::Options::=--force-confdef upgrade
apt-get install -y curl ca-certificates ufw sudo tar openssh-client python3 python3-venv python3-pip git jq
hostnamectl set-hostname servermain
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=200M\n' > /etc/systemd/journald.conf.d/limite.conf
systemctl restart systemd-journald

descargar() {  # descargar <url> <binario-dentro-del-tar> <destino>
  local TMP; TMP="$(mktemp -d)"
  curl -fsSL -o "$TMP/a.tgz" "$1"; tar xzf "$TMP/a.tgz" -C "$TMP"
  install -m 0755 "$(find "$TMP" -type f -name "$2" | head -n1)" "$3"; rm -rf "$TMP"
}
usuario() { id "$1" &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin "$1"; }
servicio() {  # servicio <nombre> <usuario> <ExecStart>
  cat > "/etc/systemd/system/$1.service" <<EOT
[Unit]
Description=$1
After=network-online.target
Wants=network-online.target
[Service]
User=$2
ExecStart=$3
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOT
}

echo "== 2/8 Prometheus $PROM_VER (solo 127.0.0.1:9090, retención 7 días)"
usuario prometheus
descargar "https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-${ARCH}.tar.gz" prometheus /usr/local/bin/prometheus
descargar "https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-${ARCH}.tar.gz" promtool /usr/local/bin/promtool
install -d -o prometheus -g prometheus /var/lib/prometheus
install -d /etc/prometheus/reglas
install -m 0640 -o root -g prometheus "$CONF/prometheus/prometheus.yml" /etc/prometheus/
install -m 0640 -o root -g prometheus "$CONF/prometheus/reglas/"*.yml /etc/prometheus/reglas/
promtool check config /etc/prometheus/prometheus.yml
servicio prometheus prometheus "/usr/local/bin/prometheus --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus --storage.tsdb.retention.time=7d --web.listen-address=127.0.0.1:9090"

echo "== 3/8 Alertmanager $AM_VER (solo 127.0.0.1:9093)"
usuario alertmanager
descargar "https://github.com/prometheus/alertmanager/releases/download/v${AM_VER}/alertmanager-${AM_VER}.linux-${ARCH}.tar.gz" alertmanager /usr/local/bin/alertmanager
descargar "https://github.com/prometheus/alertmanager/releases/download/v${AM_VER}/alertmanager-${AM_VER}.linux-${ARCH}.tar.gz" amtool /usr/local/bin/amtool
install -d -o alertmanager -g alertmanager /var/lib/alertmanager /etc/alertmanager
install -m 0640 -o root -g alertmanager "$CONF/alertmanager/alertmanager.yml" /etc/alertmanager/
amtool check-config /etc/alertmanager/alertmanager.yml
servicio alertmanager alertmanager "/usr/local/bin/alertmanager --config.file=/etc/alertmanager/alertmanager.yml --storage.path=/var/lib/alertmanager --web.listen-address=127.0.0.1:9093 --cluster.listen-address="

echo "== 4/8 blackbox_exporter $BB_VER (solo 127.0.0.1:9115) y node_exporter"
usuario blackbox; usuario node_exporter
descargar "https://github.com/prometheus/blackbox_exporter/releases/download/v${BB_VER}/blackbox_exporter-${BB_VER}.linux-${ARCH}.tar.gz" blackbox_exporter /usr/local/bin/blackbox_exporter
install -d /etc/blackbox; install -m 0640 -o root -g blackbox "$CONF/prometheus/blackbox.yml" /etc/blackbox/
servicio blackbox_exporter blackbox "/usr/local/bin/blackbox_exporter --config.file=/etc/blackbox/blackbox.yml --web.listen-address=127.0.0.1:9115"
descargar "https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXP_VER}/node_exporter-${NODE_EXP_VER}.linux-${ARCH}.tar.gz" node_exporter /usr/local/bin/node_exporter
servicio node_exporter node_exporter "/usr/local/bin/node_exporter --web.listen-address=127.0.0.1:9100"

echo "== 5/8 Usuario opsbot y su clave SSH (para ops-mcp)"
id opsbot &>/dev/null || useradd -m -s /bin/bash opsbot
install -d -m 700 -o opsbot -g opsbot /home/opsbot/.ssh
[ -f /home/opsbot/.ssh/opsbot ] || sudo -u opsbot ssh-keygen -t ed25519 -N '' -C opsbot@servermain -f /home/opsbot/.ssh/opsbot
echo ">> Clave pública de opsbot (úsala como OPSBOT_PUBKEY en comun.sh de cada nodo):"
cat /home/opsbot/.ssh/opsbot.pub

echo "== 6/8 ops-mcp (entorno Python aislado, auditoría en /var/log/ops-mcp)"
install -d -o opsbot -g opsbot /opt/ops-mcp /var/log/ops-mcp
cp "$REPO/implementacion/codigo/ops_mcp.py" /opt/ops-mcp/
chown opsbot:opsbot /opt/ops-mcp/ops_mcp.py
sudo -u opsbot python3 -m venv /opt/ops-mcp/venv
sudo -u opsbot /opt/ops-mcp/venv/bin/pip install --quiet "mcp[cli]>=1.9,<2"
# Lanzadores: cada agente ejecuta ops-mcp como opsbot (único usuario con la clave SSH)
for AG in hermes openclaw; do
cat > /usr/local/bin/ops-mcp-$AG <<EOT
#!/bin/sh
cd /opt/ops-mcp || exit 1   # FastMCP lee .env del directorio actual; evita el .env de secretos del agente
exec sudo -n -u opsbot /usr/bin/env OPS_AGENTE=$AG /opt/ops-mcp/venv/bin/python /opt/ops-mcp/ops_mcp.py
EOT
chmod 755 /usr/local/bin/ops-mcp-$AG
id $AG &>/dev/null || useradd -m -s /bin/bash $AG     # usuario propio de cada agente, sin sudo general
done
# Cada agente solo puede lanzar SU ops-mcp como opsbot (el permiso por agente no depende del modelo)
cat > /etc/sudoers.d/agentes <<'EOT'
hermes   ALL=(opsbot) NOPASSWD: /usr/bin/env OPS_AGENTE=hermes /opt/ops-mcp/venv/bin/python /opt/ops-mcp/ops_mcp.py
openclaw ALL=(opsbot) NOPASSWD: /usr/bin/env OPS_AGENTE=openclaw /opt/ops-mcp/venv/bin/python /opt/ops-mcp/ops_mcp.py
EOT
chmod 440 /etc/sudoers.d/agentes; visudo -cf /etc/sudoers.d/agentes

echo "== 7/8 Firewall: solo SSH público (con clave)"
ufw default deny incoming; ufw default allow outgoing
ufw allow 22/tcp comment 'SSH administrador (solo clave)'
ufw --force enable
cat > /etc/ssh/sshd_config.d/10-endurecido.conf <<'EOT'
PasswordAuthentication no
EOT
sshd -t && systemctl reload ssh

echo "== 8/8 Arranque de servicios"
systemctl daemon-reload
systemctl enable --now prometheus alertmanager blackbox_exporter node_exporter
sleep 3
systemctl --no-pager --lines=0 status prometheus alertmanager blackbox_exporter node_exporter | grep -E '●|Active:'
echo
echo "Listo. Comprueba los objetivos:  curl -s 127.0.0.1:9090/api/v1/targets | jq -r '.data.activeTargets[] | \"\(.labels.job) \(.labels.nodo) \(.health)\"'"
echo "Desde tu PC, para ver Prometheus:  ssh -L 9090:127.0.0.1:9090 root@IP_PUBLICA_SERVERMAIN  y abre http://localhost:9090"
