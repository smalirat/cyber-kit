# Alcance y reglas de enfrentamiento del lab

En un pentest real, lo primero que se firma es el **alcance**: qué se puede atacar, desde dónde, con qué técnicas y qué está prohibido. Atacar algo fuera del alcance es, literalmente, un delito. Este documento cumple ese rol para el homelab, y cada ejercicio de las ramas 1 (Red Team) y 4 (AppSec) lo referencia.

## Desde dónde

| Origen | IP | Notas |
|---|---|---|
| `attacker-kali` | 10.10.99.10 | Única máquina atacante. Se entra con `vagrant ssh attacker-kali` |

## Qué se puede atacar

| Objetivo | IP | Servicios | Para qué |
|---|---|---|---|
| **OWASP Juice Shop** | 10.10.30.10:3000 | Web (Node/Angular) | OWASP Top 10 web, 100+ retos con tablero de puntaje (`/#/score-board`) |
| **DVWA** | 10.10.30.10:8080 | Web (PHP/MariaDB) | SQLi, XSS, command injection, file upload, con niveles low/medium/high/impossible. Usuario `admin` / `password` |
| **VAmPI** | 10.10.30.10:5000 | API REST (Flask) | OWASP API Security Top 10: BOLA, mass assignment, auth rota, etc. Documentación en `/` |
| **Dominio `lab.local`** | 10.10.10.0/24 | corp-dc (10.10.10.10), corp-ws01 (10.10.10.21) | Kill chain de AD (proyecto 1.4). Debilidades: ver [vulnerabilidades.md](vulnerabilidades.md) |

## Qué está FUERA del alcance

| Objetivo | Por qué |
|---|---|
| `router` (10.10.x.1) | Es la infraestructura del lab. Si se rompe, se rompe todo. El firewall ya bloquea su administración desde el atacante |
| `soc-siem` (10.10.20.10) | Es el "equipo defensor". Atacarlo invalida los ejercicios purple. El atacante **sí** llega al puerto 1514, como en una red real, pero no está en alcance |
| `dmz-web` como **host** (SSH, Docker) | Se atacan las apps, no la VM que las aloja. Escapar de un contenedor es un ejercicio aparte y explícito |
| Placas NAT 10.0.2.x | Red de gestión de Vagrant, fuera del diseño del lab (ver [red.md](red.md)) |
| **Cualquier cosa en Internet** | Kali tiene salida a Internet sólo para `apt` y descargar herramientas. **Nunca** escanear ni atacar IPs públicas |
| Tu red real y tu PC | El lab vive en redes internas de VirtualBox. Ninguna app vulnerable se publica en un puerto del host |

## Qué permite el firewall desde la zona atacante

| Destino | Permitido |
|---|---|
| DMZ (10.10.30.0/24) | ✅ Todo |
| corp (10.10.10.0/24) | ✅ Todo. Escenario: el atacante ya está "adentro" (assume breach) |
| SIEM 1514-1515/tcp | ✅ Como cualquier segmento, para que los agentes reporten. Fuera de alcance |
| SOC, resto | ❌ |
| Router (SSH) | ❌ |
| Internet | ✅ Sólo para herramientas |

`tests/Test-Network.ps1` verifica todo esto con conexiones reales desde Kali.

## Antes de cada ejercicio

1. Levantar el perfil que corresponda (`ataque-web` para web, `red` para AD).
2. Si el ejercicio es **purple**, levantar también el SIEM y anotar la hora de inicio: después se buscan las huellas del ataque en Wazuh.
3. Al terminar, volver el lab a un estado conocido:
   - Apps: borrar los contenedores y recrearlos de cero (vuelven los datos originales):
     ```powershell
     vagrant ssh dmz-web -c "sudo docker rm -f -v `$(sudo docker ps -aq)"
     vagrant provision dmz-web --provision-with dmz-compose,dmz-apps
     ```
   - Dominio: volver al modo sano (ver [vulnerabilidades.md](vulnerabilidades.md)).
