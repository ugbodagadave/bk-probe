#!/usr/bin/env bash
set -u
echo "PROBE_HEAD=$(git rev-parse HEAD 2>/dev/null || true)"
echo "PROBE_AUTHOR=$(git log -1 --format=%ae 2>/dev/null || true)"
if V=$(buildkite-agent secret get ZZ_CHECKOUT_SECRET 2>/dev/null); then echo "SECRET_ZZ_CHECKOUT_SECRET=OK:${V}"; else echo "SECRET_ZZ_CHECKOUT_SECRET=DENIED"; fi
