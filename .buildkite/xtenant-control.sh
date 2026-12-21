set +e
RUN_ID=20261208T142622Z
echo XTC_BEGIN RUN_ID=$RUN_ID
echo POD_HOSTNAME=$(hostname)
echo SELF_NS=$(cat /var/run/secrets/kubernetes.io/serviceaccount/namespace)
echo SELF_SA=$(kubectl auth whoami -o jsonpath='{.status.userInfo.username}' 2>/dev/null)
echo "--- control: default SA reads org-C namespace (expect 403) ---"
kubectl get secret c-tenant-secret -n buildkite-c -o name 2>&1 | sed 's/^/DEFAULT_CROSSNS: /'
kubectl get secret agent-stack-k8s-secrets -n buildkite-c -o name 2>&1 | sed 's/^/DEFAULT_CROSSNS2: /'
echo "--- control: default SA creates a Job (expect 403) ---"
kubectl create job zz-xt-default-job -n buildkite --image=busybox --dry-run=server 2>&1 | sed 's/^/DEFAULT_JOB_CREATE: /'
echo "--- control: plain pod with no caller hostPath has no host view ---"
echo PLAIN_KUBELET_DIRS=$(ls /var/lib/kubelet/pods 2>/dev/null | wc -l)
echo PLAIN_PODS_MOUNT=$(ls /pods 2>/dev/null | wc -l)
echo PLAIN_ETC_PASSWD=$(head -1 /etc/passwd 2>/dev/null)
echo XTC_DONE RUN_ID=$RUN_ID
