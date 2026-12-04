#!/usr/bin/env bash
# Follow-up read-only probe for Buildkite hosted macOS agent.
# Focus: provider (Namespace) virtio-fs host mounts, guest token scope, host gateway,
# cross-instance/tenant visibility. LIST/READ only; no writes, no token use.
set +e
sec() { printf '\n===== %s =====\n' "$1"; }
mask() { sed -E 's/^((export[[:space:]]+)?[A-Za-z0-9_]*(TOKEN|SECRET|KEY|PASSWORD|PASSWD|CREDENTIAL|AUTH)[A-Za-z0-9_]*=).*/\1<redacted>/I'; }
tcp() { nc -vz -G 3 -w 3 "$1" "$2" 2>&1 | tail -1; }
http() { echo "--> $1"; curl -sS -m 5 -D - -o /dev/null "$1" 2>&1 | head -8; }

sec "PROVIDER MOUNT TOPOLOGY"
mount | grep -Ei 'namespace|virtio|nsc|powertoys|buildkite'
echo "--- df per path ---"
df -h /opt/namespace /opt/nsc /opt/powertoys /opt/buildkite-agent-* / /Users/agent /Volumes/guestdata 2>&1
echo "--- device ids (same-device check) ---"
for p in /opt/namespace /opt/nsc /opt/powertoys /opt/buildkite-agent-* / /Users/agent /Volumes/guestdata; do
  printf '%s dev=%s inode=%s\n' "$p" "$(stat -f '%d' "$p" 2>&1)" "$(stat -f '%i' "$p" 2>&1)"
done
echo "--- /opt top ---"
ls -la /opt 2>&1

sec "/opt/namespace (HOST-EXPORTED VIRTIO-FS)"
ls -la /opt/namespace 2>&1 | head -60
echo "--- depth 2 ---"
find /opt/namespace -maxdepth 2 -mindepth 1 2>/dev/null | head -80
echo "--- look for container/instance/tenant roots (names only) ---"
for d in containers instances tenants docker buildkit cache volumes; do
  if [ -e "/opt/namespace/$d" ]; then echo "EXISTS /opt/namespace/$d"; ls -la "/opt/namespace/$d" 2>&1 | head -25; fi
done
echo "--- instance id of THIS guest ---"
echo "NSC_INSTANCE_ID=$NSC_INSTANCE_ID HOSTNAME=$(hostname)"

sec "/opt/nsc/bin (provider CLI, ro)"
ls -la /opt/nsc/bin 2>&1 | head -30
/opt/nsc/bin/nsc --version 2>&1 | head -5
/opt/nsc/bin/nsc --help 2>&1 | head -40

sec "/opt/powertoys (ro)"
ls -la /opt/powertoys 2>&1 | head -40
find /opt/powertoys -maxdepth 2 -mindepth 1 2>/dev/null | head -40

sec "AGENT PACKAGE MOUNT"
ls -la /opt/buildkite-agent-* 2>&1 | head -30
ls -la /opt/buildkite-agent-*/hooks 2>&1 | head -20

sec "/var/run/nsc + TOKEN CLAIMS (token value never printed)"
ls -la /var/run/nsc /var/run/secrets /run/secrets 2>&1 | head -40
if [ -r /var/run/nsc/token.json ]; then
  python3 - <<'PY'
import json, base64
try:
    d = json.load(open('/var/run/nsc/token.json'))
    t = d.get('bearer_token','')
    parts = t.split('.')
    def dec(s):
        s += '=' * (-len(s) % 4)
        return json.loads(base64.urlsafe_b64decode(s))
    c = dec(parts[1]) if len(parts) > 2 else {}
    keep = {k: c.get(k) for k in ('token_id','tenant_id','tenant_visible_name','owner_id','instance_id',
                                  'workload_region','workload_site','iss','aud','exp','sub')}
    print(json.dumps({'claims': keep}, indent=1))
    if c.get('permissions'):
        print('permissions=', base64.b64decode(c['permissions']).decode())
except Exception as e:
    print('TOKEN_PARSE_ERR', type(e).__name__, e)
PY
else
  echo "token.json not readable by $(id -un)"
fi
echo "--- guest mTLS material search (names only) ---"
for p in /run/secrets/guest /var/run/secrets/guest /etc/namespace /var/namespace; do
  [ -e "$p" ] && { echo "EXISTS $p"; ls -la "$p" 2>&1 | head -15; }
done

sec "/Volumes/guestdata (config disk)"
ls -la /Volumes/guestdata 2>&1 | head -40
find /Volumes/guestdata -maxdepth 3 -type f 2>/dev/null | head -40
echo "--- small text file previews (masked) ---"
find /Volumes/guestdata -maxdepth 3 -type f -size -8k 2>/dev/null | head -10 | while read f; do
  echo "### $f"; head -c 500 "$f" 2>&1 | mask; echo
done

sec "HOST GATEWAY 10.0.0.1"
for p in 22 80 443 2375 2376 4134 5000 8080 8443 10250; do
  echo "PROBE:tcp_10.0.0.1_${p}=$(tcp 10.0.0.1 $p)"
done
http "http://10.0.0.1:4134/"
http "https://10.0.0.1:4134/"

sec "PROCESSES (redacted)"
ps auxww 2>&1 | head -60 | mask

sec "PRIVILEGE / ROOT VIEW (read-only)"
sudo -n id 2>&1
sudo -n ls -la /opt/namespace 2>&1 | head -20
sudo -n ls -la /private/var/root 2>&1 | head -10

sec "SIBLING INSTANCE / SHARED-STATE INDICATORS (names only)"
echo "--- any other buildkite checkout dirs on this VM ---"
ls -la /Users/agent/buildkite/builds 2>&1 | head -20
ls -la /Users/agent/buildkite 2>&1 | head -20
echo "--- other instance ids visible anywhere in /opt/namespace top levels ---"
ls /opt/namespace 2>/dev/null | grep -E '^[a-z0-9]{8,15}$' | head -20
echo "--- buildkite cache store path ---"
ls -la /var/run/buildkit 2>&1 | head -10

sec "END OF PROBE2"
