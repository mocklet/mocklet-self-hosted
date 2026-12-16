# Move templates between Mocklet Cloud and your server

The Mocklet CLI copies templates, and the workspaces that hold them, from one Mocklet
server to another. Use it to move from Mocklet Cloud to a self-hosted installation,
back, or between two installations.

## What is copied

| Copied | Not copied |
|---|---|
| Workspaces (matched by exact name, created when missing) | Members and invitations |
| Templates: current HAR, name, description, defaults, matching rules, public-docs flag | Older template revisions |
| Personal templates (they stay personal) | |
| | Running mocks (spawn them again from the templates) |
| | Service users and tokens, instance settings, accounts |

## Steps

1. Install Mocklet CLI v0.6.0 or later. Create a profile for each server, then sign in
   to both. Workspaces can be exported and imported only with a user sign-in, not with a
   service token. Use your server's public origin
   (see [Connect clients](compose.md#connect-clients)).

   The CLI reads profiles from `profiles/<name>.json` in its config directory:
   `$MOCKLET_CONFIG_DIR` if set, otherwise `~/.config/mocklet` on Linux,
   `~/Library/Application Support/mocklet` on macOS and `%AppData%\mocklet` on Windows.

   ```sh
   dir="${MOCKLET_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mocklet}/profiles"
   mkdir -p "$dir"
   echo '{}' > "$dir/cloud.json"
   echo '{"api_base_url":"https://mocklet.example.com","auth_base_url":"https://mocklet.example.com"}' > "$dir/selfhost.json"

   mocklet --profile cloud auth login --google
   mocklet --profile selfhost auth login --email you@example.com --password-stdin
   ```

2. Export from the source:

   ```sh
   mocklet --profile cloud export -o mocklet-export.tar.gz
   ```

3. Preview the import, then run it:

   ```sh
   mocklet --profile selfhost import mocklet-export.tar.gz --dry-run
   mocklet --profile selfhost import mocklet-export.tar.gz
   ```

4. Invite your team to the workspaces on the new server and spawn mocks from the imported
   templates.

The bundle holds your HAR files exactly as the source stored them. Keep it private and
delete it when you are done. Import does not redact the HARs again.

Templates whose name already exists in the destination are skipped by default; use
`--on-conflict rename` or `--on-conflict fail` to change that. A single HAR must fit the
destination's upload limit (110 MiB on a self-hosted server; see
[Request body limit](sizing.md#request-body-limit-har-uploads)).

Run `mocklet export --help` and `mocklet import --help` for every option, including
`--workspace`, `--personal` and `--force`.
