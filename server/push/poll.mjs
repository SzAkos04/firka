// Firka's notifications from the server: polls KRÉTA, works out what is new (a port of Notifier.changes in
// Firka/Notifier.swift), publishes it to ntfy. No dependencies. Why it exists: server/README.md.
import { readFileSync, writeFileSync, renameSync, realpathSync } from 'node:fs'
import { createServer } from 'node:http'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { DatabaseSync } from 'node:sqlite'

// An OS-level lock (SQLite) shared with login.mjs; no network waits inside. A crashed process releases it.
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
  // Refresh tokens are single-use: one renewal at a time; a request whose token was replaced retries with the new one.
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
  return t && { get, iss: t.iss, loginId: t.loginId ?? null, whileCurrent }
}

// --- fetching ---

const pad = (n) => String(n).padStart(2, '0')
const day = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
const addDays = (d, n) => { const x = new Date(d); x.setDate(x.getDate() + n); return x }
const monday = (now) => { const d = new Date(now); d.setHours(0, 0, 0, 0); return addDays(d, -((d.getDay() + 6) % 7)) }

/**
 * What the diff needs, from KRÉTA. Grades must succeed; the rest are null when they fail, each timetable week on its
 * own (`timetable`: week's Monday → its lessons, or null), so one failing week holds back nothing else.
 */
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
  const week = (start) => soft(list('OrarendElemek', { datumTol: day(addDays(start, -1)), datumIg: day(addDays(start, 6)) })
    .then((items) => items.filter((o) => { const t = new Date(o.KezdetIdopont); return t >= start && t < addDays(start, 7) })))
  const m = monday(now)
  const sept1 = new Date(now.getFullYear(), 8, 1), schoolStart = sept1 > now ? new Date(now.getFullYear() - 1, 8, 1) : sept1
  const [grades, w1, w2, absences, homework, tests, notices, notes, inbox] = await Promise.all([
    // grades too: failed or not KRÉTA's, they're missing (null), the other sources still advance; a Reauth still ends the poll
    optional(list('Ertekelesek')), week(m), week(addDays(m, 7)),
    optional(list('Mulasztasok')), optional(list('HaziFeladatok', { datumTol: day(schoolStart) })), optional(list('BejelentettSzamonkeresek')),
    optional(list('FaliujsagElemek')), optional(list('Feljegyzesek')),
    optional(s.get(`${k.inbox}/api/v1/kommunikacio/postaladaelemek/sajat`), 'azonosito'),
  ])
  // three sources, each on its own: a failed one is null (the inbox lives on another host and fails apart)
  const messages = {
    // titles as text from here on: a known id with an unusable title is still a message, with a plain title
    // and who sent it (Package 4: a notification says sender and subject, never the text)
    n: notices?.map((n) => ({ id: 'n' + n.Uid, title: text(n.Cim, 'Üzenet'), from: text(n.RogzitoNeve, null) })),
    f: notes?.map((n) => ({ id: 'f' + n.Uid, title: text(n.Cim, text(n.Tipus?.Leiras, 'Feljegyzés')), from: text(n.KeszitoTanarNeve, null) })),
    p: inbox?.filter((p) => p.tipus?.kod === 'BEERKEZETT' && p.isToroltElem !== true)
      .map((p) => ({ id: 'p' + p.azonosito, title: text(p.uzenet?.targy, 'Üzenet'), from: text(p.uzenet?.feladoNev, null) })),
  }
  const timetable = { [day(m)]: w1, [day(addDays(m, 7))]: w2 }
  return { grades, lessons: [...(w1 ?? []), ...(w2 ?? [])], timetable, absences, homework, tests, messages }
}

// --- what is new ---

const cap = (s) => s.slice(0, 1).toUpperCase() + s.slice(1)
// a display field KRÉTA sent as something else than text (the row's id is fine): a plain label, not a failed poll
const text = (v, plain) => (typeof v === 'string' ? v : plain)
// text with something in it, trimmed; null otherwise (#204): an empty field gets no separator
const said = (v) => (typeof v === 'string' && v.trim()) || null
const count = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : null)
// an identifier: non-empty text or a finite number; anything else identifies nothing
const id = (v) => (typeof v === 'string' && v.trim() ? v : typeof v === 'number' && Number.isFinite(v) ? String(v) : null)
const pick = (custom, original) => custom?.trim() || original
const weekday = new Intl.DateTimeFormat('hu-HU', { weekday: 'long' })
// Package 4, as the app words them (Notifier.swift): "9:50", "Hétfő, 3. óra · 9:50–10:35", "Kedd, jan. 19.", "Jan. 18."
// A date KRÉTA sent unusably is left out of the words, never a failed poll: each returns null for it.
// only a non-empty text that parses is a date: null, 0 or '' would be 1 January 1970
const valid = (iso) => { if (typeof iso !== 'string' || !iso.trim()) return null; const d = new Date(iso); return Number.isNaN(d.getTime()) ? null : d }
const when = (iso) => { const d = valid(iso); return d ? `${weekday.format(d)} ${pad(d.getHours())}:${pad(d.getMinutes())}` : null }
// a lesson's end only when it is after its start
const endOf = (o) => { const s = valid(o.KezdetIdopont), e = valid(o.VegIdopont); return s && e && e > s ? hm(o.VegIdopont) : null }
const hm = (iso) => { const d = valid(iso); return d && `${d.getHours()}:${pad(d.getMinutes())}` }
const monthDay = new Intl.DateTimeFormat('hu-HU', { month: 'short', day: 'numeric' })
const md = (iso) => { const d = valid(iso); return d && monthDay.format(d) }
const dayText = (iso) => { const d = valid(iso); return d && `${cap(weekday.format(d))}, ${monthDay.format(d)}` }
const lessonWhen = (o) => {
  const d = valid(o.KezdetIdopont), n = count(o.Oraszam), end = endOf(o)
  return `${d ? cap(weekday.format(d)) : 'Óra'}${n !== null ? `, ${n}. óra` : ''}${d ? ` · ${hm(o.KezdetIdopont)}${end ? `–${end}` : ''}` : ''}`
}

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
  // sources that failed or came back suspiciously empty, with their kind (whether that's a gap depends on the settings)
  const unusable = [['grades', 'notifyGrades', d.grades], ['homework', 'notifyHomework', d.homework], ['tests', 'notifyHomework', d.tests],
    ['absences', 'notifyAbsences', d.absences], ['notices', 'notifyMessages', d.messages.n], ['notes', 'notifyMessages', d.messages.f],
    ['inbox', 'notifyMessages', d.messages.p]].filter(([, , items]) => items == null).map(([what, kind]) => ({ what, kind }))
  const surprise = prefs.surprise ?? true
  const subject = (nev) => pick(prefs.subjects?.[cap(nev)], cap(nev))
  const teacher = (n) => pick(prefs.teachers?.[n], n)
  const out = []
  const add = (id, one, many, ls, day, uids) => {
    if (ls.length) out.push({ id, title: ls.length === 1 ? one : many(ls.length), lines: ls.slice(0, 5), ...(day && { day, uids }) })
  }
  // one change in its own words (title, body, the item it opens), several of a kind a count and a line each (the app's way)
  const addItems = (id, items, many, day, uids) => {
    if (!items.length) return
    const one = items.length === 1 ? items[0] : null
    out.push({ id, title: one ? one.title : many(items.length), lines: one ? one.body : items.slice(0, 5).map((x) => x.line),
      ...(one?.target && { target: one.target }), ...(day && { day, uids }) })
  }
  // a test's lesson only when certain, as the app's HomeLogic.lesson(of:in:): KRÉTA's link on one lesson, else the day's
  // only lesson of its subject (with its number, if it has one)
  const testLesson = (t) => {
    const date = valid(t.Datum)
    if (!date) return null
    const of = (d.lessons ?? []).filter((o) => o.Tipus?.Nev !== 'TanevRendjeEsemeny' && valid(o.KezdetIdopont) && day(valid(o.KezdetIdopont)) === day(date))
    // #190 only a real id identifies: two missing ones (undefined === undefined) are no match
    const test = id(t.Uid), subjectId = id(t.Tantargy?.Uid)
    const linked = test === null ? [] : of.filter((o) => id(o.BejelentettSzamonkeresUid) === test)
    if (linked.length) return linked.length === 1 ? linked[0] : null
    if (subjectId === null) return null
    const n = count(t.OrarendiOraOraszama)
    const same = of.filter((o) => id(o.Tantargy?.Uid) === subjectId && (n === null || count(o.Oraszam) === n))
    return same.length === 1 ? same[0] : null
  }
  const testWhen = (t) => {
    const o = testLesson(t), n = o && count(o.Oraszam), own = count(t.OrarendiOraOraszama)
    const date = dayText(t.Datum)
    if (!date) return date
    // no certain lesson: KRÉTA's own number for the test, as the app (#189)
    if (!o) return own !== null ? `${date}, ${own}. óra` : date
    const span = endOf(o) ? `${hm(o.KezdetIdopont)}–${endOf(o)}` : null
    return `${date}${n !== null ? `, ${n}. óra` : ''}${cancelled(o) ? ' · az óra elmarad' : span ? ` · ${span}` : ''}`
  }
  const fresh = (kind, items, idOf = (x) => x.Uid) => {
    const seen = old?.[kind] && new Set(old[kind])
    if (!items || !seen) return []
    return items.filter((x) => !seen.has(idOf(x)))
  }
  // a grade's value as text; null when KRÉTA sent something unusable: then it's neither compared nor saved
  const display = (g) => {
    const n = g.SzamErtek, num = count(n) ?? text(n, null)
    if (g.ErtekFajta?.Nev === 'Osztalyzat' && n != null) return num === null ? null : `${num}`
    if (g.ErtekFajta?.Nev === 'Szazalekos' && n != null) return num === null ? null : `${num}%`
    const said = text(g.SzovegesErtekelesRovidNev, null) ?? text(g.SzovegesErtek, null)
    return said ?? (g.SzovegesErtekelesRovidNev == null && g.SzovegesErtek == null ? '–' : null)
  }
  const absence = (a) => {
    // as the app reads it (Absence.validLateMinutes): a whole number is a lateness when above 0, its length only 0–1440;
    // anything else is no length, never a made-up one (#170a). count() stays as it is for the other fields.
    const whole = Number.isInteger(a.KesesPercben) ? a.KesesPercben : null
    const minutes = whole !== null && whole >= 0 && whole <= 24 * 60 ? whole : null
    const late = text(a.Tipus?.Nev, '').toLowerCase() === 'keses' || (whole ?? 0) > 0
    const kind = late ? (minutes === null ? 'késés' : `késés (${minutes} perc)`) : 'hiányzás'
    return ({ Igazolt: 'Igazolt', Igazolatlan: 'Igazolatlan' }[text(a.IgazolasAllapota, '')] ?? 'Igazolandó') + ' ' + kind
  }
  const cancelled = (o) => text(o.Allapot?.Nev, '').toLowerCase().includes('elmarad') || o.Tipus?.Nev === 'UresOra'
  // the substitute's name as compared and saved: text, a plain label for an unusable one, null without a substitute
  const sub = (o) => (o.HelyettesTanarNeve ? text(o.HelyettesTanarNeve, 'helyettes tanár') : null)
  const title = (o) => subject(text(o.Tantargy?.Nev, text(o.Nev, 'Óra')))
  const of = (x) => subject(text(x.Tantargy?.Nev, 'Tantárgy'))   // a row without its subject still says something

  if (on('notifyGrades')) {
    add('grades', 'Új jegy érkezett', (n) => `${n} új jegy érkezett`,
      fresh('grades', d.grades).map((g) => `${of(g)}: ${surprise ? 'új jegy' : display(g) ?? '–'}`))
    // the same grade with another value: the teacher corrected it (no values kept before this: nothing to compare)
    add('edited', 'Módosult egy jegy', (n) => `${n} jegy módosult`, old?.values && d.grades ? d.grades.flatMap((g) => {
      // only text against text: an unusable value now, or one an older server saved, says nothing about an edit
      const before = old.values[g.Uid], value = display(g)
      return typeof before !== 'string' || value === null || before === value ? [] : [`${of(g)}: ${surprise ? 'módosult' : `${before} → ${value}`}`]
    }) : [])
  }
  // Week by week: a failed or suspiciously empty week keeps its baseline, announces nothing and is `held` (not a
  // full poll for /health). Two empty answers in a row while another week has lessons accept it as emptied.
  const asked = d.timetable ?? (d.lessons.length || !old?.weeks ? Object.groupBy(d.lessons, (o) => weekOf(o.KezdetIdopont))
    : Object.fromEntries(Object.keys(old.weeks).map((k) => [k, []])))
  const legacy = { cancelled: old?.cancelled ?? [], subst: old?.subst ?? {} }
  const nothing = !Object.values(asked).some((w) => w?.length)
  // each week's old state as compared here; a delivery failing midway saves the delivered alerts onto it
  const weeks = {}, checked = {}, baseline = {}, held = []
  for (const [k, items] of Object.entries(asked)) {
    const own = old?.weeks?.[k]
    const had = own?.lessons ?? (nothing ? old?.lessons ?? 0 : 0)
    const base = own ?? (old && legacy)
    if (old) baseline[k] = base
    const qualifies = items?.length === 0 && !nothing
    // only a count is evidence: an older server's true/false said nothing about lessons elsewhere
    const run = qualifies ? (Number.isInteger(own?.suspect) ? own.suspect : 0) + 1 : 0
    if (items === null || (items.length === 0 && had && run < 2)) {
      held.push(k)
      // an older state.json's comparison is kept for the week; a newer one's week without state stays without
      const keep = old?.weeks ? own : base
      if (keep) weeks[k] = run || keep.suspect ? { ...keep, suspect: run } : keep
      continue
    }
    weeks[k] = { lessons: items.length, cancelled: items.filter(cancelled).map((o) => o.Uid),
      subst: Object.fromEntries(items.filter(sub).map((o) => [o.Uid, sub(o)])) }
    checked[k] = { items, base }
  }
  if (on('notifyLessons') && old?.lessons) {
    // one alert per school day (Budapest's), so a tap has one day to open, as in the app (Notifier.changes)
    const byDay = (ls) => Object.entries(Object.groupBy(ls, (o) => day(new Date(o.KezdetIdopont)))).sort(([a], [b]) => (a < b ? -1 : 1))
    const future = (items) => items.filter((o) => o.Tipus?.Nev !== 'TanevRendjeEsemeny' && valid(o.KezdetIdopont) && valid(o.VegIdopont) > now && !hidden(o, prefs.hidden))
    const off = Object.values(checked).flatMap(({ items, base }) => future(items).filter((o) => cancelled(o) && !base.cancelled.includes(o.Uid)))
    for (const [d, ls] of byDay(off)) {
      addItems('cancelled', ls.map((o) => ({ title: `Elmarad: ${title(o)}`, body: [lessonWhen(o)], line: `${title(o)} · ${lessonWhen(o).toLowerCase()}` })),
        (n) => `${n} elmaradt óra`, d, ls.map((o) => o.Uid))
    }
    // subst was a list of uids before it kept the names: then only a lesson not in it is news
    const subst = Object.values(checked).flatMap(({ items, base }) => future(items).filter((o) => !cancelled(o) && sub(o) &&
      (Array.isArray(base.subst) ? !base.subst.includes(o.Uid) : base.subst?.[o.Uid] !== sub(o))))
    for (const [d, ls] of byDay(subst)) {
      addItems('substituted', ls.map((o) => ({ title: `Helyettesítés: ${title(o)}`,
        body: [lessonWhen(o) + (said(o.TeremNeve) ? ` · ${said(o.TeremNeve)}` : ''), `Helyettesít: ${teacher(sub(o))}`],
        line: `${[title(o), when(o.KezdetIdopont)].filter(Boolean).join(' · ')}: ${teacher(sub(o))}` })), (n) => `${n} helyettesítés`, d, ls.map((o) => o.Uid))
    }
  }
  if (on('notifyHomework')) {
    addItems('homework', fresh('homework', d.homework).map((h) => ({ title: `Új házi feladat: ${of(h)}`,
      body: [`Határidő: ${dayText(h.HataridoDatuma)?.toLowerCase() ?? 'nem ismert'}`],
      line: md(h.HataridoDatuma) ? `${of(h)} · határidő: ${md(h.HataridoDatuma)}` : of(h),
      target: h.Uid })), (n) => `${n} új házi feladat`)
    addItems('tests', fresh('tests', d.tests).map((t) => {
      const what = [said(t.Modja?.Leiras), said(t.Temaja)].filter(Boolean).join(' · ') || 'Számonkérés'
      const date = dayText(t.Datum)
      return { title: `Új számonkérés: ${of(t)}`, body: [what, testWhen(t)].filter(Boolean),
        line: `${[of(t), said(t.Temaja) ?? said(t.Modja?.Leiras)].filter(Boolean).join(': ')}${date ? ` · ${date.toLowerCase()}` : ''}`, target: t.Uid }
    }), (n) => `${n} új számonkérés`)
  }
  if (on('notifyAbsences')) {
    // "Jan. 18., 1. óra": the day and lesson an absence is for
    const at = (a) => [md(a.Datum) && cap(md(a.Datum)), count(a.Ora?.Oraszam) !== null ? `${a.Ora.Oraszam}. óra` : null].filter(Boolean).join(', ')
    const isLate = (a) => text(a.Tipus?.Nev, '').toLowerCase() === 'keses' || (Number.isInteger(a.KesesPercben) ? a.KesesPercben : 0) > 0
    const minutes = (a) => { const m = Number.isInteger(a.KesesPercben) && a.KesesPercben >= 0 && a.KesesPercben <= 1440 ? a.KesesPercben : null; return m === null ? '' : `${m} perc · ` }
    const stateWord = (a) => ({ Igazolt: 'igazolt', Igazolatlan: 'igazolatlan' }[text(a.IgazolasAllapota, '')] ?? 'igazolandó')
    addItems('absences', fresh('absences', d.absences).map((a) => ({ title: `${isLate(a) ? 'Új késés' : 'Új hiányzás'}: ${of(a)}`,
      body: [[at(a), isLate(a) ? minutes(a).replace(' · ', '') : '', stateWord(a)].filter(Boolean).join(' · ')], line: `${of(a)}: ${absence(a)}` })),
    (n) => `${n} új hiányzás/késés`)
    // KRÉTA keeps the absence and changes its state; unexcused is the one that matters
    addItems('unexcused', d.absences && old?.unexcused && old.absences ? d.absences
      .filter((a) => a.IgazolasAllapota === 'Igazolatlan' && old.absences.includes(a.Uid) && !old.unexcused.includes(a.Uid))
      .map((a) => ({ title: `Igazolatlan lett: ${of(a)}`, body: [[at(a), isLate(a) ? 'késés' : 'hiányzás'].filter(Boolean).join(' · ')], line: `${of(a)}: ${absence(a)}` })) : [],
    (n) => `${n} mulasztás igazolatlan lett`)
  }
  // Messages by source (the id's first letter): a source that failed keeps its ids; one never loaded before is a baseline.
  const loaded = Object.keys(d.messages).filter((src) => d.messages[src])
  const knew = old?.sources ?? (old?.messages ? ['n', 'f', 'p'] : [])
  const msgs = loaded.flatMap((src) => d.messages[src])
  if (on('notifyMessages')) {
    // sender and subject only (#186), the sender as the phone renamed them
    addItems('messages', fresh('messages', msgs.filter((m) => knew.includes(m.id[0])), (m) => m.id).map((m) => {
      const from = m.from ? teacher(m.from) : null
      return { title: from ? `Új üzenet: ${from}` : 'Új üzenet', body: [m.title], line: from ? `${from}: ${m.title}` : m.title, target: m.id }
    }), (n) => `${n} új üzenet`)
  }

  const ids = (kind, items, idOf = (x) => x.Uid) => (items ? items.map(idOf) : old?.[kind] ?? null)
  const state = {
    grades: ids('grades', d.grades), homework: ids('homework', d.homework), tests: ids('tests', d.tests),
    absences: ids('absences', d.absences),
    messages: old?.messages || loaded.length ? [...msgs.map((m) => m.id), ...(old?.messages ?? []).filter((id) => !loaded.includes(id[0]))] : null,
    sources: [...new Set([...knew, ...loaded])],
    // like the app: no lesson alerts until a timetable with lessons has been seen
    lessons: d.lessons.length ? d.lessons.length : old?.lessons ?? 0,
    weeks, ...flat(weeks),
    // text only; an unusable value keeps the last usable one (or none)
    values: d.grades ? Object.fromEntries(d.grades.flatMap((g) => {
      const v = display(g) ?? old?.values?.[g.Uid]
      return typeof v === 'string' ? [[g.Uid, v]] : []
    })) : old?.values ?? {},
    unexcused: d.absences ? d.absences.filter((a) => a.IgazolasAllapota === 'Igazolatlan').map((a) => a.Uid) : old?.unexcused ?? null,
  }
  // a held timetable week the same way (its baseline is kept either way); lacking: what counts under these settings
  const gaps = [...held.map((w) => ({ what: `the timetable week of ${w}`, kind: 'notifyLessons' })), ...unusable]
  return { alerts: out, state, baseline, held, gaps, lacking: gaps.filter((g) => on(g.kind)).map((g) => g.what) }
}

/** The week (its Monday, as YYYY-MM-DD) of a lesson's start or of a school day. */
const weekOf = (when) => day(monday(new Date(/^\d{4}-\d{2}-\d{2}$/.test(when) ? `${when}T12:00` : when)))
/** All weeks' cancellations and substitutions in one: what an older server's state.json had, and the base for a new week. */
const flat = (weeks) => ({ cancelled: Object.values(weeks).flatMap((w) => w.cancelled),
  subst: Object.assign({}, ...Object.values(weeks).map((w) => (Array.isArray(w.subst) ? Object.fromEntries(w.subst.map((u) => [u, null])) : w.subst))) })

/** HideRule.matches (HiddenLessons.swift): the rules the phone sends, applied the same way. */
function hidden(o, rules = []) {
  const t = new Date(o.KezdetIdopont)
  const subject = cap(text(o.Tantargy?.Nev, text(o.Nev, '')))
  const number = count(o.Oraszam) ?? text(o.Oraszam, null)   // the rules say it as text: '3'
  const slot = number !== null ? String(number) : `${pad(t.getHours())}:${pad(t.getMinutes())}`
  return rules.some((r) => r.subject === subject && (
    r.kind === 'subject' ||
    (r.kind === 'once' && r.day === day(t) && r.slot === slot) ||
    (r.kind === 'weekly' && r.weekday === t.getDay() + 1 && r.slot === slot)))
}

// --- one poll, and the loop ---

/** Where a tap on the notification opens Firka (its URL scheme, AppTab in the app). */
const tabs = { test: 'home', grades: 'grades', edited: 'grades', unexcused: 'absences', cancelled: 'timetable', substituted: 'timetable', absences: 'absences', homework: 'more/homework', tests: 'more/tests', messages: 'more/messages' }
// one message, test or homework: its own page (the app opens it only if the account has it, else the list)
export const link = (id, day, target) => tabs[id] && `firka://${tabs[id]}${day ? `/${day}` : ''}${target && tabs[id].startsWith('more/') ? `/${encodeURIComponent(target)}` : ''}`

async function publish(ntfy, a, timeout = 15_000) {
  const r = await fetch(ntfy.url, {
    method: 'POST', headers: { authorization: `Bearer ${ntfy.token}` },
    body: JSON.stringify({ topic: ntfy.topic, title: a.title, message: a.lines.join('\n'), click: link(a.id, a.day, a.target) }),
    signal: AbortSignal.timeout(timeout),
  })
  if (!r.ok) throw new Http(`ntfy: HTTP ${r.status}`)
}

/**
 * What an alert that went out adds to the saved state: the items it announced, and nothing taken away. An item
 * missing from this answer stays until the poll ends (its final, whole state decides, under the trust rules), so a
 * later failure can't leave an omission saved. A grouped alert (a count in the title, five lines) acknowledges all.
 */
function announced(a, saved, state) {
  if (a.id === 'cancelled' || a.id === 'substituted') {
    // its week in the saved state: what was known of it, plus this alert's lessons
    const k = weekOf(a.day), was = saved.weeks?.[k] ?? { lessons: state.weeks[k]?.lessons ?? 0, cancelled: [], subst: {} }
    const names = (subst) => (Array.isArray(subst) ? Object.fromEntries(subst.map((u) => [u, state.subst[u] ?? null])) : subst ?? {})
    const add = (into) => (a.id === 'cancelled' ? { cancelled: [...new Set([...(into.cancelled ?? []), ...a.uids])] }
      // the older list of uids: those are known with today's names
      : { subst: { ...names(into.subst), ...Object.fromEntries(a.uids.map((u) => [u, state.subst[u]])) } })
    return { ...add(saved), weeks: { ...(saved.weeks ?? {}), [k]: { ...was, ...add(was) } } }
  }
  const union = (key) => [...new Set([...(saved[key] ?? []), ...(state[key] ?? [])])]
  if (a.id === 'grades') {
    // new ids and their values in the same write; known grades keep their saved value until their edit alert goes out
    const known = new Set(saved.grades ?? [])
    const values = { ...(saved.values ?? {}) }
    for (const id of state.grades) if (!known.has(id) && typeof state.values[id] === 'string') values[id] = state.values[id]
    return { grades: union('grades'), values }
  }
  // the edits: grades whose saved value was text take the new one; the others (a missing grade) keep theirs
  if (a.id === 'edited') {
    const values = { ...(saved.values ?? {}) }
    for (const [id, v] of Object.entries(state.values)) if (typeof saved.values?.[id] === 'string') values[id] = v
    return { values }
  }
  if (a.id === 'messages') return { messages: union('messages'), sources: union('sources') }
  return ['homework', 'tests', 'absences', 'unexcused'].includes(a.id) ? { [a.id]: union(a.id) } : {}
}

/**
 * Delivery: each alert at least once. A publish that ntfy took but whose answer was lost (a timeout) is sent again
 * next poll; one that succeeded is saved at once, so a later one failing doesn't repeat it.
 */
export async function pollOnce(dir, { k = KRETA, ntfy, now = new Date(), timeout = 15_000, refused = () => {}, missed = () => {} }) {
  const tokenFile = join(dir, 'token.json'), stateFile = join(dir, 'state.json')
  const s = session(dir, k)
  if (!s) return 'no-login'
  const old = readJSON(stateFile, null)
  let held = []
  try {
    const d = await fetchAll(s, now, k)
    let prefs = prefsFor(dir), base = old
    let { alerts, state, baseline, ...rest } = changes(old, d, now, prefs)
    held = rest.lacking
    // told before anything goes out, so /health is unhealthy while deliveries are still out
    s.whileCurrent(() => missed(s.loginId, rest.gaps))
    for (const g of d.grades ?? []) {
      if (old?.grades && !old.grades.includes(g.Uid) && typeof g.RogzitesDatuma === 'string') console.log(`new grade, ${Math.round((now - new Date(g.RogzitesDatuma)) / 60e3)} min after KRÉTA recorded it`)
    }
    // an older state.json gets its weeks here: a timetable alert going out adds to its week's old baseline, not to nothing
    let saved = { ...(old ?? {}), ...(old && { weeks: baseline }) }
    let sent = 0
    // checked once more after the last alert too: a save that landed while it was out decides what is saved
    for (let i = 0; ; i++) {
      s.whileCurrent(() => {})
      // settings saved since the alerts were built: what isn't out yet is rebuilt under them
      const now_ = prefsFor(dir)
      if (JSON.stringify(now_) !== JSON.stringify(prefs)) {
        prefs = now_; base = saved
        ;({ alerts, state, ...rest } = changes(saved, d, now, prefs))
        held = rest.lacking; i = -1
        continue
      }
      if (i >= alerts.length) break
      const a = alerts[i]
      // a failure throws: what's not out yet is retried next poll; meanwhile the phone announces (record)
      await publish(ntfy, a, timeout).catch((e) => { if (e instanceof Error) e.undelivered = true; throw e })
      saved = { ...saved, ...announced(a, saved, state) }
      // new absences that came in unexcused are announced as new: never a change of state later
      if (a.id === 'absences' && saved.unexcused && state.unexcused) {
        saved.unexcused = [...new Set([...saved.unexcused, ...state.unexcused.filter((id) => !base?.absences?.includes(id))])]
      }
      s.whileCurrent(() => writeJSON(stateFile, saved))
      sent++
    }
    s.whileCurrent(() => writeJSON(stateFile, state))
    const done = sent ? `${sent} sent` : 'ok'
    // a held week or source: not a full poll, so the phone announces
    return held.length ? `partial: ${done}` : done
  } catch (e) {
    if (e instanceof Replaced) return 'replaced'
    // signed in again meanwhile (a delivery failing late, say): the old login's failure isn't the new one's
    if (!(e instanceof Reauth)) try { s.whileCurrent(() => {}) } catch (r) { if (r instanceof Replaced) return 'replaced'; throw r }
    // a delivery failing after something was held back: still not a full poll (record)
    if (held.length && e instanceof Error) e.partial = true
    if (!(e instanceof Reauth)) throw e
    // unhealthy before the sign-out warning goes out; refused or timed out, each poll tells again
    try {
      s.whileCurrent(() => refused(s.loginId))
      await publish(ntfy, { title: 'A Firka szerver kijelentkezett', lines: ['Jelentkeztesd be újra: node login.mjs a szerveren.'] }, timeout)
      s.whileCurrent(() => renameSync(tokenFile, join(dir, 'token.dead.json')))
    } catch (error) {
      if (error instanceof Replaced) return 'replaced'
      // signed in again while the warning was out: the old login's failure isn't the new one's
      try { s.whileCurrent(() => {}) } catch (r) { if (r instanceof Replaced) return 'replaced'; throw r }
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
      const why = healthy(status, readJSON(join(dir, 'token.json'), null), new Date(), prefsFor(dir))
      res.writeHead(why ? 503 : 200, { 'content-type': 'text/plain' }); return res.end(why ?? 'ok')
    }
    if (!owner || req.headers['tailscale-user-login'] !== owner) return reply(403)
    if (req.method === 'GET' && req.url === '/api/status') {
      const t = readJSON(join(dir, 'token.json'), null)   // which account it polls: the phone tells when it's another
      const p = readJSON(join(dir, 'prefs.json'), null)   // the takeover generation a phone binds its takeover to
      // healthy for this very login, from the same read: a phone stays quiet only on its own account's good polls
      return reply(200, { ...status, loggedIn: t != null, account: t && { iss: t.iss, user: t.user },
        generation: t && p && sameAccount(p.account, t) ? p.generation ?? 0 : 0, healthy: healthy(status, t, new Date(), prefsFor(dir)) === null })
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
          // One installation writes an account's settings; another takes over only with a takeover decided on the current
          // generation (`basis`), so an old takeover sent again can't win. With none active, the first save claims it.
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
export function healthy(status, token, now, prefs = {}) {
  if (!token) return 'not signed in to KRÉTA (node login.mjs)'
  // KRÉTA refused this login's session and the sign-out warning didn't go out yet (retried each poll)
  if (status.expired && status.expired.login === (token.loginId ?? null)) return 'KRÉTA refused this login (node login.mjs); the warning is retried'
  if (!status.lastOk && !status.done) return 'no good poll yet'
  // a category ON now that this login's last poll couldn't read: the phone announces
  const login = token.loginId ?? null, on = (kind) => prefs.kinds?.[kind] ?? true
  const gaps = status.gaps && status.gapsLogin === login ? status.gaps.filter((g) => on(g.kind)).map((g) => g.what) : null
  if (gaps ? gaps.length : status.missing && (status.missingLogin ?? null) === login) {
    return `no usable answer from ${gaps?.join(', ') || 'a timetable week or notification source'} since the full poll at ${status.lastOk}`
  }
  // an alert refused or timed out (ntfy may or may not have it): the phone announces until a poll delivers them all
  if (status.undelivered) return 'a notification could not be delivered through ntfy'
  // any other poll of this login that stopped before the end (a save failing, a bug): what it didn't do, the phone does
  if (status.failed && status.failed.login === (token.loginId ?? null)) return `the last poll failed: ${status.failed.why}`
  // a poll that went to its end (full or partial: coverage is weighed above) for this login, within the hour
  if ((status.doneLogin ?? status.okLogin ?? null) !== login) return 'no good poll for this login yet'
  if (now - new Date(status.done ?? status.lastOk) > 60 * 60e3) return `no good poll since ${status.done ?? status.lastOk}`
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
  if (outcome instanceof Error && outcome.partial) Object.assign(status, { missing: true, missingLogin: loginId })
  if (outcome instanceof Error && outcome.undelivered) status.undelivered = true
  // unhealthy for that login at once; /health is open, so a system error says its code, not its paths
  if (outcome instanceof Error) status.failed = { login: loginId, why: outcome.code ?? outcome.message }
  if (outcome instanceof Error || ['no-login', 'reauth', 'replaced'].includes(outcome)) return
  // the poll's alerts all went out, the session works, the poll went to its end
  Object.assign(status, { undelivered: false, expired: null, failed: null, done: lastPoll, doneLogin: loginId })
  // partial: a timetable week failed. lastOk stays the last full poll's; unhealthy until the next full one
  if (String(outcome).startsWith('partial')) Object.assign(status, { missing: true, missingLogin: loginId })
  else Object.assign(status, { lastOk: lastPoll, okLogin: loginId, missing: false, missingLogin: null })
}

/** One turn of the server's loop: poll, remember how it went, and how long to wait for the next. */
export async function step(dir, status, opts) {
  // read before: a login during the poll replaces it (no good poll) or, if it came just before, is polled only next time
  const loginId = readJSON(join(dir, 'token.json'), null)?.loginId ?? null
  try {
    // KRÉTA refusing the session is told before the sign-out warning goes out (pollOnce): unhealthy at once
    const r = await pollOnce(dir, { ...opts, refused: (login) => { status.expired = { login } }, missed: (login, gaps) => { Object.assign(status, { gaps, gapsLogin: login }) } })
    record(status, r, new Date(), loginId)
    if (r !== 'no-login') console.log(status.lastPoll, r)
    return r === 'no-login' ? 60e3 : interval(new Date())
  } catch (e) {
    record(status, e instanceof Error ? e : new Error(String(e)), new Date(), loginId)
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
