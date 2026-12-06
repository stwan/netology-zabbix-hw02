$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)

if (-not $principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    throw "Run Git Bash as Administrator"
}

if (-not [Environment]::Is64BitOperatingSystem) {
    throw "64-bit Windows is required"
}

$existing = Get-Service -Name 'Zabbix Agent' -ErrorAction SilentlyContinue

if ($existing) {
    throw "Zabbix Agent already installed. Existing settings preserved."
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$url = 'https://cdn.zabbix.com/zabbix/binaries/stable/8.0/8.0.0/zabbix_agent-8.0.0-windows-amd64-openssl.msi'

$msi = Join-Path $env:TEMP 'zabbix_agent-8.0.0-windows-amd64-openssl.msi'

Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing

Get-Item $msi | Select-Object Name, Length

$log = Join-Path $env:TEMP 'zabbix-agent-install.log'

$arguments = "/i `"$msi`" /qn /norestart /l*v `"$log`" HOSTNAME=netology-windows SERVER=127.0.0.1 SERVERACTIVE=127.0.0.1:18051 STARTAGENTS=0 STARTUPTYPE=manual SKIP=fw"

$process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -Wait -PassThru

Write-Host "MSI exit code: $($process.ExitCode)"

if ($process.ExitCode -notin @(0, 3010)) {
    throw "MSI installation failed. Log: $log"
}

Start-Service -Name 'Zabbix Agent'

Get-Service -Name 'Zabbix Agent' |
    Format-Table Name, Status, StartType

$directory = Join-Path $env:ProgramFiles 'Zabbix Agent'
$conf = Join-Path $directory 'zabbix_agentd.conf'
$exe = Join-Path $directory 'zabbix_agentd.exe'

Select-String -Path $conf -Pattern '^(Hostname|Server|ServerActive|StartAgents|LogFile)='

& $exe -V
& $exe -c $conf -t 'vfs.fs.size[C:,free]'

Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" |
    Select-Object DeviceID,
        @{Name='FreeGB';Expression={
            [math]::Round($_.FreeSpace / 1GB, 2)
        }},
        @{Name='TotalGB';Expression={
            [math]::Round($_.Size / 1GB, 2)
        }} |
    Format-Table

Write-Host "WINDOWS AGENT INSTALLED"
