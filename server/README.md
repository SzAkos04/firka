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
2. The poller's data folder, yours before Docker creates it as root. The poller runs as uid 1000 (`node`), so the folder
   and everything in it has to belong to that uid: usually yours (`id -u`); if not, `sudo chown -R 1000:1000 data` after step 5.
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

## What it announces

New grades, corrected ones, cancelled and substituted lessons, homework, tests, absences (and ones turned unexcused) and
messages, plus changes of what is already known, all worded as the app words them (`Notifier.swift`):

| Change | Told when | Not told |
|---|---|---|
| Room (`room`) | a known lesson ahead has another room than its last known one | a room missing, unreadable or first learnt; another subject under the same id (without subject ids: another or no lesson name) |
| Time (`moved`) | the same KRÉTA id and subject is at another time: its only lesson of that day, or its only one in the two weeks, both weeks known before and now | one lesson gone and another there, a new id, a week that failed or just entered the window. KRÉTA may give a moved lesson a new id: then nothing says it moved |
| Test (`testsEdited`) | its own date, lesson number, type or topic changed; its lesson's time only when that is certain and the lesson numbers agree | a timetable change alone; a test gone from the list (KRÉTA has no "cancelled" for tests, and expiry, filtering and an incomplete answer look the same) |
| Deadline (`homeworkEdited`) | another Budapest day, still ahead, homework not done | a missing or unreadable deadline (KRÉTA always sends one: added or removed deadlines aren't told apart from a bad answer) |

One lesson gives one alert: a cancellation says only that; a move names the room and the substitute too; a substitution
the room. A weekly lesson's change that says exactly the same a week later (time, room, substitute) is told once. Several of a kind on a day are one alert.

**Identifiers.** A record listed twice identically counts once. Two different ones under one id, or one without an id, make
that source unusable for the poll (the app's rule): its baseline stays, the poll is partial, the others go on. A lesson is
its id at its start, since KRÉTA uses one id for a lesson on several days. KRÉTA gives a planned lesson a new id once the
teacher logs it: it is still the known one if it is its subject's only lesson at that time, before and now, and the old id is
gone from there; otherwise it counts as a new lesson. `23`, `"23"` and `" 23 "` are one id. A lesson
without a readable start, or an end after it, makes its week unusable in the same way: a change it hides is told when the
week can be read again. A lesson listed with two different tests proves the time of neither.

## Pausing it from the app

Turning Értesítések a szerverről off sends an ordinary settings save with `"paused": true`, under the same rules as any
save (the polled account, the installation in charge, a newer number). `GET /api/status` lists `"features": ["pause"]`; the app
sends the field only to a server that does, so an older one is never sent something it refuses.

- **Paused**, it polls as before and publishes nothing. So the session stays alive, and what a successful paused poll has read
  isn't announced after the resume. What it hasn't read can be: a source that failed while paused, or a change between the
  last paused poll and the resume, first shows afterwards and is announced then, even if the phone already told it. A save
  without `paused` resumes (the switch turned on, an older app's too). What was found but not yet delivered when the pause
  landed is dropped; the phone announces its own.
- **`/health`** is 200 `ok (paused)`; a paused server that can't poll is still 503. **`/api/status`** says `paused: true`,
  `state: "paused"` and `healthy: false`, so every phone, one with an older app included, announces for itself.
- **The test button's** notification goes out anyway. **An expired KRÉTA session** sends no notification while paused: the
  server signs itself out, `/health` is 503 and `/api/status` says `loggedIn: false`, which the app's Settings show as signed out
  (not why, and no longer as paused: that is the account's).
- **Signing in again** as the same student keeps the pause; another student starts without any settings.
- **Offline**, the app keeps the request and repeats it when it's opened or left, and Settings; until the server answers, it
  keeps its warning. Logging out of the app drops the request and leaves the server as it was: pause it first.
- **A reinstalled app** is another installation: it can't pause the server the earlier one set up until its switch has been
  turned on once (which takes over).

## Updating an existing installation

Users, tokens, the KRÉTA session and the state are in `data/` and `ntfy/data/`, which an update keeps: nothing to
provision again. After pulling the new code:

```bash
docker compose up -d --build push
```

When `docker-compose.yml` changed (a new ntfy version, ports, environment), `docker compose up -d --build` instead,
which also recreates ntfy. When the app's settings change shape, update the server before the app: a server that
doesn't know a field refuses the save (400) and keeps what it has. (The pause is the exception: either order works, and until
the server is updated the app keeps its warning.) Then check `curl -s http://127.0.0.1:8087/health` (`ok` once it has polled) and
the app's test button.

Back up first, with the poller stopped so the files belong together. The copy holds the same secrets as `data/`, so it goes
outside this repository, into a new folder only you can open (`mktemp -d` makes a fresh one each time; `sudo` because
containers up to December 2026 wrote the files as root). It prints where it put it:

```bash
docker compose stop push
```
```bash
backup=$(mktemp -d "$HOME/firka-push-backup.$(date +%F).XXXXXX") && sudo cp -a data "$backup"/ && echo "$backup"
```

The KRÉTA refresh token is single-use, so the copy's `token.json` is good only until the next renewal. Delete the backup once
the update has proved itself. Earlier versions of this page made `data.backup-<date>` next to `data/`: those are ignored by git
now, but move or delete them, and check that none was ever committed (`git log --all -- 'server/data.backup-*'`).

**Once, from a version before December 2026** (the poller ran as root, ntfy was 2.11). With the new `docker-compose.yml` and
`push/` in place, stop both services (the phone announces for itself meanwhile) and back up both folders, ntfy's databases
included; then give the poller's files to uid 1000, without which it can't read its token, and start:

```bash
docker compose stop
```
```bash
backup=$(mktemp -d "$HOME/firka-push-backup.$(date +%F).XXXXXX") && sudo cp -a data "$backup/push" && sudo cp -a ntfy/data "$backup/ntfy" && echo "$backup"
```
```bash
sudo chown -R 1000:1000 data
```
```bash
docker compose up -d --build
```

ntfy upgrades its databases at the first start, and an older ntfy may not open them afterwards. So a rollback to 2.11 also
needs `ntfy/data` back from the backup (with ntfy stopped); that loses at most the messages of the last 24 hours. The poller's
own rollback needs nothing: root reads files of any owner.

`state.json` needs no migration. The first poll adds what the comparisons need (`weeks.*.rows`, `due`, `exams`) as a baseline
and announces none of it; `cancelled` and `subst` are still written as before, so an earlier version can read the same files. It
ignores the new fields, a pause included: a paused server sends again. After a rollback keep the current
`token.json`; don't restore the backed-up one. Kept data stays bounded: two weeks of lessons (id, subject id, or a hash of the
lesson's name where KRÉTA gives none, number, room, substitute), a deadline or a hash of topic and type per listed homework and test.

**Known limit of a rollback.** This version keeps every id as trimmed text; earlier ones compare ids exactly as KRÉTA wrote
them. If KRÉTA sends an id as a number (`23`) or with spaces around it, an earlier version finds only `"23"` in the state, takes
the item for a new one and announces it again, once (several of a kind as one "N új …"). Unpadded text
ids (KRÉTA's usual form; the app can't read numeric ones at all) stay silent, and so does updating again. Nothing converts the
ids back.

## Watching it

Dozzle lists both containers under the group "firka". Uptime Kuma joins `firka-push_default` and checks
`http://ntfy/v1/health` and `http://push:8087/health`.

### When `/health` says 503

The phone notifies itself while `/api/status` isn't `healthy` (the same check, and not paused), so each field below fails towards "the phone announces".
`condition()` checks them in this order and names the state the app words (`expired`, `partial`, `undelivered`, `failed`,
`starting`, `stale`, `loggedOut`); `record()` and `step()` in `push/poll.mjs` set and clear them. Every field
except `undelivered` counts only for the login in `token.json`.

| Field | Set by | Cleared by | Unhealthy while |
|---|---|---|---|
| `expired` | KRÉTA refusing the session (`refused`), before the sign-out warning | a poll that reaches its end | set, and the same login |
| `gaps` | each poll that fetched, before any alert goes out (`missed`): held timetable weeks, unusable sources. A source that is empty where items were known counts too, until the second such answer in a row beside other rows of the school (both weeks at once: about a day of them); `empties` in `state.json` counts them | the next poll's list | a kind in it is on in the phone's settings |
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
