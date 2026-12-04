# Probe 5 (Windows): reachability + gRPC mapping of the Namespace host control endpoint
# 10.0.0.1:4134 with the guest mTLS identity. Read-only (reflection/health only).
# Native tools' stdout/stderr are redirected to files so PowerShell cannot lose them.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"
function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }
function RunCap([string]$exe, [string[]]$argv) {
    $o = "$env:TEMP\cap-out.txt"; $e = "$env:TEMP\cap-err.txt"
    Remove-Item $o, $e -Force -ErrorAction SilentlyContinue
    Write-Output ("> " + $exe + " " + ($argv -join " "))
    $p = Start-Process -FilePath $exe -ArgumentList $argv -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    Write-Output ("EXIT=" + $p.ExitCode)
    foreach ($f in @($o, $e)) {
        if (Test-Path $f) {
            $txt = [IO.File]::ReadAllText($f) -replace "`0", ""
            if ($txt.Trim().Length -gt 0) { Write-Output ("--- " + (Split-Path $f -Leaf) + " ---"); Write-Output ($txt.Substring(0, [Math]::Min(4000, $txt.Length))) }
        }
    }
}

Section "CONTEXT"
$inst = $env:NSC_INSTANCE_ID
Write-Output ("INSTANCE=" + $inst)
$hostName = "host.$inst.internal"
Write-Output ("HOST_CERT_CN=" + $hostName)
$openssl = "C:\Program Files\Git\usr\bin\openssl.exe"
if (-not (Test-Path $openssl)) { $openssl = (Get-Command openssl.exe -ErrorAction SilentlyContinue).Source }

Section "TLS HANDSHAKE (file-captured)"
if ($openssl) {
    RunCap $openssl @("s_client", "-connect", "10.0.0.1:4134", "-CAfile", "C:\secrets\guest\host.public.pem", "-servername", $hostName, "-verify_return_error", "-brief")
    RunCap $openssl @("s_client", "-connect", "10.0.0.1:4134", "-cert", "C:\secrets\guest\public.pem", "-key", "C:\secrets\guest\private.key", "-CAfile", "C:\secrets\guest\host.public.pem", "-servername", $hostName, "-verify_return_error", "-brief", "-alpn", "h2")
} else { Write-Output "openssl missing" }

Section "GRPCURL (file-captured)"
$grpcurl = Get-ChildItem "$env:TEMP\grpcurl" -Recurse -Filter grpcurl.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $grpcurl) {
    try {
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/fullstorydev/grpcurl/releases/latest" -Headers @{ "User-Agent" = "bk-probe" } -TimeoutSec 15
        $asset = $rel.assets | Where-Object { $_.name -like "*windows_x86_64.zip" } | Select-Object -First 1
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile "$env:TEMP\grpcurl.zip" -TimeoutSec 60
        Expand-Archive -Path "$env:TEMP\grpcurl.zip" -DestinationPath "$env:TEMP\grpcurl" -Force
        $grpcurl = Get-ChildItem "$env:TEMP\grpcurl" -Recurse -Filter grpcurl.exe | Select-Object -First 1
    } catch { Write-Output ("GRPCURL_DL_ERR " + $_.Exception.Message) }
}
if ($grpcurl) {
    $g = $grpcurl.FullName
    $base = @("-cert", "C:\secrets\guest\public.pem", "-key", "C:\secrets\guest\private.key", "-max-time", "12")
    Write-Output "### list with -insecure (no server-verify)"
    RunCap $g (@("list", "-insecure") + $base + @("10.0.0.1:4134"))
    Write-Output "### list with -cacert + authority"
    RunCap $g (@("list", "-cacert", "C:\secrets\guest\host.public.pem", "-authority", $hostName) + $base + @("10.0.0.1:4134"))
    Write-Output "### verbose list (insecure)"
    RunCap $g (@("list", "-insecure", "-v") + $base + @("10.0.0.1:4134"))
    Write-Output "### health check (insecure)"
    RunCap $g (@("-d", '{"service":""}', "grpc.health.v1.Health/Check", "-insecure") + $base + @("10.0.0.1:4134"))
} else { Write-Output "grpcurl unavailable" }

Section "HTTP/2 CURL (OpenSSL build, if present)"
foreach ($c in @("C:\Program Files\Git\mingw64\bin\curl.exe", "C:\Program Files\Git\usr\bin\curl.exe")) {
    if (Test-Path $c) {
        Write-Output ("FOUND " + $c)
        RunCap $c @("--version")
        RunCap $c @("--http2-prior-knowledge", "-sS", "-m", "8", "-o", "NUL", "-w", "code=%{http_code} ver=%{http_version}", "--cert", "C:\secrets\guest\public.pem", "--key", "C:\secrets\guest\private.key", "--cacert", "C:\secrets\guest\host.public.pem", "--resolve", "$($hostName):4134:10.0.0.1", "https://$($hostName):4134/")
        break
    }
}

Section "END OF PROBE5"
