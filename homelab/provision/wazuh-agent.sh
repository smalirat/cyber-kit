#!/usr/bin/env bash
# Instala el agente Wazuh y auditd en un Linux del lab (proyecto 0.3).
# El agente se inscribe solo en el SIEM; si el SIEM está apagado, reintenta hasta que aparezca.
# Uso: wazuh-agent.sh manager=10.10.20.10 version=4.14.11
set -euo pipefail

MANAGER="" VERSION=""
for arg in "$@"; do
  case "${arg%%=*}" in manager) MANAGER="${arg#*=}" ;; version) VERSION="${arg#*=}" ;; esac
done
[[ -n "$MANAGER" && -n "$VERSION" ]] || { echo "Uso: $0 manager=<ip> version=<x.y.z>" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive

# --- Repositorio oficial de Wazuh, con la clave de firma ---
if [[ ! -f /etc/apt/sources.list.d/wazuh.list ]]; then
  curl -sSf https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --dearmor -o /usr/share/keyrings/wazuh.gpg
  echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list
  apt-get update -qq
fi

# --- Agente (versión fija: nunca más nuevo que el manager) ---
if [[ "$(dpkg-query -W -f '${Version}' wazuh-agent 2>/dev/null || true)" != "${VERSION}-1" ]]; then
  WAZUH_MANAGER="$MANAGER" apt-get install -y -qq --allow-change-held-packages "wazuh-agent=${VERSION}-1" > /dev/null
  apt-mark hold wazuh-agent > /dev/null      # Que un apt upgrade no lo actualice por su cuenta
fi

# --- auditd: registra ejecución de comandos como root y cambios en archivos de identidad ---
apt-get install -y -qq auditd > /dev/null
cat > /etc/audit/rules.d/homelab.rules <<'EOF'
# Reglas del homelab (provision/wazuh-agent.sh).
# Las claves (-k) son las que Wazuh reconoce en etc/lists/audit-keys: con otras claves el evento llega pero no genera alerta.
#   audit-wazuh-w -> escritura (regla "Audit: Watch - Write access") | audit-wazuh-c -> comando ("Audit: Command")
-w /etc/passwd -p wa -k audit-wazuh-w
-w /etc/shadow -p wa -k audit-wazuh-w
-w /etc/sudoers -p wa -k audit-wazuh-w
-w /etc/sudoers.d/ -p wa -k audit-wazuh-w
# Comandos ejecutados como root por un usuario que inició sesión (auid = quién se logueó, aunque después use sudo)
-a always,exit -F arch=b64 -S execve -F euid=0 -F auid>=1000 -F auid!=unset -k audit-wazuh-c
EOF
augenrules --load > /dev/null
systemctl enable --now auditd > /dev/null 2>&1

# --- Logs que lee el agente, además de los que trae por defecto ---
# Bloque propio entre marcas: al reprovisionar se reemplaza en vez de duplicarse
CONF=/var/ossec/etc/ossec.conf
sed -i '/<!-- homelab:inicio -->/,/<!-- homelab:fin -->/d' "$CONF"
cat >> "$CONF" <<'EOF'
<!-- homelab:inicio -->
<ossec_config>
  <localfile><log_format>syslog</log_format><location>/var/log/syslog</location></localfile>    <!-- dnsmasq, sshd, etc. -->
  <localfile><log_format>syslog</log_format><location>/var/log/kern.log</location></localfile>  <!-- drops del firewall (router) -->
  <localfile><log_format>audit</log_format><location>/var/log/audit/audit.log</location></localfile>
</ossec_config>
<!-- homelab:fin -->
EOF

systemctl daemon-reload
systemctl enable wazuh-agent > /dev/null 2>&1
systemctl restart wazuh-agent
echo "[wazuh-agent] $(hostname): agente ${VERSION} instalado, reportando a ${MANAGER}"
