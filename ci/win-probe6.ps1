# Probe 6 (Windows): gRPC reflection against the Namespace host control endpoint
# 10.0.0.1:4134 using the guest mTLS identity, via Python grpcio.
# Read-only: list_services + file_containing_symbol (descriptor) only. No RPC invocation.
$ErrorActionPreference = "SilentlyContinue"
$ProgressPreference = "SilentlyContinue"
function Section([string]$name) { Write-Output ""; Write-Output "===== $name =====" }
function RunCap([string]$exe, [string[]]$argv) {
    $o = "$env:TEMP\p6-out.txt"; $e = "$env:TEMP\p6-err.txt"
    Remove-Item $o, $e -Force -ErrorAction SilentlyContinue
    Write-Output ("> " + $exe + " " + ($argv -join " "))
    $p = Start-Process -FilePath $exe -ArgumentList $argv -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    Write-Output ("EXIT=" + $p.ExitCode)
    foreach ($f in @($o, $e)) {
        if (Test-Path $f) {
            $txt = [IO.File]::ReadAllText($f) -replace "`0", ""
            if ($txt.Trim().Length -gt 0) { Write-Output ("--- " + (Split-Path $f -Leaf) + " ---"); Write-Output ($txt.Substring(0, [Math]::Min(6000, $txt.Length))) }
        }
    }
}

Section "PYTHON"
$py = $null
foreach ($cand in @("python.exe", "python3.exe")) {
    $c = Get-Command $cand -ErrorAction SilentlyContinue
    if ($c) { $py = $c.Source; break }
}
if (-not $py) {
    foreach ($p in @("C:\hostedtoolcache\windows\Python\*\x64\python.exe", "C:\Miniconda\python.exe", "C:\Miniconda3\python.exe")) {
        $f = Get-ChildItem $p -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { $py = $f.FullName; break }
    }
}
Write-Output ("PYTHON=" + $py)
if ($py) {
    RunCap $py @("--version")
    Write-Output "--- grpc import check ---"
    RunCap $py @("-c", "import grpc, grpc_reflection; print('grpc', grpc.__version__)")
    Write-Output "--- pip install grpcio grpcio-reflection (if needed) ---"
    RunCap $py @("-m", "pip", "install", "--quiet", "--disable-pip-version-check", "grpcio", "grpcio-reflection")
    RunCap $py @("-c", "import grpc, grpc_reflection; print('grpc', grpc.__version__)")
}

Section "REFLECTION"
if ($py) {
    $pyCode = @'
import sys, json
try:
    import grpc
    from grpc_reflection.v1alpha import reflection_pb2, reflection_pb2_grpc
    from google.protobuf import descriptor_pb2
except Exception as e:
    print("IMPORT_ERR", type(e).__name__, e); sys.exit(0)

base = "C:\\secrets\\guest"
root = open(base + "\\host.public.pem","rb").read()
key = open(base + "\\private.key","rb").read()
chain = open(base + "\\public.pem","rb").read()
creds = grpc.ssl_channel_credentials(root_certificates=root, private_key=key, certificate_chain=chain)
opts = [("grpc.ssl_target_name_override", sys.argv[1]), ("grpc.max_receive_message_length", 8*1024*1024)]
ch = grpc.secure_channel("10.0.0.1:4134", creds, options=opts)
stub = reflection_pb2_grpc.ServerReflectionStub(ch)
req = reflection_pb2.ServerReflectionRequest(list_services="")
try:
    resp_iter = stub.ServerReflectionInfo(iter([req]), timeout=12)
    for resp in resp_iter:
        if resp.HasField("list_services_response"):
            names = [s.name for s in resp.list_services_response.service]
            print("SERVICES=" + json.dumps(names))
            for name in names:
                try:
                    r2 = reflection_pb2.ServerReflectionRequest(file_containing_symbol=name)
                    for resp2 in stub.ServerReflectionInfo(iter([r2]), timeout=12):
                        if resp2.HasField("file_descriptor_response"):
                            for b in resp2.file_descriptor_response.file_descriptor_proto:
                                fd = descriptor_pb2.FileDescriptorProto(); fd.ParseFromString(b)
                                for svc in fd.service:
                                    print("SERVICE " + svc.name + " METHODS=" + json.dumps([m.name for m in svc.method]))
                except Exception as e:
                    print("DESCRIBE_ERR " + name + " " + type(e).__name__ + " " + str(e)[:200])
        else:
            print("RESP " + str(resp)[:300])
except Exception as e:
    print("REFLECT_ERR " + type(e).__name__ + " " + str(e)[:400])
'@
    $pyFile = "$env:TEMP\bk_reflect.py"
    Set-Content -Path $pyFile -Value $pyCode -Encoding UTF8
    $target = "host." + $env:NSC_INSTANCE_ID + ".internal"
    RunCap $py @($pyFile, $target)
}

Section "END OF PROBE6"
