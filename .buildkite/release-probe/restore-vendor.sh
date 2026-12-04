#!/usr/bin/env bash
# Release fixture: restore the vendor cache the same way @actions/cache does
# (cache-v2 Twirp API, job-scoped ghac token), then hand vendor/ to the release step.
set -uo pipefail

AGENT_TOKEN=${BUILDKITE_AGENT_ACCESS_TOKEN:?}
JOB_ID=${BUILDKITE_JOB_ID:?}
GHACS=https://ghacs.buildkite.com
VERSION=$(printf 'vendor|zstd|1.0' | sha256sum | cut -d' ' -f1)
KEY_EXACT="zz-release-vendor-v1"
PREFIX="${ZZ_PREFIX:-zz-release-assets-}"
PREFIX_KEY="zz-release-assets-primary-${BUILDKITE_BUILD_NUMBER}"

echo "RESTORE target_exact=${KEY_EXACT} target_prefix=${PREFIX_KEY} version=${VERSION}"

tok=$(curl -sS --http1.1 -X POST "https://agent.buildkite.com/v3/jobs/${JOB_ID}/ghac_tokens" \
  -H "Authorization: Token ${AGENT_TOKEN}" -H 'Accept: application/json' | jq -r '.token // empty')
if [ -z "$tok" ]; then echo "GHAC_TOKEN=none"; exit 1; fi
echo "GHAC_TOKEN=minted"
python3 - "$tok" <<'PY'
import base64,json,sys
t=sys.argv[1].split('.')
t[1]+='='*((4-len(t[1])%4)%4)
c=json.loads(base64.urlsafe_b64decode(t[1]))
print("CACHE_TOKEN_SUB="+str(c.get('sub')))
print("CACHE_TOKEN_AC="+json.dumps(c.get('ac')))
PY

twirp() { # METHOD JSON
  curl -sS --http1.1 -X POST "${GHACS}/twirp/github.actions.results.api.v1.CacheService/$1" \
    -H "Authorization: Bearer ${tok}" -H 'Content-Type: application/json' -d "$2"
}

restore_entry() { # KEY VERSION RESTOREKEYS_JSON OUTDIR LABEL
  local key="$1" ver="$2" rk="$3" out="$4" label="$5" resp ok mk url
  resp=$(twirp GetCacheEntryDownloadURL "$(jq -nc --arg k "$key" --arg v "$ver" --argjson rk "$rk" '{key:$k,version:$v,restoreKeys:$rk}')")
  ok=$(jq -r '.ok // false' <<<"$resp")
  mk=$(jq -r '.matched_key // ""' <<<"$resp")
  url=$(jq -r '.signed_download_url // ""' <<<"$resp")
  echo "RESTORE_${label}_ok=${ok} requested=${key} matched_key=${mk}"
  [ "$ok" = "true" ] || return 1
  [ -n "$url" ] || { echo "RESTORE_${label}_no_url"; return 1; }
  rm -rf "$out"; mkdir -p "$out"
  curl -sS -o "$out/entry.tar.zst" "$url"
  echo "RESTORE_${label}_sha256=$(sha256sum "$out/entry.tar.zst" | cut -d' ' -f1) size=$(wc -c < "$out/entry.tar.zst")"
  zstd -dc "$out/entry.tar.zst" | tar -xf - -C "$out"
  return 0
}

mkdir -p .cache
if restore_entry "$KEY_EXACT" "$VERSION" '[]' "$PWD/.cache/exact" EXACT; then
  rm -rf vendor
  cp -a .cache/exact/vendor "$PWD/vendor"
  echo "VENDOR_FROM_EXACT=$(find vendor -maxdepth 2 -type f | sort | tr '\n' ' ')"
fi

if restore_entry "$PREFIX_KEY" "$VERSION" "[\"${PREFIX}\"]" "$PWD/.cache/prefix" PREFIX; then
  echo "PREFIX_CONTENT=$(find .cache/prefix -name 'CANARY*' -maxdepth 3 -type f -exec cat {} \; 2>/dev/null | head -c 200)"
fi

if [ ! -d "$PWD/vendor" ]; then echo "VENDOR_MISSING"; exit 1; fi
echo "RESTORE_DONE"
