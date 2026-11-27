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
| nftables, dnsmasq | Paquetes de Ubuntu | Los de 24.04 | GPL-2.0 |

Todo el resto del repo es código propio armado por mi y con ayuda de agentes.
