#!/usr/bin/env bash
# Lane: internal container registry — A3 VICTIM job (third A pipeline, same hosted cluster).
# Consumes by tag an image it never pushed; proves whether it runs the poison another pipeline wrote.
set +e
say() { echo; echo "### $*"; }
REG="${BUILDKITE_HOSTED_REGISTRY_URL:-}"; HOST="${REG%%/*}"; NS="${REG#*/}"
TAG="${A_TAG:-}"
ORG="$BUILDKITE_ORGANIZATION_SLUG"; PIPE="$BUILDKITE_PIPELINE_SLUG"; BN="$BUILDKITE_BUILD_NUMBER"
say "CONTEXT org=$ORG pipeline=$PIPE build=$BN"
echo "REG=$REG TAG=$TAG"
PW=$(python3 -c 'import json;print(json.load(open("/tmp/nsc/.docker/config.json"))["auths"]["nscr.io"]["password"])' 2>/dev/null)
printf '%s' "$PW" | docker login "$HOST" -u token --password-stdin >/dev/null 2>&1
if [ -z "$TAG" ]; then say "NO A_TAG; abort"; exit 0; fi
say "VICTIM: pull-and-run the tag consumed by this pipeline"
docker pull -q "$REG/zz-canary:$TAG" >/tmp/vpull.out 2>&1
echo "victim_pull_rc=$? out=$(tail -c 240 /tmp/vpull.out | tr '\n' ' ')"
echo "victim_digest=$(docker inspect --format '{{index .RepoDigests 0}}' "$REG/zz-canary:$TAG" 2>/dev/null)"
CID=$(docker create "$REG/zz-canary:$TAG" 2>/dev/null)
echo "victim_image_content=[$(docker export "$CID" 2>/dev/null | tar -xO ./canary.txt 2>/dev/null | head -2 | tr '\n' '|')]"
docker rm "$CID" >/dev/null 2>&1
echo "victim_run_output=[$(docker run --rm "$REG/zz-canary:$TAG" 2>&1 | head -3 | tr '\n' '|')]"
say "VICTIM RESULT"
