# Security policy

## Report a vulnerability privately

Email [security@mocklet.io](mailto:security@mocklet.io) or open a
[confidential GitLab issue](https://gitlab.com/keystr0ke/mocklet-self-hosted/-/issues/new?issue[confidential]=true).
Check that the issue is marked confidential before submitting it. Keep vulnerability
details out of public issues, discussions and pull requests.

Include the affected component and version, installation method, steps to reproduce
and the impact you observed. Use a minimal example with synthetic data. Remove
passwords, tokens, private keys, personal data and internal addresses from any
logs or screenshots. Never attach a live `.env` file or database backup.

## What to expect

We will acknowledge the report privately, investigate and ask for details if needed.
For confirmed vulnerabilities, we will coordinate a fix and disclosure with you.
Please give us time to release a fix before publishing details.

We announce advisories in the [release notes](https://gitlab.com/keystr0ke/mocklet-self-hosted/-/releases).
Administrators with update checks enabled also see a security update banner in the
web UI. If checks are disabled or your server is offline, monitor the release notes
directly. See [supported versions](docs/support-policy.md) and [upgrade instructions](docs/compose.md#upgrade).
