# Mocklet self-hosted

Deployment files for running [Mocklet](https://mocklet.io) in your own infrastructure:
Docker Compose, a Helm chart, Nomad jobs, example configuration and installation guides.

> **Status: not released yet.** The first public release will ship Docker Compose files and
> guides; the Helm chart and Nomad jobs follow. This README will link to them as they land.

## What is in this repository

| Path | Contents | Status |
|---|---|---|
| `compose/` | Docker Compose setup for a single VM | planned (first release) |
| `charts/mocklet/` | Helm chart for Kubernetes | planned |
| `nomad/` | Nomad job files | planned |
| `docs/` | installation, upgrade and operations guides | planned |

Releases are tagged `vX.Y.Z`, in step with the `mocklet-server` image version.

## Licenses

- **Files in this repository** (chart, Compose and Nomad files, examples, guides) are
  licensed under the [Apache License 2.0](LICENSE). You may read, change and redistribute them.
- **The Mocklet server image** (`mocklet-server`, including the web UI) will be closed source
  and free to use under the Mocklet Self-Hosted License ([draft](EULA.md), not in effect
  yet): run it inside your organization, but do not resell it, offer it as a service to third
  parties or distribute modified images. Third-party notices will ship inside the image as
  `/app/THIRD_PARTY_LICENSES`.
- The Mocklet CLI, MCP server and integrations have their own licenses in their repositories.

## Telemetry

Self-hosted Mocklet will check for new releases once a day (version and install method
only, no installation ID; can be turned off) and send telemetry only if an administrator
turns it on. The details will be
published in `docs/telemetry.md` before the first release.

## Issues and questions

This repository lives on GitLab ([keystr0ke/mocklet-self-hosted](https://gitlab.com/keystr0ke/mocklet-self-hosted))
and is mirrored to GitHub. Open issues in either place: we read and answer both, using the
same issue templates. Please report security problems privately, not in public issues:
open a [confidential issue on GitLab](https://gitlab.com/keystr0ke/mocklet-self-hosted/-/issues/new?issue[confidential]=true)
(a `SECURITY.md` with the full policy comes with the first release).

Contributions to the files in this repository are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
