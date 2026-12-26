# Mocklet self-hosted

Run [Mocklet](https://mocklet.io) on your own infrastructure with the deployment
files and installation guides in this repository.

> The server image is released: `mocklet/mocklet` on Docker Hub, mirrored to `ghcr.io/mocklet/mocklet`, signed with cosign.
> Full documentation: [docs.mocklet.io/self-hosting](https://docs.mocklet.io/self-hosting/).

## What is in this repository

| Path | Contents | Status |
|---|---|---|
| [`compose/`](compose/) | Docker Compose setup for a single VM | available |
| [`charts/mocklet/`](charts/mocklet/) | Helm chart for Kubernetes | available |
| [`compose/runner/`](compose/runner/), [`charts/mocklet-runner/`](charts/mocklet-runner/) | Hybrid runner for Mocklet Cloud workspaces (Compose and Helm) | available |
| [`nomad/`](nomad/) | Nomad job files (Mocklet, example MySQL and Traefik) | available |
| [`docs/mcp.md`](docs/mcp.md) | Remote MCP server (optional) for Claude, ChatGPT, Claude Code, Codex and Cursor: Compose profile `mcp`, Helm `mcp.enabled`, Nomad `mcp_enabled` | off by default; needs the server release with the OAuth server |
| [`docs/`](docs/) | Installation, upgrade and operations guides | available |

Releases are tagged `vX.Y.Z`, in step with the server release. The image tag drops the
`v` (`mocklet/mocklet:1.6.1`); Helm charts are published to
`oci://registry.gitlab.com/keystr0ke/mocklet-self-hosted/charts`.

## Quick start

The server image is published as `mocklet/mocklet` on Docker Hub, mirrored to
`ghcr.io/mocklet/mocklet`, and signed with cosign
([verify it](docs/security.md#images-updates-and-vulnerability-reporting) with [`cosign.pub`](cosign.pub)).

Start in the repository root on a VM with Docker Engine 24+, Compose v2.20.2+ and OpenSSL.
Point your domain and its wildcard at the VM and open TCP ports 80 and 443.
Open UDP port 443 for HTTP/3.
In the editor, set `MOCKLET_DOMAIN` and the [scoped Cloudflare DNS token](docs/compose.md#prepare-the-vm)
(`CADDY_DNS_TOKEN`). The image and its version are already set to this release.

```sh
cd compose
./scripts/init-env.sh
"${EDITOR:-vi}" .env
docker compose --profile caddy up -d
docker compose logs mocklet | grep -i "setup token"
```

Open `https://<domain>/setup` and enter the token to create the first administrator.
Keep the token and `.env` private.

- [Install with Compose, connect clients, upgrade, back up and restore](docs/compose.md)
- [Install on Kubernetes with the Helm chart](charts/mocklet/README.md) ([EKS, GKE and AKS notes](docs/kubernetes-providers.md))
- [Install on Nomad](docs/nomad.md)
- [Use an existing nginx, Traefik or Caddy proxy](docs/reverse-proxy.md)
- [Configure Mocklet](docs/configuration.md)
- [DNS and wildcard TLS](docs/dns-and-tls.md)
- [Sign-in, Google OAuth and administrators](docs/sign-in.md)
- [Email delivery (SMTP and Resend)](docs/email.md)
- [HAR storage (filesystem and S3)](docs/storage.md)
- [Sizing, scaling and timeouts](docs/sizing.md)
- [Monitoring, metrics and logs](docs/monitoring.md)
- [Security hardening](docs/security.md)
- [Audit log](docs/audit-log.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Move templates from Mocklet Cloud](docs/migrate-from-cloud.md)
- [Serve Mocklet Cloud mocks inside your network with the hybrid runner](docs/hybrid-runner.md)
- [Connect AI clients with the remote MCP server (optional)](docs/mcp.md)
- [Check supported versions](docs/support-policy.md)

## Licenses

- **Files in this repository** (chart, Compose and Nomad files, examples, guides) are
  licensed under the [Apache License 2.0](LICENSE). You may read, change and redistribute them.
- **The Mocklet server image** (`mocklet/mocklet`, including the web UI) is closed source
  and free to use under the [Mocklet Self-Hosted License](EULA.md), which takes effect with the
  first release: run it inside your organization (or operate a dedicated installation for a
  client), but do not resell it, offer it as a public or multi-customer service or distribute
  modified images. Third-party notices will ship inside the image as
  `/app/THIRD_PARTY_LICENSES`.
- The Mocklet CLI, MCP server and integrations have their own licenses in their repositories.

## Telemetry

Telemetry is off by default. The daily update check sends the version and install
method without an installation ID. [See what is sent and how to disable both](docs/telemetry.md).

## Issues and questions

This repository lives on [GitLab](https://gitlab.com/keystr0ke/mocklet-self-hosted)
and is mirrored to GitHub. We read and answer issues on both platforms.
[Report vulnerabilities privately](SECURITY.md).

See [CONTRIBUTING.md](CONTRIBUTING.md) to contribute to the deployment files.
