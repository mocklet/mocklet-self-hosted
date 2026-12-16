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
- Service users and service tokens: create and revoke (never the token value).
- Templates and mocks deleted by a user (expired mocks are not recorded).

Each event has the time, action, outcome, actor (user, service token, system or CLI),
target, workspace, client IP, user agent and request ID. Events can include email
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
newest first; repeat the request with `cursor` set to `next_cursor` until it is absent.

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
- **Nomad**: in the `env` map of `mocklet.vars.hcl`, for example
  `env = { MOCKLET_AUDIT_STDOUT = "true" }`.

Streaming is best effort: a slow syslog collector can fill the bounded queue and drop
events, and an event that MySQL could not store is still streamed with ID `0`. Watch the
`harmockery_audit_write_failures_total` metric (see [Monitoring](monitoring.md)).

`mocklet-server admin grant` and `revoke` run as a separate process: their events go to
MySQL, to syslog when configured, and to the stdout of the command (for example your
`docker exec` terminal), not to the server container's log.

## Client IP addresses

Behind the bundled proxies (Caddy in Compose, the Helm Ingress with
`trustedProxies`, Traefik on Nomad) the recorded IP is the real client. If you put
another proxy in front, list it in `MOCKLET_TRUSTED_PROXIES` (see
[Use an existing proxy](reverse-proxy.md)); otherwise the log shows the proxy's address.
