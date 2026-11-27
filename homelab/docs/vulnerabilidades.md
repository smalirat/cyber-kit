# Debilidades sembradas en el dominio

> ⚠️ **Spoiler del proyecto 1.4.** Si querés atacar el dominio "a ciegas", primero intentalo y después leé esto.

El dominio `lab.local` se puede levantar en dos modos con el mismo código:

| Modo | Cómo | Para qué |
|---|---|---|
| **Sano** (por defecto) | `ad_vulnerable: false` en `lab.yml` | Línea base: así debería estar configurado |
| **Vulnerable** | `$env:LAB_VULN="1"; vagrant provision corp-dc --provision-with ad-vuln` | Practicar ataque (1.4) y detección (2.1) |

Para volver a sano: `Remove-Item Env:LAB_VULN; vagrant provision corp-dc --provision-with ad-vuln`. El script revierte cada debilidad. `tests/Test-AD.ps1` detecta el modo y verifica que cada debilidad esté presente o ausente según corresponda.

Los datos (usuarios y contraseñas débiles) están en [`ad/debilidades.yml`](../ad/debilidades.yml), y la lógica en [`provision/windows-ad-vuln.ps1`](../provision/windows-ad-vuln.ps1).

## Resumen

| ID | Debilidad | Cuenta | ATT&CK | Qué permite |
|---|---|---|---|---|
| V-00 | Política de contraseñas débil y sin bloqueo | Todo el dominio | [T1110.003](https://attack.mitre.org/techniques/T1110/003/) | Password spraying sin que se bloqueen cuentas |
| V-01 | Usuario sin preautenticación Kerberos | `pacosta` | [T1558.004](https://attack.mitre.org/techniques/T1558/004/) | AS-REP roasting: crackear su contraseña **sin tener ninguna cuenta** |
| V-02 | Cuenta de servicio con SPN y contraseña débil | `svc-sql` | [T1558.003](https://attack.mitre.org/techniques/T1558/003/) | Kerberoasting: cualquier usuario del dominio crackea su contraseña |
| V-03 | Contraseña en el campo descripción | `fcastro` | [T1552](https://attack.mitre.org/techniques/T1552/) | Cualquier usuario del dominio la lee por LDAP |
| V-04 | Cuenta de backup en `Backup Operators` | `svc-backup` | [T1003.003](https://attack.mitre.org/techniques/T1003/003/) | Copiar `NTDS.dit` del DC = todos los hashes del dominio |

## Cadena de ataque que habilitan

```mermaid
flowchart LR
  A[Atacante en la red<br/>sin credenciales] -->|V-01 AS-REP roast| B[pacosta<br/>usuario de Ventas]
  A -->|V-00 spraying| B
  B -->|V-03 lee descripciones| C[fcastro]
  B -->|V-02 kerberoast| D[svc-sql]
  B -->|enumera grupos con BloodHound| E{svc-backup está en<br/>Backup Operators}
  E -->|crackea / spraying| F[svc-backup]
  F -->|V-04 copia NTDS.dit| G[Hash de Administrator<br/>= dominio comprometido]
```

## Detalle

### V-00 · Política de contraseñas débil y sin bloqueo

- **Qué se cambia:** complejidad desactivada, largo mínimo 6 y sin bloqueo por intentos fallidos. En modo sano: complejidad, largo 7 y bloqueo tras 10 intentos.
- **Por qué pasa en la realidad:** "los usuarios se quejaban de que se les bloqueaba la cuenta".
- **Ataque:** probar 1 o 2 contraseñas comunes contra todos los usuarios (`nxc smb corp-dc -u usuarios.txt -p 'Verano2026'`). Sin bloqueo, se puede repetir indefinidamente.
- **Detección:** muchos eventos **4625** (login fallido) o **4771** (preautenticación Kerberos fallida) desde un mismo origen hacia **muchas cuentas distintas**, en poco tiempo.
- **Corrección:** bloqueo de cuenta, largo mínimo de 12 o más y lista de contraseñas prohibidas.

### V-01 · AS-REP roasting (`pacosta`)

- **Qué se cambia:** se activa en `pacosta` la opción *"Do not require Kerberos preauthentication"*.
- **Por qué pasa en la realidad:** compatibilidad con algún sistema viejo; alguien la activó "para probar" y quedó.
- **Ataque:** sin credenciales, se pide un AS-REP para `pacosta` (`impacket-GetNPUsers lab.local/ -usersfile usuarios.txt -no-pass`). Parte de la respuesta está cifrada con su contraseña, y se crackea offline con `hashcat -m 18200`.
- **Detección:** evento **4768** (TGT pedido) con *Pre-Authentication Type = 0*.
- **Corrección:** desactivar la opción. Auditar con `Get-ADUser -Filter 'DoesNotRequirePreAuth -eq $true'`.

### V-02 · Kerberoasting (`svc-sql`)

- **Qué se cambia:** `svc-sql` recibe el SPN `MSSQLSvc/corp-sql.lab.local:1433` y una contraseña débil.
- **Por qué pasa en la realidad:** las cuentas de servicio tienen contraseñas que nadie cambia en años, porque "si la cambio se cae el sistema".
- **Ataque:** con cualquier usuario del dominio, se pide un ticket de servicio para ese SPN (`impacket-GetUserSPNs lab.local/pacosta -request`). El ticket está cifrado con la contraseña de `svc-sql`, y se crackea offline con `hashcat -m 13100`.
- **Detección:** evento **4769** (ticket de servicio) con cifrado **RC4 (0x17)**, sobre todo si un mismo usuario pide tickets para muchos SPN.
- **Corrección:** gMSA (contraseñas de 120 caracteres que rota el dominio), o contraseñas largas y cifrado AES solamente.

### V-03 · Contraseña en la descripción (`fcastro`)

- **Qué se cambia:** la descripción dice *"Ingreso 03/2026 - clave inicial ..."*, y es la contraseña real.
- **Por qué pasa en la realidad:** RRHH o soporte anota la contraseña inicial "para no olvidarla".
- **Ataque:** cualquier usuario del dominio lee todas las descripciones (`nxc ldap corp-dc -u pacosta -p ... -M get-desc-users`, o BloodHound).
- **Detección:** difícil, porque leer LDAP es normal. Se previene auditando: `Get-ADUser -Filter * -Properties Description | Where Description -match 'clave|pass|contr'`.
- **Corrección:** nunca guardar secretos en atributos legibles. Usar contraseña temporal con cambio obligatorio en el primer login.

### V-04 · `svc-backup` en Backup Operators

- **Qué se cambia:** `svc-backup` se agrega a `Backup Operators` y recibe una contraseña débil.
- **Por qué pasa en la realidad:** el software de backup "necesitaba permisos" y era más fácil darle un grupo privilegiado.
- **Ataque:** Backup Operators puede leer cualquier archivo saltando permisos e iniciar sesión en el DC. Con eso copia `NTDS.dit` y la hive `SYSTEM` (`reg save`, `diskshadow`, o `impacket-secretsdump` remoto) y extrae el hash de `Administrator`. Es *pass-the-hash* hacia Domain Admin.
- **Detección:** miembros nuevos en grupos privilegiados (evento **4728**/**4732**), uso del privilegio `SeBackupPrivilege` (**4672**/**4674**) y creación de shadow copies en el DC.
- **Corrección:** el agente de backup con una gMSA y permisos mínimos. Los grupos *Operators* deberían estar vacíos.

## Por qué no hay una debilidad de delegación

Helpdesk puede resetear contraseñas en Ventas, Finanzas, RRHH y Ciberseguridad: es una delegación **correcta** (ver `ad/empresa.yml`). Aunque se aplicara sobre toda la OU `Cyberlab`, no alcanzaría a los Domain Admins. AD protege a los miembros de grupos privilegiados con **AdminSDHolder**: cada 60 minutos les reescribe los permisos y les corta la herencia. Ver eso en el lab es un buen ejercicio de la 1.4: aplicar la delegación a toda la OU y comprobar que `mgomez` no la hereda.
