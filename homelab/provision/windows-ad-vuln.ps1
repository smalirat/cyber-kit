<#
.SYNOPSIS
  Aplica o revierte las debilidades de ad/debilidades.yml (proyecto 0.2, etapa 4).
.DESCRIPTION
  Corre DENTRO del DC, después de windows-ad-data.ps1.
    -Enabled true  -> siembra cada debilidad
    -Enabled false -> la revierte (contraseña del lab, sin SPN, sin preautenticación desactivada, etc.)
  Así el mismo dominio se levanta "sano" o "vulnerable" cambiando un flag. Idempotente en los dos sentidos.
#>
param(
  [Parameter(Mandatory)][string]$DataB64,
  [Parameter(Mandatory)][ValidateSet('true', 'false')][string]$Enabled,
  [Parameter(Mandatory)][string]$Password
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

$data = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($DataB64)) | ConvertFrom-Json
$on = $Enabled -eq 'true'
$domain = Get-ADDomain
function ConvertTo-Secure($p) { ConvertTo-SecureString $p -AsPlainText -Force }

# La política va primero: con complejidad activada, las contraseñas débiles no se podrían asignar
if ($on) {
  Set-ADDefaultDomainPasswordPolicy -Identity $domain.DNSRoot -ComplexityEnabled $data.politica.complejidad `
    -MinPasswordLength $data.politica.largo_minimo -LockoutThreshold 0
  Write-Host "[vuln] V-00 política: complejidad=$($data.politica.complejidad), largo mínimo=$($data.politica.largo_minimo), sin bloqueo de cuenta"
} else {
  # Línea base sana: complejidad y largo por defecto de Windows Server, más bloqueo tras 10 intentos
  # (Windows Server trae el bloqueo desactivado; 10 es la línea base de seguridad de Microsoft)
  Set-ADDefaultDomainPasswordPolicy -Identity $domain.DNSRoot -ComplexityEnabled $true -MinPasswordLength 7 `
    -LockoutThreshold 10 -LockoutDuration '00:10:00' -LockoutObservationWindow '00:10:00'
}

foreach ($d in $data.debilidades) {
  $user = Get-ADUser -Identity $d.usuario -Properties Title, ServicePrincipalName
  $newPassword = if ($on) { $d.password } else { $Password }
  Set-ADAccountPassword -Identity $user -Reset -NewPassword (ConvertTo-Secure $newPassword)

  switch ($d.tipo) {
    'asrep' { Set-ADAccountControl -Identity $user -DoesNotRequirePreAuth $on }
    'kerberoast' {
      if ($on) { Set-ADUser -Identity $user -ServicePrincipalNames @{ Add = $d.spn } }
      elseif ($user.ServicePrincipalName -contains $d.spn) { Set-ADUser -Identity $user -ServicePrincipalNames @{ Remove = $d.spn } }
    }
    'password_en_descripcion' {
      $desc = if ($on) { $d.descripcion } else { $user.Title }   # Sin el flag, la descripción vuelve a ser el cargo
      Set-ADUser -Identity $user -Description $desc
    }
    'grupo_privilegiado' {
      $member = @(Get-ADGroupMember -Identity $d.grupo | Where-Object SamAccountName -eq $d.usuario).Count -gt 0
      if ($on -and -not $member) { Add-ADGroupMember -Identity $d.grupo -Members $user }
      if (-not $on -and $member) { Remove-ADGroupMember -Identity $d.grupo -Members $user -Confirm:$false }
    }
    default { throw "Tipo de debilidad desconocido: $($d.tipo)" }
  }
  if ($on) { Write-Host "[vuln] $($d.id) $($d.tipo) en $($d.usuario) ($($d.attck))" }
}

$mode = if ($on) { 'VULNERABLE: debilidades sembradas (ver docs/vulnerabilidades.md)' } else { 'SANO: debilidades revertidas' }
Write-Host "[vuln] OK: dominio en modo $mode"
