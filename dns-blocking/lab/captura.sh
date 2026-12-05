#!/usr/bin/env bash
# "Lo que ve el ISP": captura y resumen en el router del homelab (proyecto 5.5).
# La instala scripts/Invoke-Escenario.ps1 como /usr/local/bin/lab-captura. Corre como root.
#
#   lab-captura preparar               -> instala tcpdump y tshark si faltan
#   lab-captura start <nombre> <ip>    -> captura en segundo plano el tráfico de <ip> en la placa de corp
#   lab-captura stop  <nombre>         -> corta la captura y muestra el resumen
#   lab-captura resumen <nombre>       -> qué vio el ISP: consultas DNS, SNI de TLS y destinos
#   lab-captura b64 <nombre>           -> el pcap en Base64 (para bajarlo al host sin scp)
set -euo pipefail

DIR=/var/tmp/lab-capturas
mkdir -p "$DIR"

# Placa del router en corp (10.10.10.1). Del lado de corp el router ve al cliente como lo vería su ISP.
corp_if() { ip -o -4 addr show | awk '$4 ~ /^10\.10\.10\.1\// && !f {print $2; f=1}'; }

ts() { tshark -r "$1" "${@:2}" 2>/dev/null; }   # tshark avisa que corre como root: se descarta ese ruido

resumen() {
  local pcap="$DIR/$1.pcap"
  [[ -s "$pcap" ]] || { echo "No hay captura '$1'" >&2; exit 1; }

  echo "=== Lo que vio el ISP en '$1' ($(ts "$pcap" | wc -l) paquetes) ==="
  echo
  echo "--- Consultas DNS legibles (puerto 53, sin cifrar) ---"
  ts "$pcap" -Y 'dns.flags.response == 0' -T fields -E separator='  ' \
     -e ip.dst -e dns.qry.type -e dns.qry.name | sort | uniq -c | sed 's/^/  /'
  echo
  echo "--- Respuestas DNS legibles (el ISP también ve la IP que te dieron) ---"
  ts "$pcap" -Y 'dns.flags.response == 1 && dns.a' -T fields -E separator='  ' \
     -e ip.src -e dns.qry.name -e dns.a | sort -u | sed 's/^/  /'
  echo
  echo "--- Inicios de TLS (ClientHello): destino y SNI en texto plano ---"
  ts "$pcap" -Y 'tls.handshake.type == 1' -T fields -E separator='  ' \
     -e ip.dst -e tcp.dstport -e tls.handshake.extensions_server_name | sort | uniq -c | sed 's/^/  /'
  echo
  echo "--- Todos los destinos (aunque el contenido vaya cifrado) ---"
  local ip; ip="$(cat "$DIR/$1.ip")"
  ts "$pcap" -Y "ip.src == $ip && ((tcp.flags.syn == 1 && tcp.flags.ack == 0) || udp)" \
     -T fields -e ip.dst -e tcp.dstport -e udp.dstport \
     | awk -F'\t' '{proto = ($2 != "") ? "tcp" : "udp"; print $1 ":" $2 $3 "/" proto}' \
     | sort | uniq -c | sed 's/^/  /'
}

case "${1:-}" in
  preparar)
    if ! command -v tshark >/dev/null || ! command -v tcpdump >/dev/null; then
      export DEBIAN_FRONTEND=noninteractive
      echo "wireshark-common wireshark-common/install-setuid boolean false" | debconf-set-selections
      apt-get update -qq
      apt-get install -y -qq tcpdump tshark >/dev/null
    fi
    echo "[lab-captura] listo en $(hostname): placa de corp = $(corp_if)"
    ;;
  start)
    name="$2" ip="$3" pcap="$DIR/$2.pcap"
    pkill -INT -f "tcpdump .*-w $pcap" 2>/dev/null || true
    rm -f "$pcap"
    echo "$ip" > "$DIR/$name.ip"
    # Sólo el cliente, sin los agentes de Wazuh (1514/1515): no son parte del experimento.
    # -U escribe paquete por paquete: el archivo existe (con su cabecera) apenas tcpdump arranca.
    setsid nohup tcpdump -i "$(corp_if)" -U -s 0 -w "$pcap" \
      "host $ip and not port 1514 and not port 1515" >/dev/null 2>&1 </dev/null &
    for _ in $(seq 40); do [[ -s "$pcap" ]] && break; sleep 0.25; done
    [[ -s "$pcap" ]] || { echo "tcpdump no arrancó" >&2; exit 1; }
    echo "[lab-captura] capturando '$name' (host $ip)"
    ;;
  stop)
    pcap="$DIR/$2.pcap"
    pkill -INT -f "tcpdump .*-w $pcap" 2>/dev/null || true
    for _ in $(seq 20); do pgrep -f "tcpdump .*-w $pcap" >/dev/null || break; sleep 0.25; done
    resumen "$2"
    ;;
  resumen) resumen "$2" ;;
  b64)     base64 -w0 "$DIR/$2.pcap" ;;
  *)       echo "uso: lab-captura preparar|start|stop|resumen|b64" >&2; exit 2 ;;
esac
