# Firka's push server

Polls KRÉTA every few minutes and sends what's new through a self-hosted ntfy. Without it, notifications wait for
iOS to run the app's background refresh: 30 minutes to hours later, and never while the app is swiped away or the
phone is in Low Power Mode. The app can't receive push itself (the free developer account has no push
capability); the ntfy app can.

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
which also recreates ntfy. When the app's settings change shape, update the server before the app: a server that
doesn't know a field refuses the save (400) and keeps what it has. Then check `curl -s http://127.0.0.1:8087/health` (`ok` once it has polled) and
the app's test button.

## Watching it

Dozzle lists both containers under the group "firka". Uptime Kuma joins `firka-push_default` and checks
`http://ntfy/v1/health` and `http://push:8087/health`.

### When `/health` says 503

The phone notifies itself while `/health` isn't 200, so each field below fails towards "the phone announces".
`healthy()` checks them in this order; `record()` and `step()` in `push/poll.mjs` set and clear them. Every field
except `undelivered` counts only for the login in `token.json`.

| Field | Set by | Cleared by | Unhealthy while |
|---|---|---|---|
| `expired` | KRÉTA refusing the session (`refused`), before the sign-out warning | a poll that reaches its end | set, and the same login |
| `gaps` | each poll that fetched, before any alert goes out (`missed`): held timetable weeks, unusable sources | the next poll's list | a kind in it is on in the phone's settings |
| `missing` | a partial poll, or a failed one that had already held something | a full poll | `gaps` is absent for this login (it rules otherwise) |
| `undelivered` | ntfy refusing an alert or timing out | a poll that reaches its end (all alerts out) | set |
| `failed` | any other thrown error (its code, not its paths) | a poll that reaches its end | set, and the same login |
| `done` / `doneLogin` | a poll that reaches its end, full or partial | — | older than an hour, or another login's |
| `lastOk` / `okLogin` | a full poll | — | (shown in the text; `done` decides) |

Not good polls: no login, a reauth, a session replaced midway (login during the poll). Reattempts stay bounded:
after an error the next poll is in 15 minutes, otherwise in 5 (30 at night). The checkpoint is `state.json`,
written after each delivered alert, so a later failure doesn't send it again. `missing` is a fallback for `gaps`:
in the loop `gaps` is always set when `missing` is, but `record()` on its own (as in the tests) can record a
partial poll without it.

## Risks

- `data/token.json` is a full KRÉTA session (0600, reachable only over the tailnet). Deleting it ends the session.
- KRÉTA could rate-limit about 1 400 requests a day from one address; after a 429 or 5xx the poll backs off to
  15 minutes and logs it.
- If Tailscale is off on the iPhone when a push arrives, ntfy shows "New message" instead of the text; Tailscale's
  on-demand setting avoids it.

## Tests

`node --test 'server/push/*.test.mjs'` from the repo root, on Node 22 like the image (no dependencies;
`scripts/test.sh` runs them too).
