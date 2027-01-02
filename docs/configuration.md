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

The server image is `mocklet/mocklet` on Docker Hub (mirror: `ghcr.io/mocklet/mocklet`).

| Variable | Compose value or default | Purpose |
|---|---|---|
| `MOCKLET_IMAGE` | `mocklet/mocklet` | Repository without tag: `mocklet/mocklet`, the mirror `ghcr.io/mocklet/mocklet`, or your own mirror. |
| `MOCKLET_VERSION` | `1.11.0` | Release tag, without the `v`. Pin it for repeatable upgrades. |
| `MOCKLET_DOMAIN` | Required | Public web and API hostname, such as `mocklet.example.com`. |
| `MOCKLET_MOCK_DOMAIN` | `MOCKLET_DOMAIN` | Suffix for mock hosts, without `*.`. |
| `APP_PUBLIC_URL` | `https://<domain>` | Public web origin for links and Google sign-in. |
| `MOCKLET_SUBNET` | `172.30.0.0/24` | Compose network for Mocklet and the proxy. MySQL and Redis use a separate internal network. |
| `MOCKLET_IP_RANGE` | `172.30.0.0/25` | [Automatic allocation range](https://docs.docker.com/reference/compose-file/networks/#ipam) within `MOCKLET_SUBNET`. |
| `MOCKLET_CADDY_IP` | `172.30.0.254` | Fixed Caddy IPv4 address inside `MOCKLET_SUBNET` and outside `MOCKLET_IP_RANGE`. |
| `MOCKLET_TRUSTED_PROXIES` | `MOCKLET_CADDY_IP/32`, plus `MOCKLET_MCP_IP/32` when `MOCKLET_MCP=on` | Trust only Caddy for forwarded headers by default. For a [host proxy](reverse-proxy.md), set the proxy's source IP or bridge gateway as a `/32`. An empty value disables trust. |
| `MYSQL_ROOT_PASSWORD` | Generated | Initializes MySQL root access. |
| `MYSQL_DATABASE`, `MYSQL_USER` | Fixed at `mocklet` | Database and application account created at first start. |
| `MYSQL_PASSWORD` | Generated | Initializes the `mocklet` database user. |
| `MYSQL_DSN` | Built by Compose | Required connection string, `mocklet:<password>@tcp(mysql:3306)/mocklet?parseTime=true`. Keep `parseTime=true`. Add `&interpolateParams=false` if a proxy in front of MySQL cannot handle statements with the values inside. |
| `JWT_SECRET` | Generated, required | Signs login tokens. Replacing it invalidates existing tokens. |
| `MOCKLET_SECRET_KEY` | Generated | Encrypts credentials saved in Administration. Use 32 random bytes in base64 (`openssl rand -base64 32`). |
| `MOCKLET_REDIS` | `off` | Set `on` to share sequence and OAuth state via [Redis](compose.md#optional-redis). |
| `REDIS_ADDR` | `redis:6379` | Redis host and port when enabled. |
| `MOCKLET_HTTP_ADDR` | Fixed at `:8080` | Listener inside the container. |
| `MOCKLET_DATA_DIR` | Fixed at `/data` | Persistent files, including `/data/har`. |
| `HAR_STORAGE` | Auto (`filesystem` via `/data`) | Template HAR backend: `filesystem`, `s3` or `none`. Set `s3` (with `S3_ENDPOINT`, `S3_BUCKET`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`) for multi-replica Kubernetes deployments without a `ReadWriteMany` volume. |
| `MOCKLET_AUTO_MIGRATE` | `true` in Compose (`false` in Helm when the migration Job is enabled) | Run embedded MySQL migrations at startup (`true`/`false`). |
| `MOCKLET_LEADER_ELECTION` | `true` | Coordinate background workers across replicas via MySQL `GET_LOCK` (per MySQL server instance, not shared across Galera/multi-primary clusters). |
| `TEMPLATE_SHARE_MAX_ACTIVE_MOCKS` | `20` | Mocks that one [share link](security.md#access-control) can have running at one time. |
| `TEMPLATE_SHARE_IP_RATE_LIMITER_MAX_REQUESTS`, `TEMPLATE_SHARE_IP_RATE_LIMITER_PERIOD` | `20`, `1h` | Mocks that one IP address can start in the period, per replica: through share links and, without an account, from public contracts. |
| `CONTRACTS_PUBLIC_URL` | `<APP_PUBLIC_URL>/contracts` | Address of the API contracts page, used in invitations. Leave it unset unless the page is served elsewhere: mocks started from contracts get its scheme (`https` or `http`) too. |
| `CONTRACT_INVITATION_TTL` | `168h` | How long an invitation to a contract works. |
| `CONTRACT_MAX_COMMENT_BYTES` | `4000` | Size limit of one comment on a contract or a defect, at most `65535`. |
| `CONTRACT_ANON_SPAWN_ENABLED` | `false` | Let people without an account start mocks from [public contracts](security.md#access-control). |
| `CONTRACT_ANON_MOCK_TTL` | `5m` | Lifetime of such a mock, from `1s` to `24h`. |
| `CONTRACT_ANON_MAX_ACTIVE_PER_CONTRACT` | `50` | Such mocks that one contract can have running at one time. |
| `DEFECTS_ENABLED` | `false` | Turn on defects: pages with a bug, and the mocks and calls that reproduce it. Without it the tab **Defects** is hidden. Their texts can have images from other sites, so the web UI loads `https:` images while defects are on. |
| `DEFECTS_PUBLIC_ENABLED` | `false` | Let people open defects [without an account](security.md#access-control): public ones, and with a password the others that allow it. Turning it off closes them without changing them: when it is on again, they are open again. |
| `DEFECT_REPORTS_EMAIL` | empty | Address that gets a message when somebody reports a defect that can be opened without an account, besides the administrators. |
| `DEFECTS_CLOUD_SPAWN_ENABLED` | `true` | Let readers start the mocks of a defect on this server. When off, they start only with the CLI on the machine of the reader. |
| `DEFECT_INVITATION_TTL` | `168h` | How long an invitation to a defect works. |
| `DEFECT_MOCK_MAX_TTL` | `24h` | Longest lifetime of a mock started from a defect, from `1m` to `8760h`. |
| `DEFECT_UPSTREAM_TRACKING_ENABLED` | `false` | Ask GitHub regularly whether the bugs that defects link to are fixed. Needs `DEFECTS_ENABLED` and `GITHUB_API_TOKEN`. See [below](#follow-the-fix-of-a-defect-on-github). |
| `GITHUB_API_TOKEN` | empty | Secret. GitHub token for these questions, without any permissions. |
| `GOMEMLIMIT` | Unset | Soft memory limit of the server process, for example `3200MiB`. See [Memory for large recordings](sizing.md#memory-for-large-recordings). |
| `MODE` | Fixed at `Prod` | Production mode. |
| `MOCKLET_DISTRIBUTION` | Fixed at `compose` (or `helm` in the Helm chart) | Install method for update checks and telemetry. |

Compose runs `serve --role=all` with automatic migrations. The fixed settings and
DSN are defined in `docker-compose.yml`. Changing MySQL initialization passwords
in `.env` alone cannot rotate existing credentials.

### Follow the fix of a defect on GitHub

When a defect links to an issue or a pull request in a public GitHub repository, Mocklet can look whether the bug is
fixed, and show a badge such as **Fix in review** or **Fixed in v4.2.3**. It looks once a day, and less often when nothing
changes for a long time. This is off by default.

1. On GitHub, [create a fine-grained personal access token](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens#creating-a-fine-grained-personal-access-token)
   with access to **Public repositories** and without any permissions. Mocklet only reads public data.
2. Set `DEFECTS_ENABLED=true`, `DEFECT_UPSTREAM_TRACKING_ENABLED=true` and `GITHUB_API_TOKEN=<your-token>`:
   - **Compose**: in `.env`.
   - **Helm**: the first two in `extraEnv`, the token under the key `GITHUB_API_TOKEN` in a Secret that `extraEnvFrom` names.
   - **Nomad**: the first two in `env` of the variable file, the token as the item `GITHUB_API_TOKEN` of the Nomad Variable.
3. Recreate the container. In Kubernetes, a changed Secret does not restart the pods: run
   `kubectl -n mocklet rollout restart deployment/mocklet` after you change the token. The server needs outbound HTTPS to
   `api.github.com`.

Without a token the server starts, logs a warning and does not ask GitHub. When the token expires, the badges stay as they
are: watch `mocklet_defect_upstream_auth_failed_total` ([Monitoring](monitoring.md)), then repeat steps 2 and 3 with a new token.

What the badges mean: [Follow the fix on GitHub](https://docs.mocklet.io/guides/web/defects-create#follow-the-fix-on-github).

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

## Remote MCP server

Optional and off by default; see [Remote MCP server](mcp.md). In Compose, `MOCKLET_MCP`
drives the other settings; Helm and Nomad set them from `mcp.*`/`oauth.*` values and
`mcp_*` job variables.

Mocklet server (OAuth server):

| Variable | Compose value or default | Purpose |
|---|---|---|
| `MOCKLET_MCP` | Empty (Compose only) | Set `on` to turn on the OAuth server, the internal listener and the MCP routes in the bundled Caddy. Start the `mcp` profile as well. Only `on` and empty are supported. |
| `MOCKLET_MCP_IP` | `172.30.0.253` (Compose only) | Fixed address of the MCP container. Added to the default `MOCKLET_TRUSTED_PROXIES` while `MOCKLET_MCP=on`. |
| `MOCKLET_OAUTH` | `on` when `MOCKLET_MCP=on` | Turns on the OAuth 2.1 authorization server (`/oauth/*`, `/.well-known/oauth-authorization-server`, `/.well-known/jwks.json`). |
| `MOCKLET_INTERNAL_ADDR` | `:8090` when `MOCKLET_MCP=on` | Internal listener for the MCP token exchange. Never publish it or route it through the proxy. |
| `MOCKLET_MCP_INTERNAL_TOKEN` | Generated | Shared secret of Mocklet and the MCP server for the token exchange. Empty disables the exchange. |
| `OAUTH_ISSUER` | `https://<domain>` | Public issuer URL. Change it only if clients reach Mocklet under another origin. |
| `OAUTH_CONSENT_URL` | `<APP_PUBLIC_URL>/oauth/consent` | Consent page in the web UI that the authorize endpoint redirects to. |
| `MCP_RESOURCE_URL` | `MCP_PUBLIC_URL` | The MCP URL that access tokens are issued for (their audience). |
| `OAUTH_SIGNING_KEY` | Unset | Token signing key (PEM, EC P-256). When unset, Mocklet generates one on first start and keeps it in MySQL, encrypted with `MOCKLET_SECRET_KEY`. |

MCP server (`mcp` service):

| Variable | Compose value or default | Purpose |
|---|---|---|
| `MCP_IMAGE`, `MCP_VERSION` | `mocklet/mcp`, `1.25.0` | Image repository without a tag, and its release tag. |
| `MCP_PUBLIC_URL` | `https://<domain>/mcp` | Public MCP URL given to AI clients. |
| `MCP_LISTEN` | Fixed at `:8087` | Listener inside the container. |
| `MOCKLET_API_URL` | `http://mocklet-api:8080` in Compose, `http://<release>:8080` in Helm, the first Mocklet address in Nomad | Mocklet API, called directly. |
| `MOCKLET_API_HOST` | `<domain>` | `Host` header of API calls: Mocklet answers the API only for its own host name. |
| `OAUTH_JWKS_URL` | Mocklet's internal listener (`http://mocklet:8090/.well-known/jwks.json`; Helm: `http://<release>-internal:8090/...`) | Public keys used to verify access tokens. |
| `MOCKLET_AUTH_INTERNAL_URL` | `http://mocklet:8090` (Helm: `http://<release>-internal:8090`) | Mocklet's internal token-exchange listener. |
| `MCP_UPLOAD_HMAC_KEY` | Generated | Signs upload and download links. |
| `MCP_UPLOAD_STORAGE` | `filesystem` | `filesystem` (one replica) or `s3`. See [storage](storage.md#mcp-uploads). |
| `MCP_UPLOAD_DIR` | Fixed (`/uploads` tmpfs in Compose) | Directory for `filesystem` uploads. |
| `MCP_UPLOAD_TTL`, `MCP_UPLOAD_PREFIX` | Server defaults | How long an unused upload is kept, and the S3 key prefix (`mcp-uploads/`). |
| `MCP_UPLOAD_TMPFS_SIZE` | `512m` (Compose only) | Size of the upload `tmpfs`. |
| `MCP_S3_ENDPOINT`, `MCP_S3_BUCKET`, `MCP_S3_REGION`, `MCP_S3_ACCESS_KEY_ID`, `MCP_S3_SECRET_ACCESS_KEY` | Unset (Compose only) | Passed to the MCP server as `S3_*` for `MCP_UPLOAD_STORAGE=s3`. |
| `MCP_MAX_HAR_BYTES` | `5242880` (5 MiB) | Largest HAR file a tool accepts, up to 100 MiB. Raise the proxy body limit to match. |
| `MCP_REDIS_ADDR` | Unset (Compose only) | Passed as `REDIS_ADDR`: rate limits in Redis instead of memory. Required for more than one MCP replica. |
| `MCP_ALLOWED_ORIGINS` | `https://claude.ai`, `https://claude.com`, `https://chatgpt.com` | Comma-separated browser origins allowed to call `/mcp`. The server's variable replaces the defaults; Compose and Helm add your value to them, in Nomad (`mcp_env`) list the defaults too. |
| `MCP_METRICS_LISTEN` | Unset | Separate listener for `/metrics`; unset serves it on `8087` to direct (not proxied) requests. |
| `MCP_TRUSTED_PROXIES` | Caddy's address (`MOCKLET_CADDY_IP/32`) | Proxies whose `X-Real-IP` the MCP server trusts. |

## Guides

Topic guides (DNS and TLS, sign-in, email, storage, sizing, monitoring, security,
Kubernetes providers, troubleshooting) are listed in the [README](../README.md#quick-start).
