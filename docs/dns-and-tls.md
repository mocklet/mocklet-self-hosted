# DNS and TLS

Mocklet routes requests by the `Host` header: the main domain serves the web UI and API,
and single-label subdomains serve mocks. Both DNS and your TLS certificate must cover the
main domain and the mock wildcard.

## Required DNS records

Point these records at your reverse proxy or load balancer (A records for IPv4; add AAAA
records only if the proxy is reachable over IPv6):

| Record | Purpose |
|---|---|
| `mocklet.example.com` | Web UI, API and sign-in (`MOCKLET_DOMAIN`). |
| `*.mocklet.example.com` | Mock hosts (`<label>.<mock_domain>`), plus `api.` and `app.` aliases when the mock domain matches `MOCKLET_DOMAIN`. |

Mocklet routes `<domain>`, `api.<domain>` and `app.<domain>` to the web UI and API. Any
other single DNS label (`[a-zA-Z0-9-]`) under the mock domain routes to the mock runtime.
`api.` and `app.` always keep priority when both domains are the same.

### Separate mock domain

To serve mocks under a different suffix, set `MOCKLET_MOCK_DOMAIN` (or `mockDomain` in
Helm, `mock_domain` in Nomad) to a bare hostname such as `mocks.example.com` without a
scheme, port, path or wildcard.

Create DNS records for:

- `mocklet.example.com` (the main domain)
- `*.mocks.example.com` (the mock wildcard)
- `api.mocklet.example.com` and `app.mocklet.example.com` if you use those aliases

Include those hostnames in your TLS certificate and proxy rules as well. When `mockDomain`
differs from `domain`, the Helm chart adds `api.<domain>` and `app.<domain>` to the Ingress
and its TLS entry automatically.

### Remote MCP server

The optional [remote MCP server](mcp.md) and its OAuth server need no DNS records or
certificates of their own: they are served by path on the main host
(`https://<domain>/mcp`, `https://<domain>/oauth/*`, `https://<domain>/.well-known/*`).
Do not create `mcp.` or `auth.` host names for them: any other single label under the
mock domain is a mock. AI clients check the certificate of the main host, so use one
from a public CA if claude.ai or ChatGPT must connect.

## Why wildcard certificates require DNS-01

Public ACME certificate authorities such as Let's Encrypt issue wildcard certificates
(`*.mocklet.example.com`) only through the **DNS-01** challenge. HTTP-01 validates a
single hostname at a time and cannot authorize a wildcard.

Your certificate must list **both** `mocklet.example.com` and `*.mocklet.example.com` as
Subject Alternative Names (SANs). A wildcard alone does not match the parent hostname.

## Obtaining a wildcard certificate by install method

- **Docker Compose**: enable `--profile caddy` to run the bundled Caddy container. It
  builds with a DNS plugin (`CADDY_DNS_MODULE`, `CADDY_DNS_PROVIDER`, `CADDY_DNS_TOKEN`)
  and renews both names automatically. See [Install with Compose](compose.md#prepare-the-vm)
  and [Caddy settings](configuration.md#caddy). If you bring your own nginx, Traefik or
  Caddy proxy, see [Use an existing reverse proxy](reverse-proxy.md).
- **Kubernetes (Helm)**: install [cert-manager](https://cert-manager.io/docs/configuration/acme/dns01/)
  with a DNS-01 `ClusterIssuer` and a `Certificate` resource that writes to the Secret named
  in `ingress.tls.secretName`. See the [Helm chart README](../charts/mocklet/README.md#dns-and-wildcard-tls)
  and [Kubernetes cloud providers](kubernetes-providers.md) for workload identity options.
- **Nomad**: run the example `nomad/traefik.nomad.hcl` job, which uses Traefik's ACME
  DNS-01 resolver (`dns_provider` and the `nomad/jobs/traefik` variable) and persists
  certificates on a host volume. See [Install on Nomad](nomad.md#ingress).

## DNS providers

Create credentials limited to editing DNS records in the target zone only. Consult your
proxy or certificate manager's provider documentation for the exact credential names:

| Provider | cert-manager (Kubernetes) | Caddy (Compose) | Traefik (Nomad) |
|---|---|---|---|
| Cloudflare | [Cloudflare solver](https://cert-manager.io/docs/configuration/acme/dns01/cloudflare/) | [`caddy-dns/cloudflare`](https://github.com/caddy-dns/cloudflare) | [Traefik ACME DNS providers](https://doc.traefik.io/traefik/reference/install-configuration/tls/certificate-resolvers/acme/#opt-acme-dnsChallenge-provider) (`cloudflare`) |
| Amazon Route 53 | [Route 53 solver](https://cert-manager.io/docs/configuration/acme/dns01/route53/) | [`caddy-dns`](https://github.com/caddy-dns) (`route53`) | [Traefik ACME DNS providers](https://doc.traefik.io/traefik/reference/install-configuration/tls/certificate-resolvers/acme/#opt-acme-dnsChallenge-provider) (`route53`) |
| Google Cloud DNS | [Cloud DNS solver](https://cert-manager.io/docs/configuration/acme/dns01/google/) | [`caddy-dns`](https://github.com/caddy-dns) (`googleclouddns`) | [Traefik ACME DNS providers](https://doc.traefik.io/traefik/reference/install-configuration/tls/certificate-resolvers/acme/#opt-acme-dnsChallenge-provider) (`gcloud`) |
| Azure DNS | [Azure DNS solver](https://cert-manager.io/docs/configuration/acme/dns01/azuredns/) | [`caddy-dns`](https://github.com/caddy-dns) (`azure`) | [Traefik ACME DNS providers](https://doc.traefik.io/traefik/reference/install-configuration/tls/certificate-resolvers/acme/#opt-acme-dnsChallenge-provider) (`azuredns`) |
| Other providers | [All DNS-01 solvers](https://cert-manager.io/docs/configuration/acme/dns01/) | [Caddy DNS modules](https://github.com/caddy-dns) | [Traefik ACME DNS providers](https://doc.traefik.io/traefik/reference/install-configuration/tls/certificate-resolvers/acme/#opt-acme-dnsChallenge-provider) |

On Cloudflare, start with DNS-only (unproxied) records. Proxied wildcard records work on
all plans, but Universal SSL covers only one subdomain level, so a proxied
`*.mocklet.example.com` needs Advanced Certificate Manager, and `MOCKLET_TRUSTED_PROXIES`
must then include [Cloudflare's IP ranges](https://www.cloudflare.com/ips/).

## Private and internal certificate authorities

On private networks where public ACME cannot reach or validate your DNS zone, issue a
certificate from your internal CA with SANs for `<domain>` and `*.<mock_domain>` (plus
`api.<domain>` and `app.<domain>` if `MOCKLET_MOCK_DOMAIN` differs):

- **Reverse proxy (Compose / Nomad)**: mount the certificate chain and private key into
  your proxy (nginx, Traefik or Caddy) and omit automatic ACME issuance. See
  [Use an existing reverse proxy](reverse-proxy.md).
- **Kubernetes**: store the certificate and key in a `kubernetes.io/tls` Secret (or use a
  cert-manager CA/Vault issuer) and set `ingress.tls.secretName` to that Secret.

Every client that talks to Mocklet must trust the internal CA root certificate: user
browsers, the browser extension, the Mocklet CLI, the MCP server, and any application or
test suite sending requests to mock URLs.

## Verify DNS and TLS

Replace `mocklet.example.com` with your `MOCKLET_DOMAIN` and `MOCKLET_MOCK_DOMAIN`:

```sh
dig +short mocklet.example.com
dig +short test.mocklet.example.com
```

Both queries must resolve to your proxy or load balancer address.

Verify HTTPS on the main host and on an arbitrary single-label mock host:

```sh
curl -fsS https://mocklet.example.com/health
curl -I https://anything.mocklet.example.com/
```

The `/health` check should return HTTP 200. The request to `anything.<mock_domain>` should
complete TLS verification without certificate errors and get an HTTP response from
Mocklet rather than from your proxy (confirming wildcard DNS, TLS and `Host` forwarding
all work).
