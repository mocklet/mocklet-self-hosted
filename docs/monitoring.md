# Monitoring and logs

Mocklet exposes health endpoints, an optional private Prometheus `/metrics` listener and
structured JSON logs on stdout.

## Health endpoints

No authentication is required for health endpoints:

| Endpoint | What it checks | Typical use |
|---|---|---|
| `GET /health` | Management service, MySQL connectivity, and Redis connectivity when `MOCKLET_REDIS=on` (bounded by `HEALTH_CHECK_TIMEOUT`, default `1s`). | Readiness probes, load balancer health checks and uptime checks. |
| `GET /auth/health` | Auth role health. | Auth-specific checks. |

Avoid restarting containers immediately when `/health` fails during a database blip. The
Helm chart uses a TCP liveness probe on port `8080` and `/health` for the readiness probe,
so a MySQL or Redis outage removes pods from rotation without triggering a restart loop.

## Prometheus metrics

In `--role=all`, the public router on `:8080` returns `404` for `/metrics`. To expose
metrics, set `MOCKLET_METRICS_ADDR` (for example `:9090`). Mocklet starts a separate HTTP
listener that serves only `/metrics` for all roles (`management`, `runtime` and `auth`)
from a single Prometheus registry. A loopback address such as `127.0.0.1:9090` is
reachable only from inside the container, so use it only with a sidecar or a
host-network agent.

> **Keep `/metrics` private.** The metrics listener has no authentication and answers
> only loopback and private-network callers. Publish it only on a private management or
> monitoring network, never on a public interface or Ingress.

How to enable it per deployment method:

- **Docker Compose**: set `MOCKLET_METRICS_ADDR=:9090` in `.env` and attach your
  Prometheus container to the Compose network. See [Compose metrics](compose.md#metrics).
- **Kubernetes (Helm)**: set `metrics.enabled: true` (port `metrics.port`, default
  `9090`). The chart adds a `metrics` port to the Service, and
  `metrics.serviceMonitor.enabled: true` creates a ServiceMonitor for the Prometheus
  Operator. With `networkPolicy.enabled: true`, restrict scrapers with
  `networkPolicy.metricsFrom`. See the [chart README](../charts/mocklet/README.md#monitoring).
- **Nomad**: set `metrics = true` in `mocklet.vars.hcl`. The job registers the service
  `<service_name>-metrics` with the tag `prometheus`. Do not set `MOCKLET_METRICS_ADDR`
  through the `env` map: the port is mapped only with `metrics = true`. See
  [Nomad metrics](nomad.md#metrics).

Example Prometheus scrape configuration:

```yaml
scrape_configs:
  - job_name: mocklet
    metrics_path: /metrics
    scrape_interval: 30s
    static_configs:
      - targets:
          - 10.0.0.20:9090
```

## Key metrics

| Metric | Meaning |
|---|---|
| `harmockery_db_rows` | Current row count per table collected by the inventory worker (`DB_INVENTORY_METRICS_INTERVAL`, default `5m`). |
| `harmockery_mock_relations_cleanup_backlog` | Expired or deleted mocks waiting for related rows and Redis keys to be purged. |
| `harmockery_mock_relations_cleanup_runs_total` | Total executions of the mock relations cleanup worker (`MOCK_RELATIONS_CLEANUP_INTERVAL`, default `1h`). |
| `harmockery_mock_relations_cleanup_duration_seconds` | Duration of mock relations cleanup runs. |
| `harmockery_mock_relations_cleanup_mocks_total` | Total mocks purged by the cleanup worker. |
| `harmockery_mock_relations_cleanup_rows_deleted_total` | Total related database rows deleted by the cleanup worker. |
| `harmockery_mock_relations_cleanup_last_success_timestamp_seconds` | Unix timestamp of the last successful cleanup run. |
| `harmockery_db_inventory_collect_runs_total` | Total executions of the DB inventory collector. |
| `harmockery_db_inventory_collect_duration_seconds` | Duration of DB inventory collection runs. |
| `harmockery_db_inventory_last_success_timestamp_seconds` | Unix timestamp of the last successful DB inventory collection. |
| `harmockery_leader_is_leader{lock}` | `1` while this replica holds worker leadership (`mocklet:management-workers`, `mocklet:auth-workers`), `0` otherwise. |
| `harmockery_leader_transitions_total{lock,event}` | Counter of leadership events (`acquired`, `lost`, `released`). |
| `harmockery_audit_write_failures_total` | Audit events that could not be stored in MySQL. Any increase means gaps in the audit table. |
| `mocklet_contract_events_total{event}` | Events of API contracts: `created`, `proposed`, `approved` and `commented`. |
| `mocklet_contract_mocks_total{caller,result}` | Attempts to start a mock from a contract. |
| `mocklet_contract_violations_total{validation}` | Requests that broke the contract of their mock, for strict and lenient mocks. |
| `mocklet_defect_events_total{event}` | Events of defects: `created`, a new state (`draft`, `invited`, `password`, `public`), `recording_downloaded`, `reported` and `hidden_by_admin`. |
| `mocklet_defect_mocks_total{result}` | Attempts to start a mock of a defect on the server. |
| `mocklet_defect_unlocks_total{result}` | Attempts to open a defect with its password. |
| `mocklet_defect_upstream_checks_total{result}` | Questions to GitHub about the fixes of defects: `ok`, or why one failed. |
| `mocklet_defect_upstream_auth_failed_total` | Times GitHub refused `GITHUB_API_TOKEN`. Alert when it grows: the token expired or was revoked. |
| `mocklet_defect_upstream_rate_limit_remaining{api}` | Requests that GitHub still allows in this hour. |
| `harmockery_db_query_duration_seconds{op,table}` | MySQL round-trip time across management, runtime and auth (`op`: `read`, `write`, `prepare`, `begin`, `commit`, `rollback`; `table`: first table named in the statement). |

A `read` lasts until its rows are closed (including result transfer). Since 1.11.0 a statement
with parameters takes one round trip, so `prepare` stays near zero: only a value too large for one
packet still uses it. With `interpolateParams=false` in the connection string every such statement
runs as `prepare` followed by `read` or `write`, as in earlier versions. For example, mean MySQL
write duration per table over 5 minutes:

```promql
sum by (table) (rate(harmockery_db_query_duration_seconds_sum{op="write"}[5m]))
  / sum by (table) (rate(harmockery_db_query_duration_seconds_count{op="write"}[5m]))
```

## Suggested alerts

Start with these four alerts and adjust thresholds after observing normal traffic:

- **Health check failing**: `/health` fails for more than 1–2 minutes (or Prometheus `up{job="mocklet"} == 0`). Indicates Mocklet, MySQL or Redis is down or unreachable.
- **Leader flapping**: `sum by (lock) (increase(harmockery_leader_transitions_total{event="lost"}[15m])) > 2`. Indicates unstable MySQL connections or an unsupported multi-primary/Galera MySQL topology where `GET_LOCK` is not shared.
- **Cleanup worker stale**: `time() - max(harmockery_mock_relations_cleanup_last_success_timestamp_seconds) > 7200` (more than twice the default `1h` `MOCK_RELATIONS_CLEANUP_INTERVAL`). Use `max(...)` across replicas because only the elected leader runs cleanup.
- **Elevated DB query latency**: mean write or read latency from `harmockery_db_query_duration_seconds` sustained above your baseline (for example > `0.25s` over 5–10 minutes), which points to MySQL saturation, lock contention or disk I/O bottlenecks.
- **Audit write failures**: `increase(harmockery_audit_write_failures_total[15m]) > 0`.

## Logs

Mocklet writes structured JSON logs to standard error; standard output carries only audit
events when `MOCKLET_AUDIT_STDOUT=true` (see [Audit log](audit-log.md)). Collect them with your platform's
log driver (Docker `json-file` with rotation is configured in `compose/docker-compose.yml`).

- **Setup token**: while first-run setup is pending and `MOCKLET_SETUP_TOKEN` is unset,
  Mocklet logs `Mocklet setup is pending: open … and enter this setup token` at warn level
  on every start. Restrict log access until setup is complete.
- **Telemetry payloads**: when optional telemetry is enabled, Mocklet logs each sent
  payload (`telemetry ping sent`), which includes the random `instance_id`. Treat the
  instance ID as private and never share it in public issues or logs. See
  [Telemetry and update checks](telemetry.md).
- Always redact tokens, passwords, connection strings and instance IDs before sharing logs.

## Remote MCP server

The [remote MCP server](mcp.md) answers `GET /healthz` and serves Prometheus metrics at
`/metrics` on its own port `8087`; the proxy routes only the MCP paths, so neither is
public, and `/metrics` refuses requests that carry `X-Real-IP` or `X-Forwarded-For`
(that is, requests through a proxy). Set `MCP_METRICS_LISTEN` (for example `:9091`) to
serve metrics on a separate port instead. The Helm chart scrapes port `8087` with
`mcp.metrics.serviceMonitor.enabled: true`; in Compose, attach Prometheus to the
`mocklet_default` network and scrape `mcp:8087`.

| Metric | Meaning |
|---|---|
| `mocklet_mcp_requests_total{method,tool,result}` | MCP requests and tool calls by result. |
| `mocklet_mcp_tool_duration_seconds{tool}` | Tool call duration. |
| `mocklet_mcp_auth_failures_total{reason}` | Rejected tokens (missing, expired, revoked, wrong audience). |
| `mocklet_mcp_upstream_errors_total{status}` | Errors from the Mocklet API. |
| `mocklet_mcp_uploads_total{source,result}`, `mocklet_mcp_uploads_bytes` | HAR uploads. |
| `mocklet_mcp_inflight` | Requests in progress. |
| `mocklet_mcp_rate_limited_total` | Requests refused with `429`. |
| `mocklet_mcp_clients_total{client_name}` | Sessions by client name. |

The OAuth server in Mocklet adds `mocklet_oauth_tokens_issued_total{grant,client_kind}`,
`mocklet_oauth_errors_total{endpoint,error}` and `mocklet_oauth_cimd_fetch_seconds` to the
server metrics.

Suggested alerts: the MCP server down for more than 2 minutes; more than 5% of MCP
requests failing over 10 minutes; p95 tool duration above 20 seconds; p95 of
`/oauth/token` above 2 seconds (clients give up after 10); a burst of
`mocklet_mcp_auth_failures_total` or of `oauth.token.reuse_detected` audit events.
