# Move templates between Mocklet Cloud and your server

The Mocklet CLI copies templates, and the workspaces that hold them, from one Mocklet
server to another. Use it to move from Mocklet Cloud to a self-hosted installation,
back, or between two installations.

## What is copied

| Copied | Not copied |
|---|---|
| Workspaces (matched by name, created when missing) | Members and invitations |
| Templates: current HAR, name, description, defaults, matching rules, public-docs flag | Older template revisions |
| | Running mocks (spawn them again from the templates) |
| | Service users and tokens, instance settings, accounts |

## Steps

1. Install a Mocklet CLI release that has the `export` and `import` commands, and sign
   in to both servers with separate profiles. Workspaces can be exported and imported
   only with a user sign-in, not with a service token. Use your server's public origin
   (see [Connect clients](compose.md#connect-clients)).

   ```sh
   mocklet --profile cloud auth login
   mocklet --profile selfhost --api-base-url https://mocklet.example.com \
     --auth-base-url https://mocklet.example.com auth login
   ```

   Pass the same `--api-base-url` on the `selfhost` commands below, or set
   `MOCKLET_API_BASE_URL` and `MOCKLET_AUTH_BASE_URL` in that shell.

2. Export from the source:

   ```sh
   mocklet --profile cloud export -o mocklet-export.tar.gz
   ```

3. Preview the import, then run it:

   ```sh
   mocklet --profile selfhost --api-base-url https://mocklet.example.com import mocklet-export.tar.gz --dry-run
   mocklet --profile selfhost --api-base-url https://mocklet.example.com import mocklet-export.tar.gz
   ```

4. Invite your team to the workspaces on the new server and spawn mocks from the imported
   templates.

The bundle holds your HAR files exactly as the source stored them. Keep it private and
delete it when you are done. Import does not redact the HARs again.

Templates whose name already exists in the destination are skipped by default; use
`--on-conflict rename` or `--on-conflict fail` to change that. A single HAR must fit the
destination's upload limit (100 MiB by default).

Run `mocklet export --help` and `mocklet import --help` for every option.
