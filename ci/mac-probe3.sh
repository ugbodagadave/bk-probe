#!/usr/bin/env bash
# Probe 3 (macOS): test whether the provider virtio-fs tool share /opt/namespace is
# writable and shared across VMs (benign unique marker), and read guest-side configs.
# Writes exactly one 1-line marker in /opt/namespace; no other writes.
set +e
sec() { printf '\n===== %s =====\n' "$1"; }
mask() { sed -E 's/(("|^|[ ,])(token|secret|key|password|credential)[a-z_]*("|:|=)[[:space:]]*)("[^"]*"|[^,}[:space:]]+)/\1<redacted>/Ig'; }

sec "IDENTITY"
id; hostname; echo "NSC_INSTANCE_ID=$NSC_INSTANCE_ID"
date -u +%FT%TZ

sec "/opt/namespace WRITABILITY + MARKER"
ls -ld /opt/namespace
touch /opt/namespace/.bk-write-test 2>&1 && { echo "TOUCH_OK"; rm -f /opt/namespace/.bk-write-test; } || echo "TOUCH_FAIL"
MARKER="/opt/namespace/.bkprobe-$(date -u +%Y%m%dT%H%M%SZ)-$$.marker"
echo "MARKER_PATH=$MARKER"
printf 'buildkite-hosted-macos-probe instance=%s host=%s ts=%s\n' "$NSC_INSTANCE_ID" "$(hostname)" "$(date -u +%FT%TZ)" > "$MARKER" 2>&1
if [ -f "$MARKER" ]; then echo "MARKER_WRITE_OK"; ls -la "$MARKER"; cat "$MARKER"; else echo "MARKER_WRITE_FAIL"; fi
echo "--- all probe markers currently visible ---"
ls -la /opt/namespace/.bkprobe-* 2>&1
ls -la /opt/namespace | head -20
sync

sec "BINARY FINGERPRINTS (cross-job comparison)"
shasum -a 256 /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1
ls -li /opt/namespace /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1
stat -f '%N inode=%i size=%z mtime=%m' /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1

sec "NAMESPACE CONFIGS"
ls -la /etc/vector /etc/namespace /var/namespace /var/namespace/buildkite /var/namespace/buildkite/bin 2>&1 | head -50
for f in /etc/vector/vector.json /etc/namespace/local.json /etc/namespace/dnsd.conf /var/namespace/buildkite/bin/entrypoint.sh; do
  echo "### $f"
  if [ -r "$f" ]; then head -c 5000 "$f" 2>&1 | mask; else echo "unreadable"; fi
  echo
done

sec "GUESTDATA JSON (masked preview)"
head -c 4000 /Volumes/guestdata/guestdata.json 2>&1 | mask

sec "VSOCK / VIRTIO DEVICES"
ls -la /dev/vsock /dev/virtio-ports 2>&1
ioreg -l 2>/dev/null | grep -iE 'vsock|virtio-serial|virtio-console' | head -10

sec "PROVIDER PROCESSES"
ps aux 2>&1 | grep -Ei 'vmguest|dnsd|vector|namespace' | grep -v grep

sec "LAUNCHD PROVIDER SERVICES"
launchctl list 2>&1 | grep -iE 'namespace|nsc|vector|dnsd' | head -20

sec "END OF PROBE3"
