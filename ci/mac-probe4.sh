#!/usr/bin/env bash
# Probe 4 (macOS, different queue): check whether the /opt/namespace marker written by
# probe3 on another macOS job/queue is visible here (shared host export test), compare
# binary fingerprints, then remove the probe markers (cleanup).
set +e
sec() { printf '\n===== %s =====\n' "$1"; }

sec "IDENTITY"
id; hostname; echo "NSC_INSTANCE_ID=$NSC_INSTANCE_ID"; date -u +%FT%TZ

sec "CROSS-JOB MARKER VISIBILITY"
ls -la /opt/namespace/.bkprobe-* 2>&1
FOUND=0
for f in /opt/namespace/.bkprobe-*; do
  [ -f "$f" ] || continue
  FOUND=1
  echo "### $f"
  cat "$f" 2>&1
done
echo "MARKERS_FOUND=$FOUND"

sec "WRITABILITY AS ROOT"
sudo -n touch /opt/namespace/.bk-root-write-test 2>&1 && { echo "ROOT_TOUCH_OK"; sudo -n rm -f /opt/namespace/.bk-root-write-test; } || echo "ROOT_TOUCH_FAIL"
sudo -n sh -c 'echo x > /opt/namespace/.bk-root-write-test' 2>&1 && { echo "ROOT_WRITE_OK"; sudo -n rm -f /opt/namespace/.bk-root-write-test; } || echo "ROOT_WRITE_FAIL"
mount | grep namespace

sec "BINARY FINGERPRINTS (compare with probe3)"
shasum -a 256 /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1
ls -li /opt/namespace /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1
stat -f '%N inode=%i size=%z mtime=%m' /opt/namespace/vmguest /opt/namespace/vector /opt/namespace/dnsd 2>&1
ls -ld /opt/namespace

sec "CLEANUP (probe markers only)"
rm -f /opt/namespace/.bkprobe-* 2>&1 && echo "CLEANUP_OK"
ls -la /opt/namespace | head -10

sec "END OF PROBE4"
