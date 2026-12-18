#!/bin/sh
# Installs charts/mocklet into a throwaway kind cluster next to a MySQL 8.4 pod
# and checks that the release migrates, becomes ready and answers its API.
# With KIND_MCP=true, then enables the remote MCP server (mcp.enabled) and checks
# the OAuth and protected resource metadata (MCP_IMAGE_TAG overrides the MCP image).
# Runs in CI against a Docker-in-Docker daemon reachable as $KIND_DOCKER_HOST_NAME.
set -eu

name=mocklet-ci
api_host=${KIND_DOCKER_HOST_NAME:-docker}
ns=mocklet
mysql_password=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')

cat > /tmp/kind.yaml <<KIND
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
networking:
  apiServerAddress: "0.0.0.0"
  apiServerPort: 6443
kubeadmConfigPatches:
  - |
    kind: ClusterConfiguration
    apiServer:
      certSANs: ["${api_host}", "127.0.0.1", "localhost"]
KIND

kind create cluster --name "$name" --config /tmp/kind.yaml --wait 120s
kind get kubeconfig --name "$name" | sed "s#https://0.0.0.0:6443#https://${api_host}:6443#" > /tmp/kubeconfig
export KUBECONFIG=/tmp/kubeconfig
kubectl get nodes

dump() {
	kubectl -n "$ns" get pods,jobs,pvc,events -o wide || true
	kubectl -n "$ns" logs -l app.kubernetes.io/name=mocklet --all-containers --tail=80 2>&1 |
		grep -viE 'setup token' || true
}
on_exit() {
	status=$?
	[ "$status" -eq 0 ] || dump
	kind delete cluster --name "$name" || true
	exit "$status"
}
trap on_exit EXIT

kubectl create namespace "$ns"
kubectl -n "$ns" create secret generic mysql --from-literal=password="$mysql_password"
kubectl -n "$ns" apply -f - <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mysql
spec:
  selector:
    matchLabels: {app: mysql}
  template:
    metadata:
      labels: {app: mysql}
    spec:
      containers:
        - name: mysql
          image: mysql:8.4
          env:
            - {name: MYSQL_RANDOM_ROOT_PASSWORD, value: "yes"}
            - {name: MYSQL_DATABASE, value: mocklet}
            - {name: MYSQL_USER, value: mocklet}
            - name: MYSQL_PASSWORD
              valueFrom: {secretKeyRef: {name: mysql, key: password}}
          ports: [{containerPort: 3306}]
          readinessProbe:
            exec: {command: ["sh", "-c", "mysql -h127.0.0.1 -umocklet -p\"\$MYSQL_PASSWORD\" -e 'SELECT 1' mocklet"]}
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: mysql
spec:
  selector: {app: mysql}
  ports: [{port: 3306}]
YAML
kubectl -n "$ns" rollout status deployment/mysql --timeout=300s

helm install mocklet charts/mocklet -n "$ns" --wait --timeout 15m \
	--set domain=mocklet.test \
	--set mysql.host="mysql.${ns}.svc.cluster.local" \
	--set mysql.existingSecret=mysql --set mysql.existingSecretKey=password \
	${MOCKLET_IMAGE_TAG:+--set image.tag="$MOCKLET_IMAGE_TAG"}

kubectl -n "$ns" port-forward svc/mocklet 18080:8080 >/tmp/port-forward.log 2>&1 &
pf=$!
attempts=0
until curl -fsS http://127.0.0.1:18080/health >/dev/null 2>&1; do
	attempts=$((attempts + 1))
	[ "$attempts" -lt 30 ] || { cat /tmp/port-forward.log; exit 1; }
	sleep 2
done
# The API answers only on the Mocklet domain.
curl -fsS -H "Host: mocklet.test" http://127.0.0.1:18080/api/v1/version | jq -e '.version | strings | length > 0'
curl -fsS -H "Host: mocklet.test" http://127.0.0.1:18080/api/v1/auth/setup/status | jq -e '.setup_required == true'
kubectl -n "$ns" logs deploy/mocklet | grep -qi "setup token"
kill "$pf" || true

# Upgrading in place must keep working: Secret kept by lookup, migration hook reruns,
# and the changed pod annotation forces a rollout.
helm upgrade mocklet charts/mocklet -n "$ns" --reuse-values --set-string podAnnotations.ci-upgrade=1 --wait --timeout 15m

if [ "${KIND_MCP:-false}" = true ]; then
	helm upgrade mocklet charts/mocklet -n "$ns" --reuse-values --set mcp.enabled=true \
		${MCP_IMAGE_TAG:+--set mcp.image.tag="$MCP_IMAGE_TAG"} --wait --timeout 15m
	kubectl -n "$ns" port-forward svc/mocklet 18080:8080 >/tmp/port-forward.log 2>&1 &
	pf=$!
	kubectl -n "$ns" port-forward svc/mocklet-mcp 18087:8087 >/tmp/port-forward-mcp.log 2>&1 &
	pf_mcp=$!
	attempts=0
	until curl -fsS -H "Host: mocklet.test" http://127.0.0.1:18087/.well-known/oauth-protected-resource/mcp >/tmp/prm.json 2>/dev/null; do
		attempts=$((attempts + 1))
		[ "$attempts" -lt 30 ] || { cat /tmp/port-forward-mcp.log; exit 1; }
		sleep 2
	done
	jq -e '.resource == "https://mocklet.test/mcp" and (.authorization_servers | index("https://mocklet.test"))' /tmp/prm.json
	curl -fsS -H "Host: mocklet.test" http://127.0.0.1:18080/.well-known/oauth-authorization-server |
		jq -e '.issuer == "https://mocklet.test" and .token_endpoint == "https://mocklet.test/oauth/token"'
	# Without a token, /mcp answers 401 and points at the protected resource metadata.
	status=$(curl -sS -o /dev/null -D /tmp/mcp-headers -w '%{http_code}' -H "Host: mocklet.test" \
		-H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
		-d '{"jsonrpc":"2.0","id":1,"method":"ping"}' http://127.0.0.1:18087/mcp)
	[ "$status" = 401 ] || { echo "expected 401 from /mcp without a token, got $status" >&2; exit 1; }
	grep -qi '^www-authenticate:.*resource_metadata=' /tmp/mcp-headers
	kill "$pf" "$pf_mcp" || true
fi
echo "kind install OK"
