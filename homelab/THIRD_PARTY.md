# Código y recursos de terceros

| Componente | Fuente | Versión | Licencia 
|---|---|---|---|
| Box `bento/ubuntu-24.04` | https://github.com/chef/bento | La última al momento del `vagrant up` | Apache-2.0 
| Vagrant | https://www.vagrantup.com | ≥ 2.4 | BUSL-1.1 
| VirtualBox | https://www.virtualbox.org | ≥ 7.0 | GPL-3.0|
| Boxes `gusztavvargadr/windows-server-2022-standard-core` y `gusztavvargadr/windows-11` | https://github.com/gusztavvargadr/packer | La última al momento del `vagrant up` | MIT (plantillas); Windows bajo licencia de evaluación de Microsoft |
| Wazuh (indexer, manager, dashboard y agentes) | https://wazuh.com · https://github.com/wazuh/wazuh | 4.14.11 (fijada en `lab.yml`) | GPL-2.0 (indexer y dashboard: Apache-2.0) |
| Sysmon | https://learn.microsoft.com/sysinternals/downloads/sysmon | La última al momento del provisioning | Licencia de Sysinternals (Microsoft) |
| Configuración de Sysmon de SwiftOnSecurity | https://github.com/SwiftOnSecurity/sysmon-config | Commit `1836897` (fijado en `lab.yml`) | CC BY 4.0 (declarada en el encabezado del XML) |
| auditd | Paquete de Ubuntu | El de 24.04 | GPL-2.0 |
| Box `kalilinux/rolling` | https://www.kali.org/docs/virtualization/install-vagrant-guest-vm/ | 2026.2.0 | Varias (las de cada paquete de Kali) |
| OWASP Juice Shop | https://github.com/juice-shop/juice-shop | v20.5.0 (fijada por digest en `dmz/compose.yml`) | MIT |
| DVWA | https://github.com/digininja/DVWA | Imagen oficial `ghcr.io/digininja/dvwa`, fijada por digest | GPL-3.0 |
| VAmPI | https://github.com/erev0s/VAmPI | Imagen `erev0s/vampi`, fijada por digest | MIT |
| MariaDB (base de DVWA) | https://mariadb.org | 10.11, fijada por digest | GPL-2.0 |
| Docker Engine y Compose | Paquetes `docker.io` y `docker-compose-v2` de Ubuntu | Los de 24.04 | Apache-2.0 |
| nftables, dnsmasq | Paquetes de Ubuntu | Los de 24.04 | GPL-2.0 |

Todo el resto del repo es código propio armado por mi y con ayuda de agentes.
