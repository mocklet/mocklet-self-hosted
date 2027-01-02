# Install Mocklet on Nomad

The job files in [`nomad/`](../nomad/) run Mocklet on an existing
[Nomad](https://developer.hashicorp.com/nomad) cluster:

| File | Purpose |
|---|---|
| [`mocklet.nomad.hcl`](../nomad/mocklet.nomad.hcl) | Mocklet: a prestart task applies database migrations, then `mocklet-server serve --role=all` runs the web UI, API, sign-in and mocks. |
| [`mysql.nomad.hcl`](../nomad/mysql.nomad.hcl) | Example MySQL 8.4 on a host volume, for evaluation. |
| [`traefik.nomad.hcl`](../nomad/traefik.nomad.hcl) | Example Traefik v3 ingress with a wildcard certificate (ACME DNS-01). |
| [`mocklet.vars.hcl.example`](../nomad/mocklet.vars.hcl.example) | Variable file to copy and edit. |
| [`scripts/init-variables.sh`](../nomad/scripts/init-variables.sh) | Generates the secrets and stores them in Nomad Variables. |

Secrets live in [Nomad Variables](https://developer.hashicorp.com/nomad/docs/concepts/variables)
by default; Vault is optional ([see below](#use-vault-instead-of-nomad-variables)).
Mocklet registers a service in Nomad service discovery (or Consul) with Traefik
tags, so any proxy that reads the catalog can route to it.

## Requirements

- Nomad 1.7 or later with the Docker driver on the clients. The files are tested
  in CI with `nomad agent -dev`.
- MySQL 8.4: your own server with `max_allowed_packet` of at least 64 MiB, the default, or
  `mysql.nomad.hcl` for evaluation.
- DNS for `mocklet.example.com` and `*.mocklet.example.com` pointing at the ingress,
  and a certificate covering both names (the Traefik example obtains one).
- For more than one Mocklet allocation: Redis and S3-compatible storage for HAR files.

The server image is `mocklet/mocklet` on Docker Hub (mirror: `ghcr.io/mocklet/mocklet`).
Set `image` in your variable file to a pinned release tag.

## Prepare host volumes

Mocklet keeps HAR files in `/data` on a [host volume](https://developer.hashicorp.com/nomad/docs/configuration/client#host_volume-block)
named `mocklet-data` (skip it with `har_storage = "s3"`). The example MySQL and Traefik
jobs use `mocklet-mysql` and `traefik-acme`. On the client that will run them, create
the directories and register them in the client configuration of **exactly one
client**, then restart that client. Nomad then always places the job there; a volume
registered on several clients would let a rescheduled allocation start on an empty copy.

```sh
sudo install -d -m 0750 -o 1000 -g 1000 /opt/mocklet/data   # Mocklet runs as UID 1000
sudo install -d -m 0700 /opt/mocklet/mysql /opt/mocklet/traefik-acme
```

```hcl
client {
  host_volume "mocklet-data" {
    path = "/opt/mocklet/data"
  }
  host_volume "mocklet-mysql" {
    path = "/opt/mocklet/mysql"
  }
  host_volume "traefik-acme" {
    path = "/opt/mocklet/traefik-acme"
  }
}
```

On Nomad 1.10 or later you can create
[dynamic host volumes](https://developer.hashicorp.com/nomad/docs/other-specifications/volume/host)
with `nomad volume create` instead; give `mocklet-data` the `uid` and `gid` 1000.

## Create the secrets

The script generates `jwt_secret`, `secret_key` and `mysql_password` and stores them
in the variable `nomad/jobs/mocklet`, which only the `mocklet` job can read. With
`--with-mysql` it also creates `nomad/jobs/mocklet-mysql` for the example MySQL job.
It uses your usual `NOMAD_ADDR`, `NOMAD_TOKEN` and `NOMAD_NAMESPACE`, passes values on
standard input and never prints them:

```sh
./nomad/scripts/init-variables.sh --with-mysql
```

Back up the variable: without `secret_key`, credentials saved in Administration
cannot be decrypted. Add other secret settings as items in the same variable; every
item named like an upper-case environment variable (`A-Z`, `0-9`, `_`) is passed to
Mocklet as is and takes precedence over the job's own settings:

```sh
nomad var get -out=json nomad/jobs/mocklet > mocklet-var.json   # keep this file private
# edit Items, for example add "SMTP_PASSWORD" or "S3_SECRET_ACCESS_KEY"
nomad var put @mocklet-var.json && rm mocklet-var.json
```

Values may contain any characters. Lower-case items other than the three above are
ignored. When the variable changes, running allocations restart one by one, spread
over up to a minute.

## Configure and run

Copy the example variable file and set at least `domain`, `trusted_proxies` and `image`:

```sh
cp nomad/mocklet.vars.hcl.example mocklet.vars.hcl
```

`trusted_proxies` lists the addresses (CIDRs; use `/32` for one address) that Mocklet
accepts `X-Forwarded-For` and `X-Forwarded-Proto` from. Any host in the list can make
up client addresses, so keep it as narrow as possible. With the Traefik example pinned
to one client (`node_constraint`) on the host network, Docker presents connections from
that client as the Docker bridge gateway (usually `172.17.0.1/32`) and from other
clients as the Traefik client's address, so use
`"172.17.0.1/32,<traefik-client-ip>/32"`. Other containers on the same bridge reach
Mocklet through the same gateway, so keep untrusted workloads off these clients. Non-secret settings (email provider, sign-up,
telemetry) go in the `env` map; see [Configuration](configuration.md).

Start MySQL (if you use the example), then Mocklet, then the ingress:

```sh
nomad job run nomad/mysql.nomad.hcl
nomad job run -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl
nomad job status mocklet
```

Without `mysql_address`, Mocklet finds MySQL through the Nomad service
`mocklet-mysql`. The prestart task `migrate` waits up to 3 minutes for MySQL and
applies pending migrations; the `server` task starts after it succeeds. With
`service_provider = "consul"` both the service registration and the MySQL lookup
use Consul; pass the same `-var service_provider=consul` to `mysql.nomad.hcl`.

### Ingress

The Traefik example routes by the tags Mocklet registers and requests a wildcard
certificate through the DNS-01 challenge. It watches the Nomad catalog, so an
allocation that is stopping leaves the routing table within its 10-second
`shutdown_delay`. Store the DNS token (and, with Nomad ACLs, a token that can read jobs
and services in Mocklet's namespace) in its variable. Each `nomad var put` replaces the
whole variable, so write all items at once, from files only you can read:

```sh
nomad var put nomad/jobs/traefik dns_api_token=@cloudflare.token   # add nomad_token=@nomad.token with ACLs
nomad job run -var acme_email=ops@example.com -var node_constraint=<client-name> nomad/traefik.nomad.hcl
```

For another DNS provider, change `dns_provider` and the environment variable in its
template ([Traefik providers](https://doc.traefik.io/traefik/https/acme/#providers)).
To use your own proxy, set `traefik = false` and a static `http_port`, then follow
[Use an existing reverse proxy](reverse-proxy.md) with the client address as the
upstream.

### Create the administrator

Read the setup token from the server log and open `https://<domain>/setup`:

```sh
alloc=$(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{println .ID}}{{end}}{{end}}' mocklet | head -n 1)
nomad alloc logs -task server "$alloc" | grep -i "setup token"
```

Keep the token private. Connect the extension and CLI as described in
[Connect clients](compose.md#connect-clients).

## Scale out

More than one allocation needs Redis and S3. Set `count`, `redis_addr` and
`har_storage = "s3"` in the variable file, and add `S3_ENDPOINT`, `S3_BUCKET`,
`S3_REGION`, `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY` as items of the Nomad Variable.
The job fails to parse if `count` is above 1 without them. Background workers run on
one allocation at a time (MySQL `GET_LOCK`), and each allocation's `migrate` task
waits for the migration lock, so allocations start safely in parallel.

Health checks call `/health`, which also checks MySQL (and Redis). After a database
outage of more than about two minutes Nomad restarts the allocations; they come back
once the database is reachable.

## Remote MCP server

The optional [remote MCP server](mcp.md) runs as a second group, `mcp`, of the same job.
It needs a Mocklet release with the OAuth server and two items in the Nomad Variable,
`mcp_internal_token` and `mcp_upload_hmac_key`. `init-variables.sh` creates them for new
installations; for an existing one run:

```sh
./nomad/scripts/init-variables.sh --add-mcp
```

Then set `mcp_enabled = true` (and `mcp_image`, pinned like `image`) in the variable file
and run the job again. With it:

- the server task turns on the OAuth server (`MOCKLET_OAUTH=on`) and gets a dynamic
  port `internal` (container port `8090`) registered as `mocklet-internal` with
  `traefik.enable=false`. The MCP task finds it through service discovery. Keep the
  clients' dynamic port range closed to networks other than the Nomad clients;
- the MCP service `mocklet-mcp` carries a Traefik router for the MCP paths of `<domain>`
  with priority 10000, so it wins over the main router. The main router's certificate
  covers it. For another proxy, set `traefik = false` and route the paths in
  [Reverse proxy](reverse-proxy.md#remote-mcp-server) to the `mocklet-mcp` service;
- the MCP task calls the first registered address of the Mocklet service directly and
  sends `<domain>` as the `Host` header (`MOCKLET_API_HOST`): Mocklet answers the API
  only for its own host name. `mcp_api_url` overrides the URL. Mocklet then sees the MCP
  allocation's address as the client: add the Nomad clients' addresses (or the bridge
  network the MCP task uses) to `trusted_proxies` to keep the AI client's address in rate
  limits and the audit log;
- the MCP task's template restarts it, with up to 30 seconds of splay, when the Mocklet or
  `mocklet-internal` addresses change (for example after a server deployment). In-flight
  tool calls fail and AI clients retry them;
- `MCP_ALLOWED_ORIGINS` in `mcp_env` replaces the default browser origins: list
  `https://claude.ai,https://claude.com,https://chatgpt.com` along with your own.

Uploads are kept in the allocation directory. For more than one MCP allocation set
`mcp_count`, `redis_addr` and `mcp_upload_storage = "s3"`; the MCP task reads every
`S3_*`, `MCP_*` and `REDIS_*` item of the Nomad Variable, and `mcp_s3_bucket` names a
separate upload bucket. Non-secret settings go to the `mcp_env` map, for example
`MCP_MAX_HAR_BYTES`. Health checks call `/healthz`.

## Metrics

Set `metrics = true` in the variable file to serve Prometheus metrics on a separate
port, registered as the service `mocklet-metrics` with the tag `prometheus`. Point
Prometheus' [Nomad service discovery](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#nomad_sd_config)
at it, or [Consul service discovery](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#consul_sd_config)
when `service_provider = "consul"`. The port is bound on the client's host
interface, and the server answers only loopback and private-network addresses, so
Prometheus must reach the node on a private address. Set metrics only with
`metrics = true`: the port is not mapped otherwise.

## Back up

Stop Mocklet so the database dump and the HAR files reflect the same point in time.
With the example MySQL job:

```sh
backup="$HOME/mocklet-$(date -u +%Y%m%dT%H%M%SZ)"
(
  set -eu
  umask 077
  mkdir "$backup"
  nomad var get -out=json nomad/jobs/mocklet > "$backup/variable.json"
  count=$(nomad job inspect -t '{{(index .TaskGroups 0).Count}}' mocklet)
  nomad job scale mocklet mocklet 0
  trap 'nomad job scale mocklet mocklet "$count"' EXIT
  db=$(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{println .ID}}{{end}}{{end}}' mocklet-mysql | head -n 1)
  nomad alloc exec -task mysql "$db" sh -c '
    MYSQL_PWD="$MYSQL_PASSWORD" mysqldump -u "$MYSQL_USER" --single-transaction \
      --no-tablespaces --set-gtid-purged=OFF "$MYSQL_DATABASE"
  ' > "$backup/mysql.sql"
)
```

Then archive the `mocklet-data` host volume directory on its client
(`sudo tar -C /opt/mocklet/data -czf data.tar.gz .`) or back up the S3 bucket.
Encrypt the backup and store it off the cluster. With your own MySQL, use its
backup tooling instead.

## Restore

Use empty volumes and the release you backed up. Set `backup` to the decrypted backup
directory. Restore the variable first: `-check-index=0` creates it and refuses to
overwrite an existing one (the file carries the old cluster's index).

```sh
nomad var put -check-index=0 @"$backup/variable.json"
nomad job run nomad/mysql.nomad.hcl          # with the example MySQL job
db=$(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{println .ID}}{{end}}{{end}}' mocklet-mysql | head -n 1)
nomad alloc exec -i -task mysql "$db" sh -c '
  MYSQL_PWD="$MYSQL_PASSWORD" mysql -u "$MYSQL_USER" "$MYSQL_DATABASE"
' < "$backup/mysql.sql"
```

On the client with the `mocklet-data` volume, extract the HAR files so that UID 1000
owns them: `sudo tar -C /opt/mocklet/data -xzf data.tar.gz && sudo chown -R 1000:1000 /opt/mocklet/data`.
Then run the Mocklet job, check `/health`, sign in and open a saved HAR.

## Upgrade

[Back up](#back-up) first and read the release notes. Update `image` in the variable
file and compare it with the new `mocklet.vars.hcl.example`, then:

```sh
nomad job plan -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl
nomad job run -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl
```

Nomad replaces allocations one at a time; the `migrate` task applies new migrations
before the new server starts. A deployment that does not become healthy within
10 minutes is rolled back to the previous version (`auto_revert`). Migrations are
backward compatible within a release line, but to roll back across a schema change,
restore the pre-upgrade backup with the previous release.

## Use Vault instead of Nomad Variables

Replace the `with nomadVar …` block in `secrets_template` (in `mocklet.nomad.hcl`)
with a Vault read and add a `vault` block to both tasks. Inside the Vault block the
items are under `.Data.data`, so the upper-case loop becomes
`range $k, $v := .Data.data`. For example, with KV v2 at `secret/mocklet`:

```hcl
vault {
  role = "mocklet"   # a Vault JWT role for Nomad workload identities
}
```

```text
{{- with secret "secret/data/mocklet" }}
JWT_SECRET={{ .Data.data.jwt_secret | toJSON }}
MOCKLET_SECRET_KEY={{ .Data.data.secret_key | toJSON }}
MYSQL_DSN={{ printf "%s:%s@tcp(%s)/%s?%s" "mocklet" .Data.data.mysql_password $mysql "mocklet" "parseTime=true" | toJSON }}
{{- end }}
```

See [Vault integration](https://developer.hashicorp.com/nomad/docs/integrations/vault)
for the cluster setup.

## Uninstall

`nomad job stop -purge mocklet` removes the job. The host volume, the database and
the variable remain; delete them (`nomad var purge nomad/jobs/mocklet`) only after
verifying a backup, because the database cannot be read without `secret_key` for
saved credentials.

## Troubleshooting

| Symptom | Check |
|---|---|
| Allocation stays pending | `nomad job status mocklet` and `nomad alloc status <id>`: a missing host volume, a missing variable (`Missing: nomad.var.block`) or no client with the Docker driver. |
| `migrate` keeps restarting | `nomad alloc logs -task migrate <id>`: MySQL unreachable (check `mysql_address` or the `mocklet-mysql` service), wrong password or a held migration lock. A host named `mysql-service-<name>-not-found` means the MySQL service was not registered when the task started; the task picks it up on restart. |
| Job fails to parse | Read the message: `domain`, `trusted_proxies` and the `count` guard are checked before submission. |
| Every client appears with the proxy's IP | `trusted_proxies` does not match the address Mocklet sees; compare it with the proxy's source address. |
| Mocks return 404 | Check the wildcard DNS record, the certificate and that the proxy preserves `Host`. |
| No setup token | Setup closes once an administrator exists. While it is pending, `nomad alloc restart <id> server` logs the token again. |
