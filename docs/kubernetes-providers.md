# Kubernetes cloud providers (EKS, GKE, AKS)

Provider-specific notes for running the [Mocklet Helm chart](../charts/mocklet/README.md)
on Amazon EKS, Google Kubernetes Engine (GKE) and Azure Kubernetes Service (AKS). All
configuration keys below match [`charts/mocklet/values.yaml`](../charts/mocklet/values.yaml).

## Ingress controller

Mocklet needs wildcard host routing (`<domain>` and `*.<mockDomain>`), `Host` header
preservation and request bodies up to 110 MiB.

- Any controller that implements the standard `networking.k8s.io/v1` Ingress, such as
  Traefik or `ingress-nginx`, works across EKS, GKE and AKS with a `cert-manager` TLS
  Secret. `ingress-nginx` is retired upstream and gets no more maintenance after 2026, so
  prefer Traefik (or another maintained controller) for new clusters.
- With `ingress-nginx`, set `ingress.enabled: true`, `ingress.className: nginx`,
  `ingress.tls.secretName` and the body-size annotation:

```yaml
ingress:
  enabled: true
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "110m"
  tls:
    enabled: true
    secretName: mocklet-wildcard-tls
```

## Wildcard TLS with cert-manager and workload identity

Wildcard certificates require ACME DNS-01 ([DNS and TLS](dns-and-tls.md)). Rather than
storing long-lived cloud credentials in Kubernetes Secrets, bind the `cert-manager`
ServiceAccount to your cloud's workload identity:

- **EKS (Route 53)**: configure
  [IAM Roles for Service Accounts (IRSA)](https://docs.aws.amazon.com/eks/latest/userguide/iam-roles-for-service-accounts.html)
  for `cert-manager` with permissions scoped to the target Route 53 hosted zone, and use
  the [cert-manager Route 53 solver](https://cert-manager.io/docs/configuration/acme/dns01/route53/).
- **GKE (Cloud DNS)**: configure
  [GKE Workload Identity Federation](https://cloud.google.com/kubernetes-engine/docs/how-to/workload-identity)
  for `cert-manager` with DNS admin permissions on the target zone, and use the
  [cert-manager Google Cloud DNS solver](https://cert-manager.io/docs/configuration/acme/dns01/google/).
- **AKS (Azure DNS)**: configure
  [Microsoft Entra Workload ID on AKS](https://learn.microsoft.com/en-us/azure/aks/workload-identity-overview)
  for `cert-manager` with DNS Zone Contributor access on the target zone, and use the
  [cert-manager Azure DNS solver](https://cert-manager.io/docs/configuration/acme/dns01/azuredns/).

Point the resulting `Certificate` Secret at `ingress.tls.secretName`.

## Managed MySQL 8.4

The chart expects an external MySQL 8.4 database (`utf8mb4` / `utf8mb4_0900_ai_ci`):

- **EKS**: [Amazon RDS for MySQL](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_MySQL.html)
- **GKE**: [Cloud SQL for MySQL](https://cloud.google.com/sql/docs/mysql)
- **AKS**: [Azure Database for MySQL Flexible Server](https://learn.microsoft.com/azure/mysql/flexible-server/)

Set `mysql.host`, `mysql.port`, `mysql.database`, `mysql.user` and `mysql.existingSecret`
(or `existingSecret`). Enable TLS to managed MySQL with `mysql.extraParams` (for example
`tls=true`, depending on the CA configuration of your managed instance). Use a
single-primary MySQL instance so `leaderElection: true` (`GET_LOCK`) works reliably.

Mocklet takes the limit for one packet from the server. The default of MySQL 8.4, 64 MiB, is
enough. Check a managed instance with `SELECT @@global.max_allowed_packet`, which answers in
bytes, and raise a value below `67108864`.

Since 1.11.0 the MySQL driver puts parameters into the statement itself, which halves the round
trips. If a proxy in front of MySQL cannot handle this, add `interpolateParams=false` to
`mysql.extraParams` (for example `tls=true&interpolateParams=false`).

## Managed Redis (multi-replica only)

A single replica (`replicaCount: 1`) does not need Redis (`redis.enabled: false`). When
running `replicaCount > 1`, point `redis.enabled: true` and `redis.addr` (`<host>:<port>`)
at a reachable Redis 7+ endpoint:

- **EKS**: [Amazon ElastiCache](https://docs.aws.amazon.com/elasticache/)
- **GKE**: [Google Cloud Memorystore](https://cloud.google.com/memorystore/docs)
- **AKS**: [Azure Managed Redis](https://learn.microsoft.com/en-us/azure/azure-managed-redis/)
  or [Azure Cache for Redis](https://learn.microsoft.com/en-us/azure/azure-cache-for-redis/)

## Object storage for HAR files

For `replicaCount > 1`, S3-compatible storage (`s3.enabled: true` and
`persistence.enabled: false`) is recommended. Store credentials in a Kubernetes Secret
referenced by `s3.existingSecret` (with keys matching `s3.existingSecretKeys`):

- **EKS**: Amazon S3 (`s3.endpoint: https://s3.<region>.amazonaws.com`, `s3.region`,
  `s3.bucket`).
- **GKE**: Google Cloud Storage via its S3-compatible XML API
  (`s3.endpoint: https://storage.googleapis.com`, `s3.region: auto`) using service
  account HMAC keys. This is untested with Mocklet; recent AWS SDK checksum defaults are
  known to break some GCS requests, so test uploads before relying on it.
- **AKS**: Azure Blob Storage is not S3-compatible. Use a single replica with a persistent
  disk PVC, multiple replicas with an Azure Files `ReadWriteMany` PVC, or an S3-compatible
  gateway.

See [HAR storage](storage.md) for bucket permissions and provider documentation links.

## Storage classes for `/data`

When `persistence.enabled: true`, leave `persistence.storageClass` empty to use the
cluster default or set an explicit StorageClass:

- **EKS**: EBS CSI (`ReadWriteOnce`) for 1 replica, or EFS CSI (`ReadWriteMany`) if
  running `replicaCount > 1` without S3. See
  [Amazon EKS storage](https://docs.aws.amazon.com/eks/latest/userguide/storage.html).
- **GKE**: Persistent Disk CSI (`ReadWriteOnce`) for 1 replica, or Filestore CSI
  (`ReadWriteMany`) without S3. See
  [GKE persistent volumes](https://cloud.google.com/kubernetes-engine/docs/concepts/persistent-volumes).
- **AKS**: Azure Disk CSI (`ReadWriteOnce`) for 1 replica, or Azure Files CSI
  (`ReadWriteMany`) without S3. See
  [AKS storage options](https://learn.microsoft.com/en-us/azure/aks/concepts-storage).

Set `persistence.accessModes: [ReadWriteMany]` when using a shared filesystem class with
`replicaCount > 1`, and enable `podDisruptionBudget.enabled: true` for multi-replica
deployments.

## `trustedProxies` and preserving client IPs

Set `trustedProxies` in `values.yaml` to the **pod CIDR of your Ingress controller** (the
network from which Ingress controller pods connect to Mocklet pods). Do not use
`0.0.0.0/0`.

When a cloud load balancer sits in front of `ingress-nginx`, Kubernetes `LoadBalancer`
Services default to `externalTrafficPolicy: Cluster`, which applies SNAT and hides the
real client IP behind a node IP. Preserve the client IP using one of two mechanisms:

1. **`externalTrafficPolicy: Local`** on the Ingress controller's `LoadBalancer` Service
   so traffic routes directly to local Ingress pods without SNAT. See
   [Kubernetes: Using Source IP](https://kubernetes.io/docs/tutorials/services/source-ip/)
   and your provider's load balancer docs
   ([AWS Load Balancer Controller](https://kubernetes-sigs.github.io/aws-load-balancer-controller/),
   [GKE LoadBalancer Services](https://cloud.google.com/kubernetes-engine/docs/concepts/service-load-balancer),
   [AKS Standard Load Balancer](https://learn.microsoft.com/en-us/azure/aks/load-balancer-standard)).
2. **PROXY protocol** enabled on both the cloud load balancer and `ingress-nginx`. See
   [ingress-nginx PROXY protocol](https://kubernetes.github.io/ingress-nginx/user-guide/miscellaneous/#proxy-protocol).

If client IPs are not preserved, Mocklet sees the load balancer or node IP for every
request, causing shared IP rate limits on registration, password reset and setup.
