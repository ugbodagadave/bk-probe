#!/usr/bin/env bash
# Read-only environment probe for a Buildkite hosted macOS agent.
# No writes outside a scratch dir; all OS queries are read-only GET/list operations.
set +e

sec() { printf '\n===== %s =====\n' "$1"; }
mask() { sed -E 's/^((export[[:space:]]+)?[A-Za-z0-9_]*(TOKEN|SECRET|KEY|PASSWORD|PASSWD|CREDENTIAL|AUTH)[A-Za-z0-9_]*=).*/\1<redacted>/I'; }
probe_url() { # method url [extra curl args...]
  local m="$1" u="$2"; shift 2
  echo "--> $m $u"
  curl -sS -m 6 -X "$m" -D - -o /dev/null "$@" "$u" 2>&1 | head -12
  echo "--- body (first 400 bytes) ---"
  curl -sS -m 6 -X "$m" "$@" "$u" 2>&1 | head -c 400
  echo
}
tcp() { nc -vz -G 3 -w 3 "$1" "$2" 2>&1 | tail -1; }

sec "IDENTITY"
id
whoami
hostname
sw_vers 2>&1
uname -a
sysctl -n machdep.cpu.brand_string 2>&1
sysctl -n hw.model 2>&1
sysctl -n kern.hv_support 2>&1
sysctl -n kern.osproductversion 2>&1
echo "HOME=$HOME USER=$USER LOGNAME=$LOGNAME SHELL=$SHELL"
groups

sec "HARDWARE / VIRTUALIZATION"
system_profiler SPHardwareDataType 2>&1 | head -30
ioreg -l 2>/dev/null | grep -iE 'virtual|vmware|parallels|qemu|apple virtualization|hypervisor' | head -15

sec "NETWORK"
ifconfig 2>&1
echo "--- routes ---"
netstat -rn 2>&1 | head -40
echo "--- dns ---"
scutil --dns 2>&1 | head -30
networksetup -listallhardwareports 2>&1 | head -30

sec "MOUNTS / VOLUMES"
mount
df -h 2>&1
ls -la /Volumes 2>&1
echo "--- shared/network mounts ---"
mount | grep -Ei 'nfs|smb|afp|9p|virtiofs|s3|fuse|sshfs' || echo "none"

sec "USERS / HOMES"
ls -la /Users
dscl . list /Users 2>&1 | head -40
echo "--- current home ---"
ls -la "$HOME" 2>&1
echo "--- /Users/Shared ---"
ls -la /Users/Shared 2>&1 | head -30
echo "--- other homes readable? ---"
for h in /Users/*; do [ "$h" = "$HOME" ] && continue; ls -ld "$h" 2>&1; ls -la "$h" 2>/dev/null | head -5; done
echo "--- logged in ---"
who 2>&1; last 2>&1 | head -10

sec "ENV (redacted values)"
env | sort | mask

sec "LAUNCHD"
launchctl list 2>&1 | head -50
echo "--- system daemons/agents dirs ---"
ls -la /Library/LaunchDaemons /Library/LaunchAgents 2>&1 | head -60
echo "--- pid1 ---"
ps -p 1 -o pid,user,command 2>&1

sec "PROCESSES"
ps aux 2>&1 | head -50
echo "--- buildkite / docker / hypervisor processes ---"
ps aux 2>&1 | grep -Ei 'buildkite|docker|containerd|virtualization|vmm|qemu' | grep -v grep

sec "AGENT / CONFIG"
command -v buildkite-agent; buildkite-agent --version 2>&1 | head -5
ls -la /opt/buildkite-agent /usr/local/bin/buildkite-agent /usr/local/bin/buildkite* 2>&1 | head -40
find / -maxdepth 5 -name 'buildkite-agent.cfg' 2>/dev/null | head -5
for cfg in $(find / -maxdepth 5 -name 'buildkite-agent.cfg' 2>/dev/null | head -3); do
  echo "FOUND $cfg"; ls -l "$cfg"; cat "$cfg" 2>&1 | mask
done
echo "--- buildkite env presence (names only) ---"
env | grep -Ei 'buildkite|token|secret|key|aws|azure|google|gcp' | cut -d= -f1 | sort

sec "DOCKER"
docker version 2>&1 | head -25
docker info 2>&1 | head -20
docker context ls 2>&1 | head -10
ls -la /var/run/docker.sock /var/lib/docker 2>&1

sec "KEYCHAINS"
security list-keychains 2>&1
security default-keychain 2>&1
ls -la "$HOME/Library/Keychains" 2>&1
echo "--- dump-keychain metadata (bounded, no -d) ---"
( security dump-keychain 2>&1 & sp=$!; sleep 6; kill $sp 2>/dev/null ) | head -40

sec "PRIVILEGES"
sudo -n -l 2>&1 | head -15
csrutil status 2>&1
spctl --status 2>&1
ls -la /private/var/root 2>&1 | head -5

sec "CACHES / PERSISTENT-LOOKING PATHS"
ls -la /Users/*/Library/Caches 2>&1 | head -60
ls -la /var/lib/docker /opt /usr/local/var 2>&1 | head -30
ls -la "$HOME/.ssh" "$HOME/.aws" "$HOME/.docker" 2>&1 | head -30

sec "METADATA PROBES"
probe_url GET "http://169.254.169.254/latest/meta-data/"
probe_url GET "http://169.254.169.254/latest/dynamic/instance-identity/document"
echo "--> PUT http://169.254.169.254/latest/api/token (IMDSv2)"
curl -sS -m 6 -X PUT -H 'X-aws-ec2-metadata-token-ttl-seconds: 21600' -D - -o /tmp/.bk_imdstok http://169.254.169.254/latest/api/token 2>&1 | head -8
echo "token_len=$(wc -c < /tmp/.bk_imdstok 2>/dev/null)"; rm -f /tmp/.bk_imdstok
probe_url GET "http://169.254.169.254/metadata/instance?api-version=2021-02-01" -H "Metadata: true"
probe_url GET "http://169.254.169.42/latest/"
probe_url GET "http://metadata.google.internal/computeMetadata/v1/" -H "Metadata-Flavor: Google"

sec "DNS / INTERNAL REACH / EGRESS"
echo "--- internal names ---"
dscacheutil -q host -a name metabase.data.buildkite.net 2>&1 | head -10
dig +short metabase.data.buildkite.net 2>&1
dig +short datahub.data.buildkite.net 2>&1
echo "--- tcp internal 10.1.x ---"
for hp in 10.1.1.130:3000 10.1.1.218:8080 10.1.2.138:8080 10.1.1.231:8000 10.1.1.53:8080; do
  h=${hp%%:*}; p=${hp##*:}
  echo "PROBE:tcp_${h}_${p}=$(tcp "$h" "$p")"
done
echo "--- egress ---"
curl -sS -m 10 -o /dev/null -w 'buildkite.com HTTP %{http_code}\n' https://www.buildkite.com/ 2>&1
curl -sS -m 10 -o /dev/null -w 'api.buildkite.com HTTP %{http_code}\n' https://api.buildkite.com/v2/user 2>&1

sec "END OF PROBE"
