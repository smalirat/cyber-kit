#!/usr/bin/env bash
# Instala Docker y levanta el catálogo de apps vulnerables de la DMZ (proyecto 0.4).
# El Vagrantfile copia dmz/compose.yml a /tmp/dmz-compose.yml antes de correr este script.
# Uso: dmz-apps.sh apps=juice-shop,dvwa,vampi
set -euo pipefail

APPS=""
for arg in "$@"; do
  case "${arg%%=*}" in apps) APPS="${arg#*=}" ;; esac
done
[[ -n "$APPS" ]] || { echo "Uso: $0 apps=<app1,app2,...>" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive

# --- Docker (paquetes de Ubuntu: suficientes para un lab y sin repos extra) ---
if ! command -v docker > /dev/null; then
  apt-get update -qq
  apt-get install -y -qq docker.io docker-compose-v2 > /dev/null
  systemctl enable --now docker > /dev/null 2>&1
fi

install -d /opt/dmz
install -m 644 /tmp/dmz-compose.yml /opt/dmz/compose.yml

# Un --profile por app
profiles=()
IFS=',' read -ra wanted <<< "$APPS"
for app in "${wanted[@]}"; do profiles+=(--profile "$app"); done
cd /opt/dmz
active="$(docker compose "${profiles[@]}" config --services)"

# Apps que se sacaron de la lista: se borran sus contenedores. Se buscan por la etiqueta que Compose pone a cada uno,
# porque con perfiles inactivos `docker compose down` ya no los "ve".
docker ps -a --filter label=com.docker.compose.project=dmz --format '{{.ID}} {{.Label "com.docker.compose.service"}}' |
  while read -r id svc; do
    grep -qx "$svc" <<< "$active" || { docker rm -f "$id" > /dev/null; echo "[dmz] - $svc (ya no está en apps de lab.yml)"; }
  done

echo "[dmz] Descargando imágenes y levantando: ${APPS} (la primera vez tarda)"
docker compose "${profiles[@]}" up -d --quiet-pull > /tmp/dmz-up.log 2>&1 || { tail -n 20 /tmp/dmz-up.log; exit 1; }

# --- Esperar a que cada app responda y dejarla lista para usar ---
wait_http() {   # wait_http <url> <segundos>
  local deadline=$((SECONDS + $2))
  until curl -s -o /dev/null --max-time 5 "$1"; do
    (( SECONDS < deadline )) || { echo "[dmz] $1 no respondió en $2 s" >&2; return 1; }
    sleep 5
  done
}

for app in "${wanted[@]}"; do
  case "$app" in
    juice-shop)
      wait_http http://localhost:3000 300 ;;
    dvwa)
      wait_http http://localhost:8080/setup.php 180
      # DVWA arranca sin tablas: hay que apretar "Create / Reset Database". Se hace por HTTP, con el token anti-CSRF.
      jar="$(mktemp)"
      token="$(curl -s -c "$jar" http://localhost:8080/setup.php | grep -o "user_token' value='[a-f0-9]*" | cut -d"'" -f3)"
      curl -s -b "$jar" -c "$jar" -o /dev/null -d "create_db=Create+%2F+Reset+Database&user_token=${token}" http://localhost:8080/setup.php
      rm -f "$jar" ;;
    vampi)
      wait_http http://localhost:5000 120
      curl -s -o /dev/null http://localhost:5000/createdb ;;   # Crea la base con usuarios de ejemplo
  esac
done

echo "[dmz] OK: $(docker compose "${profiles[@]}" ps --format '{{.Service}}' | sort | paste -sd, -) corriendo en $(hostname)"
