# Read-only environment probe for a Buildkite hosted Windows agent.
# No writes outside a temp dir. Uses only GET/read-only OS queries.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"

function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }

function Redact([string]$text) {
    if ($null -eq $text) { return "" }
    $lines = $text -split "`r?`n"
    $out = foreach ($l in $lines) {
        if ($l -match '(?i)(token|secret|password|passwd|credential|api[_-]?key|access[_-]?key|private[_-]?key|_auth)') {
            if ($l -match '^([^=]{1,120}=)(.*)$') { "$($Matches[1])<redacted>" }
            elseif ($l -match '^(\s*[^=:\s]{1,120}\s*[:=]\s*)(.+)$') { "$($Matches[1])<redacted>" }
            else { $l }
        } else { $l }
    }
    return ($out -join "`n")
}

function Show([string]$label, $value) {
    Write-Output ("PROBE:{0}={1}" -f $label, ($value -join "; "))
}

function Test-Tcp([string]$h, [int]$p, [int]$ms = 4000) {
    try {
        $c = New-Object Net.Sockets.TcpClient
        $t = $c.ConnectAsync($h, $p)
        if ($t.Wait($ms) -and $c.Connected) { $r = "OPEN" } else { $r = "TIMEOUT/CLOSED" }
        $c.Close()
        return $r
    } catch { return "ERR" }
}

function Probe-Url([string]$method, [string]$url, [hashtable]$headers, [int]$timeout = 6) {
    Write-Output ("--> {0} {1}" -f $method, $url)
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri $url -Method $method -Headers $headers -TimeoutSec $timeout -MaximumRedirection 0
        Write-Output ("HTTP {0} len={1}" -f [int]$r.StatusCode, $r.Content.Length)
        if ($r.Content -is [string]) { Write-Output ($r.Content.Substring(0, [Math]::Min(700, $r.Content.Length))) }
    } catch {
        $resp = $_.Exception.Response
        if ($resp) { Write-Output ("HTTP {0}" -f [int]$resp.StatusCode) }
        else { Write-Output ("ERR: " + $_.Exception.Message) }
    }
}

# ---------------------------------------------------------------- identity
Section "IDENTITY"
Write-Output ("COMPUTERNAME=" + $env:COMPUTERNAME)
Write-Output ("USERDOMAIN=" + $env:USERDOMAIN + " USERNAME=" + $env:USERNAME)
whoami.exe /all 2>&1 | Out-String -Width 300
Write-Output "--- privileges ---"
whoami.exe /priv 2>&1 | Out-String -Width 300
Write-Output "--- local admins ---"
net.exe localgroup administrators 2>&1 | Out-String -Width 300
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
Write-Output ("PROBE:is_admin=" + $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
Write-Output ("PROBE:is_system=" + $id.IsSystem)

Section "OS / HYPERVISOR"
systeminfo.exe 2>&1 | Out-String -Width 300
Get-CimInstance Win32_ComputerSystem | Format-List Manufacturer,Model,HypervisorPresent,NumberOfLogicalProcessors,TotalPhysicalMemory,Domain,PartOfDomain,Workgroup 2>&1 | Out-String -Width 300
Get-CimInstance Win32_BIOS | Format-List Manufacturer,SMBIOSBIOSVersion,SerialNumber 2>&1 | Out-String -Width 300

# ---------------------------------------------------------------- network
Section "IPCONFIG"
ipconfig.exe /all 2>&1 | Out-String -Width 300
Section "ROUTE"
route.exe print 2>&1 | Out-String -Width 300
Section "ARP"
arp.exe -a 2>&1 | Out-String -Width 300
Section "LISTENERS"
Get-NetTCPConnection -State Listen 2>&1 | Sort-Object LocalPort | Format-Table -AutoSize LocalAddress,LocalPort,OwningProcess 2>&1 | Out-String -Width 200
Get-NetIPConfiguration 2>&1 | Out-String -Width 300

# ---------------------------------------------------------------- users / shares
Section "LOCAL USERS"
net.exe user 2>&1 | Out-String -Width 300
Write-Output "--- Get-LocalUser ---"
Get-LocalUser 2>&1 | Format-Table -AutoSize Name,Enabled,LastLogon,Description 2>&1 | Out-String -Width 200
Section "SESSIONS"
query.exe user 2>&1 | Out-String -Width 200
net.exe session 2>&1 | Out-String -Width 200
Section "SHARES"
net.exe share 2>&1 | Out-String -Width 300
Get-SmbMapping 2>&1 | Out-String -Width 200
Write-Output "--- SMB shares via CIM ---"
Get-SmbShare 2>&1 | Format-Table -AutoSize Name,Path,Description 2>&1 | Out-String -Width 200
Section "DRIVES / VOLUMES"
Get-PSDrive -PSProvider FileSystem 2>&1 | Format-Table -AutoSize 2>&1 | Out-String -Width 200
Get-Volume 2>&1 | Format-Table -AutoSize DriveLetter,FileSystemLabel,FileSystem,Size,SizeRemaining 2>&1 | Out-String -Width 200
Get-Disk 2>&1 | Format-Table -AutoSize Number,FriendlyName,SerialNumber,Size 2>&1 | Out-String -Width 200

# ---------------------------------------------------------------- filesystem layout
Section "C ROOT"
cmd.exe /c dir C:\ 2>&1 | Out-String -Width 300
Section "C:\Users"
cmd.exe /c dir C:\Users 2>&1 | Out-String -Width 300
Section "C:\buildkite* (glob)"
Get-ChildItem -Path C:\ -Filter "buildkite*" -Force 2>&1 | Select-Object FullName,Mode,Length | Format-Table -AutoSize 2>&1 | Out-String -Width 200
Section "PROGRAMDATA TOP"
cmd.exe /c dir C:\ProgramData 2>&1 | Out-String -Width 300
Section "TEMP"
Write-Output ("TEMP=" + $env:TEMP + " TMP=" + $env:TMP)
cmd.exe /c dir $env:TEMP 2>&1 | Out-String -Width 300
Section "OTHER HOME DIRS"
Get-ChildItem C:\Users -Force 2>&1 | ForEach-Object {
    Write-Output ("DIR " + $_.FullName)
    Get-ChildItem $_.FullName -Force 2>&1 | Select-Object -First 25 | Format-Table -AutoSize Name,Mode,Length | Out-String -Width 200
}

# ---------------------------------------------------------------- services
Section "SERVICES (buildkite/docker/cloud/remote-mgmt)"
Get-Service 2>&1 | Where-Object { $_.Name -match '(?i)buildkite|docker|amazon|ssm|azure|google|winrm|termservice|vmtools|qemu|virtio' } | Format-List Name,DisplayName,Status,StartType 2>&1 | Out-String -Width 200
Write-Output "--- all auto services (names only) ---"
Get-Service 2>&1 | Where-Object { $_.StartType -eq "Automatic" } | Select-Object Name,Status | Format-Table -AutoSize 2>&1 | Out-String -Width 200
Write-Output "--- service binary paths of interest ---"
Get-CimInstance Win32_Service 2>&1 | Where-Object { $_.PathName -match '(?i)buildkite|docker|amazon|ssm|azure' } | Select-Object Name,StartMode,PathName | Format-List 2>&1 | Redact | Out-String -Width 300

# ---------------------------------------------------------------- agent
Section "BUILDKITE AGENT"
Get-CimInstance Win32_Process 2>&1 | Where-Object { $_.Name -match '(?i)buildkite|agent' } | ForEach-Object {
    Write-Output ("PID " + $_.ProcessId + " NAME " + $_.Name)
    Write-Output ("CMDLINE " + $_.CommandLine)
} | Redact
Write-Output "--- docker processes ---"
Get-CimInstance Win32_Process 2>&1 | Where-Object { $_.Name -match '(?i)docker|containerd' } | ForEach-Object { Write-Output ("PID " + $_.ProcessId + " " + $_.Name + " :: " + $_.CommandLine) } | Redact
Write-Output "--- agent config locations ---"
foreach ($p in @("C:\buildkite-agent\buildkite-agent.cfg", "C:\Program Files\Buildkite Agent\buildkite-agent.cfg", "C:\ProgramData\Buildkite\buildkite-agent.cfg", "C:\ProgramData\Buildkite Agent\buildkite-agent.cfg")) {
    if (Test-Path $p) {
        Write-Output ("FOUND " + $p)
        (Get-Item $p).FullName
        (Get-Acl $p).AccessToString
        Get-Content $p -Raw 2>&1 | Redact
    }
}
Write-Output "--- find buildkite-agent.cfg (bounded) ---"
Get-ChildItem C:\Users, C:\ProgramData, "C:\Program Files" -Filter "buildkite-agent.cfg" -Recurse -ErrorAction SilentlyContinue 2>&1 | Select-Object -First 5 FullName,Length | Format-Table -AutoSize 2>&1 | Out-String -Width 200
Write-Output "--- agent version ---"
$bk = Get-Command buildkite-agent -ErrorAction SilentlyContinue
if ($bk) { Write-Output ("PATH " + $bk.Source); & buildkite-agent --version 2>&1 } else { Write-Output "buildkite-agent not on PATH" }
Write-Output "--- env names only (presence) ---"
Get-ChildItem Env: 2>&1 | Where-Object { $_.Name -match '(?i)buildkite|aws|azure|google|token|secret|key' } | ForEach-Object { Write-Output ($_.Name + " len=" + ([string]$_.Value).Length) }

# ---------------------------------------------------------------- env
Section "ENV (redacted values)"
Get-ChildItem Env: 2>&1 | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" } | Redact

# ---------------------------------------------------------------- docker
Section "DOCKER"
$dk = Get-Command docker -ErrorAction SilentlyContinue
if ($dk) {
    docker.exe version 2>&1 | Out-String -Width 300
    docker.exe info 2>&1 | Out-String -Width 300
    docker.exe ps -a 2>&1 | Out-String -Width 300
    docker.exe images 2>&1 | Out-String -Width 300
    docker.exe context ls 2>&1 | Out-String -Width 300
} else { Write-Output "docker not on PATH" }
if (Test-Path \\.\pipe\docker_engine) { Write-Output "PROBE:docker_pipe=present" } else { Write-Output "PROBE:docker_pipe=absent" }

# ---------------------------------------------------------------- secrets hunting
Section "CREDENTIAL-LIKE FILES (targeted, read-only listing)"
$roots = @("C:\Users", "C:\ProgramData", "C:\buildkite-agent")
if (Test-Path "C:\Program Files\Buildkite Agent") { $roots += "C:\Program Files\Buildkite Agent" }
Get-ChildItem $roots -Recurse -ErrorAction SilentlyContinue -Include "*token*", "*secret*", "*credential*", "*.pem", "*.key", "id_rsa", "*.aws*" 2>&1 |
    Select-Object -First 40 FullName,Length,LastWriteTime | Format-Table -AutoSize 2>&1 | Out-String -Width 250
Write-Output "--- .aws / .ssh / .docker config presence ---"
foreach ($d in @("$env:USERPROFILE\.aws", "$env:USERPROFILE\.ssh", "$env:USERPROFILE\.docker", "C:\Users\Administrator\.aws", "C:\Users\Administrator\.ssh")) {
    if (Test-Path $d) { Write-Output ("EXISTS " + $d); Get-ChildItem $d -Force 2>&1 | Select-Object Name,Length,Mode | Format-Table -AutoSize | Out-String -Width 200 }
}

# ---------------------------------------------------------------- registry / winrm / rdp
Section "REMOTE MGMT"
winrm.exe enumerate winrm/config/listener 2>&1 | Out-String -Width 300
Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections 2>&1 | Out-String -Width 200

# ---------------------------------------------------------------- metadata
Section "METADATA PROBES"
Probe-Url "GET" "http://169.254.169.254/latest/meta-data/" @{}
Probe-Url "GET" "http://169.254.169.254/latest/dynamic/instance-identity/document" @{}
Probe-Url "PUT" "http://169.254.169.254/latest/api/token" @{ "X-aws-ec2-metadata-token-ttl-seconds" = "21600" }
Probe-Url "GET" "http://169.254.169.254/metadata/instance?api-version=2021-02-01" @{ "Metadata" = "true" }
Probe-Url "GET" "http://169.254.169.42/latest/" @{}
Probe-Url "GET" "http://metadata.google.internal/computeMetadata/v1/" @{ "Metadata-Flavor" = "Google" }
Probe-Url "GET" "http://100.100.100.200/latest/meta-data/" @{}

Section "DNS / INTERNAL REACH / EGRESS"
Write-Output "--- nslookup internal names ---"
nslookup.exe metabase.data.buildkite.net 2>&1 | Out-String -Width 200
nslookup.exe datahub.data.buildkite.net 2>&1 | Out-String -Width 200
Write-Output "--- tcp internal 10.1.x ---"
foreach ($t in @(@("10.1.1.130",3000), @("10.1.1.218",8080), @("10.1.2.138",8080), @("10.1.1.231",8000), @("10.1.1.53",8080))) {
    Write-Output ("PROBE:tcp_{0}_{1}={2}" -f $t[0], $t[1], (Test-Tcp $t[0] $t[1] 3000))
}
Write-Output "--- egress ---"
Probe-Url "GET" "https://www.buildkite.com/" @{}
Probe-Url "GET" "https://api.buildkite.com/v2/user" @{}

Section "END OF PROBE"
