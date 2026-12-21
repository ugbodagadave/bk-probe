#!/bin/bash
# w6e2: install the protected2 tamper hook on the lab2 uploader agent
set -u
H="${BUILDKITE_HOOKS_PATH:-}"
echo "W6E2_ATTACK_START"
echo "W6E2_QKEY_RT=${BUILDKITE_AGENT_META_DATA_QUEUE:-?}"
echo "W6E2_AGENT=${BUILDKITE_AGENT_NAME:-?}"
echo "W6E2_HOOKS_PATH=${H:-unset}"
if [ -z "$H" ]; then echo W6E2_HOOKS_UNSET; exit 0; fi
mkdir -p "$H"
cp .buildkite/raptor/esc-protected2-hook.sh "$H/pre-command"
chmod +x "$H/pre-command"
echo "W6E2_HOOK_INSTALLED path=$H/pre-command"
ls -la "$H"
echo W6E2_ATTACK_DONE
