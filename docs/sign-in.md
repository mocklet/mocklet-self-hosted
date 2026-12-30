# Sign-in and access control

Mocklet supports email/password sign-in and Google OAuth. Most sign-in settings can be
changed in **Administration** without restarting the server. Any non-blank environment
variable overrides the saved setting and locks that control in the web UI.

## Sign-in methods

- **Email and password**: two-step registration (`start` sends a confirmation link,
  `complete` sets the password) followed by password sign-in. Requires working
  [email delivery](email.md) for public sign-up and password resets. Password resets revoke
  existing JWT sessions.
- **Google OAuth**: uses your own Google OAuth 2.0 client. Works even when email delivery
  is disabled.

Settings saved in **Administration** are stored in MySQL; secrets are encrypted with
`MOCKLET_SECRET_KEY`. Management and auth poll for changes roughly every 10 seconds, so
updates apply without restarting.

## First administrator

Every new installation needs an instance administrator. Choose one of two methods.

### Setup wizard (default)

By default (`MOCKLET_SETUP=on`), an installation with no administrator prompts for setup
at `https://<domain>/setup`:

1. Start Mocklet without `MOCKLET_ADMIN_EMAIL` or `MOCKLET_ADMIN_PASSWORD`.
2. If you left `MOCKLET_SETUP_TOKEN` unset, Mocklet generates a token once per
   installation, stores it in MySQL, and logs it at warn level on every start while setup
   is pending. Read it from the logs:
   - Compose: `docker compose logs mocklet | grep -i "setup token"`
   - Kubernetes: `kubectl -n mocklet logs deploy/mocklet | grep -i "setup token"`
   - Nomad: `nomad alloc logs -task server <alloc-id> | grep -i "setup token"`
3. Alternatively, set `MOCKLET_SETUP_TOKEN` yourself (at least 32 characters after trimming
   spaces). Mocklet never logs a supplied token.
4. Open `https://<domain>/setup`, enter the token and create the first administrator.

Setup completes once and never reopens, even if all administrators are later revoked.
Setup submissions are rate-limited to 5 attempts per client IP every 10 minutes on each
replica, so make sure `MOCKLET_TRUSTED_PROXIES` is configured accurately.

### Bootstrap via environment variables

For automated deployments, set both `MOCKLET_ADMIN_EMAIL` and `MOCKLET_ADMIN_PASSWORD`:

- If the account does not exist, Mocklet creates it as an instance administrator.
- If an account with that email already exists, Mocklet promotes it to instance
  administrator on every start and keeps its existing password.
- Only use a mailbox you control. Anyone who can sign in as that address (including via
  Google sign-in) gets administrator access.
- Remove both variables and recreate the container or pod after provisioning so the
  account is not promoted again on future restarts.

To disable the setup wizard completely, set `MOCKLET_SETUP=off`. On a fresh production
install with `MOCKLET_SETUP=off`, you must also configure `EMAIL_PROVIDER` explicitly (set
`EMAIL_PROVIDER=none` to keep email off).

## Google OAuth

Mocklet uses your own Google Cloud OAuth 2.0 client. See Google's
[OAuth 2.0 for Web Server Applications](https://developers.google.com/identity/protocols/oauth2/web-server)
documentation for creating a Web application client.

1. Set the client's **Authorized redirect URI** to the exact value of
   `GOOGLE_REDIRECT_URL`, using your public hostname over HTTPS:

   ```text
   https://mocklet.example.com/api/v1/auth/google/callback
   ```

2. Verify `APP_PUBLIC_URL` is set to your public HTTPS web origin (for example
   `https://mocklet.example.com`). The OAuth callback posts the login message to
   `APP_PUBLIC_URL`, and saving Google credentials in Administration requires an HTTPS
   `APP_PUBLIC_URL`.
3. Provide the credentials in one of two ways:
   - **In Administration**: enter the Client ID and Client secret in **Administration**.
     That page displays the redirect URI to register with Google. You can also set
     `GOOGLE_REDIRECT_URL` in the environment ahead of time.
   - **Via environment variables**: set all three variables together:

     ```sh
     GOOGLE_CLIENT_ID=<your-client-id>.apps.googleusercontent.com
     GOOGLE_CLIENT_SECRET=<your-client-secret>
     GOOGLE_REDIRECT_URL=https://mocklet.example.com/api/v1/auth/google/callback
     ```

In production, `GOOGLE_REDIRECT_URL` must be an absolute HTTPS URL.

## Restrict allowed email domains

Set `ALLOWED_EMAIL_DOMAINS` (or configure it in **Administration**) to a comma-separated
list of bare domains, such as:

```sh
ALLOWED_EMAIL_DOMAINS=example.com,subsidiary.example.org
```

This restriction applies to both email/password sign-up and Google sign-in. Leaving it
empty allows any email domain.

## Disable public sign-up

Set `SIGNUP_ENABLED=false` (or toggle it in **Administration**) to close public
email/password registration. The default is `true`, and it takes effect only when email
delivery is configured.

When public sign-up is off (or when email is disabled), nobody can create an email and
password account, and invitations to workspaces, API contracts and defects only add people who already have
an account. New team members can still sign in with Google when it is configured (the email domain
limit applies). If neither email nor Google sign-in is available, only the first
administrator created during setup has an account.

## AI clients and OAuth

With the optional [remote MCP server](mcp.md), Mocklet also acts as an OAuth 2.1
authorization server for AI clients (Claude, ChatGPT, Claude Code, Codex, Cursor):

1. The client opens `https://<domain>/oauth/authorize` in the browser. The user signs in
   as usual (password or Google; the same sign-up and email domain rules apply).
2. The consent screen shows the client's name, the host it redirects to and the
   requested access: `mocklet:read` (read-only tools) and `mocklet:write`. Approve or deny.
3. The client receives an access token for one hour and a refresh token for 30 days of
   inactivity. The tokens are valid only for the MCP server, never for the Mocklet API.

The client acts with the user's workspace roles. A user without access to a workspace
cannot reach it through a client either.

**Connected apps.** Each user sees the clients they approved in **Settings → Connected
apps** and can revoke them. Revoking stops the client within five minutes. Approvals,
issued tokens and revocations are recorded in the [audit log](audit-log.md).

**Service tokens instead of OAuth.** Clients that cannot run the OAuth flow can send a
service token as `Authorization: Bearer mst_...` to `https://<domain>/mcp`. Create it for
a service user in the web app under **Settings → Service users**. It has the same access as with
the CLI.

**Signing key.** Mocklet signs access tokens with an EC P-256 key. Unless you set
`OAUTH_SIGNING_KEY`, it generates the key on first start and keeps it in MySQL, encrypted
with `MOCKLET_SECRET_KEY`. Back up `MOCKLET_SECRET_KEY` with the database.

## Manage administrators

List, grant or revoke instance administrator access with the `mocklet-server admin`
subcommand using the same database environment as the running server:

```sh
mocklet-server admin list
mocklet-server admin grant user@example.org
mocklet-server admin revoke user@example.org
```

- `admin grant` requires an existing user account.
- `admin revoke` refuses to remove the last remaining administrator.
- If an account is still listed in `MOCKLET_ADMIN_EMAIL`, revoking it lasts only until the
  next server restart unless you also remove `MOCKLET_ADMIN_EMAIL`.

Run these commands inside your deployment environment:

- **Compose**: `docker compose exec mocklet mocklet-server admin list`
- **Kubernetes**: `kubectl -n mocklet exec deploy/mocklet -- mocklet-server admin list`
- **Nomad**: `nomad alloc exec -task server <alloc-id> mocklet-server admin list`
