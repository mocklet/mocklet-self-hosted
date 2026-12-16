# Support policy

| Mocklet release | Fixes |
|---|---|
| Latest minor version | Bug fixes and security fixes |
| Previous minor version | Security fixes for three months after the next minor is released |
| Older versions | No further fixes |

Run the latest patch of a supported minor. Use the deployment files that match
your server release. See the [upgrade and backup guide](compose.md#upgrade)
and [security reporting policy](../SECURITY.md).

## Supported Compose environment

- Docker Engine 24 or later with [Docker Compose v2.20.2](https://github.com/docker/compose/releases/tag/v2.20.2)
  or later for the optional Redis dependency
- MySQL 8.4 LTS
- A single Mocklet replica running all roles on one VM

Redis is optional for this deployment. The bundled Caddy proxy is optional if
you already provide [wildcard TLS and reverse proxying](reverse-proxy.md).
