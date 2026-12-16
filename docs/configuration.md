# Configuration

Run `./scripts/init-env.sh` from `compose/` and edit `.env`. Compose gives exported
shell variables precedence over the file. The Compose file passes each service only the
settings it needs. Re-run `docker compose up -d` with your original profiles after
editing. Keep `.env` private and backed up.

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
| `MOCKLET_TRUSTED_PROXIES` | `MOCKLET_SUBNET` | IPs or CIDRs trusted for forwarded headers. Narrow this for a [host proxy](reverse-proxy.md). An empty value disables trust. |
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
| `MODE` | Fixed at `Prod` | Production mode. |
| `MOCKLET_DISTRIBUTION` | Fixed at `compose` | Install method for update checks and telemetry. |

Compose runs `serve --role=all` with automatic migrations. The fixed settings and
DSN are defined in `docker-compose.yml`. Changing MySQL initialization passwords
in `.env` alone cannot rotate existing credentials.

## Caddy

| Variable | Default | Purpose |
|---|---|---|
| `CADDY_DNS_MODULE` | `github.com/caddy-dns/cloudflare` | Module compiled by xcaddy. |
| `CADDY_DNS_PROVIDER` | `cloudflare` | Provider name in the Caddyfile. |
| `CADDY_DNS_TOKEN` | Empty | Zone-scoped token for DNS-01 issuance and renewal. |

To change providers, select the matching module and name. Adjust the `dns` directive
and Caddy environment if the provider needs other credentials. Rebuild with
`docker compose --profile caddy up -d --build`. Supply credentials only at runtime.

## First administrator

| Variable | Default | Purpose |
|---|---|---|
| `MOCKLET_ADMIN_EMAIL` | Unset | Administrator mailbox you control. |
| `MOCKLET_ADMIN_PASSWORD` | Unset | Initial password for a new administrator. |

Leave both unset for the [setup wizard](compose.md#configure-and-start).
Set both to provision the administrator at startup.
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
| Google sign-in | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | The redirect URL (`GOOGLE_REDIRECT_URL`) is configured only through the environment. |
| Telemetry | `MOCKLET_TELEMETRY` | `off` by default, also `minimal` or `extended`. |
| Update check | `MOCKLET_UPDATE_CHECK` | `on` by default, or `off`. |
| Disable both | `DO_NOT_TRACK` | Set to `1` to force [telemetry and update checks](telemetry.md) off. |

Changing the email provider or SMTP destination clears saved credentials unless
you supply new ones. Environment-provided secrets also lock the connection settings.
If the encryption key is lost, re-enter the saved credentials.
