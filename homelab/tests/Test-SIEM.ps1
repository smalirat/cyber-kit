<#
.SYNOPSIS
  Verifica que la telemetría del lab llega al SIEM (proyecto 0.3).
.DESCRIPTION
  1. Genera eventos conocidos en cada máquina: logins fallidos, un comando como root, un paquete bloqueado.
  2. Espera a que Wazuh los procese.
  3. Pregunta al SIEM (siem-check en soc-siem) si llegaron alertas de cada agente con el grupo de reglas esperado.
  Los tests de una VM apagada se saltean. Requiere soc-siem encendido.
.EXAMPLE
  .\tests\Test-SIEM.ps1
#>
param([int]$WaitSeconds = 90)
Set-Location (Split-Path $PSScriptRoot -Parent)

$running = vagrant status --machine-readable | ForEach-Object { $f = $_ -split ','; if ($f[2] -eq 'state' -and $f[3] -eq 'running') { $f[1] } }
if ($running -notcontains 'soc-siem') { Write-Host "soc-siem está apagado: no hay SIEM que verificar." -ForegroundColor Red; exit 1 }
function Invoke-Win($vm, $script) {
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
  vagrant winrm $vm -c "powershell -NoProfile -NonInteractive -EncodedCommand $enc" 2>$null | Out-Null
}

# --- 1. Generar eventos conocidos ---
Write-Host "Generando eventos de prueba..." -ForegroundColor Cyan
if ($running -contains 'dmz-web') {
  # Login SSH fallido contra dmz-web desde el SOC (sshd lo registra en syslog)
  vagrant ssh soc-siem -c "for i in 1 2 3; do timeout 5 ssh -o BatchMode=yes -o StrictHostKeyChecking=no intruso@10.10.30.10 true 2>/dev/null; done; true" 2>$null | Out-Null
  # Paquete bloqueado: la DMZ intenta administrar el router (nftables lo descarta y lo registra)
  vagrant ssh dmz-web -c "lab-check tcp 10.10.30.1 22" 2>$null | Out-Null
  # Comando como root desde un usuario logueado (auditd, clave root_cmd)
  vagrant ssh dmz-web -c "sudo id" 2>$null | Out-Null
}
if ($running -contains 'corp-dc') {
  # Login fallido de un usuario del dominio (evento 4625 en el DC)
  # (ValidateCredentials sí falla con clave incorrecta; un bind con DirectoryEntry desde WinRM no, ver D-10)
  Invoke-Win 'corp-dc' "Add-Type -AssemblyName System.DirectoryServices.AccountManagement; `$pc = New-Object DirectoryServices.AccountManagement.PrincipalContext('Domain', 'lab.local'); 1..3 | ForEach-Object { try { [void]`$pc.ValidateCredentials('jdoe', 'clave-incorrecta', 'Negotiate') } catch {} }"
}
if ($running -contains 'corp-ws01') {
  # Proceso sospechoso para Sysmon: whoami /all y un PowerShell codificado
  Invoke-Win 'corp-ws01' "whoami /all | Out-Null; powershell -NoProfile -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('Get-Date')))"
}
Write-Host "Esperando $WaitSeconds s a que Wazuh procese los eventos..." -ForegroundColor Cyan
Start-Sleep -Seconds $WaitSeconds

# --- 2. Verificar en el SIEM ---
$agents = @('router', 'dmz-web', 'corp-dc', 'corp-ws01') | Where-Object { $running -contains $_ }
$tests = @(
  @{ Check = 'agents'; Expect = (($agents | Sort-Object) -join ','); Desc = 'Cada VM encendida tiene su agente conectado' }
  @{ Check = 'seen dmz-web authentication_failed'; Desc = 'SSH fallido en la DMZ'; Needs = 'dmz-web' }
  @{ Check = 'seen dmz-web audit_command'; Desc = 'auditd: comando como root en la DMZ'; Needs = 'dmz-web' }
  @{ Check = 'seen router homelab_firewall'; Desc = 'Drop del firewall del router (regla propia 100100)'; Needs = 'router' }
  @{ Check = 'seen corp-dc authentication_failed'; Desc = 'Login fallido de un usuario del dominio (4625)'; Needs = 'corp-dc' }
  @{ Check = 'seen corp-dc sysmon'; Desc = 'Sysmon del DC llega al SIEM'; Needs = 'corp-dc' }
  @{ Check = 'seen corp-ws01 sysmon'; Desc = 'Sysmon de la estación llega al SIEM'; Needs = 'corp-ws01' }
)

$failed = 0; $skipped = 0
foreach ($t in $tests) {
  if ($t.Needs -and $running -notcontains $t.Needs) { $skipped++; continue }
  $expect = if ($t.Expect) { $t.Expect } else { 'SEEN' }
  $got = (vagrant ssh soc-siem -c "siem-check $($t.Check)" 2>$null | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
  if ($null -ne $got) { $got = "$got".Trim() }
  if ($t.Check -eq 'agents') {
    # Cada VM encendida tiene que tener su agente conectado. Puede haber de más: Wazuh tarda ~10 min
    # en marcar como desconectado a un agente cuya VM se apagó.
    $connected = "$got" -split ','
    $ok = @($agents | Where-Object { $connected -notcontains $_ }).Count -eq 0
  } else {
    $ok = $got -eq $expect
  }
  if (-not $ok) { $failed++ }
  $mark = if ($ok) { '[PASS]' } else { '[FAIL]' }
  $color = if ($ok) { 'Green' } else { 'Red' }
  Write-Host ("{0} {1,-40} esperado={2,-10} obtenido={3,-10} {4}" -f $mark, $t.Check, $expect, $got, $t.Desc) -ForegroundColor $color
}

Write-Host ""
$ran = $tests.Count - $skipped
if ($skipped) { Write-Host "$skipped tests salteados (su VM está apagada)." -ForegroundColor DarkGray }
if ($failed -eq 0) { Write-Host "Todos los tests pasaron ($ran)." -ForegroundColor Green; exit 0 }
Write-Host "$failed de $ran tests fallaron." -ForegroundColor Red
exit 1
