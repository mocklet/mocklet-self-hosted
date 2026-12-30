# Email delivery

Mocklet sends transactional email for two-step sign-up confirmation, password resets and
invitations to workspaces, API contracts and defects, and tells administrators about reports of defects. You can
configure delivery in **Administration** (saved in MySQL
with secrets encrypted by `MOCKLET_SECRET_KEY`) or through environment variables.

Setting an environment variable overrides the value stored in MySQL and locks that field
in **Administration**. Supplying a secret (`SMTP_PASSWORD` or `EMAIL_API_KEY`) through the
environment also locks the related connection settings. Changing `EMAIL_PROVIDER` or an
SMTP destination (`SMTP_HOST`, `SMTP_PORT`, `SMTP_TLS`) in **Administration** clears saved
credentials unless you enter new ones in the same save.

## SMTP settings and TLS modes

Set `EMAIL_PROVIDER=smtp` and configure your relay:

| Variable | Default | Purpose |
|---|---|---|
| `EMAIL_PROVIDER` | `memory` (server default) | Set to `smtp`, `resend` or `none` in production. With Docker Compose or Helm and the setup wizard on, leaving it unset means email is off, not `memory`. |
| `EMAIL_FROM` | `no-reply@harmockery.local` | Sender address; may include a display name such as `Mocklet <noreply@example.com>`. |
| `SMTP_HOST` | Unset | Required when `EMAIL_PROVIDER=smtp`. |
| `SMTP_PORT` | `587` | Relay port (`1`–`65535`). |
| `SMTP_USERNAME` | Unset | Optional AUTH PLAIN username. Forbidden when `SMTP_TLS=none`. |
| `SMTP_PASSWORD` | Unset | Optional AUTH PLAIN password. Forbidden when `SMTP_TLS=none`. |
| `SMTP_TLS` | `starttls` | Transport security: `starttls`, `tls` or `none`. |
| `SMTP_TIMEOUT` | `10s` | Dial and delivery timeout. |

Choose the `SMTP_TLS` mode that matches the port your relay expects:

- `starttls` (default, commonly port `587`): opens a plain connection and upgrades with
  STARTTLS before sending credentials or mail.
- `tls` (commonly port `465`): uses implicit TLS from the start of the connection.
- `none` (commonly port `25` on an internal relay): sends unencrypted. Mocklet rejects
  `SMTP_USERNAME` and `SMTP_PASSWORD` when `SMTP_TLS=none` so credentials are never sent
  in clear text.

## Provider examples

Check each provider's documentation for the exact regional hostname, port and sender
verification requirements.

### Corporate or internal relay

Unauthenticated relay on a private network:

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <mocklet@example.com>"
SMTP_HOST=mail-relay.internal.example.com
SMTP_PORT=25
SMTP_TLS=none
```

Authenticated relay with STARTTLS:

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <mocklet@example.com>"
SMTP_HOST=smtp.example.com
SMTP_PORT=587
SMTP_TLS=starttls
SMTP_USERNAME=mocklet-relay
SMTP_PASSWORD=<password>
```

### Amazon SES SMTP

Create SMTP credentials in Amazon SES and use the SMTP endpoint for your AWS region. See
[Using SMTP to send email via Amazon SES](https://docs.aws.amazon.com/ses/latest/dg/send-email-smtp.html).

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <noreply@example.com>"
SMTP_HOST=email-smtp.<region>.amazonaws.com
SMTP_PORT=587
SMTP_TLS=starttls
SMTP_USERNAME=<ses-smtp-username>
SMTP_PASSWORD=<ses-smtp-password>
```

### SendGrid

SendGrid accepts SMTP submission using a scoped API key as the password. See
[SendGrid SMTP setup](https://www.twilio.com/docs/sendgrid/for-developers/sending-email/integrating-with-the-smtp-api) for the
current host, username and port details.

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <noreply@example.com>"
SMTP_HOST=smtp.sendgrid.net
SMTP_PORT=587
SMTP_TLS=starttls
SMTP_USERNAME=apikey
SMTP_PASSWORD=<sendgrid-api-key>
```

### Mailgun

Use the US or EU SMTP hostname and domain SMTP credentials from your Mailgun domain
configuration. See [Mailgun SMTP relay](https://documentation.mailgun.com/docs/mailgun/user-manual/smtp-segment/smtp-relay/).

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <noreply@example.com>"
SMTP_HOST=smtp.mailgun.org        # or smtp.eu.mailgun.org for EU
SMTP_PORT=587
SMTP_TLS=starttls
SMTP_USERNAME=<mailgun-smtp-login>
SMTP_PASSWORD=<mailgun-smtp-password>
```

### Microsoft 365

Prefer an Exchange Online relay connector. Mocklet authenticates with `AUTH PLAIN`
(username and password), and Microsoft is retiring Basic authentication for SMTP client
submission, so a mailbox password may stop working. If your tenant still allows it, use
authenticated SMTP submission (STARTTLS on port `587`) with an account enabled for SMTP AUTH
whose address matches `EMAIL_FROM`. See
[Send email from an application using Microsoft 365](https://learn.microsoft.com/en-us/exchange/mail-flow-best-practices/how-to-set-up-a-multifunction-device-or-application-to-send-email-using-microsoft-365)
and [Authenticated client SMTP submission](https://learn.microsoft.com/en-us/exchange/clients-and-mobile/authenticated-client-smtp-submission).

```sh
EMAIL_PROVIDER=smtp
EMAIL_FROM="Mocklet <mocklet@example.com>"
SMTP_HOST=smtp.office365.com
SMTP_PORT=587
SMTP_TLS=starttls
SMTP_USERNAME=mocklet@example.com
SMTP_PASSWORD=<mailbox-password>
```

### Resend

Mocklet has a built-in Resend API backend. Verify your sending domain in Resend and create
an API key. See the [Resend documentation](https://resend.com/docs).

```sh
EMAIL_PROVIDER=resend
EMAIL_FROM="Mocklet <noreply@example.com>"
EMAIL_API_KEY=<resend-api-key>
```

## No-email mode

Set `EMAIL_PROVIDER=none` to run without outbound email (this is required on a fresh
production install if you disable the setup wizard with `MOCKLET_SETUP=off`).

When email delivery is off:

- Public email/password sign-up is unavailable even if `SIGNUP_ENABLED=true`.
- Self-service password reset is unavailable.
- Invitations to workspaces, API contracts and defects are not emailed. Mocklet shows the link after you create an
  invitation, so that you can send it yourself. For a workspace, the page may say that the invitation was
  emailed; it was not. Invitees need an existing account or Google sign-in. See
  [Sign-in and access control](sign-in.md#disable-public-sign-up).
- Google OAuth sign-in continues to work.

## Test email delivery

Open **Administration** and use the test email action (`POST /api/v1/admin/settings/test-email`).
Mocklet sends a test message to your own administrator address. You can test unsaved
settings before saving them (limited to 5 test emails per minute per admin on each
management replica).

Changes saved in **Administration** reload automatically within about 10 seconds without a
restart. If saved email settings are invalid at startup, Mocklet logs an error and starts
with delivery off; if a live reload fails, it logs an error and keeps the previous mailer.

## Troubleshooting

- **Timeouts or connection refused**: many cloud providers block outbound TCP port `25` by
  default, and some restrict `465` or `587`. Check VM firewalls, cloud security groups and
  Kubernetes `networkPolicy.egress.extraRules` (when egress network policies are enabled).
- **TLS handshake errors**: verify `SMTP_TLS` matches the port (`starttls` for `587`,
  `tls` for `465`). Do not set `SMTP_USERNAME` or `SMTP_PASSWORD` with `SMTP_TLS=none`.
- **Messages rejected or marked as spam**: publish SPF, DKIM and DMARC records for the
  domain in `EMAIL_FROM`, and confirm the sender address or domain is verified with your
  mail provider.
- **Settings locked in Administration**: remove the corresponding environment variables
  (and recreate the container or pod) if you want to manage email in the web UI instead.
