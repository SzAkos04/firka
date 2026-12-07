# Firka's push server

Polls KRÉTA every few minutes and sends what's new through a self-hosted ntfy, so notifications arrive within
minutes instead of whenever iOS runs the app's background refresh. Why and how it was designed:
[`NTFY_PUSH_PLAN.md`](../NTFY_PUSH_PLAN.md). This page is the one place for running it.

| Path | What it is |
|---|---|
| `docker-compose.yml` | Two services: `ntfy` (local port 8086) and `push` (the poller and its settings API, local port 8087) |
| `push/poll.mjs` | Poll, diff (a port of the app's `Notifier.changes`), publish, `/api/prefs`, `/api/status`, `/health` |
| `push/login.mjs` | Signs the poller in to KRÉTA with a session of its own |
| `push/links.json` | Where each alert's tap opens the app; the app's tests and the server's both check it |
| `ntfy/server.yml` | ntfy's configuration |

## Fresh installation

In this folder, on the server. The order matters: the poller reads `data/publish-token` every time round its loop
and exits at once without it (`ENOENT … publish-token`), even before any KRÉTA login; with `restart: unless-stopped`
it would only restart and exit again.

1. `.env` here (not in git):
   ```
   NTFY_BASE_URL = https://<host>.ts.net:8445   # the address the ntfy app subscribes with
   NTFY_TOPIC    = firka-<random>              # the topic it subscribes to
   OWNER_LOGIN   = <Tailscale login>            # the one allowed to send settings
   ```
2. The poller's data folder, yours before Docker creates it as root:
   ```bash
   mkdir -p data && chmod 700 data
   ```
3. Start ntfy alone. `ntfy/server.yml` has `auth-default-access: deny-all` and `enable-signup: false`, so nobody can
   publish or read until the next steps; starting creates its user database (`ntfy/data/lib/user.db`).
   ```bash
   docker compose up -d ntfy
   ```
4. The publisher: a user that may only write the topic, and its access token. `ntfy user add` asks for a password
   (the poller never uses it; only the token).
   ```bash
   docker compose exec ntfy ntfy user add firka-push
   ```
   ```bash
   docker compose exec ntfy ntfy access firka-push firka-<random> write-only
   ```
   ```bash
   docker compose exec ntfy ntfy token add firka-push
   ```
5. Put the printed token (`tk_…`) where the poller reads it, `/data/publish-token` in the container, which is
   `data/publish-token` here:
   ```bash
   (umask 077; printf '%s\n' 'tk_…' > data/publish-token)
   ```
   `ntfy token list firka-push` shows it again if needed.
6. The phone's reader: a user that may only read the topic. In the ntfy app, add the server (`NTFY_BASE_URL`) with
   this user's name and password, then subscribe to the topic.
   ```bash
   docker compose exec ntfy ntfy user add firka-phone
   ```
   ```bash
   docker compose exec ntfy ntfy access firka-phone firka-<random> read-only
   ```
7. Start the poller. Until step 8 it runs, answers `/health` with 503 (not signed in) and polls nothing.
   ```bash
   docker compose up -d --build push
   ```
8. Sign the poller in to KRÉTA: `docker compose run --rm push node login.mjs`, open the printed address in a
   browser, sign in, and paste the address the browser lands on. After a "A Firka szerver kijelentkezett"
   notification, do this again.
9. Serve both on the tailnet (needs sudo; check `tailscale serve status` first, a port in use is taken over):
   ```bash
   sudo tailscale serve --bg --https=8445 http://127.0.0.1:8086
   ```
   ```bash
   sudo tailscale serve --bg --https=8446 http://127.0.0.1:8087
   ```
10. In the app: Beállítások › Értesítések a szerverről (the build needs `PUSH_SERVER` in `Config/Local.xcconfig`);
    its test button sends one notification through the whole path (`POST /api/test`).

Data that stays out of git: `data/` (`publish-token`, `token.json` the KRÉTA session, `state.json` the ids seen,
`prefs.json` the phone's settings) and `ntfy/data/` (ntfy's users, tokens and message cache).

`push/start.test.mjs` checks this order against the real entry point with a throwaway `DATA_DIR` and a fake ntfy:
without `publish-token` it exits naming the file; with it, it serves `/health`, waits for the login and publishes
to ntfy's root URL with `Authorization: Bearer <token>` and the topic.

## Updating an existing installation

Users, tokens, the KRÉTA session and the state are in `data/` and `ntfy/data/`, which an update keeps: nothing to
provision again. After pulling the new code:

```bash
docker compose up -d --build push
```

When `docker-compose.yml` changed (a new ntfy version, ports, environment), `docker compose up -d --build` instead,
which also recreates ntfy. When the app's settings change shape, update the server before the app
(NTFY_PUSH_PLAN.md, "Upgrading"). Then check `curl -s http://127.0.0.1:8087/health` (`ok` once it has polled) and
the app's test button.

## Watching it

Dozzle lists both containers under the group "firka". Uptime Kuma joins `firka-push_default` and checks
`http://ntfy/v1/health` and `http://push:8087/health`.

## Tests

`node --test 'server/push/*.test.mjs'` from the repo root, on Node 22 like the image (no dependencies;
`scripts/test.sh` runs them too).
