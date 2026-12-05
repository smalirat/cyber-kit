<#
.SYNOPSIS
  Corre un escenario de navegación en corp-lnx01 y captura en el router lo que ve el "ISP" (proyecto 5.5).
.DESCRIPTION
  Por cada escenario: arranca tcpdump en el router, ejecuta el comando en el cliente, corta la captura y
  guarda en capturas/ el pcap, el resumen (consultas DNS, SNI, destinos) y, si hubo TLS, las claves de
  sesión (SSLKEYLOGFILE) para descifrarlo en Wireshark.
  Requiere el perfil dns levantado:  cd ..\homelab; $env:LAB_PROFILE="dns"; vagrant up
.EXAMPLE
  .\scripts\Invoke-Escenario.ps1 -Preparar      # una vez: instala tcpdump/tshark en el router y kdig en el cliente
.EXAMPLE
  .\scripts\Invoke-Escenario.ps1 -Lista
.EXAMPLE
  .\scripts\Invoke-Escenario.ps1 3-dns-publico
.EXAMPLE
  .\scripts\Invoke-Escenario.ps1 -Todos
#>
param(
  [Parameter(Position = 0)][string]$Nombre,
  [switch]$Todos,
  [switch]$Preparar,
  [switch]$Lista
)

$proyecto = Split-Path $PSScriptRoot -Parent
$homelab  = Join-Path (Split-Path $proyecto -Parent) 'homelab'
$salida   = Join-Path $proyecto 'capturas'
$cliente  = 'corp-lnx01'
$clienteIp = '10.10.10.31'

# Los comandos corren en el cliente con bash. SSLKEYLOGFILE ya viene definida: curl anota ahí las claves de TLS.
$escenarios = [ordered]@{
  '1-dns-isp' = @{
    Desc = 'Navegar normal: el DNS del ISP (el router) resuelve todo'
    Cmd  = 'dig +short example.com; curl -sS -m 10 -o /dev/null -w "HTTP %{http_code}\n" https://example.com'
  }
  '2-bloqueado' = @{
    Desc = 'El ISP bloquea example.org en su DNS: contesta 0.0.0.0'
    Cmd  = 'dig +short example.org; curl -sS -m 5 -o /dev/null -w "HTTP %{http_code}\n" https://example.org || echo "(sin conexión: el DNS mintió)"'
  }
  '3-dns-publico' = @{
    Desc = 'Lo del video: preguntarle a 8.8.8.8 en vez de al ISP (sin cifrar)'
    Cmd  = 'ip=$(dig +short @8.8.8.8 example.org | head -1); echo "8.8.8.8 dice: $ip"; curl -sS -m 10 -o /dev/null -w "HTTP %{http_code}\n" --resolve example.org:443:$ip https://example.org'
  }
  '4-dot' = @{
    Desc = 'DNS sobre TLS (DoT, puerto 853) contra Google'
    Cmd  = 'kdig +short +tls-ca +tls-hostname=dns.google @8.8.8.8 example.org'
  }
  '5-doh' = @{
    Desc = 'DNS sobre HTTPS (DoH, puerto 443) y después HTTPS al sitio'
    Cmd  = 'curl -sS -m 15 -o /dev/null -w "HTTP %{http_code}\n" --doh-url https://dns.google/dns-query https://example.org'
  }
}

function ConvertTo-B64([string]$texto) {
  [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($texto -replace "`r", '')))
}

# Ejecuta un script de bash en una VM. Viaja en Base64 para que PowerShell 5.1 no rompa las comillas.
function Invoke-Bash([string]$vm, [string]$script, [switch]$Sudo) {
  $sh = if ($Sudo) { 'sudo bash' } else { 'bash' }
  vagrant ssh $vm -c "echo $(ConvertTo-B64 $script) | base64 -d | $sh" 2>$null
}

# Trae un archivo binario de una VM (por Base64: vagrant ssh no es seguro para bytes crudos)
function Save-Remoto([string]$vm, [string]$script, [string]$destino) {
  $b64 = (Invoke-Bash $vm $script -Sudo | Where-Object { $_ -match '^[A-Za-z0-9+/=]+$' } | Sort-Object Length | Select-Object -Last 1)
  if (-not $b64) { return $false }
  [IO.File]::WriteAllBytes($destino, [Convert]::FromBase64String($b64.Trim()))
  return $true
}

function Invoke-Uno([string]$n) {
  $e = $escenarios[$n]
  if (-not $e) { Write-Host "No existe el escenario '$n'. Usá -Lista." -ForegroundColor Red; return }
  Write-Host "`n### $n · $($e.Desc)" -ForegroundColor Cyan

  Invoke-Bash router "lab-captura start $n $clienteIp" -Sudo | Out-Null
  Start-Sleep -Seconds 1
  $keys = "/tmp/lab-$n.keys"
  $out = Invoke-Bash $cliente "rm -f $keys; export SSLKEYLOGFILE=$keys; $($e.Cmd)"
  Write-Host "cliente> $($e.Cmd)" -ForegroundColor DarkGray
  $out | ForEach-Object { Write-Host "  $_" }
  Start-Sleep -Seconds 2   # Que lleguen los últimos paquetes (cierres de TLS, respuestas tardías)
  $resumen = Invoke-Bash router "lab-captura stop $n" -Sudo
  $resumen | ForEach-Object { Write-Host $_ }

  $txt = @("# $n · $($e.Desc)", "", "cliente> $($e.Cmd)") + ($out | ForEach-Object { "  $_" }) + @("") + $resumen
  $txt | Out-File (Join-Path $salida "$n.txt") -Encoding utf8
  $okPcap = Save-Remoto router "lab-captura b64 $n" (Join-Path $salida "$n.pcap")
  $okKeys = Save-Remoto $cliente "test -s $keys && base64 -w0 $keys" (Join-Path $salida "$n.keys")
  $guardado = @("$n.txt")
  if ($okPcap) { $guardado += "$n.pcap" }
  if ($okKeys) { $guardado += "$n.keys" }
  Write-Host "Guardado en capturas\: $($guardado -join ', ')" -ForegroundColor Green
}

# --- Main ---
if ($Lista) {
  $escenarios.Keys | ForEach-Object { Write-Host ("{0,-15} {1}" -f $_, $escenarios[$_].Desc) }
  return
}

Push-Location $homelab
try {
  $running = vagrant status --machine-readable | ForEach-Object { $f = $_ -split ','; if ($f[2] -eq 'state' -and $f[3] -eq 'running') { $f[1] } }
  foreach ($vm in 'router', $cliente) {
    if ($running -notcontains $vm) {
      Write-Host "$vm está apagada. Levantá el perfil:  `$env:LAB_PROFILE='dns'; vagrant up" -ForegroundColor Red
      return
    }
  }
  New-Item -ItemType Directory -Force $salida | Out-Null

  if ($Preparar) {
    $instalar = "echo $(ConvertTo-B64 (Get-Content -Raw -Encoding UTF8 (Join-Path $proyecto 'lab\captura.sh'))) | base64 -d > /usr/local/bin/lab-captura && chmod 755 /usr/local/bin/lab-captura && lab-captura preparar"
    Invoke-Bash router $instalar -Sudo | Write-Host
    Invoke-Bash $cliente 'command -v kdig >/dev/null || (DEBIAN_FRONTEND=noninteractive apt-get install -y -qq knot-dnsutils >/dev/null); echo "[cliente] dig: $(command -v dig) · kdig: $(command -v kdig) · curl: $(curl -V | head -1 | cut -d" " -f2)"' -Sudo | Write-Host
    return
  }

  if ($Todos) { $escenarios.Keys | ForEach-Object { Invoke-Uno $_ } }
  elseif ($Nombre) { Invoke-Uno $Nombre }
  else { Write-Host 'Indicá un escenario (-Lista para verlos), -Todos o -Preparar.' }
}
finally { Pop-Location }
