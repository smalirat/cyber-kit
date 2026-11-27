#!/usr/bin/env bash
# Instala Wazuh all-in-one (indexer + manager + dashboard) en el SIEM del lab (proyecto 0.3).
# Corre después de linux-client.sh, así que la descarga ya sale por el router.
# Uso: siem.sh version=4.14.11 port=8443   (port: puerto del host donde se publica el dashboard)
set -euo pipefail

VERSION="" PORT="8443"
for arg in "$@"; do
  case "${arg%%=*}" in version) VERSION="${arg#*=}" ;; port) PORT="${arg#*=}" ;; esac
done
[[ -n "$VERSION" ]] || { echo "Uso: $0 version=<x.y.z>" >&2; exit 1; }
MAJOR="${VERSION%.*}"   # 4.14.11 -> 4.14 (el instalador oficial se publica por versión menor)

# ¿Instalado? Se mira el paquete, no el servicio: un manager caído (p. ej. por timeout al bootear) no significa "no instalado"
if dpkg-query -W -f '${Status}' wazuh-manager 2>/dev/null | grep -q "install ok installed"; then
  echo "[siem] Wazuh ya está instalado: $(/var/ossec/bin/wazuh-control info -v)"
else
  cd /root
  curl -sSfO "https://packages.wazuh.com/${MAJOR}/wazuh-install.sh"
  echo "[siem] Instalando Wazuh ${MAJOR} all-in-one (tarda 15-30 minutos)..."
  # -a: all-in-one en un solo nodo | -i: ignora el chequeo de hardware (pide 2 vCPU; en modo NEM usamos 1, ver D-03)
  bash wazuh-install.sh -a -i > /root/wazuh-install.log 2>&1 || { tail -n 30 /root/wazuh-install.log; exit 1; }
fi

# Con 1 vCPU en modo NEM, el manager y el indexer tardan más que los 90 s que systemd espera por defecto
# y quedan "failed" al bootear aunque sigan arrancando. Más tiempo de arranque (drop-in, no se toca la unidad original):
for svc in wazuh-manager wazuh-indexer; do
  mkdir -p "/etc/systemd/system/${svc}.service.d"
  printf '[Service]\nTimeoutStartSec=600\n' > "/etc/systemd/system/${svc}.service.d/10-homelab-timeout.conf"
done
systemctl daemon-reload

# Credenciales: sólo root las puede leer. Se escribe a un temporal y después se mueve: si algo falla, no se trunca el archivo bueno.
PASSWORDS=/root/wazuh-passwords.txt
if [[ ! -s "$PASSWORDS" ]]; then
  if [[ -f /root/wazuh-install-files.tar ]]; then
    tar -O -xf /root/wazuh-install-files.tar wazuh-install-files/wazuh-passwords.txt > "$PASSWORDS.tmp"
  else
    # Sin el tar del instalador (se borra si el instalador falla) las contraseñas se pierden: se regeneran con la herramienta oficial
    echo "[siem] No hay archivo de contraseñas: regenerándolas con wazuh-passwords-tool.sh"
    curl -sSfo /root/wazuh-passwords-tool.sh "https://packages.wazuh.com/${MAJOR}/wazuh-passwords-tool.sh"
    systemctl is-active --quiet wazuh-manager || systemctl start wazuh-manager
    bash /root/wazuh-passwords-tool.sh -a > "$PASSWORDS.tmp" 2>&1 || { tail -n 20 "$PASSWORDS.tmp"; exit 1; }
  fi
  install -m 600 "$PASSWORDS.tmp" "$PASSWORDS" && rm -f "$PASSWORDS.tmp"
fi

# Reglas propias del lab (drops del firewall del router)
install -m 660 -o root -g wazuh /dev/stdin /var/ossec/etc/rules/local_rules.xml <<'EOF'
<!-- Reglas propias del homelab (generadas por provision/siem.sh) -->
<group name="local,homelab,">
  <!-- Paquetes descartados por el firewall del router: el prefijo LAB-IN-DROP / LAB-FWD-DROP lo pone nftables (provision/router.sh).
       Las reglas de Wazuh forman un árbol: la regla integrada 4100 ("Firewall rules grouped", nivel 0 = sin alerta)
       agarra primero los logs de firewall del kernel, así que esta tiene que ser su hija (if_sid) para evaluarse. -->
  <rule id="100100" level="5">
    <if_sid>4100</if_sid>
    <match>LAB-IN-DROP |LAB-FWD-DROP </match>
    <description>Homelab: el firewall del router descartó un paquete</description>
    <group>firewall_drop,homelab_firewall,</group>
    <mitre><id>T1046</id></mitre>
  </rule>
</group>
EOF
/var/ossec/bin/wazuh-analysisd -t > /dev/null 2>&1 || { echo "[siem] Las reglas locales tienen errores" >&2; /var/ossec/bin/wazuh-analysisd -t; exit 1; }
systemctl restart wazuh-manager

# --- Utilidad de verificación usada por tests/Test-SIEM.ps1 ---
cat > /usr/local/bin/siem-check <<'EOF'
#!/usr/bin/env bash
# siem-check agents                     -> agentes conectados, separados por coma (ordenados)
# siem-check seen <agente> <grupo> [min] -> SEEN si el SIEM tiene alertas de ese agente con ese grupo de reglas
#                                          en los últimos <min> minutos (por defecto 60), si no NONE
case "${1:-}" in
  agents)
    sudo /var/ossec/bin/agent_control -lc | awk -F', ' '/ID: [0-9]+/ && !/ID: 000/ {sub(/Name: /, "", $2); print $2}' | sort | paste -sd, - ;;
  seen)
    # Dos formatos posibles: el del instalador (indexer_username/indexer_password) o el de wazuh-passwords-tool.sh
    pass="$(sudo awk -F"'" '/indexer_username: .admin./ {getline; print $2; exit}' /root/wazuh-passwords.txt)"
    [[ -n "$pass" ]] || pass="$(sudo awk '/password for user admin is/ {print $NF; exit}' /root/wazuh-passwords.txt)"
    query='{"query":{"bool":{"filter":[{"term":{"agent.name":"'"$2"'"}},{"term":{"rule.groups":"'"$3"'"}},{"range":{"timestamp":{"gte":"now-'"${4:-60}"'m"}}}]}}}'
    count="$(curl -sk -u "admin:$pass" -H 'Content-Type: application/json' "https://localhost:9200/wazuh-alerts-*/_count" -d "$query" |
             grep -o '"count":[0-9]*' | cut -d: -f2)"
    [[ "${count:-0}" -gt 0 ]] && echo SEEN || echo NONE ;;
  *) echo "uso: siem-check agents | seen <agente> <grupo> [minutos]" >&2; exit 2 ;;
esac
EOF
chmod 755 /usr/local/bin/siem-check

echo "[siem] OK: Wazuh $(/var/ossec/bin/wazuh-control info -v) — dashboard en https://localhost:${PORT} desde el host (usuario admin, contraseña en /root/wazuh-passwords.txt)"
