# Audit log

Mocklet records security-relevant actions in MySQL and can stream them to your SIEM.

## What is recorded

- Sign-ins with a password or Google (including failed attempts), password resets and
  registrations.
- First-admin setup, `MOCKLET_ADMIN_EMAIL` bootstrap and `mocklet-server admin grant` /
  `revoke`.
- Changes in **Administration**: setting keys only, never values, plus telemetry actions.
- Workspaces: create, rename, delete and leave; member role changes and removals;
  invitations.
- API contracts: changed settings, such as making a contract public, and deletion; members and
  invitations; approvals and withdrawn proposals; comments deleted by somebody other than their author.
- Defects: who can open one, new passwords, members and invitations, downloaded recordings, deletion, comments
  deleted by somebody other than their author, and what administrators hid or unpublished. Titles of drafts are
  left out.
- Service users: create. Service tokens: create and revoke (never the token value).
- Templates and mocks deleted by a user (expired mocks are not recorded).
- With the [remote MCP server](mcp.md): AI client approvals and denials
  (`oauth.authorize.approved`, `oauth.authorize.denied`), issued and refreshed tokens
  (`oauth.token.issued`, `oauth.token.refreshed`), reuse of a refresh token
  (`oauth.token.reuse_detected`) and revoked clients (`oauth.grant.revoked`).

Each event has the time, action, outcome, actor (user, service token, system or CLI),
target and workspace, plus the client IP, user agent and request ID where available
(not for system and CLI events). Events can include email
addresses, IP addresses and names. Passwords, tokens and HAR data are never recorded.
Events stay after the actor or target is deleted.

## Read the log

Instance admins can call the API with their sign-in token:

```sh
curl -H "Authorization: Bearer $TOKEN" \
  "https://mocklet.example.com/api/v1/admin/audit-events?action=auth.login&outcome=failure&limit=50"
```

Filter by `action` (a trailing dot selects a prefix, for example `workspace.`),
`actor_user_id`, `outcome`, `since` (inclusive) and `until` (exclusive). Results are
newest first, 100 per page by default (`limit` up to 500); repeat the request with the
same filters and `cursor` set to `next_cursor` until it is absent. Times are RFC 3339.
Reading the log is not itself recorded.

## Send events to a SIEM

| Variable | Default | Purpose |
|---|---|---|
| `MOCKLET_AUDIT_STDOUT` | `false` | One JSON line per event (`"type":"audit"`) on stdout. Application logs stay on stderr, so a log collector can separate them. |
| `MOCKLET_AUDIT_SYSLOG` | unset | `udp://host:514`, `tcp://host:514` or `unix:///dev/log`. Facility `auth`, tag `mocklet`; info for success, warning for failure. |
| `MOCKLET_AUDIT_RETENTION` | `8760h` | How long MySQL keeps events (Go duration). `0` keeps them forever. |

How to set them:

- **Docker Compose**: in `.env` (see `compose/.env.example`), then `docker compose up -d`.
- **Kubernetes (Helm)**: `audit.stdout`, `audit.syslog` and `audit.retention` in your
  values.
- **Nomad**: add the variables to the existing `env` map in `mocklet.vars.hcl`, for
  example `MOCKLET_AUDIT_STDOUT = "true"`.

Streaming is best effort: a slow syslog collector can fill the bounded queue and drop
events, and an event that MySQL could not store is still streamed with ID `0`. Watch the
`harmockery_audit_write_failures_total` metric (see [Monitoring](monitoring.md)). The
management leader deletes expired events hourly, 1,000 rows at a time.

`mocklet-server admin grant` and `revoke` run as a separate process: their events go to
MySQL and, when those streams are enabled, to syslog and to the stdout of the command
(for example your `docker exec` terminal), not to the server container's log.

## Client IP addresses

Behind the bundled proxies (Caddy in Compose, the Helm Ingress with `trustedProxies`,
Traefik on Nomad with `trusted_proxies` matching Traefik's host address) the recorded IP
is the real client.

- If you **replace** the bundled proxy, see [Use an existing proxy](reverse-proxy.md).
- If you **add** a proxy or load balancer in front of it (for example Cloudflare), make
  the bundled proxy trust that hop: Caddy `trusted_proxies`, Traefik
  `forwardedHeaders.trustedIPs`, or your ingress controller's real-IP settings.
  Otherwise the log shows the outer proxy's address.
