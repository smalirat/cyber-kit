<#
.SYNOPSIS
  Carga la empresa ficticia de ad/empresa.yml en Active Directory (proyecto 0.2, etapa 2).
.DESCRIPTION
  Corre DENTRO del DC. El Vagrantfile lee ad/empresa.yml, lo convierte a JSON y lo pasa en Base64
  (PowerShell 5.1 no lee YAML, y Base64 evita problemas con tildes y comillas).
  Crea OUs, grupos, usuarios y cuentas de servicio. Es idempotente: si algo ya existe, lo actualiza y no lo duplica.
  No cambia la contraseña de usuarios que ya existen.
#>
param(
  [Parameter(Mandatory)][string]$DataB64,
  [Parameter(Mandatory)][string]$Password,
  [string]$Domain = 'lab.local'
)
$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

$data = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($DataB64)) | ConvertFrom-Json
$domainDN = (Get-ADDomain).DistinguishedName
$securePwd = ConvertTo-SecureString $Password -AsPlainText -Force

# "Martín Gómez" -> "mgomez": inicial + apellido, sin tildes ni espacios, máximo 20 caracteres (límite de sAMAccountName)
function Get-Login($nombre, $apellido) {
  $raw = ($nombre.Substring(0, 1) + $apellido).Normalize([Text.NormalizationForm]::FormD)
  $plain = -join ($raw.ToCharArray() | Where-Object {
      [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })
  $login = ($plain.ToLower() -replace '[^a-z0-9]', '')
  $login.Substring(0, [Math]::Min(20, $login.Length))
}

function Set-LabOU($name, $parentDN) {
  $dn = "OU=$name,$parentDN"
  if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'")) {
    New-ADOrganizationalUnit -Name $name -Path $parentDN -ProtectedFromAccidentalDeletion $false
    Write-Host "[ad] + OU $name"
  }
  $dn
}

function Set-LabGroup($name, $ouDN, $desc) {
  if (-not (Get-ADGroup -Filter "SamAccountName -eq '$name'")) {
    New-ADGroup -Name $name -SamAccountName $name -GroupScope Global -GroupCategory Security -Path $ouDN -Description $desc
    Write-Host "[ad] + grupo $name"
  }
}

function Set-LabUser($login, $ouDN, $props) {
  $user = Get-ADUser -Filter "SamAccountName -eq '$login'"
  if (-not $user) {
    New-ADUser -SamAccountName $login -UserPrincipalName "$login@$Domain" -Path $ouDN `
      -AccountPassword $securePwd -Enabled $true -PasswordNeverExpires $true @props
    Write-Host "[ad] + usuario $login ($($props.Name))"
  } else {
    $update = @{} + $props; $update.Remove('Name')
    Set-ADUser -Identity $user @update
    if ($user.DistinguishedName -notlike "*,$ouDN") { Move-ADObject -Identity $user -TargetPath $ouDN }
  }
}

# --- Armar la lista de personas y validar antes de tocar AD ---
$people = foreach ($area in $data.areas.PSObject.Properties) {
  foreach ($u in $area.Value.usuarios) {
    [pscustomobject]@{ Area = $area.Name; Login = Get-Login $u.nombre $u.apellido; Data = $u }
  }
}
$dupes = $people | Group-Object Login | Where-Object Count -gt 1
if ($dupes) {
  $detail = ($dupes | ForEach-Object { "$($_.Name): " + (($_.Group | ForEach-Object { "$($_.Data.nombre) $($_.Data.apellido)" }) -join ', ') }) -join '; '
  throw "Logins repetidos en empresa.yml, no se creó nada. $detail"
}

# --- Estructura de OUs ---
$rootDN = Set-LabOU $data.ou_raiz $domainDN
$groupsDN = Set-LabOU 'Grupos' $rootDN
$svcDN = Set-LabOU 'Servicios' $rootDN
Set-LabOU $data.ou_equipos $rootDN | Out-Null

foreach ($g in $data.grupos_extra) { Set-LabGroup $g.nombre $groupsDN $g.descripcion }

# --- Áreas: OU + grupo GG-<Área> + usuarios ---
foreach ($area in $data.areas.PSObject.Properties) {
  $ouDN = Set-LabOU $area.Name $rootDN
  Set-LabGroup "GG-$($area.Name)" $ouDN $area.Value.descripcion
}
foreach ($p in $people) {
  $u = $p.Data
  $ouDN = "OU=$($p.Area),$rootDN"
  Set-LabUser $p.Login $ouDN @{
    Name = "$($u.nombre) $($u.apellido)"; GivenName = $u.nombre; Surname = $u.apellido
    DisplayName = "$($u.nombre) $($u.apellido)"; Title = $u.cargo; Description = $u.cargo
    Department = $p.Area; Company = $data.empresa
  }
  # Add-ADGroupMember no falla si ya es miembro: se puede repetir
  Add-ADGroupMember -Identity "GG-$($p.Area)" -Members $p.Login
  foreach ($g in $u.grupos) { Add-ADGroupMember -Identity $g -Members $p.Login }
}

# --- Delegaciones: "este grupo puede resetear contraseñas en estas OUs" ---
# dsacls agrega un permiso (ACE) en la OU, heredado sólo por los objetos usuario (/I:S ... ;user).
# Volver a agregar el mismo ACE no lo duplica, así que se puede repetir.
$netbios = (Get-ADDomain).NetBIOSName
foreach ($g in $data.grupos_extra) {
  foreach ($area in $g.resetea_password_en) {
    $out = dsacls "OU=$area,$rootDN" /I:S /G "$netbios\$($g.nombre):CA;Reset Password;user" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "dsacls falló en OU=$area : $out" }
  }
  if ($g.resetea_password_en) { Write-Host "[ad] $($g.nombre) puede resetear contraseñas en: $($g.resetea_password_en -join ', ')" }
}

# --- Cuentas de servicio ---
foreach ($s in $data.cuentas_servicio) {
  Set-LabUser $s.nombre $svcDN @{ Name = $s.nombre; Description = $s.descripcion; Company = $data.empresa }
}

# --- Resumen ---
# @(...) fuerza una lista: con un solo resultado, PowerShell devuelve el objeto suelto y .Count no es confiable
$total = @(Get-ADUser -SearchBase $rootDN -Filter *).Count
Write-Host "[ad] OK: $($data.empresa) -> $total cuentas en OU=$($data.ou_raiz)"
foreach ($area in $data.areas.PSObject.Properties) {
  $n = @(Get-ADGroupMember "GG-$($area.Name)").Count
  Write-Host ("[ad]   {0,-15} {1} personas" -f $area.Name, $n)
}
$admins = (Get-ADGroupMember 'Domain Admins' | Where-Object SamAccountName -ne 'vagrant' | ForEach-Object SamAccountName) -join ', '
Write-Host "[ad]   Domain Admins: $admins"
