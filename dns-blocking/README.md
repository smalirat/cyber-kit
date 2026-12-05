# Lo que el DNS cifrado no oculta

![Rama](https://img.shields.io/badge/rama-5%20Infraestructura-orange) ![Tipo](https://img.shields.io/badge/tipo-LAB%2BDETECT-green) ![Origen](https://img.shields.io/badge/origen-Propio-lightgrey) ![Estado](https://img.shields.io/badge/estado-etapa%201%20de%205-yellow)

> **TL;DR:** un laboratorio que muestra, con capturas reales, qué ve el proveedor de una red cuando un usuario cambia el DNS para esquivar un bloqueo: DNS público en claro, DoT, DoH y ECH. Después cambia de lado y usa esa misma visibilidad para **detectar** a quien saltea el DNS corporativo, y para **forzar** la política con nftables.
> *(Las métricas se completan al cerrar las etapas.)*

## 1. Problema

Hay un consejo que circula mucho: "si tu ISP te bloquea un sitio, cambiá el DNS a 8.8.8.8". Funciona, pero suele venir acompañado de una idea falsa: que con eso el ISP ya no sabe qué visitás.

Tiene dos lados:

| Quién | Qué le importa |
|---|---|
| **Usuario** | Saber qué protege de verdad cada opción (DNS público, DoT, DoH, ECH, VPN) y qué no |
| **Defensor de una red** (SOC, administrador) | Un equipo que usa DoH **desaparece de los logs de DNS**, la fuente de telemetría más barata que tiene. Hay malware que lo usa justamente para eso (p. ej. Godlua y PsiXBot, que resuelven su C2 por DoH). ¿Qué telemetría le queda y cómo aplica su política? |

## 2. Enfoque

- **El router del homelab hace de ISP.** Ya resuelve el DNS de todos los segmentos (dnsmasq) y todo el tráfico pasa por él. Se le agrega un **bloqueo por DNS** como el que aplican los ISP por orden judicial: dnsmasq contesta `0.0.0.0` para `example.org` (configurable en `homelab/lab.yml` → `blocked_domains`).
- **Un cliente liviano en corp** (`corp-lnx01`, Ubuntu, 1 GB) navega con cada técnica. Se captura **en el router**, que es exactamente el punto de vista del ISP.
- **Evidencia reproducible:** cada escenario deja un `.pcap`, un resumen en texto de "lo que vio el ISP" y las claves TLS (`SSLKEYLOGFILE`), así cualquiera puede abrirlo en Wireshark y ver lo cifrado.
- **Después, el lado defensor:** la misma visibilidad (SNI, IP de destino, puertos) alimenta al SIEM para detectar y bloquear el DNS que no pasa por el resolver corporativo.

**Fuera de alcance:** saltear bloqueos reales. El "bloqueo" es del lab, sobre un dominio de ejemplo (`example.org`, reservado por la IANA para documentación).

### Etapas

| # | Etapa | Entregable | Estado |
|---|---|---|---|
| 1 | **Lo que ve el ISP**: 5 escenarios capturados en el router | `capturas/` + análisis en [docs/escenarios.md](docs/escenarios.md) | 🚧 |
| 2 | **Telemetría**: Suricata en el router → Wazuh (eventos `dns` y `tls` con SNI) | SNI y DNS visibles en el SIEM | 🔜 |
| 3 | **Detección**: reglas para DNS directo a resolvers externos, DoT y DoH | Reglas Wazuh (+ versión Sigma) probadas con los escenarios | 🔜 |
| 4 | **Política**: nftables fuerza el DNS del router y bloquea DoT/DoH conocidos, detrás de un flag | Tests antes/después (`Test-DNS.ps1`) | 🔜 |
| 5 | **ECH y cierre**: qué queda visible con Encrypted Client Hello. Guía de privacidad para usuarios | Escenario 6 + informe | 🔜 |

## 3. Arquitectura

```mermaid
flowchart LR
  C[corp-lnx01<br/>10.10.10.31<br/>dig · kdig · curl] -->|todo pasa por acá| R
  subgraph R[router = el ISP]
    D[dnsmasq<br/>bloquea example.org]
    T[tcpdump + tshark<br/>lab-captura]
  end
  R -->|NAT| I((Internet<br/>8.8.8.8 · dns.google · example.org))
  T -. pcap + resumen .-> H[host: capturas/]
```

| Componente | Rol | Tecnología |
|---|---|---|
| `homelab/` (router) | ISP: DNS con bloqueo, NAT, punto de captura | dnsmasq, nftables |
| `corp-lnx01` | Usuario que intenta esquivar el bloqueo | Ubuntu 24.04, dig, kdig (Knot), curl |
| [`lab/captura.sh`](lab/captura.sh) | `lab-captura` en el router: captura y resume | tcpdump, tshark |
| [`scripts/Invoke-Escenario.ps1`](scripts/Invoke-Escenario.ps1) | Orquesta cada escenario desde el host | PowerShell + `vagrant ssh` |

## 4. Cómo reproducirlo

**Requisitos:** el [homelab](../homelab/) instalado. El perfil `dns` usa ~1.8 GB de RAM. Wireshark en el host es opcional, para abrir los pcap.

```powershell
cd homelab
$env:LAB_PROFILE = "dns"; vagrant up          # router + corp-lnx01
vagrant provision router --provision-with router   # si el router ya existía: aplica el bloqueo de example.org

cd ..\dns-blocking
.\scripts\Invoke-Escenario.ps1 -Preparar     # una vez: tcpdump/tshark en el router, kdig en el cliente
.\scripts\Invoke-Escenario.ps1 -Lista
.\scripts\Invoke-Escenario.ps1 -Todos        # o uno solo: .\scripts\Invoke-Escenario.ps1 3-dns-publico
```

**Resultado esperado:** por cada escenario, en `capturas/` quedan `<n>.txt` (resumen), `<n>.pcap` y, si hubo TLS, `<n>.keys`. En Wireshark: *Edit → Preferences → Protocols → TLS → (Pre)-Master-Secret log filename* → elegir el `.keys` para ver el contenido descifrado.

## 5. Resultados

*Se completa al terminar cada etapa.* Análisis de las capturas: [docs/escenarios.md](docs/escenarios.md).

## 6. Lecciones aprendidas

*Se completa durante el proyecto.*

## 7. Código de terceros y créditos

No incluye código de terceros. Usa herramientas instaladas desde los repositorios de Ubuntu: tcpdump, Wireshark/tshark, BIND `dig`, Knot `kdig` y curl.

## Licencia

Código: MIT · Documentación: CC BY 4.0
