# Homelab de ciberseguridad

![Rama](https://img.shields.io/badge/rama-0%20Homelab-black) ![Tipo](https://img.shields.io/badge/tipo-LAB-green) ![Origen](https://img.shields.io/badge/origen-Propio-lightgrey) ![Estado](https://img.shields.io/badge/estado-completo-brightgreen)

> **TL;DR:** un laboratorio reproducible con un solo comando. Tiene 4 segmentos de red separados por un router-firewall con nftables, un dominio Active Directory con una empresa ficticia (y debilidades que se activan con un flag), un SIEM Wazuh que recibe telemetría de todas las máquinas, y una zona atacante con Kali frente a un catálogo de apps vulnerables. 46 tests automáticos verifican la red, el dominio y la ingesta de eventos. Sobre esta plataforma corren todos los proyectos ofensivos y defensivos del portfolio.

## 1. Problema

Para practicar y probar herramientas, hace falta un entorno realista que se pueda **romper y reconstruir** sin miedo. 

## 2. Enfoque

- **Infraestructura como código:** `lab.yml` es la fuente de verdad y el `Vagrantfile` la interpreta.
- **Segmentación:** cada red refleja una zona real (usuarios, SOC, DMZ, atacante). Ver [docs/red.md](docs/red.md).
- **Perfiles de ejecución:** en la mayoría de dispositivos domésticos, no alcanza la ram para todas las máquinas a la vez (8/16 GB), así que se levanta sólo el o los perfiles que pide cada ejercicio.
- **Datos separados del código:** la empresa ficticia (`ad/empresa.yml`) y las debilidades (`ad/debilidades.yml`) se editan sin tocar scripts.
- **Verificable:** la política de firewall se prueba con conexiones reales, el dominio con consultas a AD y el SIEM generando eventos y buscándolos en el indexer.
- Se deja documentado por escrito las decisiones tomadas y sus porqués en [docs/decisiones.md](docs/decisiones.md).

### Proyectos de esta rama

| # | Proyecto | Estado |
|---|---|---|
| 0.1 | Red segmentada y router-firewall | ✅ |
| 0.2 | Dominio Active Directory | ✅ |
| 0.3 | Stack de monitoreo (Wazuh) | ✅ |
| 0.4 | Zona atacante y objetivos vulnerables | ✅ |

## 3. Arquitectura

```mermaid
flowchart LR
  inet((Internet)) --- R[router<br/>nftables · NAT · DNS]
  R --- CORP[corp 10.10.10.0/24<br/>DC + estación]
  R --- SOC[soc 10.10.20.0/24<br/>SIEM]
  R --- DMZ[dmz 10.10.30.0/24<br/>Juice Shop · DVWA · VAmPI]
  R --- ATK[attacker 10.10.99.0/24<br/>Kali]
```

| Máquina | IP | Rol | Proyecto |
|---|---|---|---|
| router | .1 en cada segmento | Gateway, firewall, NAT, DNS | 0.1 |
| soc-siem | 10.10.20.10 | SIEM Wazuh all-in-one | 0.1 / 0.3 |
| dmz-web | 10.10.30.10 | Docker con el catálogo de apps vulnerables (`dmz/compose.yml`) | 0.1 / 0.4 |
| corp-dc | 10.10.10.10 | Controlador de dominio `lab.local` (Server 2022 Core) | 0.2 |
| corp-ws01 | 10.10.10.21 | Estación Windows 11 unida al dominio | 0.2 |
| attacker-kali | 10.10.99.10 | Atacante (Kali rolling, sin agente del SIEM) | 0.4 |

```text
homelab/
├── lab.yml                    # Redes, máquinas, perfiles, versiones y flag ad_vulnerable
├── Vagrantfile                # Lee lab.yml y ad/*.yml
├── dmz/compose.yml            # Catálogo de apps vulnerables: un perfil de Compose por app
├── ad/
│   ├── empresa.yml            # Empresa ficticia: áreas, empleados, grupos, delegaciones
│   └── debilidades.yml        # Debilidades sembradas (spoiler de la 1.4)
├── provision/
│   ├── router.sh              # Forwarding, nftables, NAT, dnsmasq
│   ├── linux-client.sh        # Gateway/DNS hacia el router (Ubuntu)
│   ├── kali-client.sh         # Ídem para Kali (networkd + NetworkManager fuera)
│   ├── lab-check              # Utilidad de verificación que usan los tests
│   ├── dmz-apps.sh            # Docker + las apps de `apps` en lab.yml
│   ├── siem.sh                # Wazuh all-in-one + regla propia + utilidad siem-check
│   ├── wazuh-agent.sh         # Agente Wazuh + auditd (Linux)
│   ├── windows-net.ps1        # Red de los Windows, en cada arranque
│   ├── windows-dc.ps1         # Promueve corp-dc a DC de lab.local
│   ├── windows-ad-data.ps1    # Carga empresa.yml en AD
│   ├── windows-ad-vuln.ps1    # Aplica o revierte debilidades.yml
│   ├── windows-client.ps1     # Une la estación al dominio
│   └── wazuh-agent.ps1        # Sysmon + agente Wazuh (Windows)
├── scripts/Setup-Host.ps1     # Prepara Windows (VirtualBox, Vagrant, dónde guardar las VMs)
├── tests/
│   ├── Test-Network.ps1       # Política de red, incluida la zona atacante (23)
│   ├── Test-AD.ps1            # Dominio, empresa, estación y debilidades según el modo (16)
│   └── Test-SIEM.ps1          # Genera eventos y verifica que lleguen al SIEM (7)
└── docs/                      # red.md, decisiones.md, vulnerabilidades.md, siem.md, alcance.md
```

## 4. Cómo reproducirlo

**Requisitos:** Windows 10/11 con virtualización activada, 16 GB de RAM y ~70 GB libres (las boxes de Windows pesan 5.4 y 12.8 GB). El SIEM solo pide 4 GB: con Docker/WSL abiertos, levantar las máquinas por partes (ver D-04).

```powershell
# 1. Preparar el host (una sola vez). Abrí una terminal nueva después.
#    Guarda las VMs en el disco con más espacio libre; para elegir otro lugar: -LabRoot E:\Lab
.\scripts\Setup-Host.ps1

# 2. Red + SIEM: router, soc-siem (instala Wazuh, ~30 min) y dmz-web
vagrant up
.\tests\Test-Network.ps1

# 3. (0.2) Dominio. Bajar antes las boxes: si una descarga se corta, se repite el comando y retoma.
vagrant box add gusztavvargadr/windows-server-2022-standard-core --provider virtualbox
vagrant box add gusztavvargadr/windows-11 --provider virtualbox
vagrant up corp-dc corp-ws01
.\tests\Test-AD.ps1

# 4. (0.3) Verificar que la telemetría llega al SIEM (genera eventos y los busca)
.\tests\Test-SIEM.ps1

# 5. (0.4) Zona atacante: Kali contra las apps de la DMZ (perfil liviano, ~4.8 GB)
vagrant box add kalilinux/rolling --provider virtualbox
$env:LAB_PROFILE = "ataque-web"; vagrant up
.\tests\Test-Network.ps1
vagrant ssh attacker-kali          # Antes de atacar: leer docs/alcance.md

# 6. (5.5) Cliente liviano de corp + "ISP" que bloquea por DNS (~1.8 GB). Ver ../dns-blocking/
$env:LAB_PROFILE = "dns"; vagrant up
```

Modo vulnerable del dominio (ver [docs/vulnerabilidades.md](docs/vulnerabilidades.md)):

```powershell
$env:LAB_VULN = "1"; vagrant provision corp-dc --provision-with ad-vuln; .\tests\Test-AD.ps1
Remove-Item Env:LAB_VULN; vagrant provision corp-dc --provision-with ad-vuln   # volver a sano
```

Otros comandos útiles:

```powershell
vagrant status                          # Estado de las VMs
vagrant ssh router -c "sudo nft list ruleset"
vagrant ssh router -c "sudo journalctl -k --grep LAB- -n 20"   # Drops del firewall
vagrant halt                            # Apagar
vagrant destroy -f                      # Borrar todo (se reconstruye con vagrant up)
$env:LAB_PROFILE = "blue"; vagrant up   # Perfil blue: router + SIEM + DC + estación
vagrant ssh soc-siem -c "sudo cat /root/wazuh-passwords.txt"   # Contraseña del dashboard (https://localhost:8443)
```

**Resultado esperado:** cada test termina con `Todos los tests pasaron (N)`. Los tests de una VM apagada se saltean, así que se pueden correr con cualquier combinación de máquinas.

## 5. Resultados

| Métrica | Valor |
|---|---|
| Tiempo de recrear las 2 VMs cliente desde cero (box ya descargada) | 1 min 44 s |
| Tests de política de red | **9 / 9**, estable en corridas repetidas y después de reiniciar las VMs |
| RAM por máquina: router / cliente Linux / SIEM / DC / estación | 0.75 / 1 / 4 / 2 / 3 GB |
| Tests de red (0.1–0.3) | **14 / 14**, incluido el DC después de reiniciar |
| Tests de AD (0.2) | **16 / 16 en modo sano y 16 / 16 en modo vulnerable** |
| Tests de ingesta del SIEM (0.3) | **7 / 7**: SSH fallido, auditd, drops del firewall, logins fallidos del dominio y Sysmon de DC y estación |
| Empresa ficticia | 17 empleados en 5 áreas, 2 cuentas de servicio, delegación de Helpdesk |
| Tests de red con la zona atacante (0.4) | **23 / 23**: Kali llega a la DMZ y a corp, no al router ni al SOC, y las 3 apps responden |
| Ciclo purple | Un `nmap` desde Kali contra el SOC generó 75 alertas en Wazuh, con los 7 puertos escaneados y MITRE T1046 |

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

Con la estación Windows 11 y el SIEM aparecieron más:

| Síntoma | Causa raíz | Arreglo | Lección |
|---|---|---|---|
| La estación quedó con IP `169.254.x.x` y nombre `DESKTOP-XXXX` | Con la box de Windows 11, Vagrant no completó la configuración de red ni el cambio de nombre | El provisioning asigna la IP y renombra al unirse al dominio (`Add-Computer -NewName`) | No depender de pasos de la herramienta que fallan en silencio: verificar y corregir |
| Después de reiniciar, el agente del DC no llegaba al SIEM | En cada `vagrant up`, Vagrant reconfigura la placa y borra la ruta por defecto | `windows-net.ps1` con `run: "always"` | Probar después de un reinicio, no sólo justo después del provisioning |
| Un test de login daba OK con cualquier contraseña | Un bind con `DirectoryEntry` desde WinRM acepta cualquier credencial | `ValidateCredentials`, más un caso negativo en el test | Un test que nunca falla no prueba nada: incluir siempre un control negativo |
| El manager de Wazuh quedaba `failed` al bootear | Con 1 vCPU tarda más que los 90 s de timeout de systemd | Drop-in con `TimeoutStartSec=600` | Leer `journalctl`: "timeout" no es lo mismo que "error" |
| Al reprovisionar, el script relanzó el instalador de Wazuh y se perdieron las contraseñas | El chequeo "¿está instalado?" miraba si el servicio estaba activo, y `tar > archivo` truncó el archivo antes de fallar | Preguntar al paquete con `dpkg-query`, escribir a un temporal y recuperar con `wazuh-passwords-tool.sh` | Idempotencia: preguntar por el estado correcto y nunca pisar un archivo bueno con uno a medio escribir |

En la 0.4:

| Síntoma | Causa raíz | Arreglo | Lección |
|---|---|---|---|
| La red de Kali andaba hasta reiniciar, y después volvía la ruta por la NAT | NetworkManager mostraba las placas como *connected (externally)*: las configuraba systemd-networkd, y los cambios con `nmcli` quedaban en conexiones temporales | Drop-ins de networkd (los de Ubuntu), NetworkManager fuera de esas placas, `resolv.conf` fijo | Antes de configurar, preguntar quién maneja realmente la placa. Y probar **siempre** después de reiniciar |
| Cambié el `mem_limit` de una app y no se aplicó | `--provision-with dmz-apps` corría el script, pero no el paso que sube `compose.yml` | Nombrar el paso de copia (`dmz-compose`) y correr los dos | En Vagrant, un `file` provisioner sin nombre no se puede correr por separado |
| Un test daba `CLOSED` en el puerto 1514 del SIEM | El SIEM estaba apagado: el test dependía de una VM que no declaraba | `Needs = 'soc-siem'` | Cada test declara todas las VMs de las que depende |

Reglas de Wazuh y auditd: ver [docs/siem.md](docs/siem.md#lecciones).

## 7. Código de terceros y créditos

Ver [THIRD_PARTY.md](THIRD_PARTY.md).

## Licencia

Código: MIT · Documentación: CC BY 4.0
