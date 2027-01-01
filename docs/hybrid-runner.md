# Hybrid runner

The hybrid runner serves the mocks of one Mocklet Cloud workspace inside your
network. You keep recording, editing and sharing mocks in Mocklet Cloud; tests,
CI jobs and services call the runner, which answers locally.

Use it when calls to mocks must stay inside your network, when CI must not
depend on internet access to Mocklet Cloud, or when latency to the cloud
matters. If nothing may leave your network at all, install
[self-hosted Mocklet](../README.md) instead.

## How it works

- The runner signs in with a **runner token** (`mrt_...`). The token is
  read-only and belongs to one workspace.
- Every sync interval (30 seconds by default) the runner asks the cloud which
  mocks of the workspace are active and downloads the ones that are new or
  changed. Mocks keep their IDs, so a mock URL differs only in its host.
- Requests to mocks are answered by the runner. **Nothing about these requests
  is sent to the cloud**: no logs, no statistics, no request bodies. The cloud
  only sees the sync requests (with the runner version in `User-Agent`).
- A copy of the synced mocks is kept on disk, so a restarted runner serves
  before the cloud answers, and keeps serving while the cloud is unreachable.
- When the token expires, the runner stops serving at that moment, even
  without the cloud. When the token is revoked or rejected, the runner stops
  serving and deletes its local copy at its next sync, normally within one
  sync interval. A runner that cannot reach the cloud keeps serving its copy
  until the token expires, so give tokens an expiry where that matters.

The runner is the regular `mocklet/mocklet` image (or its mirror `ghcr.io/mocklet/mocklet`) with
`MOCKLET_RUNTIME_SOURCE=cloud`; it needs no database, Redis or license key and
sends no telemetry.

### Differences from mocks in the cloud

- Response sequences are counted by each runner separately, and separately
  from the cloud.
- The rule `after` sees only the requests that the same runner answered. With several replicas, send
  all requests of a session to one of them.
- Mocks with the matching rules `match_on` or `after` need a runner 1.5.1 or later, mocks with `when`
  1.6.0 or later, and mocks with `query` or from an API contract 1.7.0 or later. An older one refuses
  them and keeps serving its other mocks.
- Mocks from an API contract are always lenient: a request that breaks the contract gets the usual answer
  instead of `422`, and the differences are not counted.
- Request logs, unmatched-request diagnostics and statistics are not recorded.
- Replay requests from the browser extension are not served by a runner.
- Mocks are read-only: create, change and delete them in Mocklet Cloud.

## Create a runner token

In Mocklet, select the workspace, open **Settings → Runners**, name the runner (for example
`ci` or `staging`), choose when the token expires and select **Create runner
token**. Owners and editors can create and revoke runner tokens. Prefer an
expiry over "never" for runners that may lose access to the cloud.

The token is shown **once**, together with a ready `docker run` command. Store it
as a secret, like any other credential. Revoking it in the same place stops
every runner that uses it at its next sync.

## Run with Docker

```sh
docker run -d --name mocklet-runner --restart unless-stopped -p 8081:8081 \
  -e MOCKLET_RUNTIME_SOURCE=cloud \
  -e MOCKLET_RUNNER_TOKEN=mrt_... \
  -e MOCKLET_RUNNER_PATH_ROUTING=on \
  -v mocklet-runner:/data \
  mocklet/mocklet:1.10.0 serve --role=runtime
```

To keep the token out of `docker inspect` and your shell history, mount it as
a file and set `MOCKLET_RUNNER_TOKEN_FILE` instead of `MOCKLET_RUNNER_TOKEN`
(set only one of the two).

## Run with Docker Compose

[`compose/runner/`](../compose/runner/) holds a Compose file for the runner
alone:

```sh
cd compose/runner
cp .env.example .env
# Set MOCKLET_RUNNER_TOKEN in .env, then:
docker compose up -d
curl http://localhost:8081/_mocklet/runner/status
```

The runner is published on `127.0.0.1:8081`. Set `MOCKLET_RUNNER_BIND=0.0.0.0`
in `.env` to reach it from other machines, or put it behind your own proxy.

## Run on Kubernetes

The [`mocklet-runner` chart](../charts/mocklet-runner/README.md) deploys the
runner with the token in a Secret:

```sh
kubectl -n mocks create secret generic mocklet-runner-token --from-literal=token=mrt_...
helm install mocklet-runner oci://registry.gitlab.com/keystr0ke/mocklet-self-hosted/charts/mocklet-runner --version 1.10.0 -n mocks \
  --set runner.existingSecret=mocklet-runner-token
```

Inside the cluster, mocks are then reachable at
`http://mocklet-runner.mocks.svc/_m/<mock_id>/<path>`. Pods read the token at
startup: after changing the Secret, run
`kubectl -n mocks rollout restart deployment/mocklet-runner`.

## Call a mock

A mock that Mocklet Cloud serves at `https://<mock_id>.<mock domain>/v1/users` is
served by the runner in either of two ways:

| Routing | URL | Needs |
| --- | --- | --- |
| Path | `http://runner-host:8081/_m/<mock_id>/v1/users` | `MOCKLET_RUNNER_PATH_ROUTING=on` |
| Host | `http://<mock_id>.mocks.example.com/v1/users` | a wildcard DNS record (and certificate) pointing at the runner |

Host routing is always on: the first label of the `Host` header is the mock ID.
With path routing on, recorded paths that themselves start with `/_m/` can only
be reached through host routing.

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `MOCKLET_RUNTIME_SOURCE` | `database` | `cloud` turns the runtime into a runner. Only with `serve --role=runtime`. |
| `MOCKLET_RUNNER_TOKEN` | — | Runner token. Set this or `MOCKLET_RUNNER_TOKEN_FILE`. |
| `MOCKLET_RUNNER_TOKEN_FILE` | — | File with the runner token. |
| `MOCKLET_CLOUD_URL` | `https://api.mocklet.io` | Mocklet API base URL. Must be `https://` unless `MOCKLET_RUNNER_ALLOW_INSECURE_HTTP=true` (local testing only). |
| `MOCKLET_RUNNER_SYNC_INTERVAL` | `30s` | Time between syncs, at least `5s`. |
| `MOCKLET_RUNNER_CACHE_DIR` | `/data/runner-cache` | Disk cache; `off` disables it. |
| `MOCKLET_RUNNER_PATH_ROUTING` | `off` | `on` also serves mocks at `/_m/<mock_id>/...`. |

The runner listens on port `8081`.

## Health and status

| Endpoint | Description |
| --- | --- |
| `GET /health` | `200` while serving (also from a stale cache), `503` while starting or after the token was rejected. Use it as the readiness check. |
| `GET /_mocklet/runner/status` | State (`starting`, `serving`, `stale`, `stopped`), workspace, number of mocks, last sync, last error and version. Never shows the token. |
| `POST /_mocklet/runner/mocks/<mock_id>/restart` | Resets the mock's response sequences on this runner. Requests from a browser (with an `Origin` header) are refused. |
| `GET /metrics` | Prometheus metrics, answered to loopback and private-network clients. |

`stale` means the runner serves its last copy because it has not synced for
more than three intervals; check the network path to the cloud and
`last_error`. `stopped` means the token was revoked, expired or rejected: create
a new token and restart the runner with it.

`/health`, `/metrics` and paths under `/_mocklet/runner/` are reserved and
never served from a mock.

## Security notes

- The runner only reads: a leaked runner token exposes the workspace's active
  mocks (including recorded bodies), nothing else. Revoke it to cut access.
- The runner refuses `http://` cloud URLs (unless
  `MOCKLET_RUNNER_ALLOW_INSECURE_HTTP=true`) and never follows redirects, so the
  token is not sent in clear text or to another host.
- The disk cache holds the mocks' recorded responses. It is bound to the token
  and cloud URL and readable only by the runner user. The cache of a token is
  deleted when the cloud rejects that token; caches of earlier tokens stay on
  the volume after you switch tokens, so delete the volume when you retire a
  runner. Treat the volume like the mocks themselves.
- Expose the runner only to the clients that call the mocks. The status and
  restart endpoints are unauthenticated; a wildcard ingress or proxy that
  forwards every path to the runner exposes them too.
