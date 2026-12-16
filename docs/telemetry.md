# Telemetry and update checks

**Telemetry is off by default.** Separately, a daily update check is on by default.
Both requests come from the server. An administrator can change each setting in
**Administration → Telemetry**. Set `DO_NOT_TRACK=1` to disable both.

## Update check

Release builds check for new versions and security fixes at most once every 24 hours.
The server sends a GET request to `https://telemetry.mocklet.io/v1/latest`. The
`User-Agent` contains the server version and install method, for example
`mocklet-server/<version> (compose)`. There is no request body, cookie or
installation ID. The web UI tells administrators about available updates.

We keep daily counts by version and install method. If you disable this check,
follow the [release notes](https://gitlab.com/keystr0ke/mocklet-self-hosted/-/releases)
for security fixes.

## Telemetry modes

Choose a mode in the setup wizard or **Administration → Telemetry**.

| Mode | What the server sends |
|---|---|
| `off` | No telemetry reports. The update check has its own setting. |
| `minimal` | Format version (`schema`), random installation ID (`instance_id`), server version, install method (`distribution`), CPU architecture (`arch`) and `roles_mode` (`all` for Compose or `split`). |
| `extended` | The minimal report plus the usage fields below. Counts are grouped into ranges. |

| Usage field | Possible values |
|---|---|
| `users` | `0`, `1`, `2-10`, `11-50`, `51-200`, `201+` |
| `workspaces` | `0`, `1-5`, `6-20`, `21+` |
| `active_mocks` | `0`, `1-10`, `11-100`, `101-1000`, `1001+` |
| `runtime_requests_per_day` | `0`, `1-1k`, `1k-10k`, `10k-100k`, `100k+` |
| `login_methods` | `password`, `google` or both |
| `mail` | `smtp`, `resend` or `none` |
| `har_storage` | `fs`, `s3` or `none` |

With telemetry enabled, release builds send a small JSON report by POST to
`https://telemetry.mocklet.io/v1/ping`. The first report goes out 5–15 minutes
after startup, then one every 24 hours (plus or minus an hour). The server generates
the random ID at the first report. A change of installation domain generates a
new ID. The domain stays local.

The reports exclude domains, URLs, hostnames, IP addresses, names, email addresses,
HAR files, mock and template contents, request and response data, credentials,
logs, errors and environment variables.

## Inspect or disable reports

Open **Administration → Telemetry** or run `mocklet-server telemetry preview`
to inspect the effective mode and both possible reports without writing or sending
anything. With MySQL running, you can preview the reports from `compose/`.

```sh
docker compose run --rm --no-deps -e MOCKLET_ROLE=all mocklet telemetry preview
```

Mocklet also logs each sent report and saves the most recent one locally.
Treat the installation ID as private when sharing logs.

| Variable in `compose/.env` | Effect |
|---|---|
| `MOCKLET_TELEMETRY=off` | Disables reports. Use `minimal` or `extended` to opt in. |
| `MOCKLET_UPDATE_CHECK=off` | Disables only the update check. |
| `DO_NOT_TRACK=1` | Overrides both settings and locks them off. |

Run `docker compose up -d` with your usual profiles after editing. Environment
settings lock the corresponding controls in Administration. Leave the variables
unset to manage those controls in the web UI. Failed requests do not interrupt
Mocklet or prevent offline use.

## Storage and deletion

Cloudflare processes requests for Mocklet and sees the source IP in transit for
rate limiting. We do not store the IP address or country. We keep the report fields
and the dates the installation was first and last seen. Only Mocklet maintainers
can access these records. We do not sell them.

We delete an installation record after 90 days without a report. To delete it
sooner, use **Administration → Telemetry → Delete my telemetry data**. Turn
telemetry off to prevent future reports. **Reset instance ID** starts a new
identity for future reports. Daily aggregate counts contain no installation IDs
and are retained.

For privacy questions or help with deletion, email [privacy@mocklet.io](mailto:privacy@mocklet.io).
