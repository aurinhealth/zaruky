# E-mail inbox

Users forward a receipt e-mail to their own address `<id>@warrantyguard.com` and the app adds it.

- **Cloudflare Email Routing** on the domain sends every address (catch-all) to this Worker.
- The Worker (`src/index.js`) picks the receipt out of the e-mail (the invoice PDF, else the
  largest picture, else the HTML body) and keeps it in the R2 bucket `zaruky-inbox`
  under `mail/<id>/`.
- The app downloads waiting receipts over HTTPS, adds them, and deletes them from R2.

## Addresses and access

The app makes a random secret once (iCloud Keychain, so the user's devices share it).
The inbox id is the first 50 bits of SHA-256(secret), written with the 32 characters
`abcdefghijkmnpqrstuvwxyz23456789`. The app sends the secret as `Authorization: Bearer`;
the Worker derives the id from it, so nobody can read an inbox by knowing only its address.
Mail to an id that was never registered is rejected.

| Call | What it does |
| --- | --- |
| `POST /v1/inbox` | Registers the inbox, returns `{ address }` |
| `DELETE /v1/inbox` | Deletes the inbox and everything waiting in it (new address) |
| `GET /v1/items` | Lists waiting receipts |
| `GET /v1/items/<item>` | Downloads one |
| `DELETE /v1/items/<item>` | Deletes one (404 if another device already took it) |

## Limits

Messages up to 20 MB, at most 50 waiting receipts per inbox; anything else is bounced to
the sender with a reason. Add an R2 lifecycle rule that deletes objects under `mail/`
after 30 days.

## Setup (once)

1. Domain in the Cloudflare account "Zaruky", Email Routing on, catch-all → Worker `zaruky-inbox`.
2. R2 bucket `zaruky-inbox` with the lifecycle rule above.
3. Custom domain `inbox.warrantyguard.com` for the Worker (the app calls `https://inbox.warrantyguard.com`).
4. GitHub secrets `CLOUDFLARE_API_TOKEN` (Workers Scripts: Edit, R2: Edit) and `CLOUDFLARE_ACCOUNT_ID`.
   Pushes to main then deploy through `.github/workflows/inbox.yml`.

Tests: `npm ci && npm test`.

## Before turning it on in the app

`InboxService.isAvailable` is `false`, so the app shows no address and never calls the server.
When the domain and Worker are live:

1. Check `MAIL_DOMAIN` (wrangler.toml) and `InboxService.domain` / `baseURL` match the domain bought.
2. Set `InboxService.isAvailable = true`. The in-app privacy screen then explains the server.
3. Add to the website privacy page (`AppStore/site/privacy.html`), in every language there:
   > **Receipts from e-mail.** Only if you use adding by e-mail: our server (Cloudflare)
   > receives the forwarded e-mail, takes out the receipt and keeps it only until the app
   > downloads it, at most 30 days. Then it's deleted. Nothing else from the e-mail is kept.

   and drop "run no servers of our own" there.
4. App Store Connect › App Privacy: declare "Other User Content" (receipts), not linked to
   identity, not used for tracking, used for App Functionality.
