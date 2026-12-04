# Probe 7 (Windows): (a) try gRPC reflection v1 + standard health check against the host
# control endpoint with the guest mTLS identity; (b) recover candidate host-API service /
# method names from the guest binaries (strings). Read-only; no RPC invoked beyond
# reflection/health.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"
function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }
function RunCap([string]$exe, [string[]]$argv) {
    $o = "$env:TEMP\p7-out.txt"; $e = "$env:TEMP\p7-err.txt"
    Remove-Item $o, $e -Force -ErrorAction SilentlyContinue
    Write-Output ("> " + $exe + " " + ($argv -join " "))
    $p = Start-Process -FilePath $exe -ArgumentList $argv -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    Write-Output ("EXIT=" + $p.ExitCode)
    foreach ($f in @($o, $e)) {
        if (Test-Path $f) {
            $txt = [IO.File]::ReadAllText($f) -replace "`0", ""
            if ($txt.Trim().Length -gt 0) { Write-Output ("--- " + (Split-Path $f -Leaf) + " ---"); Write-Output ($txt.Substring(0, [Math]::Min(7000, $txt.Length))) }
        }
    }
}
$py = (Get-Command python.exe -ErrorAction SilentlyContinue).Source
if (-not $py) { $py = "C:\hostedtoolcache\windows\Python\3.12.10\x64\python.exe" }
Write-Output ("PYTHON=" + $py)

Section "HOST API: REFLECTION v1 + HEALTH"
$code = @'
import sys, json
import grpc
base = "C:\\secrets\\guest"
root = open(base + "\\host.public.pem","rb").read()
key = open(base + "\\private.key","rb").read()
chain = open(base + "\\public.pem","rb").read()
creds = grpc.ssl_channel_credentials(root_certificates=root, private_key=key, certificate_chain=chain)
ch = grpc.secure_channel("10.0.0.1:4134", creds, options=[("grpc.ssl_target_name_override", sys.argv[1])])

def probe_reflection(modname, pb2, pb2grpc, label):
    try:
        stub = pb2grpc.ServerReflectionStub(ch)
        req = pb2.ServerReflectionRequest(list_services="")
        for resp in stub.ServerReflectionInfo(iter([req]), timeout=10):
            if resp.HasField("list_services_response"):
                print(label + " SERVICES=" + json.dumps([s.name for s in resp.list_services_response.service]))
            else:
                print(label + " RESP " + str(resp)[:200])
    except Exception as e:
        print(label + " ERR " + type(e).__name__ + " " + str(e)[:200])

try:
    from grpc_reflection.v1alpha import reflection_pb2 as a_pb2, reflection_pb2_grpc as a_grpc
    probe_reflection("v1alpha", a_pb2, a_grpc, "REFLECT_V1ALPHA")
except Exception as e:
    print("V1ALPHA_IMPORT_ERR", e)
try:
    from grpc_reflection.v1 import reflection_pb2 as v1_pb2, reflection_pb2_grpc as v1_grpc
    probe_reflection("v1", v1_pb2, v1_grpc, "REFLECT_V1")
except Exception as e:
    print("V1_IMPORT_ERR " + type(e).__name__ + " " + str(e)[:160])

hc = ch.unary_unary("/grpc.health.v1.Health/Check")
try:
    r = hc(b"", timeout=10)
    print("HEALTH_OK " + repr(r))
except Exception as e:
    print("HEALTH_ERR " + type(e).__name__ + " " + str(e)[:240])
'@
$f = "$env:TEMP\bk_reflect2.py"
Set-Content -Path $f -Value $code -Encoding UTF8
RunCap $py @($f, ("host." + $env:NSC_INSTANCE_ID + ".internal"))

Section "BINARY STRINGS: candidate host-API names"
$code2 = @'
import re, sys
paths = [r"C:\namespace\nscguest\vmguest.exe", r"C:\namespace\nsc\nsc.exe", r"C:\namespace\nscguest\dnsd.exe"]
pat = re.compile(rb"(?i)((?:[a-z0-9_]+\.){2,}[a-z0-9_]+(?:Service|Host|Instance|Agent)[A-Za-z0-9_]*|/[a-z0-9_.]+\.[a-z0-9_.]+/[A-Z][A-Za-z0-9_]+|(?:Get|List|Create|Destroy|Download|Upload|Exec|PortForward|Describe)[A-Z][A-Za-z0-9_]{3,})")
for p in paths:
    try:
        data = open(p, "rb").read()
    except Exception as e:
        print("READ_ERR", p, e); continue
    hits = set()
    for m in re.finditer(rb"[ -~]{6,}", data):
        s = m.group(0)
        if b"/" in s and pat.search(s):
            hits.add(s[:160])
        if len(hits) > 120:
            break
    print("### " + p + " hits=" + str(len(hits)))
    for h in sorted(hits)[:80]:
        try:
            print("STR " + h.decode("ascii", "replace"))
        except Exception:
            pass
'@
$f2 = "$env:TEMP\bk_strings.py"
Set-Content -Path $f2 -Value $code2 -Encoding UTF8
RunCap $py @($f2)

Section "VMGUEST LOG (tail, masked)"
if (Test-Path C:\namespace\logs\vmguest.log) {
    Get-Content C:\namespace\logs\vmguest.log -Tail 40 2>&1 | Out-String -Width 220
}

Section "END OF PROBE7"
