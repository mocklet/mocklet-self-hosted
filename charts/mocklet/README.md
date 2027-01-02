# Mocklet Helm Chart

Deploy self-hosted [Mocklet](https://mocklet.io) on Kubernetes.

This chart runs `mocklet-server` in all-in-one mode (`serve --role=all`), serving the
web UI, auth API, management API and mock runtime from a single Deployment on port
`8080`. Templates are structured so split-role deployments can be added in a future
chart version.

The server image is `mocklet/mocklet` on Docker Hub (mirror: `ghcr.io/mocklet/mocklet`).
The chart is published as an OCI artifact with each release; its version and `appVersion` match the server release:

```sh
helm install mocklet oci://registry.gitlab.com/keystr0ke/mocklet-self-hosted/charts/mocklet \
  --version 1.11.0 \
  --namespace mocklet --create-namespace \
  --timeout 15m \
  -f my-values.yaml
```

The examples below install from a checkout of this repository (`./charts/mocklet`);
both work the same way.

## Prerequisites

- Kubernetes 1.26+
- Helm 3.12+
- An external **MySQL 8.4** database (`utf8mb4` / `utf8mb4_0900_ai_ci`)
- An Ingress controller (for example `ingress-nginx` or Traefik) with DNS and TLS
  for both `<domain>` and `*.<mockDomain>`
- Optional: an external **Redis 7+** instance and **S3-compatible object storage**
  (or a `ReadWriteMany` StorageClass) when running more than one replica

### Installing an external MySQL database

This chart does not bundle a MySQL subchart. Use your cloud provider's managed MySQL
8.4 service, the [MySQL Operator for Kubernetes](https://dev.mysql.com/doc/mysql-operator/en/),
or a dedicated Helm chart before installing Mocklet. The example below uses the Bitnami
MySQL chart; since 2025 Bitnami publishes free images only as `bitnamilegacy/*`, so
check its current image settings or prefer the operator for production:

```sh
# Example using Bitnami MySQL in the same namespace (adjust storage and credentials):
helm install mocklet-mysql oci://registry-1.docker.io/bitnamicharts/mysql \
  --namespace mocklet --create-namespace \
  --set auth.database=mocklet \
  --set auth.username=mocklet \
  --set primary.persistence.size=10Gi
```

Then reference the generated Secret from Mocklet's values:

```yaml
mysql:
  host: mocklet-mysql.mocklet.svc.cluster.local
  port: 3306
  database: mocklet
  user: mocklet
  existingSecret: mocklet-mysql
  existingSecretKey: mysql-password
```

## DNS and wildcard TLS

Point both the apex/main hostname and the wildcard mock hostname at your Ingress
controller's external address:

- `mocklet.example.com` → Ingress controller LoadBalancer IP/CNAME
- `*.mocklet.example.com` → Ingress controller LoadBalancer IP/CNAME

The server routes `<domain>`, `api.<domain>` and `app.<domain>` to the API and web UI,
and single-label hosts `<label>.<mockDomain>` to mocks. If you set a separate
`mockDomain`, point `*.<mockDomain>`, `api.<domain>` and `app.<domain>` at the Ingress
controller as well; the chart then adds `api.<domain>` and `app.<domain>` to the Ingress
and its TLS entry, so the certificate must cover them too.

### Wildcard certificate with cert-manager (DNS-01)

A wildcard certificate requires an ACME DNS-01 solver and must list **both** the main
hostname and the wildcard (`*.<mockDomain>`). A wildcard alone does not cover the main
hostname.

1. Create a scoped DNS API token Secret and `ClusterIssuer` (Cloudflare example):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: cloudflare-api-token
  namespace: cert-manager
type: Opaque
stringData:
  api-token: "<scoped-zone-dns-edit-token>"
---
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-dns
spec:
  acme:
    email: admin@example.com
    server: https://acme-v02.api.letsencrypt.org/directory
    privateKeySecretRef:
      name: letsencrypt-dns-account-key
    solvers:
      - dns01:
          cloudflare:
            apiTokenSecretRef:
              name: cloudflare-api-token
              key: api-token
```

2. Create a `Certificate` in the Mocklet release namespace that populates the
   `mocklet-wildcard-tls` Secret:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: mocklet-wildcard
  namespace: mocklet
spec:
  secretName: mocklet-wildcard-tls
  issuerRef:
    name: letsencrypt-dns
    kind: ClusterIssuer
  dnsNames:
    - mocklet.example.com
    - "*.mocklet.example.com"
```

3. Reference `mocklet-wildcard-tls` in `values.yaml` and set the Ingress body size
   limit to match Mocklet's 110 MiB HAR upload limit (for `ingress-nginx`), plus
   `trustedProxies` set to your Ingress controller's pod CIDR:

```yaml
domain: mocklet.example.com
trustedProxies: "10.244.0.0/16"

ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "110m"
  tls:
    enabled: true
    secretName: mocklet-wildcard-tls
```

## Install

Create a `my-values.yaml` file with your domain, MySQL connection, proxy CIDR and
Ingress settings:

```yaml
domain: mocklet.example.com
trustedProxies: "10.244.0.0/16"

mysql:
  host: mocklet-mysql.mocklet.svc.cluster.local
  database: mocklet
  user: mocklet
  existingSecret: mocklet-mysql
  existingSecretKey: mysql-password

ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "110m"
  tls:
    enabled: true
    secretName: mocklet-wildcard-tls
```

Install from a local checkout of this repository:

```sh
helm install mocklet ./charts/mocklet \
  --namespace mocklet --create-namespace \
  --timeout 15m \
  -f my-values.yaml
```

`--timeout 15m` covers the migration Job: it waits up to 3 minutes for MySQL and
10 minutes for the migration lock, while Helm waits only 5 minutes for hooks by default.

### Supplying secrets externally

To manage all application secrets outside Helm (for example with External Secrets
Operator or Sealed Secrets), create a Secret with keys `jwtSecret`, `secretKey`
(a base64-encoded 32-byte key from `openssl rand -base64 32`) and `mysqlPassword`:

```sh
kubectl -n mocklet create secret generic mocklet-secrets \
  --from-literal=jwtSecret="$(openssl rand -hex 32)" \
  --from-literal=secretKey="$(openssl rand -base64 32)" \
  --from-literal=mysqlPassword="<mysql-password>"
```

Then set `existingSecret: mocklet-secrets` in `my-values.yaml`. With the
[remote MCP server](#remote-mcp-server), do the same for its Secret (keys `internalToken`
and `uploadHmacKey`, each from `openssl rand -hex 32`) and set `mcp.existingSecret`.

When `existingSecret` is omitted, the chart generates `jwtSecret` and `secretKey` on
install and uses Helm `lookup` to keep them stable across upgrades. Back up the
generated Secret — if `secretKey` (`MOCKLET_SECRET_KEY`) is lost, credentials saved in
**Administration** must be re-entered.

### Complete first-run setup

Retrieve the generated setup token from the server logs and open the setup wizard:

```sh
kubectl -n mocklet rollout status deploy/mocklet
kubectl -n mocklet logs deploy/mocklet | grep -i "setup token"
```

Open `https://<domain>/setup`, enter the token and create the first administrator.
Verify health and status:

```sh
curl -fsS https://mocklet.example.com/health
curl -fsS https://mocklet.example.com/api/v1/version
curl -fsS https://mocklet.example.com/api/v1/auth/setup/status
```

## Upgrade

1. Back up MySQL, HAR storage and your secrets first (see [Backups](#backups)).
2. Read the release notes and take the new version of the chart. If `my-values.yaml` sets
   `image.tag`, change it too: it takes precedence over the version of the chart.
3. Run `helm upgrade`:

```sh
helm upgrade mocklet ./charts/mocklet \
  --namespace mocklet \
  --timeout 15m \
  -f my-values.yaml
```

By default (`migrate.job.enabled: true`), Helm runs `mocklet-server migrate` as a
`pre-install`/`pre-upgrade` hook Job before rolling out the updated Deployment, and
sets `MOCKLET_AUTO_MIGRATE=false` on the Deployment. If you set
`migrate.job.enabled: false`, the chart sets `MOCKLET_AUTO_MIGRATE=true` so the
server applies migrations at startup using a MySQL advisory lock.

Note that Helm `lookup` requires a live cluster connection (`helm upgrade`, not
`helm template`). Keep using `existingSecret` in GitOps workflows (such as Argo CD or
Flux) where manifests are rendered offline without `lookup`.

## Uninstall

```sh
helm uninstall mocklet --namespace mocklet
```

Uninstalling removes the Deployment, Service, Ingress, ServiceAccount and the PVC
created by the chart. With a StorageClass `reclaimPolicy` of `Retain` the underlying
PersistentVolume (and the HAR files) survives, but the claim is still deleted; use
`persistence.existingClaim` to keep a claim you manage yourself.

The chart-managed Secret (`<release>-mocklet` with `jwtSecret`, `secretKey` and
`mysqlPassword`) is **kept** (`helm.sh/resource-policy: keep`): the database outlives the
release, and a new `secretKey` could not decrypt credentials saved in Administration.
A reinstall with the same release name reuses it. Delete it with `kubectl delete secret`
only when you also drop the database.

Back up your database, HAR files and Secrets before uninstalling.

## Scaling

A single replica (`replicaCount: 1`) needs only MySQL and a `ReadWriteOnce` PVC at
`/data` (no Redis and no S3).

Running more than one replica (`replicaCount > 1`) requires **both**:

1. **Redis** (`redis.enabled: true` and `redis.addr: "<host>:<port>"`) to share
   sequence counters and OAuth state across pods.
2. **Shared HAR storage**: either S3-compatible object storage (`s3.enabled: true`,
   recommended; you can set `persistence.enabled: false`) or a `ReadWriteMany` PVC
   (`persistence.accessModes: [ReadWriteMany]`).

Template rendering fails if `replicaCount > 1` without Redis, without shared HAR
storage, or with a `ReadWriteOnce` PVC (pods on different nodes cannot attach it; set
`persistence.enabled: false` when using S3).

With `persistence.enabled: false` and no S3, `/data` is an `emptyDir`: HAR files are
lost whenever the pod restarts. Use this only for evaluation.

The liveness probe checks only the TCP port, so a MySQL or Redis outage takes pods out
of the Service (readiness on `/health`) instead of restarting them. The startup probe
allows up to 15 minutes, which covers migrations at startup when
`migrate.job.enabled: false`.

Additional multi-replica notes:

- **Leader election**: `leaderElection: true` (default) sets
  `MOCKLET_LEADER_ELECTION=true`, which coordinates background workers via MySQL
  `GET_LOCK`. `GET_LOCK` is scoped to a single MySQL server instance and is not shared
  across Galera or multi-primary clusters.
- **Disruption budget**: enable `podDisruptionBudget.enabled: true` when running 2+
  replicas.
- **S3 migration**: Mocklet reads from one active HAR backend at a time. Switching
  between filesystem and S3 does not migrate previously uploaded template HAR files.

Example multi-replica configuration:

```yaml
replicaCount: 2

redis:
  enabled: true
  addr: redis-master.mocklet.svc.cluster.local:6379

persistence:
  enabled: false

s3:
  enabled: true
  endpoint: https://s3.example.com
  bucket: mocklet-har
  region: us-east-1
  existingSecret: mocklet-s3-credentials

podDisruptionBudget:
  enabled: true
  minAvailable: 1
```

## Remote MCP server

Set `mcp.enabled: true` to run the optional [remote MCP server](../../docs/mcp.md) for AI
clients at `https://<domain>/mcp`. It needs a server release with the OAuth server and
turns that server on as well (`MOCKLET_OAUTH=on`; `oauth.enabled: true` does it alone).

The chart then adds:

- the `<release>-mcp` Deployment and Service (port `8087`) and the Secret
  `<release>-mcp` with the token-exchange token and the upload signing key (kept across
  upgrades with `lookup`; for GitOps, create it yourself and set `mcp.existingSecret`);
- the port `internal` (`oauth.internalPort`, `8090`) on the Mocklet pods, for the token
  exchange and the JWKS, behind its own `ClusterIP` Service `<release>-internal` (whatever
  `service.type` is). It is never added to an Ingress;
- with `ingress.enabled`, a second Ingress `<release>-mcp` for `/mcp`, `/uploads`,
  `/downloads` and `/.well-known/oauth-protected-resource` on `<domain>`. It carries
  `mcp.ingress.annotations`, which turn off ingress-nginx buffering and allow 300-second
  reads, plus only the `ingress.annotations` keys listed in
  `mcp.ingress.inheritAnnotations` (ingress class and TLS redirects), so cert-manager and
  authentication annotations are not duplicated. The OAuth paths stay on the main Ingress;
- with `networkPolicy.enabled`, a NetworkPolicy for the MCP pods (port `8087` from
  `networkPolicy.ingressFrom`; with egress rules: DNS, the Mocklet pods, Redis and TCP
  443 for S3), and the internal port of the Mocklet pods open only to the MCP pods;
- optionally a PodDisruptionBudget (`mcp.podDisruptionBudget`, with 2+ replicas) and a
  ServiceMonitor (`mcp.metrics.serviceMonitor`).

The MCP pods call the API directly at `http://<release>:<service.port>` and send
`<domain>` as the `Host` header (`MOCKLET_API_HOST`), because Mocklet answers the API only
for its own host name; `mcp.apiUrl` overrides the URL. Mocklet then sees the MCP pods as
the clients' peers: include the MCP pods (usually the same pod CIDR as the Ingress
controller) in `trustedProxies` so that rate limits and the audit log keep the AI
client's address. More than one MCP replica needs `mcp.uploadStorage: s3` and
`redis.enabled: true`.

With GitOps (`helm template`, Argo CD, Flux), create the MCP Secret yourself and set
`mcp.existingSecret`: `lookup` does not work without a live cluster, so the generated
Secret would change on every sync and break signed upload links and the token
exchange. See [Supplying secrets externally](#supplying-secrets-externally).

`mcp.ingress.annotations` sets `proxy-body-size: 16m`. When you raise `mcp.maxHarBytes`,
raise `proxy-body-size` with it, to at least `maxHarBytes` plus a third (inline HAR content
is base64-encoded).

```yaml
mcp:
  enabled: true
  # For 2+ replicas:
  # replicaCount: 2
  # uploadStorage: s3          # uses the s3.* connection
  # s3Bucket: mocklet-mcp-uploads
```

## Monitoring

Set `metrics.enabled: true` to serve the metrics of all roles on port 9090 of the pod
and the Service (never through the Ingress). The server answers only loopback and
private-network addresses, which covers in-cluster Prometheus. With the Prometheus
Operator, also set `metrics.serviceMonitor.enabled: true` and the label your Prometheus
selects. Readiness uses `/health` (MySQL and Redis); liveness only checks the TCP port.

## Backups

Back up three things together:

1. **MySQL database**: use your managed database's point-in-time snapshots or run
   `mysqldump --single-transaction --no-tablespaces --set-gtid-purged=OFF` against the
   `mocklet` database.
2. **HAR storage**:
   - With a PVC (`persistence.enabled: true`), use Kubernetes `VolumeSnapshot` or
     archive `/data` while Mocklet is scaled to `0` so the database dump and files
     match the same point in time.
   - With S3 (`s3.enabled: true`), enable bucket versioning and cross-region or
     off-cluster replication.
3. **Secrets**: back up `secretKey` (`MOCKLET_SECRET_KEY`) and `jwtSecret`
   (`JWT_SECRET`) securely offline. Without `MOCKLET_SECRET_KEY`, encrypted credentials
   stored in **Administration** cannot be decrypted after a restore.

To roll back a schema migration, scale Mocklet to `0`, restore the pre-upgrade MySQL
dump and HAR backup, and deploy the previous release tag.

## Values

| Key | Type | Default | Description |
|---|---|---|---|
| `mode` | string | `"all"` | Deployment mode (`all` only in v1). |
| `replicaCount` | int | `1` | Number of replicas (`>1` requires `redis.enabled` and S3 or RWX PVC). |
| `image.repository` | string | `"mocklet/mocklet"` | Container image repository. |
| `image.tag` | string | `""` | Container image tag (defaults to `Chart.appVersion`). |
| `image.pullPolicy` | string | `"IfNotPresent"` | Image pull policy. |
| `image.pullSecrets` | list | `[]` | Image pull secrets (string or `{name: ...}`). |
| `nameOverride` | string | `""` | Override chart name in labels and resource names. |
| `fullnameOverride` | string | `""` | Override full release resource name. |
| `domain` | string | `""` | **Required.** Public web and API hostname (`MOCKLET_DOMAIN`). |
| `mockDomain` | string | `""` | Optional base domain for mock hosts (`MOCKLET_MOCK_DOMAIN`; defaults to `domain`). |
| `publicUrl` | string | `""` | Public origin for links and OAuth (`APP_PUBLIC_URL`; defaults to `https://<domain>`). |
| `trustedProxies` | string | `""` | Comma-separated proxy/ingress pod CIDRs (`MOCKLET_TRUSTED_PROXIES`). **Required** when `ingress.enabled`; otherwise every client appears as the ingress pod. |
| `leaderElection` | bool | `true` | Coordinate background workers via MySQL `GET_LOCK` (`MOCKLET_LEADER_ELECTION`). |
| `existingSecret` | string | `""` | Pre-existing Secret holding `jwtSecret`, `secretKey` and `mysqlPassword`. |
| `existingSecretKeys` | object | `{jwtSecret, secretKey, mysqlPassword}` | Key names read from `existingSecret`. |
| `secrets.jwtSecret` | string | `""` | Explicit `JWT_SECRET` when chart manages the Secret (generated if empty). |
| `secrets.secretKey` | string | `""` | Explicit base64 32-byte `MOCKLET_SECRET_KEY` when chart manages the Secret (generated if empty). |
| `mysql.host` | string | `""` | **Required.** External MySQL 8.4 hostname or Service DNS name. |
| `mysql.port` | int | `3306` | External MySQL port. |
| `mysql.database` | string | `"mocklet"` | MySQL database name. |
| `mysql.user` | string | `"mocklet"` | MySQL username. |
| `mysql.password` | string | `""` | MySQL password (required unless `existingSecret` or `mysql.existingSecret` is set). |
| `mysql.existingSecret` | string | `""` | Separate pre-existing Secret for MySQL password (overrides `existingSecret` for MySQL). |
| `mysql.existingSecretKey` | string | `"mysqlPassword"` | Key name in `mysql.existingSecret`. |
| `mysql.extraParams` | string | `""` | Extra DSN query parameters appended after `parseTime=true` (for example `tls=true`). `interpolateParams=false` goes back to prepared statements on the server. |
| `redis.enabled` | bool | `false` | Enable external Redis (`MOCKLET_REDIS=on`; required for `replicaCount > 1`). |
| `redis.addr` | string | `""` | Redis `host:port` (required when `redis.enabled` is `true`). |
| `persistence.enabled` | bool | `true` | Mount a PVC at `/data` (`MOCKLET_DATA_DIR`). |
| `persistence.storageClass` | string | `""` | StorageClass name (`""` for cluster default, `"-"` to disable dynamic provisioning). |
| `persistence.accessModes` | list | `["ReadWriteOnce"]` | PVC access modes (must include `ReadWriteMany` if `replicaCount > 1` without S3). |
| `persistence.size` | string | `"5Gi"` | PVC storage request size. |
| `persistence.existingClaim` | string | `""` | Use an existing PVC instead of creating one. |
| `persistence.annotations` | object | `{}` | Annotations on the created PVC. |
| `s3.enabled` | bool | `false` | Enable S3-compatible HAR storage (`HAR_STORAGE=s3`). |
| `s3.endpoint` | string | `""` | S3 endpoint URL (`S3_ENDPOINT`; required when `s3.enabled`). |
| `s3.bucket` | string | `""` | S3 bucket name (`S3_BUCKET`; required when `s3.enabled`). |
| `s3.region` | string | `""` | S3 region (`S3_REGION`; required when `s3.enabled`). |
| `s3.accessKeyId` | string | `""` | S3 access key ID (when `s3.existingSecret` is empty). |
| `s3.secretAccessKey` | string | `""` | S3 secret access key (when `s3.existingSecret` is empty). |
| `s3.existingSecret` | string | `""` | Existing Secret holding S3 credentials. |
| `s3.existingSecretKeys` | object | `{accessKeyId, secretAccessKey}` | Key names in `s3.existingSecret`. |
| `migrate.job.enabled` | bool | `true` | Run `mocklet-server migrate` as a `pre-install`/`pre-upgrade` hook Job and set `MOCKLET_AUTO_MIGRATE=false`. |
| `migrate.job.backoffLimit` | int | `3` | Retry limit for the migration Job. |
| `migrate.job.activeDeadlineSeconds` | int | `600` | Maximum duration in seconds for the migration Job. |
| `migrate.job.dbWait` | string | `""` | Optional `MOCKLET_MIGRATE_DB_WAIT` override. |
| `migrate.job.lockWait` | string | `""` | Optional `MOCKLET_MIGRATE_LOCK_WAIT` override. |
| `migrate.job.serviceAccountName` | string | `""` | Optional pre-existing ServiceAccount for the migration Job. |
| `migrate.job.annotations` | object | `{}` | Extra annotations merged onto the migration Job. |
| `migrate.job.podAnnotations` | object | `{}` | Annotations on the migration Job pod template. |
| `migrate.job.resources` | object | `{}` | Resource requests/limits for the migration Job container. |
| `migrate.job.nodeSelector` | object | `{}` | Node selector for the migration Job (falls back to `nodeSelector`). |
| `migrate.job.tolerations` | list | `[]` | Tolerations for the migration Job (falls back to `tolerations`). |
| `migrate.job.affinity` | object | `{}` | Affinity for the migration Job (falls back to `affinity`). |
| `extraEnv` | list | `[]` | Additional environment variables (email, Google OAuth, telemetry, `DO_NOT_TRACK`, `MOCKLET_SETUP_TOKEN`, `CONTRACT_*`, `DEFECT*`). Put secrets such as `GITHUB_API_TOKEN` into a Secret and name it in `extraEnvFrom`. |
| `extraEnvFrom` | list | `[]` | Additional `envFrom` Secret/ConfigMap references. |
| `serviceAccount.create` | bool | `true` | Create a dedicated ServiceAccount. |
| `serviceAccount.automount` | bool | `false` | Mount the ServiceAccount API token into pods. |
| `serviceAccount.annotations` | object | `{}` | Annotations on the ServiceAccount. |
| `serviceAccount.name` | string | `""` | Explicit ServiceAccount name. |
| `podAnnotations` | object | `{}` | Additional annotations on server pods. |
| `podLabels` | object | `{}` | Additional labels on server pods. |
| `deploymentStrategy` | object | `{}` | Deployment update strategy (defaults to `Recreate` for 1-replica RWO PVC, `RollingUpdate` otherwise). |
| `podSecurityContext` | object | non-root uid/gid/fsGroup `1000`, `RuntimeDefault` seccomp | Pod security context. |
| `securityContext` | object | `readOnlyRootFilesystem: true`, drop `ALL`, no priv escalation | Container security context (`/tmp` uses an `emptyDir`). |
| `service.type` | string | `"ClusterIP"` | Kubernetes Service type. |
| `service.port` | int | `8080` | Service port targeting container port `8080`. |
| `service.annotations` | object | `{}` | Annotations on the Service. |
| `metrics.enabled` | bool | `false` | Serve Prometheus metrics on a separate container and Service port (`MOCKLET_METRICS_ADDR`). |
| `metrics.port` | int | `9090` | Metrics port. |
| `metrics.serviceMonitor.enabled` | bool | `false` | Create a Prometheus Operator `ServiceMonitor` (needs its CRDs). |
| `metrics.serviceMonitor.interval` | string | `30s` | Scrape interval. |
| `metrics.serviceMonitor.labels` | object | `{}` | Extra labels, for example the one your Prometheus selects on. |
| `audit.stdout` | bool | `false` | Write one JSON line per audit event to the container's stdout (`MOCKLET_AUDIT_STDOUT`). |
| `audit.syslog` | string | `""` | Syslog destination for audit events (`MOCKLET_AUDIT_SYSLOG`), for example `udp://syslog.example.internal:514`. |
| `audit.retention` | string | `""` | How long MySQL keeps audit events (`MOCKLET_AUDIT_RETENTION`, Go duration; `"0"` disables purging). Empty uses the server default, `8760h`. |
| `ingress.enabled` | bool | `false` | Create a `networking.k8s.io/v1` Ingress. |
| `ingress.className` | string | `""` | IngressClass name. |
| `ingress.annotations` | object | `{}` | Annotations on the Ingress. |
| `ingress.extraHosts` | list | `[]` | Additional hostnames routed to Mocklet besides `<domain>`, `*.<mockDomain>` and (when `mockDomain` differs) `api.`/`app.<domain>`. |
| `ingress.tls.enabled` | bool | `true` | Enable TLS entry covering `<domain>`, `*.<mockDomain>` and `extraHosts`. |
| `ingress.tls.secretName` | string | `""` | TLS Secret name containing the wildcard certificate. Required when `ingress.enabled` and `ingress.tls.enabled`. |
| `ingress.tls.extraTls` | list | `[]` | Additional `spec.tls` entries. |
| `startupProbe` | object | `/health` on `http`, 5s delay/period, 30 failures | Startup probe configuration (`enabled` toggles it). |
| `livenessProbe` | object | `/health` on `http`, 15s period | Liveness probe configuration (`enabled` toggles it). |
| `readinessProbe` | object | `/health` on `http`, 10s period | Readiness probe configuration (`enabled` toggles it). |
| `resources` | object | `{}` | CPU/memory requests and limits for `mocklet-server`. |
| `nodeSelector` | object | `{}` | Node selector for server pods. |
| `tolerations` | list | `[]` | Tolerations for server pods. |
| `affinity` | object | `{}` | Affinity rules for server pods. |
| `podDisruptionBudget.enabled` | bool | `false` | Create a `policy/v1` PodDisruptionBudget (skipped when `replicaCount` is 1, so node drains are not blocked). |
| `podDisruptionBudget.minAvailable` | int/string | `1` | Minimum available pods for the PDB. |
| `podDisruptionBudget.maxUnavailable` | int/string | unset | Maximum unavailable pods for the PDB (do not set together with `minAvailable`). |
| `networkPolicy.enabled` | bool | `false` | Create a `networking.k8s.io/v1` NetworkPolicy. |
| `networkPolicy.ingressFrom` | list | `[]` | Allowed ingress peers to port `8080` (empty allows any peer to `8080`). |
| `networkPolicy.metricsFrom` | list | `[]` | Allowed peers to the metrics port when `metrics.enabled` (empty allows any peer). |
| `networkPolicy.egress.enabled` | bool | `false` | Enable egress rules (DNS 53, MySQL, optional Redis and `extraRules`). Everything else is blocked, including HTTPS 443 needed for S3, Google sign-in, the update check and telemetry: add it via `extraRules`. |
| `networkPolicy.egress.mysqlTo` | list | `[]` | Optional destination selectors for MySQL egress. |
| `networkPolicy.egress.redisPort` | int | `6379` | Redis TCP port for egress when `redis.enabled` is `true`. |
| `networkPolicy.egress.redisTo` | list | `[]` | Optional destination selectors for Redis egress. |
| `networkPolicy.egress.extraRules` | list | `[]` | Additional egress rules (for example HTTPS 443 for S3/OAuth/telemetry or SMTP 587). With the OAuth server, allow HTTPS 443 for client metadata documents (CIMD). |
| `networkPolicy.internalFrom` | list | `[]` | Extra peers allowed to reach `oauth.internalPort` (the chart's MCP pods are always allowed). |
| `oauth.enabled` | bool | `false` | Turn on the OAuth 2.1 server in Mocklet (`MOCKLET_OAUTH=on`). Implied by `mcp.enabled`. |
| `oauth.issuer` | string | `""` | Public issuer (`OAUTH_ISSUER`; defaults to `https://<domain>`). |
| `oauth.internalPort` | int | `8090` | Token-exchange and JWKS listener (`MOCKLET_INTERNAL_ADDR`) on the pods and the `ClusterIP` Service `<release>-internal`, never on the Ingress. |
| `oauth.signingKey.existingSecret` | string | `""` | Secret with the signing key (`OAUTH_SIGNING_KEY`, PEM, EC P-256). Empty: Mocklet generates one and keeps it in MySQL, encrypted with `secretKey`. |
| `oauth.signingKey.key` | string | `"signingKey"` | Key name in `oauth.signingKey.existingSecret`. |
| `mcp.enabled` | bool | `false` | Run the remote MCP server and turn on the OAuth server. |
| `mcp.image.repository` | string | `"mocklet/mcp"` | MCP server image. |
| `mcp.image.tag` | string | `"1.25.0"` | MCP server image tag. |
| `mcp.image.pullPolicy` | string | `"IfNotPresent"` | Image pull policy. |
| `mcp.replicaCount` | int | `1` | MCP replicas (`>1` requires `mcp.uploadStorage: s3` and `redis.enabled`). |
| `mcp.publicUrl` | string | `""` | Public MCP URL (`MCP_PUBLIC_URL`, also `MCP_RESOURCE_URL` of Mocklet; defaults to `https://<domain>/mcp`). |
| `mcp.apiUrl` | string | `""` | API URL for the MCP server (`MOCKLET_API_URL`; defaults to the Mocklet Service, `http://<fullname>:<service.port>`, called with `Host: <domain>`). |
| `mcp.jwksUrl` | string | `""` | JWKS URL (`OAUTH_JWKS_URL`; defaults to Mocklet's internal listener, `http://<fullname>-internal:8090/.well-known/jwks.json`). |
| `mcp.existingSecret` | string | `""` | Secret with `internalToken` and `uploadHmacKey` (generated as `<release>-mcp` with `lookup` when empty). Recommended for GitOps. |
| `mcp.existingSecretKeys` | object | `{internalToken, uploadHmacKey}` | Key names in `mcp.existingSecret`. |
| `mcp.uploadStorage` | string | `"filesystem"` | `filesystem` (`emptyDir`, one replica) or `s3` (the `s3.*` connection). |
| `mcp.s3Bucket` | string | `""` | Upload bucket for `s3` (defaults to `s3.bucket`). Uploads use the prefix `mcp-uploads/`; add a lifecycle rule that deletes them after a day. |
| `mcp.uploadDirSizeLimit` | string | `"1Gi"` | Size limit of the upload `emptyDir`. |
| `mcp.maxHarBytes` | int/string | `""` | `MCP_MAX_HAR_BYTES` (server default 5 MiB, at most 100 MiB). Raise `proxy-body-size` in `mcp.ingress.annotations` with it (at least a third above). |
| `mcp.allowedOrigins` | string | `""` | Extra browser origins for `/mcp`, comma-separated. Added to the defaults `https://claude.ai`, `https://claude.com`, `https://chatgpt.com` in `MCP_ALLOWED_ORIGINS`. |
| `mcp.extraEnv` | list | `[]` | Additional environment variables of the MCP container. |
| `mcp.extraEnvFrom` | list | `[]` | Additional `envFrom` sources of the MCP container. |
| `mcp.service.type` | string | `"ClusterIP"` | MCP Service type. |
| `mcp.service.annotations` | object | `{}` | Annotations on the MCP Service. |
| `mcp.ingress.inheritAnnotations` | list | ingress class, `ssl-redirect`, `force-ssl-redirect` | Keys of `ingress.annotations` copied to the MCP Ingress. |
| `mcp.ingress.annotations` | object | ingress-nginx: buffering off, 300 s timeouts, `proxy-body-size: 16m` | Annotations of the MCP Ingress (they win over inherited keys). |
| `mcp.metrics.serviceMonitor.enabled` | bool | `false` | ServiceMonitor for `/metrics` on the MCP port. |
| `mcp.metrics.serviceMonitor.interval` | string | `30s` | Scrape interval. |
| `mcp.metrics.serviceMonitor.labels` | object | `{}` | Extra labels of the ServiceMonitor. |
| `mcp.podDisruptionBudget.enabled` | bool | `false` | PDB for the MCP pods (skipped with one replica). |
| `mcp.podDisruptionBudget.minAvailable` | int/string | `1` | Minimum available MCP pods. |
| `mcp.networkPolicy.allowHttpsEgress` | bool | `true` | With `networkPolicy.egress.enabled`, allow TCP 443 from the MCP pods (S3). |
| `mcp.networkPolicy.egressExtraRules` | list | `[]` | Additional egress rules of the MCP pods. |
| `mcp.podAnnotations`, `mcp.podLabels` | object | `{}` | Annotations and labels on MCP pods. |
| `mcp.podSecurityContext` | object | non-root uid/gid/fsGroup `65532`, `RuntimeDefault` seccomp | Pod security context of the MCP pods. |
| `mcp.securityContext` | object | `readOnlyRootFilesystem: true`, drop `ALL`, no priv escalation | Container security context of the MCP container. |
| `mcp.resources` | object | `{}` | Requests and limits (for example `50m`/`64Mi`, limit `256Mi`). |
| `mcp.nodeSelector`, `mcp.tolerations`, `mcp.affinity` | | `{}`, `[]`, `{}` | Scheduling of the MCP pods. |
