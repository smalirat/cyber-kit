<#
.SYNOPSIS
  Red de un Windows del lab: todo el tráfico por el router, la placa NAT sólo para gestión.
.DESCRIPTION
  Corre en CADA arranque (run: "always" en el Vagrantfile): en cada `vagrant up`, Vagrant reconfigura la placa
  del lab y borra la ruta por defecto. Si esto corriera sólo la primera vez, después de apagar y prender la VM
  el tráfico hacia otras redes del lab saldría por la NAT y no llegaría (pasó con el agente Wazuh del DC).
.PARAMETER Dns
  Opcional. En las estaciones es la IP del DC. En el DC no se pasa: su DNS lo maneja windows-dc.ps1.
#>
param(
  [Parameter(Mandatory)][string]$Ip,
  [Parameter(Mandatory)][string]$Gateway,
  [string]$Dns
)
$ErrorActionPreference = 'Stop'

$nat = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like '10.0.2.*' } | Select-Object -First 1
if (-not $nat) { throw "No encontré la placa NAT de gestión (10.0.2.x)" }

$lab = Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Ip -ErrorAction SilentlyContinue
if (-not $lab) {
  # Con la box de Windows 11, Vagrant a veces no llega a configurar la IP estática y la placa queda en 169.254.x.x (APIPA).
  # Se asigna acá: la placa del lab es la otra placa activa que no es la NAT.
  $adapter = Get-NetAdapter | Where-Object { $_.ifIndex -ne $nat.InterfaceIndex -and $_.Status -eq 'Up' } | Select-Object -First 1
  if (-not $adapter) { throw "No encontré la placa del lab" }
  Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -Dhcp Disabled
  Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
  New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress $Ip -PrefixLength 24 | Out-Null
  $deadline = (Get-Date).AddSeconds(30)   # Esperar a que termine la detección de IP duplicada
  while (($lab = Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Ip).AddressState -ne 'Preferred' -and (Get-Date) -lt $deadline) { Start-Sleep 2 }
  Write-Host "[net] IP $Ip asignada a $($adapter.Name) (Vagrant no la había configurado)"
}

# La NAT es de gestión (WinRM de Vagrant) y no existe en el diseño del lab (ver docs/red.md):
#  - métrica alta: el tráfico prefiere el gateway del lab
#  - no se registra en DNS: si no, el dominio publicaría 10.0.2.15 y los clientes intentarían hablarle a esa IP
Set-NetIPInterface -InterfaceIndex $nat.InterfaceIndex -InterfaceMetric 9000
Set-NetIPInterface -InterfaceIndex $lab.InterfaceIndex -InterfaceMetric 5
Set-DnsClient -InterfaceIndex $nat.InterfaceIndex -RegisterThisConnectionsAddress $false
if ($Dns) {
  Set-DnsClientServerAddress -InterfaceIndex $nat.InterfaceIndex -ResetServerAddresses
  Set-DnsClientServerAddress -InterfaceIndex $lab.InterfaceIndex -ServerAddresses $Dns
}
if (-not (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $lab.InterfaceIndex -ErrorAction SilentlyContinue)) {
  New-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $lab.InterfaceIndex -NextHop $Gateway -RouteMetric 0 | Out-Null
}
$via = (Find-NetRoute -RemoteIPAddress 192.0.2.1 | Where-Object NextHop).NextHop
if ($via -ne $Gateway) { throw "La ruta por defecto sale por $via y debería salir por $Gateway" }
Write-Host "[net] $env:COMPUTERNAME`: gateway $Gateway$(if ($Dns) { ", DNS $Dns" }); la NAT queda sólo para gestión"
