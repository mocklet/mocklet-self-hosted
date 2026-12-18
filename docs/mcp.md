# Remote MCP server

The remote MCP server lets AI clients use Mocklet over HTTPS: Claude (claude.ai and
Claude Desktop), ChatGPT, Claude Code, Codex, Cursor and other clients that support the
[Model Context Protocol](https://modelcontextprotocol.io) streamable HTTP transport.
Users sign in with their Mocklet account through OAuth and approve the client; the
client then works with their workspaces, templates and mocks with the same roles as in
the web UI.

It is an optional component and **off by default**. When you turn it on, two things are
added to your installation:

- an `mcp` container or pod (image `mocklet/mcp`, port `8087`);
- the OAuth 2.1 authorization server inside the Mocklet server (`MOCKLET_OAUTH=on`), with an
  internal token-exchange listener on port `8090` that the proxy never publishes.

Everything is served on your main domain, by path. No new DNS names or certificates
are needed:

| URL | Served by |
|---|---|
| `https://<domain>/mcp` | MCP server: the URL you give to AI clients |
| `https://<domain>/.well-known/oauth-protected-resource/mcp` | MCP server: protected resource metadata |
| `https://<domain>/uploads/*`, `https://<domain>/downloads/*` | MCP server: HAR uploads and downloads by signed link |
| `https://<domain>/.well-known/oauth-authorization-server` | Mocklet: OAuth metadata (the issuer is `https://<domain>`) |
| `https://<domain>/oauth/*` | Mocklet: authorize, token, register (DCR), revoke |
| `https://<domain>/.well-known/jwks.json` | Mocklet: public keys of the token signing key |
| `https://<domain>/oauth/consent` | Mocklet web UI: the consent screen |

Mock hosts (`<label>.<mock_domain>`) are not affected: every path of a mock host still
goes to the mock.

The stdio MCP server (`MOCKLET_API_URL` and a service token on the user's machine) keeps
working as before and needs none of this. See [Connect clients](compose.md#connect-clients).

## Requirements

<!-- TODO(release): replace the planned versions with the released ones. -->

- **Mocklet server 1.2.0 or later**, the first release with the OAuth server. Older
  servers ignore `MOCKLET_OAUTH`. See the [compatibility matrix](support-policy.md#remote-mcp-server).
- **MCP server image `mocklet/mcp` 1.8.0 or later** (mirror: `ghcr.io/mocklet/mcp`),
  signed with the same [cosign key](../cosign.pub) as the server image.
- HTTPS on the main domain with a certificate that clients trust.
- A proxy that streams responses: no response buffering on `/mcp` and a read timeout
  of at least 300 seconds. The bundled Caddy, the Helm chart's nginx Ingress annotations
  and the Nomad Traefik tags already do this; for your own proxy see
  [Reverse proxy](reverse-proxy.md#remote-mcp-server).

## Limitations

- **claude.ai, Claude Desktop and ChatGPT connect from their own clouds.** Your instance
  must be reachable from the internet for them. Installations reachable only inside your
  network can use Claude Code, Codex, Cursor and other clients that run on the user's
  machine.
- **Client registration.** Mocklet accepts OAuth Client ID Metadata Documents (CIMD) and
  Dynamic Client Registration (DCR). CIMD needs outbound HTTPS from the Mocklet server to
  the client's metadata URL (for example `https://claude.ai/...`); without internet
  access, clients fall back to DCR.
- **File uploads from Claude.** Claude's file upload extension works only for connectors
  listed in Claude's directory, which is Mocklet Cloud. With a self-hosted server, tools
  take a HAR file as inline content (`har_content`) or through a one-time upload link
  (`create_upload_url`).
- **HAR size.** 5 MiB per HAR file by default (`MCP_MAX_HAR_BYTES`, up to 100 MiB).

## Turn it on

### Docker Compose

Upgrade to a server release with the OAuth server first. Then, in `compose/`:

```sh
./scripts/init-env.sh        # adds MOCKLET_MCP_INTERNAL_TOKEN and MCP_UPLOAD_HMAC_KEY if missing
"${EDITOR:-vi}" .env         # set MOCKLET_MCP=on
docker compose --profile caddy --profile mcp up -d
```

Add `--profile mcp` to every later `up`, `ps`, `pull` and `down` command, next to your
other profiles. `MOCKLET_MCP=on` turns on the OAuth server in Mocklet and the MCP routes
in the bundled Caddy; the `mcp` profile starts the MCP container. Set both: the profile
alone leaves `/mcp` with Mocklet, and the setting alone makes the MCP paths return `502`.
Use exactly `on`, or leave it empty: other values are not supported.

Uploaded HAR files are kept in a memory-backed `tmpfs` in the MCP container
(`MCP_UPLOAD_TMPFS_SIZE`, default `512m`) until a tool uses them or they expire. To keep them in S3
instead, set `MCP_UPLOAD_STORAGE=s3` and the `MCP_S3_*` settings
([storage](storage.md#mcp-uploads)). With the `redis` profile, set
`MCP_REDIS_ADDR=redis:6379` to keep rate limits in Redis.

The MCP container calls the API directly at `http://mocklet-api:8080` and sends your
domain as the `Host` header (`MOCKLET_API_HOST`), because Mocklet answers the API only for
its own host name. Nothing leaves the VM. The MCP container has a fixed address on the
Compose network (`MOCKLET_MCP_IP`, default `172.30.0.253`), which is added to the default
`MOCKLET_TRUSTED_PROXIES` while `MOCKLET_MCP=on`, so Mocklet's rate limits and audit log
see the AI client's address rather than the MCP container's. If you set
`MOCKLET_TRUSTED_PROXIES` yourself, add `<MOCKLET_MCP_IP>/32` to it.

With your own proxy instead of Caddy, route the MCP paths to `127.0.0.1:8087`: publish
the port with a [Compose override](https://docs.docker.com/compose/how-tos/multiple-compose-files/merge/)
(`ports: ["127.0.0.1:8087:8087"]` on the `mcp` service) and follow
[Reverse proxy](reverse-proxy.md#remote-mcp-server). Set `MCP_TRUSTED_PROXIES` to your
proxy's source address, as for `MOCKLET_TRUSTED_PROXIES`.

### Kubernetes (Helm)

```yaml
mcp:
  enabled: true        # also turns on the OAuth server (oauth.enabled)
```

The chart adds the `<release>-mcp` Deployment and Service, a second Ingress for the MCP
paths on `<domain>` with nginx annotations that turn off buffering
(`mcp.ingress.annotations`), a Secret with the token-exchange token and the upload signing
key, and, when enabled, a NetworkPolicy, a PodDisruptionBudget and a ServiceMonitor for
the MCP pods. The token-exchange port `8090` gets its own `ClusterIP` Service,
`<release>-internal`, whatever `service.type` is, and is never added to the Ingress.

The MCP pods call the API directly at the Mocklet Service (`http://<release>:8080`) and
send `<domain>` as the `Host` header (`MOCKLET_API_HOST`), because Mocklet answers the API
only for its own host name. `mcp.apiUrl` overrides the URL. Mocklet then sees the MCP
pod as the client: to keep the AI client's address in rate limits and the audit log,
`trustedProxies` must also cover the MCP pods (usually the same pod CIDR as the Ingress
controller). With `networkPolicy.egress.enabled`, the MCP pods may use TCP 443 for S3
(`mcp.networkPolicy.allowHttpsEgress`).

`mcp.allowedOrigins` adds browser origins to the defaults (claude.ai, claude.com,
chatgpt.com). The MCP Ingress copies only the `ingress.annotations` keys listed in
`mcp.ingress.inheritAnnotations` (the ingress class and TLS redirects by default), so
cert-manager and authentication annotations stay on the main Ingress. When you raise
`mcp.maxHarBytes`, raise `nginx.ingress.kubernetes.io/proxy-body-size` in
`mcp.ingress.annotations` with it, to at least `maxHarBytes` plus a third (inline HAR
content is base64-encoded). With GitOps (`helm template`, Argo CD), create the Secret
yourself and set `mcp.existingSecret`: the generated one relies on `lookup`.

One MCP replica with uploads in an `emptyDir` is the default. For more replicas, set
`mcp.uploadStorage: s3` (it uses the `s3.*` connection; `mcp.s3Bucket` can name a
separate bucket) and `redis.enabled: true`. All values: [Helm chart README](../charts/mocklet/README.md#remote-mcp-server).

### Nomad

Add the two secrets to the Nomad Variable, then set `mcp_enabled = true` in your
variable file and run the job again:

```sh
./nomad/scripts/init-variables.sh --add-mcp   # new installations already have them
nomad job run -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl
```

The MCP task calls the first registered Mocklet address directly and sends `<domain>` as
the `Host` header. Add the MCP clients' addresses to `trusted_proxies` so that Mocklet
keeps the AI client's address. See [Nomad](nomad.md#remote-mcp-server).

The job gets a `mcp` group (service `mocklet-mcp` with Traefik path rules on `<domain>`)
and the server task a dynamic `internal` port registered as `mocklet-internal` without
Traefik tags; the MCP task finds it through service discovery. Keep that port reachable
only from the Nomad clients. More than one MCP allocation needs `redis_addr` and
`mcp_upload_storage = "s3"`. See [Install on Nomad](nomad.md#remote-mcp-server).

## Connect AI clients

Use `https://<domain>/mcp` (for example `https://mocklet.example.com/mcp`). The first
connection opens the Mocklet sign-in and consent page in the browser; after approval,
the client gets its own tokens.

- **Claude (claude.ai, Claude Desktop):** Settings → Connectors → Add custom connector,
  enter the URL and click Connect.
- **ChatGPT:** Settings → Apps & Connectors → Advanced settings → turn on Developer mode,
  then create a connector with the URL and OAuth authentication.
- **Claude Code:** `claude mcp add --transport http mocklet https://mocklet.example.com/mcp`,
  then run `/mcp` in Claude Code and choose Authenticate.
- **Codex:** `codex mcp add mocklet --url https://mocklet.example.com/mcp`, then
  `codex mcp login mocklet`.
- **Cursor:** add the server to `~/.cursor/mcp.json` and click Connect in Settings → MCP:

  ```json
  { "mcpServers": { "mocklet": { "url": "https://mocklet.example.com/mcp" } } }
  ```

Clients that cannot run OAuth can send a service token instead:
`Authorization: Bearer mst_...` ([service tokens](sign-in.md#ai-clients-and-oauth)).

Users see and revoke connected clients in **Settings → Connected apps**. A revoked client
stops working within five minutes.

## Check the installation

```sh
# Protected resource metadata, from the MCP server
curl -fsS https://mocklet.example.com/.well-known/oauth-protected-resource/mcp
# Authorization server metadata, from Mocklet
curl -fsS https://mocklet.example.com/.well-known/oauth-authorization-server
# Without a token: 401 with WWW-Authenticate: Bearer resource_metadata="..."
curl -sS -o /dev/null -D - -X POST https://mocklet.example.com/mcp \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"ping"}'
```

The first response must have `"resource": "https://mocklet.example.com/mcp"` and list
`https://mocklet.example.com` in `authorization_servers`. The second must have
`"issuer": "https://mocklet.example.com"`. If an issuer or resource URL shows `http://` or
an internal host name, set `OAUTH_ISSUER` and `MCP_PUBLIC_URL` (Helm: `oauth.issuer`,
`mcp.publicUrl`; Nomad: `oauth_issuer`, `mcp_public_url`).

## Debug

- **Logs.** `docker compose logs mcp` (Helm: `kubectl logs deploy/<release>-mcp`; Nomad:
  `nomad alloc logs -task mcp <alloc-id>`). The MCP server logs JSON lines without tokens or
  HAR content. OAuth errors are in the Mocklet server logs and in the [audit log](audit-log.md)
  (`oauth.*` events).
- **Common problems:** see [Troubleshooting](troubleshooting.md#remote-mcp-server).
- **Metrics:** see [Monitoring](monitoring.md#remote-mcp-server).

## Turn it off

Set `MOCKLET_MCP=` (empty), remove the container with `docker compose rm -sf mcp` and
run `docker compose up -d` with your other profiles (Helm: `mcp.enabled: false`; Nomad:
`mcp_enabled = false`). Clients lose access at once. Grants and DCR clients stay in MySQL
and work again when you turn the server back on.
