<#
.SYNOPSIS
  Instala Sysmon y el agente Wazuh en un Windows del lab (proyecto 0.3).
.DESCRIPTION
  Sysmon agrega telemetría detallada (procesos, red, DNS, cambios de registro) al visor de eventos,
  y el agente Wazuh manda al SIEM esos eventos más los de Security y System.
  Si el SIEM está apagado, el agente reintenta hasta poder inscribirse. Idempotente.
#>
param(
  [Parameter(Mandatory)][string]$Manager,
  [Parameter(Mandatory)][string]$Version,
  [Parameter(Mandatory)][string]$SysmonConfigUrl
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # La barra de progreso de Invoke-WebRequest lo hace 10 veces más lento
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$work = 'C:\tmp\homelab'
New-Item -ItemType Directory -Force $work | Out-Null

# --- Sysmon (Sysinternals) con la configuración de SwiftOnSecurity, fijada a un commit ---
$sysmonConfig = Join-Path $work 'sysmonconfig.xml'
Invoke-WebRequest $SysmonConfigUrl -OutFile $sysmonConfig -UseBasicParsing
if (-not (Get-Service Sysmon64 -ErrorAction SilentlyContinue)) {
  Invoke-WebRequest 'https://download.sysinternals.com/files/Sysmon.zip' -OutFile "$work\Sysmon.zip" -UseBasicParsing
  Expand-Archive "$work\Sysmon.zip" -DestinationPath "$work\sysmon" -Force
  & "$work\sysmon\Sysmon64.exe" -accepteula -i $sysmonConfig | Out-Null
  Write-Host "[wazuh-agent] Sysmon instalado"
} else {
  & "$env:SystemRoot\Sysmon64.exe" -c $sysmonConfig | Out-Null   # Actualiza la configuración
}

# --- Agente Wazuh ---
$svc = Get-Service WazuhSvc -ErrorAction SilentlyContinue
if (-not $svc) {
  $msi = Join-Path $work "wazuh-agent-$Version-1.msi"
  Invoke-WebRequest "https://packages.wazuh.com/4.x/windows/wazuh-agent-$Version-1.msi" -OutFile $msi -UseBasicParsing
  $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /q WAZUH_MANAGER=$Manager" -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw "La instalación del agente falló (msiexec $($p.ExitCode))" }
}

# Que el agente también lea el canal de Sysmon. Bloque propio entre marcas: al reprovisionar se reemplaza.
$conf = "${env:ProgramFiles(x86)}\ossec-agent\ossec.conf"
$text = [IO.File]::ReadAllText($conf) -replace '(?s)\r?\n<!-- homelab:inicio -->.*<!-- homelab:fin -->', ''
$text += @"

<!-- homelab:inicio -->
<ossec_config>
  <localfile><location>Microsoft-Windows-Sysmon/Operational</location><log_format>eventchannel</log_format></localfile>
</ossec_config>
<!-- homelab:fin -->
"@
[IO.File]::WriteAllText($conf, $text)

Set-Service WazuhSvc -StartupType Automatic
Restart-Service WazuhSvc
Write-Host "[wazuh-agent] $env:COMPUTERNAME`: Sysmon + agente $Version, reportando a $Manager"
