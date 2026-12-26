# Mocklet runner Helm chart

Deploys the Mocklet [hybrid runner](../../docs/hybrid-runner.md): it serves the
active mocks of one Mocklet Cloud workspace inside your cluster, using a
read-only runner token. No database or Redis is needed, and nothing about the
served requests is sent to the cloud.

For a full self-hosted Mocklet, use the [`mocklet` chart](../mocklet/README.md).

## Prerequisites

- Kubernetes 1.26+, Helm 3.12+
- A runner token (`mrt_...`) from **Workspace settings → Runners** in Mocklet
- Outbound HTTPS from the pods to the Mocklet API (`api.mocklet.io` by default)

## Install

```sh
kubectl create namespace mocks
kubectl -n mocks create secret generic mocklet-runner-token --from-literal=token=mrt_...
helm install mocklet-runner oci://registry.gitlab.com/keystr0ke/mocklet-self-hosted/charts/mocklet-runner --version 1.6.1 -n mocks \
  --set runner.existingSecret=mocklet-runner-token
```

From a checkout of this repository, use `charts/mocklet-runner` instead of the OCI path.

`runner.token` also works, but then the token is stored in the Helm release. Pods
read the token at startup: after changing an existing Secret, run
`kubectl -n mocks rollout restart deployment/mocklet-runner`.

Check the runner:

```sh
kubectl -n mocks port-forward svc/mocklet-runner 8081:80
curl http://localhost:8081/_mocklet/runner/status
```

## Reaching mocks

- **In the cluster** (path routing, on by default):
  `http://mocklet-runner.mocks.svc/_m/<mock_id>/<path>`.
- **Through an Ingress**, set `ingress.enabled=true` and either:
  - `ingress.host: mocks.example.com` for `https://mocks.example.com/_m/<mock_id>/...`;
  - `ingress.wildcardHost: mocks.example.com` for `https://<mock_id>.mocks.example.com/...`
    (needs a wildcard DNS record and certificate). This rule routes every path, including
    `/health`, `/metrics` and the operator endpoints under `/_mocklet/runner/` (status,
    sequence restart); block those at your ingress controller if the ingress is reachable
    beyond the clients that call the mocks. The path rule (`ingress.host`) routes only `/_m/`.

## Values

| Value | Default | Description |
| --- | --- | --- |
| `runner.token` | `""` | Runner token; prefer `runner.existingSecret`. |
| `runner.existingSecret` / `runner.existingSecretKey` | `""` / `token` | Secret with the token. |
| `runner.cloudUrl` | `""` | Mocklet API base URL (`https://` only); empty means `https://api.mocklet.io`. |
| `runner.syncInterval` | `""` | Sync interval, for example `15s`; empty means `30s`. |
| `runner.pathRouting` | `true` | Serve mocks at `/_m/<mock_id>/...`. |
| `replicaCount` | `1` | Replicas sync on their own; response sequences are per replica. |
| `cache.enabled` | `true` | Disk cache of synced mocks (an `emptyDir` unless persisted). |
| `cache.persistence.enabled` | `false` | Keep the cache on a PVC; needs `replicaCount: 1`. |
| `service.port` | `80` | Service port (the container listens on `8081`). |
| `ingress.*` | disabled | See above; `ingress.tls.secretName` is required with TLS. |
| `resources`, `nodeSelector`, `tolerations`, `affinity`, `extraEnv` | | Usual pod settings. |

The pod becomes ready after its first successful sync (or once it loads its disk
cache), and leaves the Service when its token is rejected. Liveness only checks
the port, because a restart does not fix a rejected token.

Prometheus metrics are served at `/metrics` on the `http` port to loopback and
private-network clients. The chart ships no ServiceMonitor; add your own
ServiceMonitor or PodMonitor if you scrape it.
