#!/usr/bin/env bash
# Configura un host Linux del lab para que use el router como gateway y DNS.
# El adaptador NAT de Vagrant (10.0.2.x) queda sólo para gestión (vagrant ssh).
# Uso: linux-client.sh ip=10.10.30.10 gw=10.10.30.1 domain=lab.local
set -euo pipefail

IP="" GW="" DOMAIN="lab.local"
for arg in "$@"; do
  case "${arg%%=*}" in
    ip) IP="${arg#*=}" ;; gw) GW="${arg#*=}" ;; domain) DOMAIN="${arg#*=}" ;;
  esac
done
[[ -n "$IP" && -n "$GW" ]] || { echo "Uso: $0 ip=<ip> gw=<gateway> [domain=<dominio>]" >&2; exit 1; }

LAB_IF="$(ip -o -4 addr show | awk -v ip="$IP" '{split($4, a, "/"); if (a[1] == ip) print $2}')"
NAT_IF="$(ip -o -4 addr show | awk '$4 ~ /^10\.0\.2\./ && !f {print $2; f=1}')"
[[ -n "$LAB_IF" && -n "$NAT_IF" ]] || { echo "No pude detectar las interfaces (lab=$LAB_IF nat=$NAT_IF)" >&2; exit 1; }

# Archivo .network que networkd usa REALMENTE para cada interfaz.
# No se puede deducir por el nombre: netplan puede generar "10-netplan-enp0s3.network" para la placa renombrada a eth0.
# awk lee TODA la entrada (sin `exit`): si cortara antes, networkctl recibiría SIGPIPE (141) y pipefail abortaría el script.
unit_for_if() { networkctl status "$1" --no-pager 2>/dev/null | awk -F': ' '/Network File:/ && !f {gsub(/ /, "", $2); print $2; f=1}'; }
NAT_UNIT="$(unit_for_if "$NAT_IF")"
LAB_UNIT="$(unit_for_if "$LAB_IF")"
[[ -n "$NAT_UNIT" && -n "$LAB_UNIT" ]] || { echo "No encontré las unidades de networkd para $NAT_IF/$LAB_IF" >&2; exit 1; }

# --- Persistente: drop-ins de networkd (sobreviven reboot y renovación DHCP) ---
rm -f /etc/systemd/network/*.network.d/10-lab.conf     # Limpia ejecuciones anteriores (idempotencia)
NAT_DROPIN="/etc/systemd/network/$(basename "$NAT_UNIT").d"
LAB_DROPIN="/etc/systemd/network/$(basename "$LAB_UNIT").d"
mkdir -p "$NAT_DROPIN" "$LAB_DROPIN"

cat > "$NAT_DROPIN/10-lab.conf" <<EOF
# Adaptador NAT de Vagrant: sólo gestión. Sin ruta por defecto, sin DNS, sin rutas a los DNS y sin IPv6,
# para que ningún tráfico pueda saltear el router del lab.
[Network]
DNSDefaultRoute=false
IPv6AcceptRA=no
[DHCPv4]
UseRoutes=false
UseDNS=false
RoutesToDNS=false
EOF

cat > "$LAB_DROPIN/10-lab.conf" <<EOF
# Todo el tráfico sale por el router del lab
[Network]
Gateway=${GW}
DNS=${GW}
Domains=~. ${DOMAIN}
EOF

networkctl reload

# --- Inmediato: aplicar en caliente sin cortar la sesión SSH de Vagrant ---
ip route replace default via "$GW" dev "$LAB_IF"
ip route flush dev "$NAT_IF" proto dhcp                  # Ruta por defecto y rutas a DNS aprendidas por DHCP
sysctl -qw "net.ipv6.conf.$NAT_IF.accept_ra=0"
ip -6 route flush dev "$NAT_IF" proto ra 2>/dev/null || true
resolvectl dns "$LAB_IF" "$GW"
resolvectl domain "$LAB_IF" "~." "$DOMAIN"
resolvectl default-route "$NAT_IF" false
resolvectl dns "$NAT_IF" "" 2>/dev/null || true

# --- Utilidad de verificación usada por los tests (el Vagrantfile la sube a /tmp/lab-check) ---
install -m 755 /tmp/lab-check /usr/local/bin/lab-check

echo "[linux-client] $(hostname): gateway $(lab-check route) por $LAB_IF, DNS $GW"
