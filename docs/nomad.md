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
- MySQL 8.4: your own server, or `mysql.nomad.hcl` for evaluation.
- DNS for `mocklet.example.com` and `*.mocklet.example.com` pointing at the ingress,
  and a certificate covering both names (the Traefik example obtains one).
- For more than one Mocklet allocation: Redis and S3-compatible storage for HAR files.

<!-- TODO(release): image name -->
The first release will announce the image name. Until then, set `image` in your variable
file to the image you were given.

## Prepare host volumes

Mocklet keeps HAR files in `/data` on a [host volume](https://developer.hashicorp.com/nomad/docs/configuration/client#host_volume-block)
named `mocklet-data` (skip it with `har_storage = "s3"`). The example MySQL and Traefik
jobs use `mocklet-mysql` and `traefik-acme`. On the client that will run them, create
the directories and register them in the client configuration, then restart the client:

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
cannot be decrypted. Add other secret settings as upper-case items in the same
variable; every upper-case item is passed to Mocklet as an environment variable:

```sh
nomad var get -out=json nomad/jobs/mocklet > mocklet-var.json   # keep this file private
# edit Items, for example add "SMTP_PASSWORD" or "S3_SECRET_ACCESS_KEY"
nomad var put @mocklet-var.json && rm mocklet-var.json
```

Values must not contain line breaks. Lower-case items other than the three above
are ignored. A running Mocklet restarts when the variable changes.

## Configure and run

Copy the example variable file and set at least `domain`, `trusted_proxies` and `image`:

```sh
cp nomad/mocklet.vars.hcl.example mocklet.vars.hcl
```

`trusted_proxies` lists the addresses Mocklet accepts `X-Forwarded-For` and
`X-Forwarded-Proto` from. With the Traefik example on the host network, Docker
presents connections from the same client as the Docker bridge gateway
(usually `172.17.0.1/32`) and from other clients as their addresses, so use
`"172.17.0.1/32,<client subnet>"`. Other containers on the same bridge can reach
Mocklet through the same gateway, so keep untrusted workloads off these clients or
narrow the value to what you observe. Non-secret settings (email provider, sign-up,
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
use Consul.

### Ingress

The Traefik example routes by the tags Mocklet registers and requests a wildcard
certificate through the DNS-01 challenge. Store the DNS token (and, with Nomad ACLs,
a token that can read jobs and services in Mocklet's namespace) in its variable:

```sh
printf '%s' "$CLOUDFLARE_TOKEN" | nomad var put nomad/jobs/traefik dns_api_token=-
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
alloc=$(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{.ID}}{{end}}{{end}}' mocklet)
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
  nomad job scale mocklet mocklet 0
  trap 'nomad job scale mocklet mocklet 1' EXIT
  db=$(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{.ID}}{{end}}{{end}}' mocklet-mysql)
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

Restore the variable (`nomad var put @variable.json`), the database dump and the HAR
files into empty volumes with the same release, then run the Mocklet job. Check
`/health`, sign in and open a saved HAR.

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

Replace the `nomadVar` lines in `secrets_template` (in `mocklet.nomad.hcl`) with a
Vault read and add a `vault` block to both tasks, for example with KV v2 at
`secret/mocklet`:

```hcl
vault {
  role = "mocklet"   # a Vault JWT role for Nomad workload identities
}
```

```text
{{- with secret "secret/data/mocklet" }}
JWT_SECRET={{ .Data.data.jwt_secret }}
MOCKLET_SECRET_KEY={{ .Data.data.secret_key }}
MYSQL_DSN=...:{{ .Data.data.mysql_password }}@tcp(...)/...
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
| `migrate` keeps restarting | `nomad alloc logs -task migrate <id>`: MySQL unreachable (check `mysql_address` or the `mocklet-mysql` service), wrong password or a held migration lock. |
| Job fails to parse | Read the message: `domain`, `trusted_proxies` and the `count` guard are checked before submission. |
| Every client appears with the proxy's IP | `trusted_proxies` does not match the address Mocklet sees; compare it with the proxy's source address. |
| Mocks return 404 | Check the wildcard DNS record, the certificate and that the proxy preserves `Host`. |
| No setup token | Setup closes once an administrator exists. While it is pending, `nomad alloc restart <id> server` logs the token again. |
