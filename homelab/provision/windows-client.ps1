<#
.SYNOPSIS
  Configura una estación Windows del lab y la une al dominio (proyecto 0.2, etapa 3).
.DESCRIPTION
  Corre DENTRO de la VM y lo llama el Vagrantfile en dos fases:
    join : unión al dominio en la OU de equipos, con el nombre correcto (después Vagrant reinicia)
    post : verifica el canal seguro con el DC
  Idempotente: si ya está en el dominio, no lo vuelve a unir.
#>
param(
  [Parameter(Mandatory)][ValidateSet('join', 'post')][string]$Phase,
  [Parameter(Mandatory)][string]$Hostname,
  [Parameter(Mandatory)][string]$Ip,
  [Parameter(Mandatory)][string]$Gateway,
  [Parameter(Mandatory)][string]$DcIp,
  [Parameter(Mandatory)][string]$Domain,
  [Parameter(Mandatory)][string]$OUPath,
  [Parameter(Mandatory)][string]$JoinUser,
  [Parameter(Mandatory)][string]$JoinPassword
)
$ErrorActionPreference = 'Stop'

# La red (IP, gateway = router, DNS = DC) la configura windows-net.ps1, que corre antes y en cada arranque

$cs = Get-CimInstance Win32_ComputerSystem

$cred = New-Object PSCredential($JoinUser, (ConvertTo-SecureString $JoinPassword -AsPlainText -Force))

if ($Phase -eq 'join') {
  # Con la box de Windows 11, el paso "Setting hostname" de Vagrant puede fallar: el nombre se resuelve acá
  $nameOk = $env:COMPUTERNAME -eq $Hostname.ToUpper()
  if ($cs.PartOfDomain -and $cs.Domain -eq $Domain) {
    if ($nameOk) { Write-Host "[ws] Ya está en $Domain como $Hostname"; return }
    # Ya unida pero con otro nombre: renombrar también la cuenta de equipo en AD (por eso pide credenciales del dominio)
    Rename-Computer -NewName $Hostname -DomainCredential $cred -Force -WarningAction SilentlyContinue
    Write-Host "[ws] Renombrada de $env:COMPUTERNAME a $Hostname. Vagrant reinicia la VM."
    return
  }

  # Esperar a que el DC conteste: el join necesita encontrar sus registros SRV en DNS
  $deadline = (Get-Date).AddMinutes(10)
  while (-not (Resolve-DnsName "_ldap._tcp.dc._msdcs.$Domain" -Type SRV -DnsOnly -ErrorAction SilentlyContinue)) {
    if ((Get-Date) -gt $deadline) { throw "No encuentro al DC de $Domain por DNS ($DcIp). ¿Está prendido corp-dc?" }
    Write-Host "[ws] Esperando al DC..."; Start-Sleep -Seconds 15
  }

  # -NewName: renombra y une en un solo paso, así la cuenta de equipo nace con el nombre correcto
  $rename = if ($nameOk) { @{} } else { @{ NewName = $Hostname } }
  Add-Computer -DomainName $Domain -OUPath $OUPath -Credential $cred -Force -WarningAction SilentlyContinue @rename
  Write-Host "[ws] Unida a $Domain como $Hostname en $OUPath. Vagrant reinicia la VM para completar la unión."
  return
}

# --- Fase post ---
if (-not $cs.PartOfDomain) { throw "La máquina no quedó en el dominio" }
if ($env:COMPUTERNAME -ne $Hostname.ToUpper()) { throw "El nombre es $env:COMPUTERNAME y debería ser $Hostname" }
if (-not (Test-ComputerSecureChannel)) { throw "El canal seguro con el DC no funciona" }
Write-Host "[ws] OK: $env:COMPUTERNAME es miembro de $($cs.Domain) y el canal seguro con el DC funciona"
