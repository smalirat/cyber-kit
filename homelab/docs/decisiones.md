# Registro de decisiones

Formato corto tipo ADR: contexto → decisión → consecuencias.

## D-01 · VirtualBox + Vagrant como plataforma

- **Contexto:** el lab tiene que correr en una PC hogareña con Windows, sin un servidor dedicado. Las ediciones Home de Windows no traen el Administrador de Hyper-V, y Proxmox necesitaría una máquina aparte.
- **Decisión:** VirtualBox como hipervisor y Vagrant para declarar las VMs en código. La configuración vive en `lab.yml`.
- **Consecuencias:** gratis, reproducible y documentado como código. Más adelante se puede migrar a Proxmox con Terraform (en un futuro proyecto de plataforma) sin cambiar el diseño de red.

## D-02 · Router Linux con nftables en lugar de OPNsense o pfSense

- **Contexto:** OPNsense y pfSense no tienen boxes de Vagrant confiables y se configuran por interfaz web, lo que es difícil de versionar.
- **Decisión:** un Ubuntu con nftables, NAT y dnsmasq, configurado 100 % por script.
- **Consecuencias:** cero clicks y política legible en un archivo. A cambio, no hay interfaz web ni IDS integrado: Suricata se puede sumar al router en 0.3.

## D-03 · Convivencia con WSL2 y Docker Desktop

- **Contexto:** Docker Desktop activa el hipervisor de Windows. Con eso activo, VirtualBox 7 funciona sobre la API de Hyper-V, pero más lento (se nota sobre todo en VMs Windows).
- **Decisión:** por ahora se convive. Si las VMs Windows de 0.2 resultan muy lentas, hay dos opciones:
  - `bcdedit /set hypervisorlaunchtype off` y reiniciar. Esto deshabilita WSL2 y Docker.
  - `bcdedit /set hypervisorlaunchtype auto` y reiniciar, para volver a la configuración original.
- **Consecuencias:** hay que elegir entre "modo lab" y "modo Docker" por sesión de trabajo.
- **Hallazgo (0.1):** en modo NEM (se ve en `VBox.log`: `HM: ... fall back to NEM: AMD-V is not available`), una VM Ubuntu con 2 vCPUs se colgó en el arranque, con el controlador de disco sin responder. Con 1 vCPU arranca bien. Por eso las VMs Linux usan `cpus: 1`. Si se desactiva el hipervisor de Windows, se puede volver a probar con 2.

## D-04 · Presupuesto de RAM y perfiles

| Máquina | RAM | Proyecto |
|---|---|---|
| router | 0.75 GB | 0.1 |
| soc-siem | 1 GB → 4 GB con Wazuh | 0.1 / 0.3 |
| dmz-web | 1 GB | 0.1 |
| corp-dc | 2 GB | 0.2 |
| corp-ws01 | 3 GB | 0.2 |
| attacker-kali | 2.5 GB | 0.4 |

- **Decisión:** hay perfiles en `lab.yml` (`base`, `blue`, `red`) que se eligen con `LAB_PROFILE`. Nunca se levanta todo junto: el host necesita reservar ~4 GB para Windows.
- **Consecuencias:** cada ejercicio declara qué perfil usa.

## D-05 · VMs y boxes fuera de C:

- **Contexto:** el disco del sistema suele tener poco espacio libre, y las boxes de Windows pesan entre 6 y 10 GB cada una.
- **Decisión:** `scripts/Setup-Host.ps1` mueve la carpeta de VMs de VirtualBox y `VAGRANT_HOME` al disco local con más espacio libre, o a la ruta que se indique con `-LabRoot`. Además se usan *linked clones* para no duplicar discos.

## D-06 · Adaptador NAT de Vagrant como red de gestión

- **Contexto:** Vagrant necesita el adaptador 1 en NAT para hacer SSH o WinRM.
- **Decisión:** se mantiene, pero sin ruta por defecto ni DNS (con drop-ins de systemd-networkd). Todo el tráfico de las VMs pasa por el router.
- **Limitación conocida:** alguien con root en una VM podría salir por el adaptador NAT y saltear el router. Es aceptable en un lab y queda documentado como "red de gestión fuera de banda".

## D-07 · Controlador de dominio en Server Core, con boxes de gusztavvargadr

- **Contexto:** el DC necesita Windows Server. Las licencias de evaluación sirven 180 días, y armar una box propia con Packer es un proyecto en sí mismo (queda para un futuro proyecto de plataforma).
- **Decisión:**
  - Usar las boxes públicas `gusztavvargadr/windows-server-2022-standard-core` y `gusztavvargadr/windows-11`, que traen WinRM listo para Vagrant.
  - Usar **Server Core**, sin escritorio: consume menos RAM y disco, y se administra 100 % por PowerShell, que es lo que se automatiza de todos modos.
- **Consecuencias:**
  - Las boxes son de un tercero (ver THIRD_PARTY.md) y pueden cambiar entre versiones. Por eso el script verifica en vez de asumir (D-08).
  - Para usar herramientas gráficas (Usuarios y equipos de AD), se usa RSAT desde `corp-ws01`, como en una empresa real.

## D-08 · Provisioning del DC verificable e idempotente

- **Contexto:** la promoción a DC exige reiniciar a la mitad, y la box trajo sorpresas: ADWS deshabilitado, zonas DNS que no se crearon y registros que tardan en aparecer.
- **Decisión:** `windows-dc.ps1` corre en dos fases.
  - `promote` arma la red, instala AD DS y crea el bosque. Después Vagrant reinicia la VM.
  - `post`:
    - habilita ADWS y espera a AD;
    - configura el DNS (escucha sólo en la IP del lab y reenvía lo externo al router);
    - crea las zonas que falten;
    - borra los registros con la IP de la NAT;
    - espera a que existan el registro A del DC y los SRV del dominio.
  - Cada paso chequea antes de actuar, así que `vagrant provision corp-dc` se puede repetir.
- **Por qué la placa NAT no se registra en DNS:** si el DC publicara `10.0.2.15` (su IP de gestión, D-06), los clientes del lab intentarían hablarle a una IP inexistente en su red, y el join al dominio fallaría de forma intermitente.
- **Consecuencias:** si algo falta, el provisioning falla con un mensaje claro en lugar de dejar un dominio a medias.

## D-09 · Datos de AD como archivos YAML, pasados a PowerShell en JSON/Base64

- **Contexto:** la empresa ficticia (OUs, usuarios y grupos) y las debilidades cambian seguido, y no deberían requerir tocar código. PowerShell 5.1, el que trae Windows Server, no lee YAML.
- **Decisión:** los datos viven en `ad/empresa.yml` y `ad/debilidades.yml`. El `Vagrantfile` (Ruby, que sí lee YAML) los convierte a JSON y los pasa en Base64 como argumento. Base64 evita los problemas de tildes y comillas al cruzar Vagrant, WinRM y PowerShell.
- **Consecuencias:** agregar un área o un empleado es editar una línea. Los scripts validan antes de tocar AD; por ejemplo, frenan si dos personas generarían el mismo login.

## D-10 · Debilidades de AD detrás de un flag reversible

- **Contexto:** el mismo dominio tiene que servir para aprender a configurarlo bien (sano) y para atacarlo (vulnerable).
- **Decisión:** `ad_vulnerable` en `lab.yml`, que se puede forzar con `$env:LAB_VULN`. `windows-ad-vuln.ps1` aplica o **revierte** cada debilidad, y `Test-AD.ps1` verifica el estado según el modo.
- **Consecuencias:** se puede pasar de un modo al otro sin recrear el DC. Las contraseñas débiles son públicas en el repo, igual que `lab_password`: el lab es aislado y descartable.
- **Lección (falso positivo):** al principio parecía que la contraseña vieja seguía andando después de revertir. El problema era el método de prueba: un bind con `DirectoryEntry` desde una sesión WinRM aceptaba **cualquier** contraseña, incluso una inventada. Con `PrincipalContext.ValidateCredentials` la vieja se rechaza y la nueva se acepta. Antes de confiar en un test, hay que comprobar que **falla** cuando tiene que fallar (control negativo).

## D-11 · Wazuh all-in-one en una sola VM, con 1 vCPU

- **Contexto:** Wazuh tiene tres componentes (indexer basado en OpenSearch, manager y dashboard) y pide 2 vCPU y 4 GB. En modo NEM las VMs Linux con 2 vCPU se colgaban (D-03).
- **Decisión:** instalador oficial `wazuh-install.sh -a -i` en `soc-siem` con 4 GB y 1 vCPU (`-i` ignora el chequeo de hardware). La versión queda fijada en `lab.yml` y los agentes usan exactamente esa, nunca una más nueva que el manager.
- **Consecuencias:** la instalación tarda más y el dashboard responde lento, pero alcanza para un lab de 4 agentes. El dashboard se publica sólo en `127.0.0.1:8443` del host, por la red de gestión (D-06).

## D-12 · Telemetría: Sysmon en Windows, auditd en Linux y logs del router

- **Contexto:** los logs por defecto de Windows no muestran qué procesos se ejecutan ni sus conexiones, y en Linux no queda registro de los comandos.
- **Decisión:**
  - En Windows, **Sysmon** con la configuración de SwiftOnSecurity, fijada a un commit para que el lab sea reproducible.
  - En Linux, **auditd** con reglas para archivos de identidad y comandos ejecutados como root.
  - En el router, el agente lee `kern.log` (los drops de nftables) y `syslog` (las consultas a dnsmasq). Una regla propia (100100) convierte los drops `LAB-*-DROP` en alertas.
- **Consecuencias:** `Test-SIEM.ps1` genera eventos conocidos y verifica que lleguen al SIEM, así la ingesta se prueba en vez de suponerse. Sysmon-modular (Olaf Hartong) queda como alternativa para la 2.1.

## D-13 · Red de los Windows en cada arranque

- **Contexto:** en cada `vagrant up`, Vagrant reconfigura la placa del lab de las VMs Windows y borra la ruta por defecto. Después de apagar y prender el DC, el tráfico hacia el SOC salía por la NAT, y el agente Wazuh no llegaba al SIEM. Con la box de Windows 11, además, Vagrant a veces ni siquiera asigna la IP.
- **Decisión:** `windows-net.ps1`, con `run: "always"`, se encarga en cada arranque de:
  - asignar la IP si falta;
  - poner las métricas;
  - hacer que la NAT no se registre en DNS;
  - armar la ruta por el router;
  - configurar el DNS, en las estaciones.

  Al final verifica por dónde sale la ruta y falla si no es el router.
- **Consecuencias:** cada `vagrant up` de un Windows tarda unos segundos más, a cambio de que la red sobreviva reinicios. Es el mismo criterio que en Linux, donde los drop-ins de networkd persisten (0.1).
- **Prueba:** `vagrant reload corp-dc`, y después el agente del DC se inscribió solo y `Test-Network.ps1` dio 14/14.

## D-14 · Con Docker/WSL abiertos, el perfil blue no entra en 16 GB

- **Contexto:** el perfil `blue` (router, SIEM, DC y estación) suma ~9.75 GB. Con Docker Desktop y WSL2 abiertos (~3 GB), un navegador y el editor, en un host de 16 GB quedan ~7 GB para VMs.
- **Decisión:** los tests se saltean las VMs apagadas, así que se puede verificar por partes. Por ejemplo, ronda A con router + SIEM + DC, y ronda B con router + SIEM + estación. Para usar `blue` entero, cerrar Docker Desktop y correr `wsl --shutdown`.
- **Consecuencias:** es el "modo lab" contra "modo Docker" de D-03, ahora medido.

## D-15 · Catálogo de apps vulnerables con perfiles de Docker Compose

- **Contexto:** la DMZ tiene que alojar varias apps vulnerables, pero no siempre todas: la RAM es limitada y cada ejercicio usa una o dos.
- **Decisión:**
  - Un solo `dmz/compose.yml` en el que **cada app es un perfil**. `lab.yml` lista qué apps levanta `dmz-web` (`apps: [...]`).
  - `dmz-apps.sh` levanta esos perfiles y borra los contenedores de las apps que se sacaron de la lista. Los encuentra por la etiqueta `com.docker.compose.project`, porque con un perfil inactivo Compose ya no los "ve".
  - Imágenes fijadas por **digest** (`sha256`) y no sólo por tag: el tag `latest` cambia, y el lab tiene que levantar exactamente lo mismo cada vez.
  - Cada app tiene un `mem_limit` medido, no inventado: Juice Shop usa ~170 MB y VAmPI ~125 MB. El primer límite de VAmPI (128 MB) quedaba al borde.
  - El script deja cada app **lista para usar**: crea la base de DVWA por HTTP (con su token anti-CSRF) y la de VAmPI (`/createdb`).
- **crAPI, fuera por ahora:** la v1.1.6 tiene 10 contenedores, entre ellos un chatbot con LLM que necesita una API key de OpenAI, y pide ~4 GB sólo. Se suma cuando la rama 4 (AppSec) lo necesite y haya RAM.
- **Consecuencias:** agregar una app es sumar un servicio con su perfil a `compose.yml` y su nombre a `apps`. Para aplicar cambios: `vagrant provision dmz-web --provision-with dmz-compose,dmz-apps`.

## D-16 · Kali sin agente del SIEM y con su propio script de red

- **Contexto:** Kali no usa netplan ni systemd-networkd, así que `linux-client.sh` no le sirve. Además, es el atacante.
- **Decisión:**
  - `kali-client.sh` detecta si la red la maneja NetworkManager o ifupdown y aplica la misma política que en el resto del lab: la NAT nunca es ruta por defecto ni DNS.
  - `lab-check` pasa a ser un archivo propio (`provision/lab-check`) que instalan Ubuntu y Kali.
  - Kali **no** tiene agente de Wazuh: en un escenario real el atacante no reporta al SIEM de la víctima. Lo que se detecta, se detecta desde los objetivos y el router.
- **Consecuencias:** las reglas de lo que el atacante puede y no puede tocar están en [alcance.md](alcance.md) y se verifican en `Test-Network.ps1`.

## D-17 · Bloqueo de ISP simulado y un cliente Linux liviano en corp (5.5)

- **Contexto:** el proyecto 5.5 necesita un "ISP" que bloquee por DNS y un usuario que intente esquivarlo. El único cliente de corp era `corp-ws01` (Windows 11, 3 GB, y necesita al DC).
- **Decisión:**
  - `blocked_domains` en `lab.yml`: el router agrega `address=/<dominio>/#` a dnsmasq, que contesta `0.0.0.0` y `::`. Es lo que hace un ISP que cumple una orden de bloqueo sólo en su DNS: el sitio sigue accesible si conocés su IP. Por defecto bloquea `example.org`, reservado para documentación, así nunca se bloquea nada real del lab.
  - `corp-lnx01`: Ubuntu de 1 GB en corp, con el mismo `linux-client.sh` y agente de Wazuh que el resto. Nuevo perfil `dns` (router + corp-lnx01, ~1.8 GB).
  - Las herramientas de captura (tcpdump, tshark) y de prueba (kdig) las instala el propio proyecto (`Invoke-Escenario.ps1 -Preparar`), no el homelab: no son parte de la plataforma.
- **Consecuencias:** si el router ya existía, el bloqueo se aplica con `vagrant provision router --provision-with router`.
