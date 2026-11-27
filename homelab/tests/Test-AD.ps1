<#
.SYNOPSIS
  Verifica el dominio Active Directory del homelab (proyecto 0.2).
.DESCRIPTION
  Corre cada chequeo dentro de corp-dc o corp-ws01 vía `vagrant winrm` y compara con lo esperado.
  Los chequeos de debilidades esperan un resultado u otro según el modo (ad_vulnerable en lab.yml o $env:LAB_VULN).
  Los tests de una VM apagada se saltean.
.EXAMPLE
  .\tests\Test-AD.ps1
#>
Set-Location (Split-Path $PSScriptRoot -Parent)

$labYml = Get-Content lab.yml -Raw -Encoding UTF8
$labPassword = [regex]::Match($labYml, '(?m)^lab_password:\s*(\S+)').Groups[1].Value
$flag = if ($env:LAB_VULN) { $env:LAB_VULN } else { [regex]::Match($labYml, '(?m)^ad_vulnerable:\s*(\S+)').Groups[1].Value }
$vuln = $flag -match '^(1|true)$'
function Get-Mode($ifVuln, $ifSane) { if ($vuln) { $ifVuln } else { $ifSane } }

$base = 'OU=Cyberlab,DC=lab,DC=local'
# Valida usuario/contraseña contra el dominio. Devuelve True/False.
# OJO: un bind con DirectoryEntry desde WinRM acepta CUALQUIER contraseña (falso positivo); ValidateCredentials no.
function Get-AuthCheck($user, $password) {
  # [string] explícito: así el resultado se puede concatenar con '|' sin que PowerShell intente sumar un booleano
  "([string]`$(try { Add-Type -AssemblyName System.DirectoryServices.AccountManagement; " +
  "(New-Object DirectoryServices.AccountManagement.PrincipalContext('Domain', 'lab.local')).ValidateCredentials('$user', '$password', 'Negotiate') } catch { 'ERROR' }))"
}
$tests = @(
  # --- Etapa 1: el dominio ---
  @{ On = 'corp-dc'; Desc = 'El dominio existe'; Expect = 'lab.local'
     Run = '(Get-ADDomain).DNSRoot' }
  @{ On = 'corp-dc'; Desc = 'Los clientes encuentran al DC por DNS (registro SRV)'; Expect = 'corp-dc.lab.local'
     Run = '(Resolve-DnsName _ldap._tcp.dc._msdcs.lab.local -Type SRV -DnsOnly).NameTarget' }
  # --- Etapa 2: la empresa ---
  @{ On = 'corp-dc'; Desc = 'Las áreas de empresa.yml existen como OUs'; Expect = 'Ciberseguridad,Equipos,Finanzas,Grupos,IT,RRHH,Servicios,Ventas'
     Run = "(Get-ADOrganizationalUnit -SearchBase '$base' -SearchScope OneLevel -Filter * | Sort-Object Name).Name -join ','" }
  @{ On = 'corp-dc'; Desc = 'jdoe está en su área y en su grupo'; Expect = 'Ciberseguridad|GG-Ciberseguridad'
     Run = "`$u = Get-ADUser jdoe -Properties Department, MemberOf; `$u.Department + '|' + ((`$u.MemberOf | ForEach-Object { (`$_ -split ',')[0] -replace 'CN=' }) -join ',')" }
  @{ On = 'corp-dc'; Desc = 'Sólo IT administra el dominio'; Expect = 'lfernandez,mgomez'
     Run = "((Get-ADGroupMember 'Domain Admins').SamAccountName | Where-Object { `$_ -notin 'Administrator', 'vagrant' } | Sort-Object) -join ','" }
  @{ On = 'corp-dc'; Desc = 'Helpdesk resetea contraseñas en Ventas pero NO en IT'; Expect = 'Ventas=1 IT=0'
     Run = "Import-Module ActiveDirectory; `$n = foreach (`$ou in 'Ventas', 'IT') { `$ou + '=' + @((Get-Acl ('AD:OU=' + `$ou + ',$base')).Access | Where-Object IdentityReference -like '*\Helpdesk').Count }; `$n -join ' '" }
  # --- Etapa 3: la estación ---
  @{ On = 'corp-dc'; Desc = 'corp-ws01 está en la OU de equipos'; Expect = "CN=CORP-WS01,OU=Equipos,$base"
     Run = '(Get-ADComputer corp-ws01).DistinguishedName'; Needs = 'corp-ws01' }
  @{ On = 'corp-ws01'; Desc = 'La estación es miembro del dominio y su canal seguro funciona'; Expect = 'lab.local|True'
     Run = '(Get-CimInstance Win32_ComputerSystem).Domain + ''|'' + (Test-ComputerSecureChannel)'; Needs = 'corp-dc' }
  @{ On = 'corp-ws01'; Desc = 'La estación sale a Internet por el router'; Expect = '10.10.10.1'
     Run = '(Find-NetRoute -RemoteIPAddress 192.0.2.1 | Where-Object NextHop).NextHop' }
  @{ On = 'corp-ws01'; Desc = 'Un usuario del dominio se autentica desde la estación, y una clave incorrecta se rechaza'
     Run = (Get-AuthCheck 'jdoe' $labPassword) + " + '|' + " + (Get-AuthCheck 'jdoe' 'clave-incorrecta'); Expect = 'True|False'
     Needs = 'corp-dc' }
  # --- Etapa 4: debilidades (resultado según el modo) ---
  @{ On = 'corp-dc'; Desc = 'V-00 política de contraseñas'; Expect = (Get-Mode 'complejidad=False lockout=0' 'complejidad=True lockout=10')
     Run = '$p = Get-ADDefaultDomainPasswordPolicy; ''complejidad='' + $p.ComplexityEnabled + '' lockout='' + $p.LockoutThreshold' }
  @{ On = 'corp-dc'; Desc = 'V-01 AS-REP roasting (pacosta sin preautenticación)'; Expect = (Get-Mode 'True' 'False')
     Run = '(Get-ADUser pacosta -Properties DoesNotRequirePreAuth).DoesNotRequirePreAuth' }
  @{ On = 'corp-dc'; Desc = 'V-02 Kerberoasting (SPN en svc-sql)'; Expect = (Get-Mode '1' '0')
     Run = '@((Get-ADUser svc-sql -Properties ServicePrincipalName).ServicePrincipalName).Count' }
  @{ On = 'corp-dc'; Desc = 'V-02 la contraseña débil de svc-sql funciona de verdad'; Expect = (Get-Mode 'True' 'False')
     Run = (Get-AuthCheck 'svc-sql' 'P@ssw0rd') }   # Misma contraseña que ad/debilidades.yml
  @{ On = 'corp-dc'; Desc = 'V-03 contraseña en la descripción de fcastro'; Expect = (Get-Mode 'True' 'False')
     Run = '(Get-ADUser fcastro -Properties Description).Description -match ''clave''' }
  @{ On = 'corp-dc'; Desc = 'V-04 svc-backup en Backup Operators'; Expect = (Get-Mode 'True' 'False')
     Run = '@(Get-ADGroupMember ''Backup Operators'' | Where-Object SamAccountName -eq ''svc-backup'').Count -gt 0' }
)

$running = vagrant status --machine-readable | ForEach-Object { $f = $_ -split ','; if ($f[2] -eq 'state' -and $f[3] -eq 'running') { $f[1] } }
Write-Host ("Modo del dominio: " + (Get-Mode 'VULNERABLE' 'SANO')) -ForegroundColor Cyan

$failed = 0; $skipped = 0
foreach ($t in $tests) {
  if ($running -notcontains $t.On -or ($t.Needs -and $running -notcontains $t.Needs)) { $skipped++; continue }
  # -EncodedCommand (UTF-16LE en Base64): el chequeo llega intacto, sin pelear con comillas a través de vagrant y WinRM
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ProgressPreference='SilentlyContinue'; " + $t.Run))
  $raw = vagrant winrm $t.On -c "powershell -NoProfile -NonInteractive -EncodedCommand $enc" 2>$null
  $got = ($raw | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
  if ($null -ne $got) { $got = "$got".Trim() }
  $ok = $got -eq $t.Expect
  if (-not $ok) { $failed++ }
  $mark = if ($ok) { '[PASS]' } else { '[FAIL]' }
  $color = if ($ok) { 'Green' } else { 'Red' }
  Write-Host ("{0} {1,-9} {2}" -f $mark, $t.On, $t.Desc) -ForegroundColor $color
  if (-not $ok) { Write-Host "         esperado: $($t.Expect)`n         obtenido: $got" -ForegroundColor DarkYellow }
}

Write-Host ""
$ran = $tests.Count - $skipped
if ($skipped) { Write-Host "$skipped tests salteados (su VM está apagada)." -ForegroundColor DarkGray }
if ($failed -eq 0) { Write-Host "Todos los tests pasaron ($ran)." -ForegroundColor Green; exit 0 }
Write-Host "$failed de $ran tests fallaron." -ForegroundColor Red
exit 1
