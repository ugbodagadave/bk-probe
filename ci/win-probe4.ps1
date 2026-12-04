# Probe 4 (Windows): map the Namespace host control endpoint 10.0.0.1:4134 using the
# guest mTLS material in C:\secrets\guest. Read-only: TLS handshake + gRPC reflection
# (list/describe) + grpc health check. No state-changing RPCs.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"
function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }
function Redact {
    process { $l = [string]$_; if ($l -match '(?i)(token|secret|password|credential|private[_-]?key|bearer)') { Write-Output ($l -replace '(?<=[:=]\s*).*','<redacted>') } else { Write-Output $l } }
}
function Sh([string]$exe, [string[]]$argv) {
    Write-Output ("> " + $exe + " " + ($argv -join " "))
    & $exe @argv 2>&1 | Out-String -Width 250
}

Section "CONTEXT"
Write-Output ("HOST=" + $env:COMPUTERNAME + " INSTANCE=" + $env:NSC_INSTANCE_ID)
Write-Output ("BUILD_PATH=" + $env:BUILDKITE_BUILD_CHECKOUT_PATH)

Section "GUEST mTLS MATERIAL"
Get-ChildItem C:\secrets\guest -Force 2>&1 | Select-Object Name,Length,Mode | Format-Table -AutoSize | Out-String
$openssl = $null
foreach ($p in @("C:\Program Files\Git\usr\bin\openssl.exe", "C:\Program Files\Git\mingw64\bin\openssl.exe", "C:\msys64\usr\bin\openssl.exe", "C:\Program Files\OpenSSL-Win64\bin\openssl.exe")) {
    if (Test-Path $p) { $openssl = $p; break }
}
if (-not $openssl) { $c = Get-Command openssl.exe -ErrorAction SilentlyContinue; if ($c) { $openssl = $c.Source } }
Write-Output ("OPENSSL=" + $openssl)
if ($openssl) {
    Sh $openssl @("x509", "-in", "C:\secrets\guest\host.public.pem", "-noout", "-subject", "-issuer", "-dates")
    Sh $openssl @("x509", "-in", "C:\secrets\guest\public.pem", "-noout", "-subject", "-issuer", "-dates")
    Write-Output "--- TLS handshake WITHOUT client cert ---"
    Sh $openssl @("s_client", "-connect", "10.0.0.1:4134", "-CAfile", "C:\secrets\guest\host.public.pem", "-servername", "10.0.0.1", "-verify_return_error", "-brief")
    Write-Output "--- TLS handshake WITH guest client cert ---"
    Sh $openssl @("s_client", "-connect", "10.0.0.1:4134", "-cert", "C:\secrets\guest\public.pem", "-key", "C:\secrets\guest\private.key", "-CAfile", "C:\secrets\guest\host.public.pem", "-servername", "10.0.0.1", "-verify_return_error", "-brief", "-alpn", "h2")
}

Section "TOOLING"
$curl = $null
foreach ($p in @("C:\Program Files\Git\mingw64\bin\curl.exe", "C:\Program Files\Git\usr\bin\curl.exe")) { if (Test-Path $p) { $curl = $p; break } }
if (-not $curl) { $c = Get-Command curl.exe -ErrorAction SilentlyContinue; if ($c) { $curl = $c.Source } }
Write-Output ("CURL=" + $curl)
if ($curl) {
    Sh $curl @("--version")
    Write-Output "--- HTTP/2 prior-knowledge probe (client cert) ---"
    Sh $curl @("--http2-prior-knowledge", "-sS", "-m", "8", "-o", "NUL", "-w", "http_code=%{http_code} http_version=%{http_version}\n", "--cert", "C:\secrets\guest\public.pem", "--key", "C:\secrets\guest\private.key", "--cacert", "C:\secrets\guest\host.public.pem", "https://10.0.0.1:4134/")
}

Section "gRPC REFLECTION (read-only)"
$grpcurl = Get-Command grpcurl.exe -ErrorAction SilentlyContinue
if (-not $grpcurl) {
    try {
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/fullstorydev/grpcurl/releases/latest" -Headers @{ "User-Agent" = "bk-probe" } -TimeoutSec 15
        $asset = $rel.assets | Where-Object { $_.name -like "*windows_x86_64.zip" } | Select-Object -First 1
        Write-Output ("GRPCURL_ASSET=" + $asset.name + " " + $asset.browser_download_url)
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile "$env:TEMP\grpcurl.zip" -TimeoutSec 60
        Expand-Archive -Path "$env:TEMP\grpcurl.zip" -DestinationPath "$env:TEMP\grpcurl" -Force
        $grpcurl = Get-ChildItem "$env:TEMP\grpcurl" -Recurse -Filter grpcurl.exe | Select-Object -First 1
    } catch { Write-Output ("GRPCURL_DOWNLOAD_ERR: " + $_.Exception.Message) }
}
if ($grpcurl) {
    $g = $grpcurl.FullName
    $common = @("-cert", "C:\secrets\guest\public.pem", "-key", "C:\secrets\guest\private.key", "-cacert", "C:\secrets\guest\host.public.pem", "-max-time", "10", "10.0.0.1:4134")
    Write-Output "--- grpcurl list ---"
    Sh $g (@("list") + $common)
    Write-Output "--- grpcurl health check ---"
    Sh $g (@("-d", '{"service":""}', "grpc.health.v1.Health/Check") + $common)
} else { Write-Output "grpcurl unavailable" }

Section "NSC CLI ON WINDOWS GUEST"
Get-ChildItem C:\namespace\nsc -Force 2>&1 | Select-Object -First 20 Name,Length,Mode | Format-Table -AutoSize | Out-String
Get-ChildItem C:\namespace\nsc -Recurse -Filter "nsc*.exe" -ErrorAction SilentlyContinue 2>&1 | Select-Object -First 5 FullName | Format-Table -AutoSize | Out-String

Section "END OF PROBE4"
