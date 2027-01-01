# Security hardening

Use this checklist before exposing a self-hosted Mocklet installation to users.

## Transport security

- **Require TLS everywhere**: terminate HTTPS on port `443` for both `<domain>` and
  `*.<mock_domain>`, and redirect HTTP (`80`) to HTTPS. See [DNS and TLS](dns-and-tls.md)
  and [Use an existing reverse proxy](reverse-proxy.md).
- **Encrypt database connections**: when MySQL runs outside the local container network,
  enable TLS in the DSN (`tls=true` via `mysql.extraParams` in Helm or `mysql_params` in
  Nomad).
- **Enable HSTS only when all mock hosts use HTTPS**: `MOCKLET_WEB_HSTS` is `false` by
  default. Setting `MOCKLET_WEB_HSTS=true` adds
  `Strict-Transport-Security: max-age=31536000; includeSubDomains` to Web UI responses.
  Because `includeSubDomains` covers every mock subdomain under `<domain>`, enable it only
  when both the main domain and every mock host are served exclusively over HTTPS.

## Network and proxy boundaries

- **Keep `MOCKLET_TRUSTED_PROXIES` narrow**: list only the exact source IP or pod CIDR of
  your reverse proxy or Ingress controller (for example `172.30.0.254/32` for Compose
  Caddy, or the Ingress controller pod CIDR on Kubernetes). Any address in this list can
  forge `X-Forwarded-For` and `X-Forwarded-Proto`, bypassing rate limits on sign-up,
  password reset and first-run setup.
- **Block direct access to internal ports**: keep ports `8080` (Mocklet), `3306` (MySQL)
  and `6379` (Redis) off public interfaces. On Docker Engine versions before 28, also
  isolate the VM from untrusted peers on the same LAN.
- **Keep `/metrics` private**: in `--role=all`, `/metrics` is disabled on the public
  `:8080` router. If you enable `MOCKLET_METRICS_ADDR`, that listener has no
  authentication — expose it only on a private monitoring network. See
  [Monitoring and logs](monitoring.md).
- **Enable Kubernetes NetworkPolicies**: in the Helm chart, set `networkPolicy.enabled: true`
  and restrict `networkPolicy.ingressFrom` to your Ingress controller namespace or pods
  and, with `metrics.enabled: true`, `networkPolicy.metricsFrom` to your Prometheus.
  Enable `networkPolicy.egress.enabled: true` to restrict outbound traffic to DNS (`53`),
  MySQL, optional Redis and explicit `networkPolicy.egress.extraRules` (such as HTTPS `443`
  for S3, Google OAuth, Resend, update checks or the fix status of defects, and SMTP `587`). Keep the chart's default
  non-root, `readOnlyRootFilesystem: true`, dropped capabilities and
  `serviceAccount.automount: false` settings.

- **Remote MCP server**: keep the token-exchange listener (`MOCKLET_INTERNAL_ADDR`,
  port `8090`) private. Compose never publishes it, the Helm chart puts it only on the
  `ClusterIP` Service `<release>-internal` (and, with `networkPolicy.enabled`, allows only
  the MCP pods), and the Nomad job
  registers it without proxy tags: keep the Nomad clients' dynamic ports closed to other
  networks. The OAuth server needs outbound HTTPS from Mocklet to fetch client metadata
  documents (CIMD); it refuses private, loopback and link-local addresses. Without
  outbound access, clients fall back to dynamic registration. See [Remote MCP server](mcp.md).

## Secrets and keys

- **Store secrets outside Git**: keep `JWT_SECRET`, `MOCKLET_SECRET_KEY`, database
  passwords, DNS API tokens, SMTP passwords, S3 keys and OAuth secrets in restricted
  storage (`compose/.env` mode `0600`, Kubernetes Secrets via `existingSecret` / External
  Secrets, or Nomad Variables / Vault).
- **Back up `MOCKLET_SECRET_KEY`**: generate it with `openssl rand -base64 32` and store
  an encrypted copy offline alongside your database backups. If `MOCKLET_SECRET_KEY` is
  lost or changed, credentials saved in **Administration** cannot be decrypted and must be
  re-entered.
- **Treat `JWT_SECRET` changes carefully**: replacing `JWT_SECRET` immediately invalidates
  all active user sessions.
- **Protect the setup token and bootstrap variables**: restrict access to server logs
  until first-run setup is complete (or set a private `MOCKLET_SETUP_TOKEN` of at least 32
  characters, which Mocklet never logs). If you used `MOCKLET_ADMIN_EMAIL` and
  `MOCKLET_ADMIN_PASSWORD` to bootstrap the first admin, remove both variables and
  recreate the container or pod afterward.
- **Protect the MCP secrets**: `MOCKLET_MCP_INTERNAL_TOKEN` lets the MCP server exchange
  OAuth tokens for user sessions, and `MCP_UPLOAD_HMAC_KEY` signs upload links. Keep both
  with the other secrets; rotating either needs a restart of Mocklet and the MCP server.
  The OAuth signing key is stored in MySQL encrypted with `MOCKLET_SECRET_KEY` unless you
  supply `OAUTH_SIGNING_KEY`; replacing it signs every AI client out.
- **Scope third-party credentials**: limit DNS API tokens to editing the target DNS zone
  only, and limit S3 credentials to object read/write/delete inside the single HAR bucket.

## Access control

- **Restrict registration**: set `SIGNUP_ENABLED=false` if only invited users should have
  accounts, and set `ALLOWED_EMAIL_DOMAINS` to your organization's email domains (applies
  to both email/password sign-up and Google OAuth). See [Sign-in and access control](sign-in.md).
- **Know what share links do**: the owner of a personal template, and the owners and editors of a
  workspace, can create a link with which people start their own temporary mock of the template
  without an account. Everyone who has the link can read the recorded requests and responses of the
  shared revision, including any tokens, cookies or personal data in them. Links last 30 days by
  default, and can be extended to at most 90 days from the change. An expired link starts no new mocks; revoking a link also stops the
  mocks that it started.
- **Check the limits of share links**: one link has at most 20 mocks running. One IP address can start
  20 mocks at once and then one more every 3 minutes, counted by each replica on its own. Change this with
  `TEMPLATE_SHARE_*` in [Configuration](configuration.md#server-and-database). The limit per IP
  address needs a correct `MOCKLET_TRUSTED_PROXIES`.
- **Know what public contracts do**: a person who manages an API contract can make it public. Everyone who
  can reach your server can then read it without an account: its versions with their examples, all proposals,
  and the comments with the names of their authors, but no email addresses. With an account they can also
  start a mock from it.
- **Keep mocks without an account off unless you need them**: `CONTRACT_ANON_SPAWN_ENABLED=true` lets
  people without an account start a mock from a public contract. By default, such a mock stops after
  5 minutes and one contract has at most 50 running (`CONTRACT_ANON_*` in
  [Configuration](configuration.md#server-and-database)). One IP address (for IPv6, one /64 network) has
  at most one running, and its attempts also count towards `TEMPLATE_SHARE_IP_RATE_LIMITER_*`. Both limits
  need a correct `MOCKLET_TRUSTED_PROXIES`.
- **Know what public defects do**: with `DEFECTS_PUBLIC_ENABLED=true` the creator of a defect, or an owner of its
  workspace, can open it to everybody who can reach your server, with or without a password. They read its text,
  steps and comments, but no email addresses. With an account they can also start its mocks and download their
  recordings. Search engines can index public defects, and a defect can be listed in the catalog at
  `/defects/catalog`.
- **Look at reports about defects**: every reader of such a defect can report it, without an account too. The
  administrators see the reports under **Administration → Defect reports**, where they can hide a defect from the
  catalog, unpublish it or delete it. They can also read a reported defect after it was unpublished, as a draft
  too. They, and the address in `DEFECT_REPORTS_EMAIL`, get an email about the first
  report only: there is no other one while a report about the same defect is open.
- **Know what GitHub learns**: with `DEFECT_UPSTREAM_TRACKING_ENABLED=true` the server asks `api.github.com` about the
  issues and pull requests that defects link to, those of drafts too. GitHub sees the repository, the number and the
  account of your token, and nothing else from the defect. Give the token no permissions.
- **Use a least-privilege MySQL user**: do not connect Mocklet as MySQL `root`. Create a
  dedicated user granted privileges only on the `mocklet` database. To separate schema
  changes from runtime queries, point `MYSQL_DSN` at a DML-only user and pass a separate
  `MYSQL_MIGRATION_DSN` with DDL privileges only to the migration step. In
  `--role=all` the server migrates at startup with that DSN, so also set
  `MOCKLET_AUTO_MIGRATE=false` and run `mocklet-server migrate` separately (the Helm
  chart's `migrate.job` and the Nomad prestart task do this).

- **Limits of the remote MCP server**: 20 requests per second per user, 10 uploads per
  minute, 5 MiB per HAR file by default (`MCP_MAX_HAR_BYTES`), 8 MiB per request, and
  browser calls only from the allowed origins (`MCP_ALLOWED_ORIGINS`). Read-only grants
  (`mocklet:read`) cannot change anything.

## Audit

- **Collect the audit log**: send audit events to your SIEM with `MOCKLET_AUDIT_SYSLOG`
  or `MOCKLET_AUDIT_STDOUT`, and alert on failed sign-ins. See [Audit log](audit-log.md).

## Images, updates and vulnerability reporting

- **Verify image signatures**: release images are signed with
  [cosign](https://docs.sigstore.dev/cosign/). Check a tag before you deploy it with the
  public key [`cosign.pub`](../cosign.pub) from this repository:

  ```sh
  cosign verify --key cosign.pub mocklet/mocklet:1.10.1
  ```

  The GHCR mirror is signed with the same key:

  ```sh
  cosign verify --key cosign.pub ghcr.io/mocklet/mocklet:1.10.1
  ```

  Pin the verified digest (`mocklet/mocklet@sha256:...`) if your platform supports it.
  Kubernetes admission controllers such as Kyverno or the Sigstore policy-controller
  can enforce the same key.
- **Pin image tags**: set an explicit release tag such as `1.10.1` (`MOCKLET_VERSION` in Compose,
  `image.tag` in Helm, `image` in Nomad) instead of `latest`, and keep your deployment
  files on the matching release.
- **Back up before upgrading**: migrations are backward compatible within a release line
  and run automatically (or via
  the Helm hook Job or Nomad prestart task); to roll back across a schema change, restore
  the pre-upgrade backup with the previous release.
- **Track security fixes**: keep `MOCKLET_UPDATE_CHECK=on` (default) so administrators see
  security update banners in the web UI, or subscribe to the release notes if your
  installation is offline or sets `DO_NOT_TRACK=1`. See
  [Telemetry and update checks](telemetry.md) and [Support policy](support-policy.md).
- **Report vulnerabilities privately**: follow [SECURITY.md](../SECURITY.md) instead of
  opening public issues.
