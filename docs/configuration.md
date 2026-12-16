# Configuration

Mocklet reads its runtime configuration from environment variables.

- **Docker Compose**: run `./scripts/init-env.sh` from `compose/` and edit `.env`.
  Compose gives exported shell variables precedence over the file and passes each
  service only the settings it needs. Re-run `docker compose up -d` with your original
  profiles after editing. Keep `.env` private and backed up.
- **Kubernetes (Helm)**: configure core settings through [`charts/mocklet/values.yaml`](../charts/mocklet/values.yaml)
  and pass optional overrides (email, Google sign-in, telemetry, setup token) via
  `extraEnv` or `extraEnvFrom`. See the [Helm chart README](../charts/mocklet/README.md).
- **Nomad**: set job variables in a `-var-file` (domain, proxies, MySQL, scaling) and
  non-secret settings in its `env` map; keep secrets as upper-case items of the Nomad
  Variable `nomad/jobs/mocklet`. See [Install on Nomad](nomad.md).

## Server and database

<!-- TODO(release): image name -->
The first release will announce the image names on Docker Hub and GHCR.

| Variable | Compose value or default | Purpose |
|---|---|---|
| `MOCKLET_IMAGE` | `mocklet/mocklet-server` (placeholder) | Repository without tag. |
| `MOCKLET_VERSION` | `latest` | Pin a published tag for repeatable upgrades. |
| `MOCKLET_DOMAIN` | Required | Public web and API hostname, such as `mocklet.example.com`. |
| `MOCKLET_MOCK_DOMAIN` | `MOCKLET_DOMAIN` | Suffix for mock hosts, without `*.`. |
| `APP_PUBLIC_URL` | `https://<domain>` | Public web origin for links and Google sign-in. |
| `MOCKLET_SUBNET` | `172.30.0.0/24` | Compose network for Mocklet and the proxy. MySQL and Redis use a separate internal network. |
| `MOCKLET_IP_RANGE` | `172.30.0.0/25` | [Automatic allocation range](https://docs.docker.com/reference/compose-file/networks/#ipam) within `MOCKLET_SUBNET`. |
| `MOCKLET_CADDY_IP` | `172.30.0.254` | Fixed Caddy IPv4 address inside `MOCKLET_SUBNET` and outside `MOCKLET_IP_RANGE`. |
| `MOCKLET_TRUSTED_PROXIES` | `MOCKLET_CADDY_IP/32` | Trust only Caddy for forwarded headers by default. For a [host proxy](reverse-proxy.md), set the proxy's source IP or bridge gateway as a `/32`. An empty value disables trust. |
| `MYSQL_ROOT_PASSWORD` | Generated | Initializes MySQL root access. |
| `MYSQL_DATABASE`, `MYSQL_USER` | Fixed at `mocklet` | Database and application account created at first start. |
| `MYSQL_PASSWORD` | Generated | Initializes the `mocklet` database user. |
| `MYSQL_DSN` | Built by Compose | Required connection string, `mocklet:<password>@tcp(mysql:3306)/mocklet?parseTime=true`. |
| `JWT_SECRET` | Generated, required | Signs login tokens. Replacing it invalidates existing tokens. |
| `MOCKLET_SECRET_KEY` | Generated | Encrypts credentials saved in Administration. Use 32 random bytes in base64 (`openssl rand -base64 32`). |
| `MOCKLET_REDIS` | `off` | Set `on` to share sequence and OAuth state via [Redis](compose.md#optional-redis). |
| `REDIS_ADDR` | `redis:6379` | Redis host and port when enabled. |
| `MOCKLET_HTTP_ADDR` | Fixed at `:8080` | Listener inside the container. |
| `MOCKLET_DATA_DIR` | Fixed at `/data` | Persistent files, including `/data/har`. |
| `HAR_STORAGE` | Auto (`filesystem` via `/data`) | Template HAR backend: `filesystem`, `s3` or `none`. Set `s3` (with `S3_ENDPOINT`, `S3_BUCKET`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`) for multi-replica Kubernetes deployments without a `ReadWriteMany` volume. |
| `MOCKLET_AUTO_MIGRATE` | `true` in Compose (`false` in Helm when the migration Job is enabled) | Run embedded MySQL migrations at startup (`true`/`false`). |
| `MOCKLET_LEADER_ELECTION` | `true` | Coordinate background workers across replicas via MySQL `GET_LOCK` (per MySQL server instance, not shared across Galera/multi-primary clusters). |
| `MODE` | Fixed at `Prod` | Production mode. |
| `MOCKLET_DISTRIBUTION` | Fixed at `compose` (or `helm` in the Helm chart) | Install method for update checks and telemetry. |

Compose runs `serve --role=all` with automatic migrations. The fixed settings and
DSN are defined in `docker-compose.yml`. Changing MySQL initialization passwords
in `.env` alone cannot rotate existing credentials.

## Caddy

| Variable | Default | Purpose |
|---|---|---|
| `CADDY_DNS_MODULE` | `github.com/caddy-dns/cloudflare` | Module compiled by xcaddy. |
| `CADDY_DNS_PROVIDER` | `cloudflare` | Provider name in the Caddyfile. |
| `CADDY_DNS_TOKEN` | Empty | Zone-scoped token for DNS-01 issuance and renewal. |

To change providers, select the matching module and name. If the provider needs
multiple credentials, edit the `dns` line in `compose/caddy/Caddyfile` to match
its syntax. Pass each variable through the `caddy` service's `environment` in
`docker-compose.yml`. Supply credentials only at runtime. Rebuild after changing
the module with `docker compose --profile caddy up -d --build`.

## Upgrades

[Back up first](compose.md#back-up), update the deployment files and set
`MOCKLET_VERSION` to the new tag. Run `docker compose pull mysql mocklet` and,
for bundled Redis, `docker compose --profile redis pull redis`. For bundled Caddy,
refresh the base images with `docker compose --profile caddy build --pull caddy`.
Run `docker compose up -d` with your original profiles and follow the
[upgrade checks](compose.md#upgrade). Migrations run automatically.

## First administrator

| Variable | Default | Purpose |
|---|---|---|
| `MOCKLET_SETUP` | `on` | Set `off` to disable the first-run wizard. On a fresh install with the wizard off, configure `EMAIL_PROVIDER` explicitly. Use `none` to disable delivery. |
| `MOCKLET_SETUP_TOKEN` | Generated | Choose a private token of at least 32 characters after trimming whitespace. Mocklet never logs a supplied token. |
| `MOCKLET_ADMIN_EMAIL` | Unset | Administrator mailbox you control. |
| `MOCKLET_ADMIN_PASSWORD` | Unset | Initial password for a new administrator. |

For the [setup wizard](compose.md#configure-and-start), leave the admin email and
password unset. Mocklet logs the generated token on each start while setup is
pending unless you supply `MOCKLET_SETUP_TOKEN`.

Set both `MOCKLET_ADMIN_EMAIL` and `MOCKLET_ADMIN_PASSWORD` to provision the administrator at startup.
An existing account at that address gains administrator rights and keeps its
password. Remove both variables after provisioning and recreate the container
to prevent automatic promotion on later starts.

## Administration

The wizard and **Administration** save settings in MySQL. Changes apply without
restarting. **Setting an environment variable overrides the saved value and locks
the corresponding control.** Remove the variable and recreate the container to
restore the saved value or, if none exists, the default.

| Setting | Environment overrides | Behavior |
|---|---|---|
| Email | `EMAIL_PROVIDER`, `EMAIL_FROM`, `EMAIL_API_KEY` | Choose `smtp`, `resend` or `none`. Sign-up and password reset need email delivery. |
| SMTP | `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_TLS` | Use `starttls` or `tls` with credentials. |
| Registration | `SIGNUP_ENABLED`, `ALLOWED_EMAIL_DOMAINS` | Control password sign-up. The comma-separated domain list also limits Google sign-in. |
| Google sign-in | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URL` | Environment credentials require an absolute HTTPS redirect URL. |
| Telemetry | `MOCKLET_TELEMETRY` | `off` by default, also `minimal` or `extended`. |
| Update check | `MOCKLET_UPDATE_CHECK` | `on` by default, or `off`. |
| Disable both | `DO_NOT_TRACK` | Set to `1` to force [telemetry and update checks](telemetry.md) off. |

When you set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in the environment,
`GOOGLE_REDIRECT_URL` is required. Use your hostname in the absolute HTTPS URL
`https://mocklet.example.com/api/v1/auth/google/callback`. If you configure the
credentials in **Administration**, that page shows the redirect URI. Register
the exact URI with your Google OAuth client.

Changing the email provider or SMTP destination clears saved credentials unless
you supply new ones. Environment-provided secrets also lock the connection settings.
If the encryption key is lost, re-enter the saved credentials.

## Guides

- [DNS and TLS](dns-and-tls.md) — required records, DNS-01 wildcard certificates and private CAs
- [Sign-in and access control](sign-in.md) — first admin, Google OAuth, domain limits and admin CLI
- [Email delivery](email.md) — SMTP TLS modes, provider examples, Resend and no-email mode
- [HAR storage](storage.md) — local filesystem vs S3-compatible object storage
- [Sizing and performance](sizing.md) — resource starting points, scaling, DB pool and timeouts
- [Monitoring and logs](monitoring.md) — health checks, Prometheus metrics, alerts and logs
- [Security hardening](security.md) — TLS, HSTS, trusted proxies, secrets and network policies
- [Kubernetes cloud providers](kubernetes-providers.md) — EKS, GKE and AKS notes for the Helm chart
- [Troubleshooting](troubleshooting.md) — common issues across Compose, Kubernetes and Nomad
