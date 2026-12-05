// Firka's notifications from the server: polls KRÉTA, works out what is new (a port of Notifier.changes in
// Firka/Store.swift), publishes it to ntfy. No dependencies. Why it exists: NTFY_PUSH_PLAN.md.
import { readFileSync, writeFileSync, renameSync, realpathSync } from 'node:fs'
import { createServer } from 'node:http'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { DatabaseSync } from 'node:sqlite'

// SQLite supplies an OS-backed, process-wide lock shared with the standalone login command.
// Keep network waits outside this short critical section. A crashed process releases the lock.
export function withSessionLock(dir, change) {
  const db = new DatabaseSync(join(dir, 'session-lock.sqlite'))
  try {
    db.exec('PRAGMA busy_timeout=5000')
    db.exec('BEGIN IMMEDIATE')
    const result = change()
    db.exec('COMMIT')
    return result
  } finally { db.close() }
}

// School days, lesson times and the day/night polling are Budapest's, whatever the host's zone (Node reads TZ on the fly)
process.env.TZ = 'Europe/Budapest'

export const KRETA = {
  idp: 'https://idp.e-kreta.hu',
  api: (iss) => `https://${iss}.e-kreta.hu`,
  inbox: 'https://eugyintezes.e-kreta.hu',
  clientId: 'kreta-ellenorzo-student-mobile-ios',
  userAgent: 'eKretaStudent/264745 CFNetwork/1494.0.7 Darwin/23.4.0',
  apiKey: '21ff6c25-d1da-4a68-a811-c881a6057463',
}

export class Reauth extends Error {}
/** login.mjs wrote a new session while this poll renewed the old one: this poll stops, the next one uses the new. */
export class Replaced extends Error {}
class Http extends Error {}

/** A missing file is `fallback` quietly; a broken or unreadable one is `fallback` too, but logged with its name and why. */
export const readJSON = (f, fallback) => {
  try { return JSON.parse(readFileSync(f, 'utf8')) } catch (e) {
    if (e.code !== 'ENOENT') console.error(`${f}: ${e.code ?? e.name}, using the default`)
    return fallback
  }
}
export const writeJSON = (f, v) => { writeFileSync(f + '.tmp', JSON.stringify(v), { mode: 0o600 }); renameSync(f + '.tmp', f) }

// --- session ---

export async function tokenRequest(form, k = KRETA) {
  const r = await fetch(`${k.idp}/connect/token`, {
    method: 'POST', body: new URLSearchParams(form),
    headers: { 'content-type': 'application/x-www-form-urlencoded; charset=UTF-8', 'user-agent': k.userAgent },
    signal: AbortSignal.timeout(30_000),
  })
  if (r.status === 400 || r.status === 401) throw new Reauth('KRÉTA refused the session')
  if (!r.ok) throw new Http(`token: HTTP ${r.status}`)
  return r.json()
}

function session(dir, k) {
  const file = join(dir, 'token.json')
  let t = readJSON(file, null), renewing = null
  function whileCurrent(change) {
    return withSessionLock(dir, () => {
      const current = readJSON(file, null)
      if (!current || current.loginId !== t.loginId || current.refreshToken !== t.refreshToken) throw new Replaced()
      return change()
    })
  }
  // Refresh tokens are single-use: one renewal at a time, and a request that failed with a token someone else
  // already replaced just retries with the new one.
  const renew = (used) => {
    if (t.accessToken !== used) return Promise.resolve()
    return (renewing ??= (async () => {
      const g = await tokenRequest({ institute_code: t.iss, refresh_token: t.refreshToken, grant_type: 'refresh_token', client_id: k.clientId }, k)
      whileCurrent(() => {
        const next = { ...t, accessToken: g.access_token, refreshToken: g.refresh_token ?? t.refreshToken, expiry: Date.now() + (g.expires_in - 60) * 1000 }
        writeJSON(file, next)
        t = next
      })
    })().finally(() => (renewing = null)))
  }
  async function get(url) {
    for (let attempt = 0; attempt < 2; attempt++) {
      if (t.expiry <= Date.now()) await renew(t.accessToken)
      const used = t.accessToken
      const r = await fetch(url, {
        headers: { accept: '*/*', 'user-agent': k.userAgent, authorization: `Bearer ${used}`, apiKey: k.apiKey },
        signal: AbortSignal.timeout(30_000),
      })
      if (r.status === 401) { if (attempt === 0) { await renew(used); continue } throw new Reauth('401 after a renewal') }
      if (!r.ok) throw new Http(`${new URL(url).pathname}: HTTP ${r.status}`)
      return r.json()
    }
  }
  return t && { get, iss: t.iss, whileCurrent }
}

// --- fetching ---

const pad = (n) => String(n).padStart(2, '0')
const day = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
const addDays = (d, n) => { const x = new Date(d); x.setDate(x.getDate() + n); return x }
const monday = (now) => { const d = new Date(now); d.setHours(0, 0, 0, 0); return addDays(d, -((d.getDay() + 6) % 7)) }

/** What the diff needs, from KRÉTA. Grades and the timetable must succeed; the rest are null when they fail. */
async function fetchAll(s, now, k) {
  const list = (path, q) => s.get(`${k.api(s.iss)}/ellenorzo/v3/sajat/${path}${q ? '?' + new URLSearchParams(q) : ''}`)
  const rows = (list, key) => {
    if (!Array.isArray(list) || !list.every(row => row && ['number', 'string'].includes(typeof row[key]))) {
      throw new Error('Unexpected KRÉTA list; preserving its baseline')
    }
    return list
  }
  const optional = (p, key = 'Uid') => soft(p.then(items => rows(items, key)))
  const soft = (p) => p.catch((e) => { if (e instanceof Reauth) throw e; console.error(String(e)); return null })
  // KRÉTA filters by the UTC date: ask from the day before and keep the week's own days (KretaClient.week).
  const week = async (start) => (await list('OrarendElemek', { datumTol: day(addDays(start, -1)), datumIg: day(addDays(start, 6)) }))
    .filter((o) => { const t = new Date(o.KezdetIdopont); return t >= start && t < addDays(start, 7) })
  const m = monday(now)
  const sept1 = new Date(now.getFullYear(), 8, 1), schoolStart = sept1 > now ? new Date(now.getFullYear() - 1, 8, 1) : sept1
  const [grades, w1, w2, absences, homework, tests, notices, notes, inbox] = await Promise.all([
    list('Ertekelesek'), week(m), week(addDays(m, 7)),
    optional(list('Mulasztasok')), optional(list('HaziFeladatok', { datumTol: day(schoolStart) })), optional(list('BejelentettSzamonkeresek')),
    optional(list('FaliujsagElemek')), optional(list('Feljegyzesek')),
    optional(s.get(`${k.inbox}/api/v1/kommunikacio/postaladaelemek/sajat`), 'azonosito'),
  ])
  // three sources, each on its own: a failed one is null (the inbox lives on another host and fails apart)
  const messages = {
    n: notices?.map((n) => ({ id: 'n' + n.Uid, title: n.Cim ?? 'Üzenet' })),
    f: notes?.map((n) => ({ id: 'f' + n.Uid, title: n.Cim ?? n.Tipus?.Leiras ?? 'Feljegyzés' })),
    p: inbox?.filter((p) => p.tipus?.kod === 'BEERKEZETT' && p.isToroltElem !== true)
      .map((p) => ({ id: 'p' + p.azonosito, title: p.uzenet?.targy ?? 'Üzenet' })),
  }
  return { grades, lessons: [...w1, ...w2], absences, homework, tests, messages }
}

// --- what is new ---

const cap = (s) => s.slice(0, 1).toUpperCase() + s.slice(1)
const pick = (custom, original) => custom?.trim() || original
const weekday = new Intl.DateTimeFormat('hu-HU', { weekday: 'long' })
const when = (iso) => { const d = new Date(iso); return `${weekday.format(d)} ${pad(d.getHours())}:${pad(d.getMinutes())}` }

/**
 * The alerts between the last poll's state and new data, and the state to keep: ids, plus what a change of a known
 * item needs (grade values, substitute names, which absences are unexcused).
 * Same rules as the app: no alerts on the first poll (an initial baseline); a kind that failed to load (null) keeps
 * what was known, and so does an empty list where items were known (KRÉTA's stale-session answer). A baseline that
 * is empty because nothing was there (a new student, a new year) is verified: what arrives next is news.
 */
/** The phone's settings for the account logged in now. Another account's are the defaults until its own arrive. */
export function prefsFor(dir) {
  const p = readJSON(join(dir, 'prefs.json'), {}), t = readJSON(join(dir, 'token.json'), null)
  // without an account (an older app's or server's) their owner isn't known: nobody's
  return t && sameAccount(p.account, t) ? p : {}
}
const sameAccount = (a, t) => a != null && a.iss === t.iss && a.user === t.user

export function changes(old, d, now, prefs = {}) {
  // an empty answer where items were known is suspect: as if it had failed to load
  const trust = (kind, items) => (items?.length === 0 && old?.[kind]?.length ? null : items)
  d = { ...d, grades: trust('grades', d.grades), homework: trust('homework', d.homework), tests: trust('tests', d.tests),
    absences: trust('absences', d.absences),
    messages: Object.fromEntries(Object.entries(d.messages).map(([src, ms]) =>
      [src, ms?.length === 0 && old?.messages?.some((id) => id[0] === src) ? null : ms])) }
  const on = (key) => prefs.kinds?.[key] ?? true
  const surprise = prefs.surprise ?? true
  const subject = (nev) => pick(prefs.subjects?.[cap(nev)], cap(nev))
  const teacher = (n) => pick(prefs.teachers?.[n], n)
  const out = []
  const add = (id, one, many, ls, day, uids) => {
    if (ls.length) out.push({ id, title: ls.length === 1 ? one : many(ls.length), lines: ls.slice(0, 5), ...(day && { day, uids }) })
  }
  const fresh = (kind, items, idOf = (x) => x.Uid) => {
    const seen = old?.[kind] && new Set(old[kind])
    if (!items || !seen) return []
    return items.filter((x) => !seen.has(idOf(x)))
  }
  const display = (g) => {
    if (g.ErtekFajta?.Nev === 'Osztalyzat' && g.SzamErtek != null) return `${g.SzamErtek}`
    if (g.ErtekFajta?.Nev === 'Szazalekos' && g.SzamErtek != null) return `${g.SzamErtek}%`
    return g.SzovegesErtekelesRovidNev ?? g.SzovegesErtek ?? '–'
  }
  const absence = (a) => {
    const late = a.Tipus?.Nev?.toLowerCase() === 'keses' || (a.KesesPercben ?? 0) > 0
    const kind = late ? `késés (${a.KesesPercben ?? 0} perc)` : 'hiányzás'
    return ({ Igazolt: 'Igazolt', Igazolatlan: 'Igazolatlan' }[a.IgazolasAllapota] ?? 'Igazolandó') + ' ' + kind
  }
  const cancelled = (o) => (o.Allapot?.Nev ?? '').toLowerCase().includes('elmarad') || o.Tipus?.Nev === 'UresOra'
  const title = (o) => subject(o.Tantargy?.Nev ?? o.Nev ?? 'Óra')
  const of = (x) => subject(x.Tantargy?.Nev ?? 'Tantárgy')   // a row without its subject still says something

  if (on('notifyGrades')) {
    add('grades', 'Új jegy érkezett', (n) => `${n} új jegy érkezett`,
      fresh('grades', d.grades).map((g) => `${of(g)}: ${surprise ? 'új jegy' : display(g)}`))
    // the same grade with another value: the teacher corrected it (no values kept before this: nothing to compare)
    add('edited', 'Módosult egy jegy', (n) => `${n} jegy módosult`, old?.values && d.grades ? d.grades.flatMap((g) => {
      const before = old.values[g.Uid]
      return before === undefined || before === display(g) ? [] : [`${of(g)}: ${surprise ? 'módosult' : `${before} → ${display(g)}`}`]
    }) : [])
  }
  if (on('notifyLessons') && old?.lessons) {
    const future = d.lessons.filter((o) => o.Tipus?.Nev !== 'TanevRendjeEsemeny' && new Date(o.VegIdopont) > now && !hidden(o, prefs.hidden))
    // one alert per school day (Budapest's), so a tap has one day to open, as in the app (Notifier.changes)
    const byDay = (ls) => Object.entries(Object.groupBy(ls, (o) => day(new Date(o.KezdetIdopont)))).sort(([a], [b]) => (a < b ? -1 : 1))
    const off = future.filter((o) => cancelled(o) && !old.cancelled.includes(o.Uid))
    for (const [d, ls] of byDay(off)) {
      add('cancelled', 'Elmaradt óra', (n) => `${n} elmaradt óra`, ls.map((o) => `${title(o)} – ${when(o.KezdetIdopont)}`), d, ls.map((o) => o.Uid))
    }
    // subst was a list of uids before it kept the names: then only a lesson not in it is news
    const subst = future.filter((o) => !cancelled(o) && o.HelyettesTanarNeve &&
      (Array.isArray(old.subst) ? !old.subst.includes(o.Uid) : old.subst?.[o.Uid] !== o.HelyettesTanarNeve))
    for (const [d, ls] of byDay(subst)) {
      add('substituted', 'Helyettesítés', (n) => `${n} helyettesítés`,
        ls.map((o) => `${title(o)}: ${teacher(o.HelyettesTanarNeve)} (${when(o.KezdetIdopont)})`), d, ls.map((o) => o.Uid))
    }
  }
  if (on('notifyHomework')) {
    add('homework', 'Új házi feladat', (n) => `${n} új házi feladat`, fresh('homework', d.homework).map((h) => of(h)))
    add('tests', 'Új számonkérés', (n) => `${n} új számonkérés`,
      fresh('tests', d.tests).map((t) => `${of(t)}: ${t.Temaja ?? t.Modja?.Leiras ?? ''}`))
  }
  if (on('notifyAbsences')) {
    add('absences', 'Új hiányzás/késés', (n) => `${n} új hiányzás/késés`,
      fresh('absences', d.absences).map((a) => `${of(a)}: ${absence(a)}`))
    // KRÉTA keeps the absence and changes its state; unexcused is the one that matters
    add('unexcused', 'Igazolatlan lett', (n) => `${n} mulasztás igazolatlan lett`, d.absences && old?.unexcused && old.absences ? d.absences
      .filter((a) => a.IgazolasAllapota === 'Igazolatlan' && old.absences.includes(a.Uid) && !old.unexcused.includes(a.Uid))
      .map((a) => `${of(a)}: ${absence(a)}`) : [])
  }
  // Messages by source (the id's first letter): a source that failed keeps its ids; one never loaded before is a baseline.
  const loaded = Object.keys(d.messages).filter((src) => d.messages[src])
  const knew = old?.sources ?? (old?.messages ? ['n', 'f', 'p'] : [])
  const msgs = loaded.flatMap((src) => d.messages[src])
  if (on('notifyMessages')) {
    add('messages', 'Új üzenet', (n) => `${n} új üzenet`,
      fresh('messages', msgs.filter((m) => knew.includes(m.id[0])), (m) => m.id).map((m) => m.title))
  }

  const ids = (kind, items, idOf = (x) => x.Uid) => (items ? items.map(idOf) : old?.[kind] ?? null)
  const state = {
    grades: ids('grades', d.grades), homework: ids('homework', d.homework), tests: ids('tests', d.tests),
    absences: ids('absences', d.absences),
    messages: old?.messages || loaded.length ? [...msgs.map((m) => m.id), ...(old?.messages ?? []).filter((id) => !loaded.includes(id[0]))] : null,
    sources: [...new Set([...knew, ...loaded])],
    // like the app: no lesson alerts until a timetable with lessons has been seen
    lessons: d.lessons.length ? d.lessons.length : old?.lessons ?? 0,
    cancelled: d.lessons.filter(cancelled).map((o) => o.Uid),
    subst: Object.fromEntries(d.lessons.filter((o) => o.HelyettesTanarNeve).map((o) => [o.Uid, o.HelyettesTanarNeve])),
    values: d.grades ? Object.fromEntries(d.grades.map((g) => [g.Uid, display(g)])) : old?.values ?? {},
    unexcused: d.absences ? d.absences.filter((a) => a.IgazolasAllapota === 'Igazolatlan').map((a) => a.Uid) : old?.unexcused ?? null,
  }
  return { alerts: out, state }
}

/** HideRule.matches (HiddenLessons.swift): the rules the phone sends, applied the same way. */
function hidden(o, rules = []) {
  const t = new Date(o.KezdetIdopont)
  const subject = cap(o.Tantargy?.Nev ?? o.Nev ?? '')
  const slot = o.Oraszam != null ? String(o.Oraszam) : `${pad(t.getHours())}:${pad(t.getMinutes())}`
  return rules.some((r) => r.subject === subject && (
    r.kind === 'subject' ||
    (r.kind === 'once' && r.day === day(t) && r.slot === slot) ||
    (r.kind === 'weekly' && r.weekday === t.getDay() + 1 && r.slot === slot)))
}

// --- one poll, and the loop ---

/** Where a tap on the notification opens Firka (its URL scheme, AppTab in the app). */
const tabs = { test: 'home', grades: 'grades', edited: 'grades', unexcused: 'absences', cancelled: 'timetable', substituted: 'timetable', absences: 'absences', homework: 'more/homework', tests: 'more/tests', messages: 'more/messages' }
export const link = (id, day) => tabs[id] && `firka://${tabs[id]}${day ? `/${day}` : ''}`

async function publish(ntfy, a, timeout = 15_000) {
  const r = await fetch(ntfy.url, {
    method: 'POST', headers: { authorization: `Bearer ${ntfy.token}` },
    body: JSON.stringify({ topic: ntfy.topic, title: a.title, message: a.lines.join('\n'), click: link(a.id, a.day) }),
    signal: AbortSignal.timeout(timeout),
  })
  if (!r.ok) throw new Http(`ntfy: HTTP ${r.status}`)
}

/** The parts of the state each alert announces: saved as soon as it is out, so a later failure doesn't send it again. */
const covers = { grades: ['grades'], edited: ['values'], homework: ['homework'],
  tests: ['tests'], absences: ['absences'], unexcused: ['unexcused'], messages: ['messages', 'sources'] }

/** What an alert that went out adds to the saved state: a timetable one only its own day's lessons. */
function announced(a, saved, state) {
  if (a.id === 'cancelled') return { cancelled: [...new Set([...(saved.cancelled ?? []), ...a.uids])] }
  if (a.id === 'substituted') {
    // the older list of uids: those are known with today's names
    const known = Array.isArray(saved.subst) ? Object.fromEntries(saved.subst.map((u) => [u, state.subst[u] ?? null])) : saved.subst ?? {}
    return { subst: { ...known, ...Object.fromEntries(a.uids.map((u) => [u, state.subst[u]])) } }
  }
  return Object.fromEntries((covers[a.id] ?? []).map((key) => [key, state[key]]))
}

/**
 * Delivery: each alert at least once. A publish that ntfy took but whose answer was lost (a timeout) is sent again
 * next poll; one that succeeded is saved at once, so a later one failing doesn't repeat it.
 */
export async function pollOnce(dir, { k = KRETA, ntfy, now = new Date(), timeout = 15_000 }) {
  const tokenFile = join(dir, 'token.json'), stateFile = join(dir, 'state.json')
  const s = session(dir, k)
  if (!s) return 'no-login'
  const old = readJSON(stateFile, null)
  try {
    const d = await fetchAll(s, now, k)
    const { alerts, state } = changes(old, d, now, prefsFor(dir))
    for (const g of d.grades) {
      if (old?.grades && !old.grades.includes(g.Uid)) console.log(`new grade, ${Math.round((now - new Date(g.RogzitesDatuma)) / 60e3)} min after KRÉTA recorded it`)
    }
    let saved = { ...(old ?? {}) }
    for (const a of alerts) {
      s.whileCurrent(() => {})
      await publish(ntfy, a, timeout)   // a failure throws: what's not out yet is retried next poll
      saved = { ...saved, ...announced(a, saved, state) }
      // new absences that came in unexcused are announced as new: never a change of state later
      if (a.id === 'absences' && saved.unexcused && state.unexcused) {
        saved.unexcused = [...new Set([...saved.unexcused, ...state.unexcused.filter((id) => !old?.absences?.includes(id))])]
      }
      s.whileCurrent(() => writeJSON(stateFile, saved))
    }
    s.whileCurrent(() => writeJSON(stateFile, state))
    return alerts.length ? `${alerts.length} sent` : 'ok'
  } catch (e) {
    if (e instanceof Replaced) return 'replaced'
    if (!(e instanceof Reauth)) throw e
    // tell first: if ntfy is down this throws, the session stays, and the next poll tries again
    try {
      s.whileCurrent(() => {})
      await publish(ntfy, { title: 'A Firka szerver kijelentkezett', lines: ['Jelentkeztesd be újra: node login.mjs a szerveren.'] })
      s.whileCurrent(() => renameSync(tokenFile, join(dir, 'token.dead.json')))
    } catch (error) {
      if (error instanceof Replaced) return 'replaced'
      throw error
    }
    return 'reauth'
  }
}

/**
 * The phone's side, over the tailnet only (tailscale serve → 127.0.0.1): PUT /api/prefs, GET /api/status,
 * POST /api/test (Settings' test button: one notification through ntfy, to see the whole path works).
 * Tailscale names the sender in Tailscale-User-Login; only the owner gets in, so no password to keep.
 * GET /health is open (Uptime Kuma asks it over the Docker network) and says only ok or what is wrong.
 */
export function api(dir, owner, status, send) {
  return (req, res) => {
    const reply = (code, body) => { res.writeHead(code, body ? { 'content-type': 'application/json' } : {}); res.end(body && JSON.stringify(body)) }
    if (req.method === 'GET' && req.url === '/health') {
      const why = healthy(status, readJSON(join(dir, 'token.json'), null), new Date())
      res.writeHead(why ? 503 : 200, { 'content-type': 'text/plain' }); return res.end(why ?? 'ok')
    }
    if (!owner || req.headers['tailscale-user-login'] !== owner) return reply(403)
    if (req.method === 'GET' && req.url === '/api/status') {
      const t = readJSON(join(dir, 'token.json'), null)   // which account it polls: the phone tells when it's another
      const p = readJSON(join(dir, 'prefs.json'), null)   // the takeover generation a phone binds its takeover to
      // healthy for this very login, from the same read: a phone stays quiet only on its own account's good polls
      return reply(200, { ...status, loggedIn: t != null, account: t && { iss: t.iss, user: t.user },
        generation: t && p && sameAccount(p.account, t) ? p.generation ?? 0 : 0, healthy: healthy(status, t, new Date()) === null })
    }
    if (req.method === 'POST' && req.url === '/api/test') {
      send({ id: 'test', title: 'Firka teszt', lines: ['A szerver értesítései működnek.'] }).then(() => reply(204), (e) => { console.error(String(e)); reply(502) })
      return
    }
    if (req.method !== 'PUT' || req.url !== '/api/prefs') return reply(404)
    // bytes, joined at the end: a letter split between two chunks stays whole
    const chunks = []
    let size = 0
    req.on('data', (c) => { size += c.length; if (size <= 1e6) chunks.push(c) })
    req.on('end', () => {
      if (size > 1e6) return reply(413)
      let p
      try { p = JSON.parse(Buffer.concat(chunks).toString('utf8')) } catch { return reply(400) }
      if (!validPrefs(p)) return reply(400)
      try {
        // checked and written under the login's lock: a save meant for an account no longer logged in is refused
        const code = withSessionLock(dir, () => {
          const t = readJSON(join(dir, 'token.json'), null)
          // not for the account logged in now, or not saying whose (an older app's): never someone else's
          if (!t || !sameAccount(p.account, t)) return 409
          // One installation writes an account's settings: the stored save's. Another takes over only with a takeover
          // decided on the takeover generation it read when its switch was turned on (`basis`); a generation moved on
          // since (someone took over meanwhile) refuses it, so an old takeover sent again can't win the write back.
          // With no active one (none stored, or another account's file) the first save claims it.
          const was = readJSON(join(dir, 'prefs.json'), null)
          const mine = was && sameAccount(was.account, t) ? was : null
          const generation = mine?.generation ?? 0
          // the active one's older save, or a repeat (a takeover sent again too): never back, nothing changes
          if (mine && mine.client === p.client && mine.version >= p.version) return 204
          const { takeover, basis, ...kept } = p
          if (takeover) {
            if (basis !== generation) return 412
            writeJSON(join(dir, 'prefs.json'), { ...kept, generation: generation + 1 })
            return 204
          }
          if (mine && mine.client !== undefined && mine.client !== p.client) return 412
          writeJSON(join(dir, 'prefs.json'), { ...kept, generation })
          return 204
        })
        reply(code)
      } catch (e) { console.error(`prefs.json: ${e.code ?? e}`); reply(500) }
    })
  }
}

/** The shape ServerPush.Prefs sends; anything else is refused rather than written to prefs.json. */
function validPrefs(p) {
  const obj = (x) => x !== null && typeof x === 'object' && !Array.isArray(x)
  const mapOf = (x, type) => obj(x) && Object.values(x).every((v) => typeof v === type)
  if (!obj(p) || !Object.keys(p).every((k) => ['kinds', 'surprise', 'subjects', 'teachers', 'hidden', 'account', 'client', 'version', 'takeover', 'basis'].includes(k))) return false
  if (p.takeover !== undefined && typeof p.takeover !== 'boolean') return false
  // a takeover says which takeover generation it was decided on (/api/status says the current one)
  if (p.takeover && !(Number.isSafeInteger(p.basis) && p.basis >= 0)) return false
  if (p.basis !== undefined && !p.takeover) return false
  if (p.account !== undefined && !(obj(p.account) && typeof p.account.iss === 'string' && ['string', 'undefined'].includes(typeof p.account.user))) return false
  // which app sent it and its save's number: what orders two saves (the app keeps counting across restarts)
  if (typeof p.client !== 'string' || !Number.isSafeInteger(p.version) || p.version < 0) return false
  return (p.kinds === undefined || mapOf(p.kinds, 'boolean')) && (p.surprise === undefined || typeof p.surprise === 'boolean')
    && (p.subjects === undefined || mapOf(p.subjects, 'string')) && (p.teachers === undefined || mapOf(p.teachers, 'string'))
    && (p.hidden === undefined || (Array.isArray(p.hidden) && p.hidden.every((r) => obj(r) && typeof r.kind === 'string')))
}

/**
 * null when all is well; otherwise why. Well means a poll of the session in token.json went through: one of an
 * earlier login doesn't count. An hour without a good poll covers a night interval and a back-off.
 */
export function healthy(status, token, now) {
  if (!token) return 'not signed in to KRÉTA (node login.mjs)'
  if (!status.lastOk) return 'no good poll yet'
  if ((status.okLogin ?? null) !== (token.loginId ?? null)) return 'no good poll for this login yet'
  if (now - new Date(status.lastOk) > 60 * 60e3) return `no good poll since ${status.lastOk}`
  return null
}

/** What the server's status starts as. */
export const startStatus = () => ({ lastOk: null })   // down until this process has polled well: KRÉTA may be failing since the restart

/**
 * Remember a poll: pollOnce's result, or the Error it threw, and the login it began with. Signed out, a reauth,
 * a session replaced midway or an error isn't a good poll.
 */
export function record(status, outcome, at = new Date(), loginId = null) {
  const lastPoll = at.toISOString()
  Object.assign(status, { lastPoll, result: String(outcome) })
  if (!(outcome instanceof Error) && !['no-login', 'reauth', 'replaced'].includes(outcome)) Object.assign(status, { lastOk: lastPoll, okLogin: loginId })
}

/** One turn of the server's loop: poll, remember how it went, and how long to wait for the next. */
export async function step(dir, status, opts) {
  // read before: a login during the poll replaces it (no good poll) or, if it came just before, is polled only next time
  const loginId = readJSON(join(dir, 'token.json'), null)?.loginId ?? null
  try {
    const r = await pollOnce(dir, opts)
    record(status, r, new Date(), loginId)
    if (r !== 'no-login') console.log(status.lastPoll, r)
    return r === 'no-login' ? 60e3 : interval(new Date())
  } catch (e) {
    record(status, e instanceof Error ? e : new Error(String(e)))
    console.error(status.lastPoll, String(e))
    return 15 * 60e3   // KRÉTA or ntfy unwell: back off
  }
}

export const interval = (now) => { const h = now.getHours(); return (h >= 6 && h < 22 ? 5 : 30) * 60e3 }

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {   // run, not imported
  const dir = process.env.DATA_DIR ?? '/data'
  const status = startStatus()
  const ntfy = () => ({ url: process.env.NTFY_URL, topic: process.env.NTFY_TOPIC, token: readFileSync(join(dir, 'publish-token'), 'utf8').trim() })
  createServer(api(dir, process.env.OWNER_LOGIN, status, (a) => publish(ntfy(), a))).listen(Number(process.env.PORT ?? 8087))
  for (;;) {
    const wait = await step(dir, status, { ntfy: ntfy() })
    await new Promise((ok) => setTimeout(ok, wait))
  }
}
