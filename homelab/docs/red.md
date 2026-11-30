# Diseño de red

## Topología

```mermaid
flowchart LR
  inet((Internet))
  subgraph host[Host Windows · VirtualBox]
    R[router<br/>nftables + NAT + dnsmasq]
    subgraph CORP[corp · 10.10.10.0/24]
      DC[corp-dc .10<br/>0.2]
      WS[corp-ws01 .21<br/>0.2]
    end
    subgraph SOC[soc · 10.10.20.0/24]
      SIEM[soc-siem .10]
    end
    subgraph DMZ[dmz · 10.10.30.0/24]
      WEB[dmz-web .10]
    end
    subgraph ATK[attacker · 10.10.99.0/24]
      KALI[attacker-kali .10<br/>0.4]
    end
  end
  inet --- R
  R --- CORP
  R --- SOC
  R --- DMZ
  R --- ATK
```

| Segmento | Red | Gateway | Red interna de VirtualBox | Propósito |
|---|---|---|---|---|
| corp | 10.10.10.0/24 | .1 | `cyberlab-corp` | Usuarios y Active Directory |
| soc | 10.10.20.0/24 | .1 | `cyberlab-soc` | SIEM y herramientas de defensa |
| dmz | 10.10.30.0/24 | .1 | `cyberlab-dmz` | Servicios expuestos y apps vulnerables |
| attacker | 10.10.99.0/24 | .1 | `cyberlab-attacker` | Máquina atacante |

## `eth0`: interfaz de gestión, fuera del diseño del lab

Todas las VMs tienen una placa `eth0` que **no forma parte de la red del lab** y no aparece en el diagrama. La agrega Vagrant automáticamente (Adaptador 1, tipo NAT de VirtualBox) porque la necesita para entrar por SSH y configurar las máquinas.

| | Detalle |
|---|---|
| Quién la crea | Vagrant, siempre, como primer adaptador |
| IP | `10.0.2.15` por DHCP, en **todas** las VMs: cada una tiene su propia red NAT aislada, así que no chocan |
| Gateway / DHCP / DNS | `10.0.2.2` / `10.0.2.2` / `10.0.2.3`: los simula el motor NAT de VirtualBox, dentro del host, no hay VM detrás |
| Equivalente real | Red de gestión **fuera de banda** (puerto Mgmt de Cisco, iLO, iDRAC) |

Cómo se trata en cada máquina:

- **Clientes** (`soc-siem`, `dmz-web` y siguientes): queda **neutralizada**. `provision/linux-client.sh` le quita la ruta por defecto, el DNS, las rutas a DNS y el IPv6, así que sólo sirve para `vagrant ssh`. Todo el tráfico real sale por la placa del lab hacia el router.
- **Router**: se **reutiliza a propósito** como salida a Internet (WAN). Es la `eth0` de las reglas `oifname "eth0" masquerade` y "Salida a Internet".

> **Limitación conocida:** con root en una VM, alguien podría rehabilitar `eth0` y salir sin pasar por el firewall. Se acepta en un lab (ver D-06 en [decisiones.md](decisiones.md)). En una red real, la red de gestión se aísla y se monitorea especialmente.

## Política de firewall (forward)

Política por defecto: **drop + log** (`LAB-FWD-DROP`).

| Origen ↓ / Destino → | corp | soc | dmz | attacker | Internet |
|---|---|---|---|---|---|
| **corp** | — | Sólo 1514-1515/tcp al SIEM | 80, 443, 3000, 5000, 8080 | ❌ | ✅ |
| **soc** | ✅ | — | ✅ | ✅ | ✅ |
| **dmz** | ❌ | Sólo 1514-1515/tcp al SIEM | — | ❌ | ✅ |
| **attacker** | ✅ (alcance AD) | ❌ | ✅ | — | ✅ |

**Hacia el router (input):** DNS desde todos los segmentos, SSH sólo desde el SOC y por el adaptador NAT, ICMP permitido. El resto se descarta con log (`LAB-IN-DROP`).

## Por qué así

- **El atacante no ve al SOC.** Así se evita que se "haga trampa" apagando la defensa, como pasaría en una red real bien segmentada.
- **La DMZ no puede iniciar conexiones a corp.** Si comprometés un servidor de la DMZ, pivotear hacia corp requiere otra técnica. Eso es material para detección.
- **Los logs de drops y las consultas DNS** quedan en el journal del router. En 0.3 se envían al SIEM.

## Verificación

`tests/Test-Network.ps1` comprueba la tabla anterior con conexiones reales. Distingue tres resultados:
- `OPEN`: hay un servicio y el firewall dejó pasar.
- `CLOSED`: el firewall dejó pasar, pero no hay servicio (*connection refused*).
- `FILTERED`: el firewall descartó el paquete (timeout).
