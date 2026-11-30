#!/usr/bin/env bash
# Configura la Kali del lab: todo el tráfico por el router, la placa NAT sólo para gestión (vagrant ssh).
#
# En la box kalilinux/rolling las placas las configura systemd-networkd (20-wired.network + el de Vagrant),
# igual que en Ubuntu, pero NetworkManager también corre y muestra las placas como "connected (externally)".
# Lección (D-16): un primer intento con nmcli funcionó hasta el reinicio, porque NetworkManager sólo
# reflejaba lo que configuraba networkd. Por eso acá:
#   - networkd: drop-ins como en linux-client.sh (persisten)
#   - NetworkManager: deja de manejar estas placas y resolv.conf
#   - resolv.conf fijo (Kali no usa systemd-resolved)
# Uso: kali-client.sh ip=10.10.99.10 gw=10.10.99.1 domain=lab.local
set -euo pipefail

IP="" GW="" DOMAIN="lab.local"
for arg in "$@"; do
  case "${arg%%=*}" in
    ip) IP="${arg#*=}" ;; gw) GW="${arg#*=}" ;; domain) DOMAIN="${arg#*=}" ;;
  esac
done
[[ -n "$IP" && -n "$GW" ]] || { echo "Uso: $0 ip=<ip> gw=<gateway> [domain=<dominio>]" >&2; exit 1; }

install -m 755 /tmp/lab-check /usr/local/bin/lab-check

LAB_IF="$(ip -o -4 addr show | awk -v ip="$IP" '{split($4, a, "/"); if (a[1] == ip) print $2}')"
NAT_IF="$(ip -o -4 addr show | awk '$4 ~ /^10\.0\.2\./ && !f {print $2; f=1}')"
[[ -n "$LAB_IF" && -n "$NAT_IF" ]] || { echo "No pude detectar las interfaces (lab=$LAB_IF nat=$NAT_IF)" >&2; exit 1; }

# Archivo .network que networkd usa REALMENTE para cada placa (mismo criterio que linux-client.sh)
unit_for_if() { networkctl status "$1" --no-pager 2>/dev/null | awk -F': ' '/Network File:/ && !f {gsub(/ /, "", $2); print $2; f=1}'; }
NAT_UNIT="$(unit_for_if "$NAT_IF")"
LAB_UNIT="$(unit_for_if "$LAB_IF")"
[[ -n "$NAT_UNIT" && -n "$LAB_UNIT" ]] || { echo "networkd no maneja $NAT_IF/$LAB_IF: esta box no es la esperada" >&2; exit 1; }

# --- NetworkManager: fuera de estas placas y de resolv.conf ---
install -d /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/90-homelab.conf <<EOF
# Generado por provision/kali-client.sh: las placas del lab las maneja systemd-networkd
[main]
dns=none
[keyfile]
unmanaged-devices=interface-name:${NAT_IF};interface-name:${LAB_IF}
EOF
systemctl reload NetworkManager 2>/dev/null || systemctl restart NetworkManager

# --- networkd: drop-ins persistentes ---
rm -f /etc/systemd/network/*.network.d/10-lab.conf
NAT_DROPIN="/etc/systemd/network/$(basename "$NAT_UNIT").d"
LAB_DROPIN="/etc/systemd/network/$(basename "$LAB_UNIT").d"
mkdir -p "$NAT_DROPIN" "$LAB_DROPIN"
cat > "$NAT_DROPIN/10-lab.conf" <<EOF
# Adaptador NAT de Vagrant: sólo gestión. Sin ruta por defecto, sin DNS, sin rutas a los DNS y sin IPv6.
[Network]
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
EOF
networkctl reload

# --- DNS: resolv.conf fijo apuntando al router ---
rm -f /etc/resolv.conf     # Puede ser un symlink de otro gestor
printf '# Generado por provision/kali-client.sh\nsearch %s\nnameserver %s\n' "$DOMAIN" "$GW" > /etc/resolv.conf

# --- Inmediato, sin cortar la sesión SSH de Vagrant ---
ip route replace default via "$GW" dev "$LAB_IF"
ip route flush dev "$NAT_IF" proto dhcp
sysctl -qw "net.ipv6.conf.$NAT_IF.accept_ra=0"
ip -6 route flush dev "$NAT_IF" proto ra 2>/dev/null || true

echo "[kali-client] $(hostname): gateway $(lab-check route) por $LAB_IF, DNS $GW"
