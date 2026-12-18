# Troubleshooting

Common issues across Docker Compose, Kubernetes (Helm) and Nomad. For method-specific
commands, see the troubleshooting sections in [Docker Compose](compose.md#troubleshooting),
[Nomad](nomad.md#troubleshooting) and the [Helm chart README](../charts/mocklet/README.md).

## Symptom checklist

| Symptom | Check |
|---|---|
| MySQL stays unhealthy (Compose) | Check `docker compose logs mysql` for disk space, corrupted volume, port or memory limits. |
| Mocklet fails to start | Read server logs for migration, `MOCKLET_SECRET_KEY`, `S3_*` or database errors. In Compose, changing `MYSQL_PASSWORD` in `.env` does not update an initialized database: restore the original value. Check for subnet overlaps or port conflicts. |
| Migration fails or `migrate` task/Job keeps restarting | Inspect migration logs (`mocklet-server migrate`, Helm hook Job, or Nomad `migrate` task). Check MySQL reachability, password, or a held advisory lock. In Helm, pass `--timeout 15m` to cover DB/lock waits. In Nomad, `mysql-service-<name>-not-found` means the MySQL service was not registered yet. |
| `schema_migrations` marked dirty | Migration exited mid-change. Inspect the database state, fix the underlying issue, and either restore your pre-upgrade backup or clear the dirty flag with `mocklet-server migrate force <prev-version>`. |
| Certificate errors or browser warning on `*.<mock_domain>` | Confirm DNS records exist for both `<domain>` and `*.<mock_domain>`, and that the certificate SANs cover both (wildcard certs require ACME DNS-01, not HTTP-01). Check Caddy, cert-manager or Traefik logs and DNS token permissions. For a private CA, ensure browsers, the extension and CLI trust the CA root. See [DNS and TLS](dns-and-tls.md). |
| Mocks return `404` | Check wildcard DNS (`dig +short test.<mock_domain>`), TLS coverage, that the hostname uses a single label under `<mock_domain>`, and that the proxy preserves the `Host` header. Remember `api.<domain>` and `app.<domain>` take priority when `mock_domain` equals `domain`. |
| Every client appears with the proxy's IP (or rate limits trigger for everyone) | `MOCKLET_TRUSTED_PROXIES` (`trustedProxies` in Helm, `trusted_proxies` in Nomad) does not match the source IP/CIDR Mocklet sees from your proxy or Ingress controller. On cloud Kubernetes, also check `externalTrafficPolicy: Local` or PROXY protocol on the Ingress Service. See [Reverse proxy](reverse-proxy.md) and [Kubernetes cloud providers](kubernetes-providers.md). |
| No setup token in logs | Check `GET /api/v1/auth/setup/status`: setup closes permanently once an administrator exists. While pending, restarting Mocklet logs the generated token again. If `MOCKLET_SETUP_TOKEN` is set, Mocklet never logs it — use that value directly. See [Sign-in](sign-in.md). |
| Google OAuth fails or posts back to `localhost:3000` | Confirm `GOOGLE_REDIRECT_URL` uses HTTPS and matches the Google client's Authorized redirect URI exactly (`https://<domain>/api/v1/auth/google/callback`). Set `APP_PUBLIC_URL` to your public HTTPS web origin. See [Sign-in](sign-in.md#google-oauth). |
| Email sign-up or password reset unavailable | Check `EMAIL_PROVIDER` (if `none` or unconfigured/invalid at startup, sign-up and password reset are disabled) and `SIGNUP_ENABLED`. See [Email delivery](email.md). |
| SMTP timeouts, TLS handshake errors or auth rejected | Check whether outbound TCP ports `25`, `465` or `587` are blocked by a firewall, cloud security group or Kubernetes `networkPolicy.egress`. Verify `SMTP_TLS` matches the port (`starttls` for `587`, `tls` for `465`), and do not set `SMTP_USERNAME`/`SMTP_PASSWORD` with `SMTP_TLS=none`. Use **Administration** test email. See [Email delivery](email.md#troubleshooting). |
| Settings locked in Administration | A non-blank environment variable overrides the value saved in MySQL and locks the control (and environment secrets also lock their connection fields). Remove the variable and recreate the container or pod to manage it in the UI. |
| Saved Administration credentials disappeared after restore | `MOCKLET_SECRET_KEY` is missing or changed from the backup. Restore the original key or re-enter the saved credentials in **Administration**. |
| HAR storage unavailable | For filesystem storage, check that `/data` is mounted and writable by UID `1000` (especially after restoring a tar archive). For S3, verify all five `S3_*` variables are set and valid — partial `S3_*` stops startup. See [HAR storage](storage.md). |
| Template HAR returns bucket-mismatch error | Switching between `filesystem` and `s3` or changing `S3_BUCKET` does not migrate existing objects. Restore the original backend/bucket or migrate objects first. See [HAR storage](storage.md#switching-backends). |
| HAR upload fails with HTTP `413` or times out | Raise the proxy body size limit to at least `110m` (`client_max_body_size 110m` in nginx; `nginx.ingress.kubernetes.io/proxy-body-size: "110m"` in `ingress-nginx`). If large uploads or mock spawns time out, raise `HTTP_SERVER_WRITE_TIMEOUT` (for example `60s`) and proxy read timeouts. See [Sizing and performance](sizing.md). |
| Helm template validation fails | Check the message: `replicaCount > 1` requires `redis.enabled: true` and either `s3.enabled: true` (with `persistence.enabled: false`) or `persistence.accessModes: [ReadWriteMany]`; `ingress.enabled: true` requires `trustedProxies`, and `ingress.tls.secretName` when `ingress.tls.enabled` is true (the default); `domain` and `mysql.host` are always required; `metrics.port` must differ from `8080`. |
| GitOps (`helm template`) regenerates Secrets on sync | Helm `lookup` needs a live cluster connection. Create the Secret externally and pass `existingSecret` in `values.yaml`. See the [Helm chart README](../charts/mocklet/README.md#supplying-secrets-externally). |
| Nomad job fails to parse or allocation stays pending | Parse errors check `domain`, `trusted_proxies` and `count > 1` (`redis_addr` + `har_storage = "s3"`). For pending allocations, inspect `nomad alloc status <id>` for a missing host volume, missing Nomad Variable (`Missing: nomad.var.block`) or missing Docker driver. |

## Remote MCP server

See [Remote MCP server](mcp.md) for setup and the checks with `curl`.

| Symptom | Check |
|---|---|
| Client says the server has no authentication, or `401` without `resource_metadata` | The proxy sends `/mcp` or `/.well-known/oauth-protected-resource*` to Mocklet instead of the MCP server. Check the [path routes](reverse-proxy.md#remote-mcp-server); in Compose, `MOCKLET_MCP=on` and `--profile mcp`. |
| `/.well-known/oauth-authorization-server` returns `404` | The OAuth server is off: `MOCKLET_OAUTH=on` (Compose: `MOCKLET_MCP=on`; Helm: `mcp.enabled`; Nomad: `mcp_enabled`) or the server release has no OAuth server. |
| Metadata shows `http://` or an internal host | Set `OAUTH_ISSUER` and `MCP_PUBLIC_URL` to the public HTTPS URLs, and check that the proxy forwards `X-Forwarded-Proto`. |
| `invalid_grant` from `/oauth/token` | The code expired (60 seconds) or was used twice, the `redirect_uri` or PKCE verifier does not match, or a refresh token was reused (all tokens of that grant are revoked: connect the client again). Check the server log and `oauth.*` audit events. |
| Every tool call fails with `401` after sign-in | The MCP server cannot exchange tokens: `MOCKLET_MCP_INTERNAL_TOKEN` must be the same for Mocklet and the MCP server, and `MOCKLET_AUTH_INTERNAL_URL` must reach port `8090` (NetworkPolicy, Nomad client firewall). A `403` in the MCP log means the tokens differ. |
| Tool calls fail with `404` or connection errors to the API | The MCP server must send `MOCKLET_API_HOST=<domain>`: Mocklet answers the API only for its own domain. It needs an MCP release with `MOCKLET_API_HOST`. Check that `MOCKLET_API_URL` reaches Mocklet's port `8080` (NetworkPolicy, Nomad client firewall). |
| `413` on upload or on a tool call with `har_content` | The HAR is larger than `MCP_MAX_HAR_BYTES` (5 MiB by default), or the proxy body limit is lower than the file plus a third. |
| `429` | Rate limit: 20 requests per second per user or 10 uploads per minute. With several MCP replicas, configure Redis so the limit is shared. |
| Responses arrive only at the end, or calls time out after 60 seconds | The proxy buffers responses or has a short read timeout. Turn buffering off for `/mcp` and raise the timeouts to 300 seconds ([sizing](sizing.md#remote-mcp-server)). |
| claude.ai or ChatGPT cannot connect, Claude Code can | Their servers connect from the internet: the instance must be reachable from outside and use a certificate from a public CA. A web application firewall or bot protection in front of the domain must not challenge `/mcp`, `/oauth/*` and `/.well-known/*`. |

## Sharing logs safely

Before posting logs or configuration in an issue or support request, redact all passwords,
API tokens, `MYSQL_DSN`, `JWT_SECRET`, `MOCKLET_SECRET_KEY`, setup tokens, the
telemetry `instance_id`, `MOCKLET_MCP_INTERNAL_TOKEN`, `MCP_UPLOAD_HMAC_KEY`, OAuth tokens
and upload links.
