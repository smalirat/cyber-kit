# Homelab de ciberseguridad

![Rama](https://img.shields.io/badge/rama-0%20Homelab-black) ![Tipo](https://img.shields.io/badge/tipo-LAB-green) ![Origen](https://img.shields.io/badge/origen-Propio-lightgrey) ![Estado](https://img.shields.io/badge/estado-0.2%20en%20curso-yellow)

> **TL;DR:** un laboratorio reproducible con un solo comando. Tiene 4 segmentos de red separados por un router-firewall con nftables, DNS propio y tests automáticos que verifican la política de red. Sobre esta plataforma corren todos los proyectos ofensivos y defensivos del portfolio.

## 1. Problema

Para practicar y probar herramientas, hace falta un entorno realista que se pueda **romper y reconstruir** sin miedo. 

## 2. Enfoque

- **Infraestructura como código:** `lab.yml` es la fuente de verdad y el `Vagrantfile` la interpreta.
- **Segmentación:** cada red refleja una zona real (usuarios, SOC, DMZ, atacante). Ver [docs/red.md](docs/red.md).
- **Perfiles de ejecución:** en la mayoría de dispositivos domésticos, no alcanza la ram para todas las máquinas a la vez (8/16 GB), así que se levanta sólo el o los perfiles que pide cada ejercicio.
- **Verificable:** las políticas de firewall se prueban con conexiones reales.
- Se deja documentado por escrito las decisiones tomadas y sus porqués en [docs/decisiones.md](docs/decisiones.md).

### Proyectos de esta rama

| # | Proyecto | Estado |
|---|---|---|
| 0.1 | Red segmentada y router-firewall | ✅ |
| 0.2 | Dominio Active Directory | 🚧 Etapa 1/5: DC funcionando |
| 0.3 | Stack de monitoreo (Wazuh) | 🔜 |
| 0.4 | Zona atacante y objetivos vulnerables | 🔜 |
| 0.5 | Plataforma: golden images, snapshots y CI | 🔜 |

## 3. Arquitectura

```mermaid
flowchart LR
  inet((Internet)) --- R[router<br/>nftables · NAT · DNS]
  R --- CORP[corp 10.10.10.0/24<br/>DC + estación]
  R --- SOC[soc 10.10.20.0/24<br/>SIEM]
  R --- DMZ[dmz 10.10.30.0/24<br/>apps vulnerables]
  R --- ATK[attacker 10.10.99.0/24<br/>Kali]
```

| Máquina | IP | Rol | Proyecto |
|---|---|---|---|
| router | .1 en cada segmento | Gateway, firewall, NAT, DNS | 0.1 |
| soc-siem | 10.10.20.10 | SIEM (Wazuh en 0.3) | 0.1 |
| dmz-web | 10.10.30.10 | Host de apps vulnerables | 0.1 |
| corp-dc | 10.10.10.10 | Controlador de dominio `lab.local` | 0.2 |
| corp-ws01 | 10.10.10.21 | Estación Windows | 0.2 |
| attacker-kali | 10.10.99.10 | Atacante | 0.4 |

```text
homelab/
├── lab.yml                  # Redes, máquinas y perfiles
├── Vagrantfile              # Lee lab.yml
├── provision/
│   ├── router.sh            # Forwarding, nftables, NAT, dnsmasq
│   ├── linux-client.sh      # Gateway/DNS hacia el router + utilidad lab-check
│   └── windows-dc.ps1       # Promueve corp-dc a controlador de dominio de lab.local
├── scripts/Setup-Host.ps1   # Prepara Windows (VirtualBox, Vagrant, dónde guardar las VMs)
├── tests/Test-Network.ps1   # Verifica la política de red
└── docs/                    # red.md, decisiones.md
```

## 4. Cómo reproducirlo

**Requisitos:** Windows 10/11 con virtualización activada, 16 GB de RAM (8 GB alcanzan para el perfil base), ~20 GB libres para Linux y ~60 GB cuando se sumen las VMs Windows.

```powershell
# 1. Preparar el host (una sola vez). Abrí una terminal nueva después.
#    Guarda las VMs en el disco con más espacio libre; para elegir otro lugar: -LabRoot E:\Lab
.\scripts\Setup-Host.ps1

# 2. Levantar el perfil base: router + soc-siem + dmz-web
vagrant up

# 3. Verificar la política de red
.\tests\Test-Network.ps1

# 4. Verificar que la configuración sobrevive un reinicio
vagrant reload
.\tests\Test-Network.ps1

# 5. (0.2) Sumar el controlador de dominio. La primera vez descarga ~5.4 GB.
#    Si la descarga se corta, repetir el comando: retoma desde donde quedó.
vagrant box add gusztavvargadr/windows-server-2022-standard-core --provider virtualbox
vagrant up corp-dc
.\tests\Test-Network.ps1
```

Otros comandos útiles:

```powershell
vagrant status                          # Estado de las VMs
vagrant ssh router -c "sudo nft list ruleset"
vagrant ssh router -c "sudo journalctl -k --grep LAB- -n 20"   # Drops del firewall
vagrant halt                            # Apagar
vagrant destroy -f                      # Borrar todo (se reconstruye con vagrant up)
$env:LAB_PROFILE = "blue"; vagrant up   # Otro perfil (cuando existan 0.2 y 0.3)
```

**Resultado esperado:** `Test-Network.ps1` termina con `Todos los tests pasaron (9).`, o `(12)` con `corp-dc` encendido. Los tests de una VM apagada se saltean.

## 5. Resultados

| Métrica | Valor |
|---|---|
| Tiempo de recrear las 2 VMs cliente desde cero (box ya descargada) | 1 min 44 s |
| Tests de política de red | **9 / 9**, estable en corridas repetidas y después de reiniciar las VMs |
| RAM usada (perfil base) | ~2.8 GB |
| Tests con el DC (0.2) | **12 / 12**: el dominio resuelve a la IP del lab, el SOC llega a LDAP y la DMZ no llega a SMB |

## 6. Lecciones aprendidas

Cuatro problemas aparecieron al correr el lab por primera vez. Ninguno se veía leyendo el código:

| Síntoma | Causa raíz | Arreglo | Lección |
|---|---|---|---|
| Una VM se colgaba en el arranque (`AHCI: Reset the HBA`) | Con el hipervisor de Windows activo, VirtualBox corre en modo NEM, y ahí las VMs Linux con 2 vCPUs se colgaban | 1 vCPU por VM (D-03) | Leer el `VBox.log`, no adivinar. La captura de la consola mostró que el problema era anterior al script |
| Las VMs salían a Internet sin pasar por el router | La placa NAT se llama `enp0s3` en netplan y se renombra a `eth0`: el script configuraba un archivo que networkd no usaba | Preguntarle a `networkctl status` qué archivo usa cada placa | No deducir la configuración por nombres: consultar al sistema |
| Tráfico a 1.1.1.1 e IPv6 salteaban el firewall | DHCP agrega rutas hacia sus DNS, y el router advertisement IPv6 de la NAT agrega una ruta por defecto | `RoutesToDNS=false` e `IPv6AcceptRA=no` en la placa NAT | Un firewall que sólo mira IPv4 deja pasar IPv6. Verificar con `ip route` **y** `ip -6 route` |
| El script fallaba sólo a veces, con código 141 | `awk '{...; exit}'` cerraba el pipe, `networkctl` recibía SIGPIPE y `pipefail` + `set -e` abortaban | `awk` lee toda la entrada sin `exit` | Los bugs de timing se reproducen recreando desde cero y ejecutando con `bash -x` |

También: el test de "puerto alcanzable" dio un falso `FILTERED` en el primer contacto (ARP + modo NEM lento). Por eso subí el timeout de `lab-check` de 3 a 5 segundos.

En la 0.2, la box de Windows Server trajo tres sorpresas más (detalle en D-08):

| Síntoma | Causa raíz | Arreglo | Lección |
|---|---|---|---|
| `Get-ADDomain`: *Unable to find a default server with Active Directory Web Services running* | La box viene con el servicio ADWS deshabilitado | Habilitarlo y arrancarlo antes de usar los cmdlets de AD | Que el DC esté promovido (`DomainRole 5`) no significa que todos sus servicios estén andando |
| El DNS del DC no tenía la zona `lab.local` | `Install-ADDSForest -InstallDns` creó las particiones de DNS pero no las zonas (visto en el log `DNS Server`) | Crear `lab.local` y `_msdcs.lab.local` si faltan | No confiar en el "éxito" de un instalador: verificar el resultado |
| El chequeo de los registros SRV fallaba, pero segundos después estaban | Netlogon los publica de forma asíncrona | `nltest /dsregdns` más una espera con límite | Todo registro en DNS es asíncrono: esperar con timeout, no asumir |

## 7. Código de terceros y créditos

Ver [THIRD_PARTY.md](THIRD_PARTY.md).

## Licencia

Código: MIT · Documentación: CC BY 4.0
