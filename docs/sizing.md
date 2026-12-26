# Sizing and performance

All numbers in this guide are **starting points**. Measure actual CPU, memory, disk and
database latency with [monitoring](monitoring.md) and adjust to match your workload.

## Starting points

For a single-replica installation running `mocklet-server serve --role=all`:

| Component | Starting point | Notes |
|---|---|---|
| Mocklet (`--role=all`) | 1 vCPU, 1 GiB RAM | Serves the web UI, auth, management API and mock runtime in one process. |
| MySQL 8.4 | 1 vCPU, 1–2 GiB RAM | Give MySQL fast local or SSD-backed storage and room for database growth and binary logs. |
| HAR storage (`/data` or S3) | 5 GiB+ starting volume | Single HAR uploads can be up to 110 MiB; see [HAR storage](storage.md#sizing-the-volume). |
| Redis 7+ (optional) | 256–512 MiB RAM | Not needed for a single replica; required when running 2+ replicas. |
| MCP server (optional) | 0.2 vCPU, 128–256 MiB RAM | Stateless; uploads in memory or `emptyDir` add up to `MCP_MAX_HAR_BYTES` per pending upload. See [Remote MCP server](mcp.md). |

Per install method:

- **Docker Compose**: a VM with 2 vCPU and 4 GiB RAM is a reasonable starting point for
  Mocklet, MySQL 8.4, the bundled Caddy proxy and operating system overhead.
- **Kubernetes (Helm)**: `values.yaml` leaves `resources` unset by default. Set requests
  and limits in your values file based on your cluster's capacity (for example, starting
  with `requests` around `250m`–`500m` CPU / `256Mi`–`512Mi` memory and limits up to
  `1` CPU / `1Gi` memory), and provision external MySQL 8.4 with 1–2 GiB RAM.
- **Nomad**: `nomad/mocklet.nomad.hcl` defaults to `cpu = 500` (MHz) and `memory = 512`
  (MB), and `nomad/mysql.nomad.hcl` defaults to `memory = 1024` (MB). Raise `cpu` and
  `memory` in `mocklet.vars.hcl` toward 1 vCPU and 1 GiB RAM as traffic grows.

## Memory for large recordings

Mocklet limits how much memory and temporary disk space uploads, exports and request bodies take
at one time. Requests above the limits wait for a short time and then get `429` with `Retry-After`;
a single document that is too complex gets `413`.

The limits are fixed: together they suit a server (`--role=all`) with about 4 GiB of memory, and they do not
shrink with the memory limit of the container. The starting points above are enough for ordinary recordings of a few
MiB. If people upload recordings of tens of MiB, or several at one time:

- give Mocklet 4 GiB of memory, and set `GOMEMLIMIT` to about 80% of that (for example `3200MiB`), so
  that memory is reclaimed before the container reaches its limit. Set it in `.env` for Compose, in `extraEnv` for
  Helm and in `env` for Nomad. A VM for the whole Compose stack then needs 6–8 GiB;
- leave up to 4 GiB of free space for temporary files in `/tmp` of the container (an `emptyDir` in the Helm chart).

A [hybrid runner](hybrid-runner.md) receives no uploads, but keeps all mocks of its workspace in memory,
with their recorded responses. Start with 512 MiB for a small workspace, and add the size of its recordings.

## When to scale out

A single replica with `MOCKLET_REDIS=off` and local disk `/data` is enough for small
teams, with these limits:

- In-memory sequence counters reset on restart, expire after 24 hours idle, and evict
  least-recently-used entries above 100,000 concurrent sequences. Pending OAuth login
  states are also lost on restart.
- One mock tracks up to 1,000 client sessions (`X-Mocklet-Session`) with a request in the last
  hour; with Redis the limit is 10,000. Above it, new sessions share the sequence of the mock, and
  mocks with the matching rule `after` answer them with `429 too_many_sessions`.
- Restarts, upgrades or host maintenance briefly interrupt traffic.

Move to 2 or more replicas when you need zero-downtime rolling upgrades, high availability
or higher mock request throughput. Running more than one replica requires **both**:

1. **Redis** (`MOCKLET_REDIS=on` and `REDIS_ADDR`) to share sequence counters and OAuth
   state across replicas.
2. **Shared HAR storage**: S3-compatible object storage (recommended) or a `ReadWriteMany`
   PVC on Kubernetes.

Background workers coordinate across replicas via MySQL `GET_LOCK`
(`MOCKLET_LEADER_ELECTION=true`, on by default). `GET_LOCK` is scoped to one MySQL server
instance and is not shared across Galera or multi-primary clusters. On Kubernetes, also
enable `podDisruptionBudget.enabled: true` when running 2+ replicas.

## MySQL connection pool

Tune MySQL connection pooling with these environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `DB_MAX_OPEN_CONNS` | `25` | Maximum open MySQL connections per role. |
| `DB_MAX_IDLE_CONNS` | `25` | Maximum idle MySQL connections per role. |
| `DB_CONN_MAX_LIFETIME` | `5m` | Maximum lifetime of a pooled connection. |

In `--role=all`, the three internal roles (`management`, `runtime`, `auth`) each open
their own connection pool. Make sure MySQL's `max_connections` comfortably exceeds:

```text
3 × replicas × DB_MAX_OPEN_CONNS + headroom (migrations, backups, admin sessions)
```

For example, 2 replicas with the default `DB_MAX_OPEN_CONNS=25` can open up to 150
connections; either raise MySQL `max_connections` or lower `DB_MAX_OPEN_CONNS` per role
based on actual usage.

## Request body limit (HAR uploads)

Mocklet accepts HAR uploads up to **110 MiB**. Your reverse proxy or Ingress controller
must allow request bodies of at least 110 MiB, otherwise uploads fail with HTTP `413`:

- **nginx**: `client_max_body_size 110m;`
- **ingress-nginx (Kubernetes)**: annotation `nginx.ingress.kubernetes.io/proxy-body-size: "110m"`
- **Traefik**: no body size limit by default.
- **Caddy**: no body size limit by default.

## Timeouts and runtime concurrency

| Variable | Default | Purpose |
|---|---|---|
| `HTTP_SERVER_READ_TIMEOUT` | `5s` | Maximum time to read the entire request. |
| `HTTP_SERVER_READ_HEADER_TIMEOUT` | `2s` | Maximum time to read request headers. |
| `HTTP_SERVER_WRITE_TIMEOUT` | `10s` | Maximum time to write a response. |
| `HTTP_SERVER_IDLE_TIMEOUT` | `120s` | Maximum idle keep-alive duration. |
| `HEALTH_CHECK_TIMEOUT` | `1s` | Timeout for MySQL and Redis checks inside `/health`. |
| `LATENCY_MS_CAP` | Derived from `HTTP_SERVER_WRITE_TIMEOUT` | Maximum emulated response delay in runtime (ms). |
| `RUNTIME_MAX_DELAYED_INFLIGHT` | `256` | Maximum concurrent mock requests waiting on emulated delay. |

Large HAR uploads and mock creation requests can take longer than the 10-second default
`HTTP_SERVER_WRITE_TIMEOUT`. If large uploads or spawns time out, raise
`HTTP_SERVER_WRITE_TIMEOUT` (for example to `60s`) and ensure your reverse proxy's read
and upstream timeouts are at least as high (the Nomad Traefik example uses
`respondingTimeouts.readTimeout=120s`).

## Remote MCP server

The [remote MCP server](mcp.md) is stateless and light: start with `cpu = 200`,
`memory = 256` in Nomad (the job defaults), Helm `mcp.resources` requests of `50m` CPU and
`64Mi` memory with a `256Mi` limit, and no change in Compose. Add replicas for
availability, not load; more than one needs Redis and S3 uploads.

Tool calls take up to 55 seconds and responses can be event streams, so the proxy in
front of `/mcp` needs:

- read and send timeouts of at least **300 seconds** (ingress-nginx:
  `proxy-read-timeout`/`proxy-send-timeout: "300"`, set by the chart's
  `mcp.ingress.annotations`);
- response buffering off (`proxy-buffering: "off"` in ingress-nginx, `proxy_buffering off`
  in nginx; Caddy and Traefik stream by default);
- a body limit above `MCP_MAX_HAR_BYTES` plus a third for base64 (`16m` for the default).
