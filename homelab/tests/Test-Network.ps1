<#
.SYNOPSIS
  Verifica que la política de red del homelab se cumple (proyectos 0.1 a 0.3).
.DESCRIPTION
  Ejecuta `lab-check` dentro de cada VM vía `vagrant ssh` y compara con el resultado esperado.
  Requiere el perfil base levantado:  vagrant up
.EXAMPLE
  .\tests\Test-Network.ps1
#>
Set-Location (Split-Path $PSScriptRoot -Parent)

$tests = @(
  @{ From = 'dmz-web';  Check = 'route';                       Expect = '10.10.30.1'; Desc = 'La DMZ sale a Internet por el router' }
  @{ From = 'dmz-web';  Check = 'dns deb.debian.org';          Expect = 'OK';         Desc = 'DNS resuelve vía router (dnsmasq)' }
  @{ From = 'dmz-web';  Check = 'http https://deb.debian.org'; Expect = 'OK';         Desc = 'NAT de salida funciona' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.20.10 22';          Expect = 'FILTERED';   Desc = 'DMZ NO puede administrar el SOC'; Needs = 'soc-siem' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.20.10 1514';        Expect = 'OPEN';       Desc = 'DMZ llega al puerto de eventos de Wazuh (0.3)'; Needs = 'soc-siem' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.20.10 9200';        Expect = 'FILTERED';   Desc = 'DMZ NO llega al indexer del SIEM'; Needs = 'soc-siem' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.20.10 443';         Expect = 'FILTERED';   Desc = 'DMZ NO llega al dashboard del SIEM'; Needs = 'soc-siem' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.30.1 22';           Expect = 'FILTERED';   Desc = 'DMZ NO puede administrar el router' }
  @{ From = 'soc-siem'; Check = 'route';                       Expect = '10.10.20.1'; Desc = 'El SOC sale a Internet por el router' }
  @{ From = 'soc-siem'; Check = 'tcp 10.10.30.10 22';          Expect = 'OPEN';       Desc = 'El SOC administra la DMZ' }
  @{ From = 'soc-siem'; Check = 'tcp 10.10.20.1 22';           Expect = 'OPEN';       Desc = 'El SOC administra el router' }
  # --- 0.2: controlador de dominio (sólo si corp-dc está prendido) ---
  @{ From = 'soc-siem'; Check = 'resolve corp-dc.lab.local';   Expect = '10.10.10.10'; Desc = 'El dominio resuelve al DC por su IP del lab (no la NAT)'; Needs = 'corp-dc' }
  @{ From = 'soc-siem'; Check = 'tcp 10.10.10.10 389';         Expect = 'OPEN';        Desc = 'El SOC llega al LDAP del DC'; Needs = 'corp-dc' }
  @{ From = 'dmz-web';  Check = 'tcp 10.10.10.10 445';         Expect = 'FILTERED';    Desc = 'La DMZ NO llega al SMB del DC'; Needs = 'corp-dc' }
  # --- 0.4: zona atacante (alcance en docs/alcance.md) ---
  @{ From = 'attacker-kali'; Check = 'route';                  Expect = '10.10.99.1'; Desc = 'Kali sale a Internet por el router (no por la NAT)' }
  @{ From = 'attacker-kali'; Check = 'dns kali.download';      Expect = 'OK';         Desc = 'Kali resuelve DNS vía router (para apt)' }
  @{ From = 'attacker-kali'; Check = 'tcp 10.10.99.1 22';      Expect = 'FILTERED';   Desc = 'El atacante NO administra el router' }
  @{ From = 'attacker-kali'; Check = 'tcp 10.10.20.10 22';     Expect = 'FILTERED';   Desc = 'El atacante NO llega al SSH del SOC'; Needs = 'soc-siem' }
  @{ From = 'attacker-kali'; Check = 'tcp 10.10.20.10 443';    Expect = 'FILTERED';   Desc = 'El atacante NO llega al dashboard del SIEM'; Needs = 'soc-siem' }
  @{ From = 'attacker-kali'; Check = 'tcp 10.10.10.10 445';    Expect = 'OPEN';       Desc = 'El atacante llega al SMB del DC (assume breach)'; Needs = 'corp-dc' }
  @{ From = 'attacker-kali'; Check = 'page http://10.10.30.10:3000 Juice'; Expect = 'FOUND'; Desc = 'Juice Shop responde'; Needs = 'dmz-web' }
  @{ From = 'attacker-kali'; Check = 'page http://10.10.30.10:8080/login.php Damn';  Expect = 'FOUND'; Desc = 'DVWA responde'; Needs = 'dmz-web' }
  @{ From = 'attacker-kali'; Check = 'page http://10.10.30.10:5000 VAmPI';   Expect = 'FOUND'; Desc = 'VAmPI responde'; Needs = 'dmz-web' }
)

# Máquinas encendidas: los tests que dependen de una VM apagada se saltean
$running = vagrant status --machine-readable | ForEach-Object { $f = $_ -split ','; if ($f[2] -eq 'state' -and $f[3] -eq 'running') { $f[1] } }

$failed = 0
$skipped = 0
foreach ($t in $tests) {
  if ($running -notcontains $t.From -or ($t.Needs -and $running -notcontains $t.Needs)) { $skipped++; continue }
  $raw = vagrant ssh $t.From -c "lab-check $($t.Check)" 2>$null
  $got = ($raw | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
  if ($null -ne $got) { $got = $got.Trim() }
  $ok = $got -eq $t.Expect
  if (-not $ok) { $failed++ }
  $mark = if ($ok) { '[PASS]' } else { '[FAIL]' }
  $color = if ($ok) { 'Green' } else { 'Red' }
  Write-Host ("{0} {1,-9} {2,-32} esperado={3,-10} obtenido={4,-10} {5}" -f $mark, $t.From, $t.Check, $t.Expect, $got, $t.Desc) -ForegroundColor $color
}

Write-Host ""
$ran = $tests.Count - $skipped
if ($skipped) { Write-Host "$skipped tests salteados (su VM está apagada)." -ForegroundColor DarkGray }
if ($failed -eq 0) {
  Write-Host "Todos los tests pasaron ($ran)." -ForegroundColor Green
  exit 0
}
Write-Host "$failed de $ran tests fallaron." -ForegroundColor Red
exit 1
