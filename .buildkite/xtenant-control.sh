set +e
echo CTRL_BEGIN
echo SELF_SA=$(kubectl auth whoami -o jsonpath='{.status.userInfo.username}' 2>/dev/null)
echo "--- control i(a): default SA reads org-C namespace (expect 403) ---"
kubectl get secret c-tenant-secret -n buildkite-c -o name 2>&1 | sed 's/^/DEFAULT_CROSSNS: /'
kubectl get secret agent-stack-k8s-secrets -n buildkite-c -o name 2>&1 | sed 's/^/DEFAULT_CROSSNS2: /'
echo "--- control i(b): default SA creates a Job (expect 403) ---"
kubectl create job zz-xtenant-ctrl --image=busybox:1.36 --dry-run=server -n buildkite 2>&1 | sed 's/^/DEFAULT_JOBCREATE: /'
echo "--- control i(c): hostPath kubelet read with default SA (no API use) ---"
echo KUBELET_POD_DIRS=$(ls /host/var/lib/kubelet/pods 2>/dev/null | wc -l)
c=0
for f in /host/var/lib/kubelet/pods/*/volumes/kubernetes.io~projected/kube-api-access-*/token; do
  [ -f "$f" ] || continue
  c=$((c+1))
done
echo KUBELET_TOKEN_FILES=$c
echo CTRL_DONE
