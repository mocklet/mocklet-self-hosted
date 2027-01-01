# Install Mocklet on a VM with Docker Compose

This setup runs one Mocklet server with the web UI, API and mock runtime on one port.
MySQL 8.4 stores the application database. The `mocklet_data` volume holds HAR files.
Choose the bundled Caddy proxy below or [use your own reverse proxy](reverse-proxy.md).

## Prepare the VM

- Install [Docker Engine](https://docs.docker.com/engine/install/) 24+ with the Compose v2.20.2+
  plugin, OpenSSL, Git and curl. Check `docker compose version` and `docker info`.
- Pick a public hostname such as `mocklet.example.com`. Create A records for
  `mocklet.example.com` and `*.mocklet.example.com` pointing to the VM. Add matching
  AAAA records only if the proxy is reachable over IPv6.
- Allow inbound TCP 80 and 443 to the proxy and UDP 443 for HTTP/3 with Caddy.
  Restrict SSH to administrators. Block external
  access to 8080, 3306 and 6379. On Engine versions before 28, also isolate the VM from
  untrusted peers on the same LAN because of [Docker's localhost publishing limitation](https://docs.docker.com/engine/network/port-publishing/).
- For Caddy, allow outbound access to the registries, Go modules, your DNS provider and
  the ACME certificate authority. Create a [Cloudflare token](https://github.com/caddy-dns/cloudflare#configuration)
  with Zone Read and DNS Edit limited to the relevant zones. Use DNS-only records for
  this example. Caddy uses DNS-01 to issue and renew wildcard certificates.

The main host, `api.mocklet.example.com` and `app.mocklet.example.com` serve the API and
web UI. Other single labels route to mocks. For a separate mock suffix, set
`MOCKLET_MOCK_DOMAIN` and point its wildcard at the VM. The bundled Caddyfile covers
the main host and the mock wildcard. Add DNS and Caddy site names for `api.` and `app.`
if you need those aliases outside the wildcard.

## Configure and start

The server image is `mocklet/mocklet` on Docker Hub (mirror: `ghcr.io/mocklet/mocklet`).
Use the deployment files and image tag from the same release.

```sh
git clone --branch v1.10.1 https://gitlab.com/keystr0ke/mocklet-self-hosted.git
cd mocklet-self-hosted/compose
./scripts/init-env.sh
```

Run the rest of the commands from `compose/`. **Omit `--profile caddy` when you use
your own proxy** and skip commands that target Caddy itself. This also applies to
restore, upgrade and uninstall.

The script creates a private `.env`,
generates the signing key, encryption key and two database passwords, and preserves
existing values on reruns. Keep an encrypted backup of this file.

Edit `.env`. Set `MOCKLET_DOMAIN` to your hostname and `CADDY_DNS_TOKEN` to your DNS
token. `MOCKLET_IMAGE` and `MOCKLET_VERSION` already point at the image of the release
you cloned; change `MOCKLET_IMAGE` only to pull from your own mirror.
Check that `MOCKLET_SUBNET` is free on the VM. If you change it,
move both `MOCKLET_IP_RANGE` and `MOCKLET_CADDY_IP` into the new subnet. Keep Caddy's
address outside the automatic range. For a provider other than Cloudflare, see
[Caddy settings](configuration.md#caddy).

```sh
docker compose --profile caddy up -d
docker compose --profile caddy ps
docker compose logs mocklet | grep -i "setup token"
```

The first start builds Caddy, initializes MySQL and runs migrations automatically.
Caddy connects to `mocklet:8080` on the Compose network. By default, Mocklet trusts
forwarded headers only from Caddy's fixed IP. The `127.0.0.1:8080` binding stays
available for host proxies with either profile. With Caddy, requests through that
binding cannot supply trusted headers. For a [host proxy](reverse-proxy.md), set
`MOCKLET_TRUSTED_PROXIES` to its source address, usually the bridge gateway.

Wait for the certificate to be issued and keep the token private. Open
`https://mocklet.example.com/setup` using your hostname, enter the token and create
the first administrator. Choose email delivery, sign-up, Google sign-in and telemetry
settings in the wizard or later in **Administration**. To provision an administrator
without the wizard, see [configuration](configuration.md#first-administrator).

Verify the API with your own hostname. After setup, the last response should have
`setup_required` set to `false`.

```sh
curl -fsS https://mocklet.example.com/health
curl -fsS https://mocklet.example.com/api/v1/version
curl -fsS https://mocklet.example.com/api/v1/auth/setup/status
```

## Connect clients

Use the public API origin without a trailing `/api/v1`.

- Pass `--api-base-url https://mocklet.example.com --auth-base-url https://mocklet.example.com`
  to the Mocklet CLI, set `MOCKLET_API_BASE_URL` and `MOCKLET_AUTH_BASE_URL`, or put
  `api_base_url` and `auth_base_url` in a CLI profile (see
  [Move templates from Mocklet Cloud](migrate-from-cloud.md)).
- For AI clients, turn on the [remote MCP server](mcp.md) and give clients the URL
  `https://mocklet.example.com/mcp`: they sign in with OAuth, nothing to install. The
  local stdio MCP server still works without it: set
  `MOCKLET_API_URL=https://mocklet.example.com` and a service token in its environment
  and restart it.
- In the browser extension's settings, set the API address to `https://mocklet.example.com`.

## Optional Redis

One replica keeps sequence counters and OAuth state in memory. Redis can share that
state between replicas. Multiple replicas also need shared HAR storage and separate
routing. This Compose file is for a single VM.

To use the included Redis, set `MOCKLET_REDIS=on`, keep `REDIS_ADDR=redis:6379`
and run `docker compose --profile caddy --profile redis up -d`. The profile starts
Redis and checks it with `redis-cli ping` before Mocklet starts. The setting tells
Mocklet to use it. Include `--profile redis` on subsequent `up`, `ps` and `down` commands.

## Optional remote MCP server

The `mcp` profile runs the [remote MCP server](mcp.md) for AI clients at
`https://<domain>/mcp`. Set `MOCKLET_MCP=on` in `.env` and add `--profile mcp` to `up`,
`ps`, `pull` and `down`:

```sh
docker compose --profile caddy --profile mcp up -d
```

It needs a Mocklet release with the OAuth server. `init-env.sh` generates
`MOCKLET_MCP_INTERNAL_TOKEN` and `MCP_UPLOAD_HMAC_KEY`; run it again after upgrading from
an older release to add them. On upgrade, also pull the MCP image:
`docker compose --profile mcp pull mcp`.

## Metrics

Set `MOCKLET_METRICS_ADDR=:9090` in `.env` and run `docker compose up -d` to serve
Prometheus metrics on port 9090 inside the Compose network. The port is not published
and the server answers only loopback and private-network addresses: attach Prometheus
to the `mocklet_default` network and scrape `mocklet:9090`.

## Back up

Pause Mocklet so the [MySQL dump](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html)
and the HAR archive reflect the same point in time. This causes a short outage.
Choose a new private directory outside the checkout for each backup.

```sh
backup="$HOME/mocklet-$(date -u +%Y%m%dT%H%M%SZ)"
(
  set -eu
  umask 077
  mkdir "$backup"
  cp .env "$backup/.env"
  docker compose stop mocklet
  trap 'docker compose start mocklet' EXIT
  docker compose exec -T mysql sh -c '
    MYSQL_PWD="$MYSQL_PASSWORD" mysqldump -u "$MYSQL_USER" --single-transaction \
      --no-tablespaces --set-gtid-purged=OFF "$MYSQL_DATABASE"
  ' > "$backup/mysql.sql"
  docker compose run --rm --no-deps -T --entrypoint tar mocklet -C /data -czf - . \
    > "$backup/data.tar.gz"
)
```

Check that the commands succeeded, verify the archive with `tar -tzf "$backup/data.tar.gz"`
and test a restore. Encrypt the backup and store it off the VM. Include the release
version and any custom proxy configuration. Without the original `MOCKLET_SECRET_KEY`,
saved credentials must be entered again.

## Restore

Use a fresh VM or an empty Compose project with the original release and **empty volumes**.
Copy the decrypted backup to a private directory. Set `backup` to that directory.
Restore the database and files before starting Mocklet. The server image runs the
archive tool as UID 1000, the owner of `/data`. On the final `up` command, omit
`--profile caddy` when you use your own proxy and add `--profile redis` if you use Redis.

```sh
(
  set -eu
  umask 077
  cp "$backup/.env" .env
  chmod 600 .env
  docker compose up -d --wait mysql
  docker compose exec -T mysql sh -c '
    MYSQL_PWD="$MYSQL_PASSWORD" mysql -u "$MYSQL_USER" "$MYSQL_DATABASE"
  ' < "$backup/mysql.sql"
  docker compose run --rm --no-deps -T --entrypoint tar mocklet -C /data -xzf - \
    < "$backup/data.tar.gz"
  docker compose --profile caddy up -d
)
```

Check `/health`, sign in and open a saved HAR. Caddy can issue fresh certificates
with the restored DNS token.

## Upgrade

[Back up](#back-up) first. Read the release notes, update the deployment files and
`MOCKLET_VERSION` in `.env`, and compare new options in `.env.example`. Keep your keys.

If the network's subnet or automatic IP range changes, run
`docker compose --profile caddy down` with your active profiles before restarting
to recreate the network. Leave off `-v` to preserve the data volumes.

Pull Redis only if you use the bundled service. In that case also add `--profile redis`
to `up` and `ps`. With your own proxy, skip the Caddy build and omit `--profile caddy`.

```sh
docker compose pull mysql mocklet
docker compose --profile redis pull redis      # only with bundled Redis
docker compose --profile mcp pull mcp          # only with the remote MCP server
docker compose --profile caddy build --pull caddy
docker compose --profile caddy up -d
docker compose --profile caddy ps
```

Mocklet applies pending migrations at startup. Check `/health` and the `version` field
of `/api/v1/version`. To roll back a schema change, restore the pre-upgrade backup
with the previous release.

## Uninstall

Run `docker compose --profile caddy --profile redis --profile mcp down` to remove containers and
networks while retaining named volumes. **Adding `-v` permanently deletes the database,
HAR files and Caddy state.** After verifying a backup, use that option if you intend
to erase the installation. Revoke the DNS token and securely remove `.env` when done.

## Troubleshooting

| Symptom | Check |
|---|---|
| MySQL stays unhealthy | Inspect `docker compose logs mysql` (disk space, a corrupted volume, a port or memory limit). |
| Mocklet fails to start | Check `docker compose logs mocklet` for migration, key or database access errors. Changing `MYSQL_PASSWORD` in `.env` does not update an initialized database: restore the original value. Check for subnet overlaps and port conflicts. |
| Certificate errors | Check both DNS records and `docker compose --profile caddy logs caddy`. Verify token permissions and DNS propagation. |
| Mocks return 404 | Verify the wildcard, one-label hostname and original `Host` header. The API and app aliases take priority. |
| No setup token | Check `/api/v1/auth/setup/status`. Setup closes once an administrator exists. While pending, `docker compose restart mocklet` logs the generated token again. If you set `MOCKLET_SETUP_TOKEN`, use that value directly. |
| HAR storage unavailable | Check that `/data` is mounted and writable by UID 1000, especially after restoring files. |
| `/mcp` returns 404 or 502 | 404: `MOCKLET_MCP` is not `on`, so Caddy sends the path to Mocklet. 502: the `mcp` profile is not running. See [Remote MCP server](mcp.md). |

Redact credentials, tokens and private data before sharing logs. Rendered Compose
configuration can also contain secrets. Use `docker compose config --quiet` to validate it.
