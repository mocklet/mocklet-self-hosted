# Use an existing reverse proxy

These examples run the proxy on the Docker host. Follow the [VM and DNS setup](compose.md#prepare-the-vm)
and initialize `compose/.env`. Leave `CADDY_DNS_TOKEN` empty and omit the `caddy`
profile. From `compose/`, start Mocklet and MySQL with `docker compose up -d`.
The only published port is `127.0.0.1:8080`.

## TLS and headers

Point the main domain and wildcard at the proxy. Use DNS-01 to obtain and renew a
certificate covering **both** `mocklet.example.com` and `*.mocklet.example.com`.
A wildcard alone leaves the main host uncovered. If `MOCKLET_MOCK_DOMAIN` differs,
adjust the wildcard in DNS, TLS and the proxy rules. Include the `api.` and `app.`
aliases of the main host separately if needed.

Terminate TLS on 443, redirect HTTP to HTTPS, and forward all paths without rewriting.
Preserve `Host` for routing. At the public edge, replace client-supplied forwarding
headers with `X-Forwarded-For` set to the client IP and `X-Forwarded-Proto` set to
`https`. Mocklet needs no WebSocket configuration.

Mocklet trusts only the bundled Caddy IP by default. For your own proxy, set
`MOCKLET_TRUSTED_PROXIES` in `.env` to the proxy's source IP as seen by Mocklet.
Docker usually presents the bridge gateway for a proxy on the host. Inspect the
default project's network to find that gateway.

```sh
docker network inspect mocklet_default --format '{{(index .IPAM.Config 0).Gateway}}'
```

For example, use `MOCKLET_TRUSTED_PROXIES=172.30.0.1/32` if that is the observed
address. Use comma-separated CIDRs for multiple trusted hops. Other host processes
can share the same gateway address, so limit local access to port 8080 to trusted
processes. Apply changes with
`docker compose up -d`.

## nginx

Put both server blocks in the `http` context. Set your own certificate paths.
The 110 MiB request limit matches Mocklet's limit for HAR uploads.
The [proxy headers](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_set_header)
below assume nginx receives requests directly from clients.

```nginx
server {
    listen 80;
    server_name mocklet.example.com *.mocklet.example.com;
    return 308 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name mocklet.example.com *.mocklet.example.com;
    ssl_certificate /etc/ssl/mocklet/fullchain.pem;
    ssl_certificate_key /etc/ssl/mocklet/privkey.pem;
    client_max_body_size 110m;

    location / {
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_pass http://127.0.0.1:8080;
    }
}
```

## Traefik v3

Use the file provider with a `websecure` entry point on 443. This dynamic configuration
loads your [certificate files](https://doc.traefik.io/traefik/reference/routing-configuration/http/tls/tls-certificates/).
Traefik sets the [forwarding headers](https://doc.traefik.io/traefik/reference/routing-configuration/http/middlewares/headers/)
automatically. Keep [`forwardedHeaders.insecure`](https://doc.traefik.io/traefik/reference/install-configuration/entrypoints/)
disabled.

```yaml
tls:
  certificates:
    - certFile: /etc/ssl/mocklet/fullchain.pem
      keyFile: /etc/ssl/mocklet/privkey.pem
http:
  routers:
    mocklet:
      entryPoints: [websecure]
      rule: 'Host(`mocklet.example.com`) || HostRegexp(`^[a-z0-9-]+\.mocklet\.example\.com$`)'
      service: mocklet
      tls: {}
  services:
    mocklet:
      loadBalancer:
        passHostHeader: true
        servers:
          - url: http://127.0.0.1:8080
```

## Caddy

Use a Caddy build with the [Cloudflare module](https://github.com/caddy-dns/cloudflare)
and supply `CADDY_DNS_TOKEN` to the **host Caddy process**. Caddy manages DNS-01
and [sets the forwarding headers](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#defaults).
If your DNS provider requires several credentials, edit the `dns` line to match
its module's syntax and supply all credentials to the host process.

```caddyfile
mocklet.example.com, *.mocklet.example.com {
    tls {
        dns cloudflare {env.CADDY_DNS_TOKEN}
    }
    reverse_proxy 127.0.0.1:8080
}
```

Reload your proxy and verify `https://mocklet.example.com/health`. Follow the
[setup steps](compose.md#configure-and-start) to create the administrator, then
test a mock using its full wildcard hostname.
