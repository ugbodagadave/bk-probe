# Follow-up read-only probe for a Buildkite hosted Windows agent.
# Focus: C:\secrets, provider (Namespace) mounts, agent config, host metadata service,
# installer profile leftovers, env (masked), gateway ports. No writes.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"

function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }

function Redact {
    process {
        $l = [string]$_
        if ($l -match '(?i)(token|secret|password|passwd|credential|api[_-]?key|access[_-]?key|private[_-]?key|_auth)') {
            if ($l -match '^([^=]{1,140}=)(.*)$') { Write-Output ("$($Matches[1])<redacted>") }
            elseif ($l -match '^(\s*[^=:\s]{1,140}\s*[:=]\s*)(.+)$') { Write-Output ("$($Matches[1])<redacted>") }
            else { Write-Output $l }
        } else { Write-Output $l }
    }
}

function Test-Tcp([string]$h, [int]$p, [int]$ms = 4000) {
    try {
        $c = New-Object Net.Sockets.TcpClient
        $t = $c.ConnectAsync($h, $p)
        if ($t.Wait($ms) -and $c.Connected) { $r = "OPEN" } else { $r = "TIMEOUT/CLOSED" }
        $c.Close(); return $r
    } catch { return "ERR" }
}

function Probe([string]$url, [hashtable]$headers) {
    Write-Output ("--> GET " + $url)
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri $url -Headers $headers -TimeoutSec 6 -MaximumRedirection 0
        Write-Output ("HTTP {0} len={1}" -f [int]$r.StatusCode, $r.Content.Length)
        if ($r.Content -is [string]) { Write-Output $r.Content.Substring(0, [Math]::Min(500, $r.Content.Length)) }
    } catch {
        $resp = $_.Exception.Response
        if ($resp) {
            Write-Output ("HTTP {0}" -f [int]$resp.StatusCode)
            try {
                $sr = New-Object IO.StreamReader($resp.GetResponseStream())
                $body = $sr.ReadToEnd()
                Write-Output $body.Substring(0, [Math]::Min(400, $body.Length))
            } catch {}
        } else { Write-Output ("ERR: " + $_.Exception.Message) }
    }
}

function DumpDir([string]$path, [int]$max = 60) {
    Write-Output ("--- dir " + $path + " ---")
    if (Test-Path $path) {
        (Get-Item $path).Attributes
        cmd.exe /c dir "$path" 2>&1 | Out-String -Width 250
        Get-ChildItem $path -Force 2>&1 | Select-Object -First $max FullName,Mode,Length,LastWriteTime | Format-Table -AutoSize | Out-String -Width 250
    } else { Write-Output "ABSENT" }
}

Section "C:\secrets (job secret mount?)"
if (Test-Path C:\secrets) {
    (Get-Item C:\secrets).Attributes
    (Get-Acl C:\secrets).AccessToString
    cmd.exe /c dir C:\secrets 2>&1 | Out-String -Width 250
    Get-ChildItem C:\secrets -Force -Recurse 2>&1 | Select-Object -First 50 FullName,Mode,Length,LastWriteTime | Format-Table -AutoSize | Out-String -Width 250
} else { Write-Output "ABSENT" }

Section "PROVIDER / NAMESPACE PATHS"
DumpDir "C:\namespace"
DumpDir "C:\namespace\buildkite-agent"
DumpDir "C:\nscmeta"
DumpDir "C:\var"
DumpDir "C:\buildkite" 20
DumpDir "D:\" 20
DumpDir "D:\buildkite" 20
Write-Output "--- nsc binaries anywhere obvious ---"
Get-ChildItem C:\namespace, C:\nscmeta, C:\ProgramData\Namespace -Recurse -Filter "nsc*.exe" -ErrorAction SilentlyContinue 2>&1 | Select-Object -First 10 FullName | Format-Table -AutoSize | Out-String -Width 250

Section "AGENT CONFIG"
Write-Output ("BUILDKITE_CONFIG_PATH=" + $env:BUILDKITE_CONFIG_PATH)
if ($env:BUILDKITE_CONFIG_PATH -and (Test-Path $env:BUILDKITE_CONFIG_PATH)) {
    (Get-Item $env:BUILDKITE_CONFIG_PATH).Attributes
    (Get-Acl $env:BUILDKITE_CONFIG_PATH).AccessToString
    Get-Content $env:BUILDKITE_CONFIG_PATH -Raw 2>&1 | Redact
}
Write-Output "--- agent dir listing ---"
ls C:\namespace\buildkite-agent 2>&1 | Select-Object Name,Length,Mode | Format-Table -AutoSize | Out-String -Width 200

Section "PROCESSES (redacted)"
Get-CimInstance Win32_Process 2>&1 | Select-Object -First 60 ProcessId,Name,CommandLine | Format-List | Redact

Section "ENV (masked)"
# Dump every env var, one per line, then redact.
$lines = foreach ($e in (Get-ChildItem Env: | Sort-Object Name)) { "$($e.Name)=$($e.Value)" }
$lines | Redact

Section "HOST METADATA SERVICE 169.254.169.42"
foreach ($p in @("/", "/latest", "/latest/", "/latest/meta-data/", "/latest/config_files", "/latest/config_files/", "/latest/authorized_keys", "/latest/guest_ip", "/latest/container_manager/", "/latest/debug_settings/", "/version", "/health")) {
    Probe ("http://169.254.169.42" + $p) @{}
}

Section "GATEWAY 10.0.0.1 PORTS"
foreach ($p in @(22,80,443,4134,5000,5985,8080,8443)) {
    Write-Output ("PROBE:tcp_10.0.0.1_{0}={1}" -f $p, (Test-Tcp "10.0.0.1" $p 3000))
}

Section "INSTALLER PROFILE / OTHER HOMES (names + attrs only)"
foreach ($u in @("C:\Users\installer", "C:\Users\runneradmin", "C:\Users\Public")) {
    Write-Output ("--- " + $u + " ---")
    if (Test-Path $u) {
        Get-ChildItem $u -Force 2>&1 | Select-Object Name,Mode,Length,LastWriteTime | Format-Table -AutoSize | Out-String -Width 200
        foreach ($sub in @("$u\.ssh", "$u\.aws", "$u\.docker", "$u\.git-credentials", "$u\.npmrc", "$u\.config", "$u\AppData\Roaming\gcloud")) {
            if (Test-Path $sub) { Write-Output ("EXISTS " + $sub); Get-ChildItem $sub -Force 2>&1 | Select-Object Name,Length,Mode | Format-Table -AutoSize | Out-String -Width 200 }
        }
    } else { Write-Output "ABSENT" }
}
Write-Output "--- image build leftovers at root ---"
Get-ChildItem C:\ -Force 2>&1 | Where-Object { $_.Name -match '(?i)secret|token|cred|nsct|post-gen|temp_task' } | Select-Object Name,Mode,LastWriteTime | Format-Table -AutoSize | Out-String -Width 200

Section "REMOTE MGMT / QEMU GA"
winrm.exe enumerate winrm/config/listener 2>&1 | Out-String -Width 250
netstat.exe -ano 2>&1 | findstr /R ":5985 :3389 " | Out-String -Width 200
Get-Service QEMU-GA 2>&1 | Format-List Name,Status,StartType | Out-String -Width 200
DumpDir "C:\ProgramData\qemu-ga" 15

Section "DOCKER DAEMON (per-VM check)"
docker.exe info --format '{{.Name}} containers={{.Containers}} running={{.ContainersRunning}} images={{.Images}} isolation={{.Isolation}}' 2>&1
docker.exe ps -a --format '{{.ID}} {{.Image}} {{.Status}} {{.Names}}' 2>&1

Section "END OF PROBE2"
