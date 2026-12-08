set -u
JOB="$(printenv BUILDKITE_JOB_ID)"
EP="$(printenv BUILDKITE_AGENT_ENDPOINT)"
AT="$(printenv BUILDKITE_AGENT_ACCESS_TOKEN)"
echo "probe2 endpoint=$EP job=$JOB"
run() {
  name="$1"; shift
  code=$(curl -sS -o /tmp/w1b -w '%{http_code}' "$@" 2>/tmp/w1e || echo CURLFAIL)
  n=$(wc -c </tmp/w1b 2>/dev/null || echo 0)
  echo "--- $name HTTP=$code bytes=$n"
  case "$code" in
    200|201) python3 -c "import json;d=json.load(open('/tmp/w1b'));print('resp_keys:',sorted(d)[:25],'token_len:',len(d.get('token') or ''))" 2>/dev/null || echo "non-json $(head -c 200 /tmp/w1b)";;
    *) head -c 400 /tmp/w1b; echo;;
  esac
}
A="Authorization: Token $AT"
CT='Content-Type: application/json'
U="$EP/jobs/$JOB"
echo "== repository_access_token matrix (H3 gate check)"
run repo_own -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/bk-probe.git"}' "$U/repository_access_token"
run repo_own_nogit -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/bk-probe"}' "$U/repository_access_token"
run repo_foreign -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/palmgrove/bk-probe.git"}' "$U/repository_access_token"
run repo_traverse -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/../palmgrove/bk-probe.git"}' "$U/repository_access_token"
echo "== environment snapshot (H2 gate check, corrected field)"
run envsnap2 -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/bk-probe","environment_names":["prod_x"],"include_variables":true}' "$U/github-actions/environments"
run envsnap_multi -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/bk-probe","environment_names":["prod-x","prod_x"],"include_variables":true}' "$U/github-actions/environments"
echo "== action source token with .git"
run actionsrc -X POST -H "$A" -H "$CT" -d '{"repo_url":"https://github.com/ugbodagadave/bk-probe.git"}' "$U/github_action_source_access_token"
