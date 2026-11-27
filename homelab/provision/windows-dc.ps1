<#
.SYNOPSIS
  Convierte la VM en el controlador de dominio del lab (proyecto 0.2, etapa 1).
.DESCRIPTION
  Corre DENTRO de la VM Windows y lo llama el Vagrantfile en dos fases:
    promote : red del lab + instala AD DS + crea el bosque (después Vagrant reinicia)
    post    : DNS del dominio (forwarder al router, sólo IP del lab) + verificación
  Las dos fases son idempotentes: se pueden repetir con `vagrant provision corp-dc`.
#>
param(
  [Parameter(Mandatory)][ValidateSet('promote', 'post')][string]$Phase,
  [Parameter(Mandatory)][string]$Ip,
  [Parameter(Mandatory)][string]$Gateway,
  [string]$Domain = 'lab.local',
  [string]$Netbios = 'LAB',
  [Parameter(Mandatory)][string]$SafeModePassword
)
$ErrorActionPreference = 'Stop'

function Get-LabNics {
  $lab = Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Ip -ErrorAction SilentlyContinue
  $nat = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like '10.0.2.*' } | Select-Object -First 1
  if (-not $lab -or -not $nat) { throw "No pude detectar las placas (lab=$Ip, nat=10.0.2.x)" }
  @{ Lab = $lab.InterfaceIndex; Nat = $nat.InterfaceIndex }
}

# La placa NAT es de gestión (WinRM de Vagrant) y no existe en el diseño del lab (ver docs/red.md):
#  - métrica alta: el tráfico prefiere el gateway del lab
#  - no se registra en DNS: si no, el dominio publicaría 10.0.2.15 como IP del DC y los clientes fallarían
function Set-LabNetwork($nics) {
  Set-NetIPInterface -InterfaceIndex $nics.Nat -InterfaceMetric 9000
  Set-NetIPInterface -InterfaceIndex $nics.Lab -InterfaceMetric 5
  Set-DnsClient -InterfaceIndex $nics.Nat -RegisterThisConnectionsAddress $false
  $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $nics.Lab -ErrorAction SilentlyContinue
  if (-not $route) {
    New-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $nics.Lab -NextHop $Gateway -RouteMetric 0 | Out-Null
  }
  Write-Host "[dc] Red: gateway $Gateway por la placa del lab; la NAT queda sólo para gestión"
}

$nics = Get-LabNics

if ($Phase -eq 'promote') {
  Set-LabNetwork $nics

  if ((Get-CimInstance Win32_ComputerSystem).DomainRole -ge 4) {
    Write-Host "[dc] Ya es controlador de dominio, no hay nada que promover"
    return
  }
  # Mientras no es DC, que resuelva nombres por el router
  Set-DnsClientServerAddress -InterfaceIndex $nics.Lab -ServerAddresses $Gateway

  Write-Host "[dc] Instalando el rol AD DS..."
  Install-WindowsFeature AD-Domain-Services -IncludeManagementTools | Out-Null

  Write-Host "[dc] Creando el bosque $Domain ($Netbios)... (tarda varios minutos)"
  Install-ADDSForest -DomainName $Domain -DomainNetbiosName $Netbios `
    -SafeModeAdministratorPassword (ConvertTo-SecureString $SafeModePassword -AsPlainText -Force) `
    -InstallDns -NoRebootOnCompletion -Force -WarningAction SilentlyContinue | Out-Null
  Write-Host "[dc] Bosque creado. Vagrant reinicia la VM para completar la promoción."
  return
}

# --- Fase post: ya es DC ---------------------------------------------------
Set-LabNetwork $nics

# La box viene con ADWS (Active Directory Web Services) deshabilitado, y sin él no andan los cmdlets Get-AD*
Set-Service ADWS -StartupType Automatic
Start-Service ADWS

# AD tarda en estar listo después del reinicio
$deadline = (Get-Date).AddMinutes(10)
while ($true) {
  try { $ad = Get-ADDomain -ErrorAction Stop; break } catch {
    if ((Get-Date) -gt $deadline) { throw "AD no respondió en 10 minutos" }
    Write-Host "[dc] Esperando a que AD esté listo..."; Start-Sleep -Seconds 15
  }
}

# DNS: el DC se pregunta a sí mismo, escucha sólo en la IP del lab y reenvía lo externo al router
Set-DnsClientServerAddress -InterfaceIndex $nics.Lab -ServerAddresses '127.0.0.1'
$dnsSettings = Get-DnsServerSetting -All
$dnsSettings.ListeningIPAddress = @($Ip)
Set-DnsServerSetting -InputObject $dnsSettings
Set-DnsServerForwarder -IPAddress $Gateway

# Install-ADDSForest -InstallDns debería crear las zonas del dominio, pero con esta box no aparecen: se crean si faltan.
#   lab.local        -> registros de las máquinas (se replica a los DCs del dominio)
#   _msdcs.lab.local -> registros SRV para que los clientes encuentren al DC (se replica a todo el bosque)
if (-not (Get-DnsServerZone -Name $Domain -ErrorAction SilentlyContinue)) {
  Add-DnsServerPrimaryZone -Name $Domain -ReplicationScope Domain -DynamicUpdate Secure
  Write-Host "[dc] Zona DNS $Domain creada"
}
if (-not (Get-DnsServerZone -Name "_msdcs.$Domain" -ErrorAction SilentlyContinue)) {
  Add-DnsServerPrimaryZone -Name "_msdcs.$Domain" -ReplicationScope Forest -DynamicUpdate Secure
  Write-Host "[dc] Zona DNS _msdcs.$Domain creada"
}

# Limpia cualquier registro que haya publicado la IP de la NAT antes de que la bloqueáramos
foreach ($zone in @($Domain, "_msdcs.$Domain")) {
  Get-DnsServerResourceRecord -ZoneName $zone -RRType A -ErrorAction SilentlyContinue |
    Where-Object { $_.RecordData.IPv4Address.IPAddressToString -like '10.0.2.*' } |
    ForEach-Object {
      Remove-DnsServerResourceRecord -ZoneName $zone -InputObject $_ -Force
      Write-Host "[dc] Borrado registro DNS de la NAT: $($_.HostName).$zone"
    }
}
Register-DnsClient          # Publica el registro A del DC (sólo la IP del lab)
Restart-Service Netlogon    # Netlogon publica los SRV del dominio (_ldap, _kerberos) con los que los clientes encuentran al DC

# El registro es asíncrono: esperar a que aparezca
$deadline = (Get-Date).AddMinutes(3)
while (-not ($resolved = (Resolve-DnsName "$env:COMPUTERNAME.$Domain" -Type A -DnsOnly -ErrorAction SilentlyContinue |
                          Where-Object Type -eq 'A').IPAddress -join ', ')) {
  if ((Get-Date) -gt $deadline) { throw "El DC no registró su nombre en DNS" }
  Start-Sleep -Seconds 10
}
nltest /dsregdns | Out-Null   # Fuerza a Netlogon a publicar los SRV ya, sin esperar su ciclo
$deadline = (Get-Date).AddMinutes(3)
while (-not (Resolve-DnsName "_ldap._tcp.dc._msdcs.$Domain" -Type SRV -DnsOnly -ErrorAction SilentlyContinue)) {
  if ((Get-Date) -gt $deadline) { throw "Faltan los registros SRV del dominio: los clientes no podrían encontrar al DC" }
  Start-Sleep -Seconds 10
}
Write-Host "[dc] OK: dominio $($ad.DNSRoot) ($($ad.NetBIOSName)), $env:COMPUTERNAME.$Domain -> $resolved"
