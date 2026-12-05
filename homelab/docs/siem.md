# Stack de monitoreo (proyecto 0.3)

Todo el lab manda telemetría a **Wazuh 4.14.11**, instalado all-in-one en `soc-siem` (10.10.20.10).

## Arquitectura

```mermaid
flowchart LR
  subgraph corp[corp 10.10.10.0/24]
    DC[corp-dc<br/>Security + Sysmon]
    WS[corp-ws01<br/>Security + Sysmon]
  end
  subgraph dmz[dmz 10.10.30.0/24]
    WEB[dmz-web<br/>syslog + auditd]
  end
  R[router<br/>kern.log: drops nftables<br/>syslog: dnsmasq]
  subgraph soc[soc 10.10.20.0/24]
    SIEM[soc-siem<br/>indexer + manager + dashboard]
  end
  DC -- 1514/1515 --> R
  WS -- 1514/1515 --> R
  WEB -- 1514/1515 --> R
  R -- agente local --> SIEM
  R --> SIEM
  H[Host: https://localhost:8443] -. red de gestión .-> SIEM
```

El firewall del router ya permitía `1514` (eventos) y `1515` (inscripción de agentes) desde cualquier segmento hacia el SIEM, y nada más (ver [red.md](red.md)).

## Qué manda cada máquina

| Máquina | Fuente | Qué aporta |
|---|---|---|
| corp-dc, corp-ws01 | Event Log `Security`, `System`, `Application` | Logins (4624/4625), tickets Kerberos (4768/4769), cambios en grupos (4728/4732) |
| corp-dc, corp-ws01 | **Sysmon** (config de SwiftOnSecurity) | Procesos con línea de comandos (ID 1), conexiones de red (3), DNS (22), cambios de registro (13) |
| dmz-web, router | `/var/log/syslog` | sshd, sudo, dnsmasq (cada consulta DNS del lab pasa por el router) |
| router | `/var/log/kern.log` | Paquetes descartados por nftables (`LAB-IN-DROP`, `LAB-FWD-DROP`) |
| dmz-web, router | **auditd** | Escritura en `/etc/passwd`, `/etc/shadow` y `sudoers`; comandos ejecutados como root |

## Reglas propias

En [`provision/siem.sh`](../provision/siem.sh) → `/var/ossec/etc/rules/local_rules.xml`:

| ID | Nivel | Qué detecta | Por qué hizo falta |
|---|---|---|---|
| 100100 | 5 | Drop del firewall del router | La regla integrada 4100 agrupa los logs de firewall con nivel 0, o sea sin alerta. La 100100 es su hija y sube el nivel sólo para los prefijos del lab |

Para probar una regla sin esperar eventos reales (la línea es real, copiada de `/var/log/kern.log` del router durante un `nmap` desde Kali):

```bash
vagrant ssh soc-siem
echo '2026-11-30T13:08:23.178074+00:00 router kernel: LAB-FWD-DROP IN=eth4 OUT=eth2 MAC=08:00:27:27:3c:15:08:00:27:80:cf:b5:08:00 SRC=10.10.99.10 DST=10.10.20.10 LEN=44 TOS=0x00 PREC=0x00 TTL=36 ID=33081 PROTO=TCP SPT=57664 DPT=3389 WINDOW=1024 RES=0x00 SYN URGP=0' | sudo /var/ossec/bin/wazuh-logtest
```

La línea tiene que empezar con la fecha. Sin ella, la fase 1 (*pre-decoding*) no reconoce el host ni el programa (`kernel`), la fase 2 responde `No decoder matched` y no se evalúa ninguna regla. Al escribir líneas de prueba a mano, conviene copiar una real.

## Uso

```powershell
# El SIEM necesita 4 GB: con Docker/WSL abiertos, apagar otras VMs (ver D-04)
vagrant up router soc-siem

# Dashboard: https://localhost:8443 (certificado autofirmado), usuario admin
vagrant ssh soc-siem -c "sudo cat /root/wazuh-passwords.txt"

# Verificar la ingesta de punta a punta
.\tests\Test-SIEM.ps1
```

`Test-SIEM.ps1` genera eventos conocidos en cada máquina encendida (SSH fallido, `sudo`, un paquete bloqueado, logins fallidos de dominio y procesos en Windows). Después le pregunta al indexer si llegaron las alertas correspondientes. Para eso usa `siem-check`, que en `soc-siem` consulta `agent_control` y la API de OpenSearch.

## Lecciones

| Síntoma | Causa | Arreglo |
|---|---|---|
| La regla de drops no generaba alertas | Las reglas son un árbol: la 4100 agarraba el evento primero, con nivel 0 | `<if_sid>4100</if_sid>`. Se diagnosticó con `wazuh-logtest`, que muestra qué decoder y qué regla matchean |
| Un log de prueba escrito a mano daba `No decoder matched` | Le faltaba la fecha: sin encabezado de syslog, Wazuh no identifica el programa y no elige decoder | Probar con líneas copiadas del log real |
| auditd registraba los comandos, pero no había alertas | Wazuh sólo eleva los eventos de auditd cuyas claves (`-k`) están en `etc/lists/audit-keys` | Usar `audit-wazuh-c` (comandos) y `audit-wazuh-w` (escrituras) |
| Un test de autenticación daba OK con cualquier contraseña | El bind con `DirectoryEntry` desde WinRM "acepta" cualquier contraseña | Usar `PrincipalContext.ValidateCredentials` y siempre probar el caso negativo (D-10). Los eventos de prueba de `Test-SIEM.ps1` se generan con ese método |
