// Run: node --test server/push   (the server's whole test suite; no dependencies)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createServer, request } from 'node:http'
import { mkdtempSync, readFileSync, writeFileSync, existsSync, chmodSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { changes, pollOnce, interval, api, link, healthy, readJSON, prefsFor, startStatus, record, step } from './poll.mjs'
import { codeFrom, saveLogin, REDIRECT } from './login.mjs'

const now = new Date('2026-11-26T10:00:00+01:00')   // a Thursday; the week starts on Monday the 23rd
const subj = (nev) => ({ Uid: nev, Nev: nev })
const grade = (uid, nev = 'irodalom', n = 5, extra = {}) =>
  ({ Uid: uid, Tantargy: subj(nev), ErtekFajta: { Nev: 'Osztalyzat' }, SzamErtek: n, RogzitesDatuma: '2026-11-26T08:40:00Z', ...extra })
const lesson = (uid, start, extra = {}) => ({
  Uid: uid, KezdetIdopont: new Date(start).toISOString(), VegIdopont: new Date(+new Date(start) + 45 * 60e3).toISOString(),
  Tantargy: subj('matematika'), Tipus: { Nev: 'OrarendiOra' }, ...extra,
})
const data = (o = {}) => ({ grades: [], lessons: [], absences: [], homework: [], tests: [], messages: { n: [], f: [], p: [] }, ...o })
const lines = (alerts) => alerts.flatMap((a) => [a.title, ...a.lines])
/** A save as the app sends it: its client id and a newer number each time (ServerPush.send). */
let saveNumber = 0
const numbered = (p) => ({ client: 'phone1', version: ++saveNumber, ...p })

test('the first poll sets the baseline and sends nothing', () => {
  const { alerts, state } = changes(null, data({ grades: [grade('g1')] }), now)
  assert.deepEqual(alerts, [])
  assert.deepEqual(state.grades, ['g1'])
})

test('a new grade: the value stays hidden unless surprise grades are off, like in the app', () => {
  const { state } = changes(null, data({ grades: [grade('g1')] }), now)
  const d = data({ grades: [grade('g1'), grade('g2', 'irodalom', 4)] })
  assert.deepEqual(lines(changes(state, d, now).alerts), ['Új jegy érkezett', 'Irodalom: új jegy'])
  assert.deepEqual(lines(changes(state, d, now, { surprise: false }).alerts), ['Új jegy érkezett', 'Irodalom: 4'])
  const two = data({ grades: [grade('g1'), grade('g2'), grade('g3', 'fizika', 80, { ErtekFajta: { Nev: 'Szazalekos' } })] })
  assert.deepEqual(lines(changes(state, two, now, { surprise: false }).alerts), ['2 új jegy érkezett', 'Irodalom: 5', 'Fizika: 80%'])
  assert.deepEqual(lines(changes(state, d, now, { kinds: { notifyGrades: false } }).alerts), [])
  assert.deepEqual(lines(changes(state, d, now, { subjects: { Irodalom: 'Iroda' } }).alerts), ['Új jegy érkezett', 'Iroda: új jegy'])
})

test('an empty grade list: a verified empty baseline announces the first four; one right after grades is suspect and keeps them', () => {
  const four = ['g1', 'g2', 'g3', 'g4'].map((id) => grade(id))
  const empty = changes(null, data({ grades: [] }), now).state   // a new student's first poll: no grades yet
  assert.deepEqual(empty.grades, [])
  const first = changes(empty, data({ grades: four }), now)
  assert.deepEqual(lines(first.alerts), ['4 új jegy érkezett', ...Array(4).fill('Irodalom: új jegy')], 'the first four are news')
  assert.deepEqual(first.state.grades, ['g1', 'g2', 'g3', 'g4'])

  const history = changes(null, data({ grades: four }), now)   // the first poll of a running year: a baseline, not news
  assert.deepEqual(history.alerts, [])
  assert.deepEqual(history.state.grades, ['g1', 'g2', 'g3', 'g4'])

  const suspect = changes(history.state, data({ grades: [] }), now)   // KRÉTA answered empty (a stale session)
  assert.deepEqual(suspect.alerts, [])
  assert.deepEqual(suspect.state.grades, ['g1', 'g2', 'g3', 'g4'], 'the known grades stay the baseline')
  assert.deepEqual(suspect.state.values, history.state.values)
  const back = changes(suspect.state, data({ grades: [...four, grade('g5', 'fizika')] }), now)
  assert.deepEqual(lines(back.alerts), ['Új jegy érkezett', 'Fizika: új jegy'], 'the list back is not news; the one new grade is')

  const failed = changes(history.state, data({ grades: null }), now)   // the grades request failed
  assert.deepEqual(failed.alerts, [])
  assert.deepEqual([failed.state.grades, failed.state.values], [history.state.grades, history.state.values])

  const msg = (id) => ({ id, title: `Cím ${id}` })
  const mail = changes(null, data({ messages: { n: [msg('n1')], f: [], p: [] } }), now).state
  const blank = changes(mail, data({ messages: { n: [], f: [], p: [] } }), now)   // the inbox answered empty
  assert.deepEqual(blank.state.messages, ['n1'], 'a suspect empty inbox keeps its ids')
  assert.deepEqual(changes(blank.state, data({ messages: { n: [msg('n1')], f: [], p: [] } }), now).alerts, [])
})

test('messages: one failing source (the inbox has its own host) holds back neither the others nor its ids', () => {
  const msg = (id) => ({ id, title: `Cím ${id}` })
  const { state } = changes(null, data({ messages: { n: [msg('n1')], f: [], p: [msg('p1')] } }), now)
  const r = changes(state, data({ messages: { n: [msg('n1'), msg('n2')], f: [], p: null } }), now)
  assert.deepEqual(lines(r.alerts), ['Új üzenet', 'Cím n2'])
  assert.deepEqual(r.state.messages.sort(), ['n1', 'n2', 'p1'])
  assert.deepEqual(lines(changes(r.state, data({ messages: { n: [msg('n1'), msg('n2')], f: [], p: [msg('p1'), msg('p2')] } }), now).alerts),
    ['Új üzenet', 'Cím p2'])
})

test('messages: a source that has never loaded starts as a baseline when it first does, not as years of messages', () => {
  const msg = (id) => ({ id, title: `Cím ${id}` })
  const { state } = changes(null, data({ messages: { n: [msg('n1')], f: [], p: null } }), now)
  const r = changes(state, data({ messages: { n: [msg('n1')], f: [], p: [msg('p1'), msg('p2')] } }), now)
  assert.deepEqual(r.alerts, [])
  assert.deepEqual(lines(changes(r.state, data({ messages: { n: [msg('n1')], f: [], p: [msg('p1'), msg('p2'), msg('p3')] } }), now).alerts),
    ['Új üzenet', 'Cím p3'])
})

test('changes to known items: an absence turned unexcused, another substitute, a corrected grade', () => {
  const thu12 = '2026-11-26T12:00:00+01:00'
  const absence = (uid, state) => ({ Uid: uid, Tantargy: subj('matematika'), IgazolasAllapota: state })
  const before = data({
    grades: [grade('g1', 'irodalom', 3), grade('g2')],
    lessons: [lesson('l1', thu12, { HelyettesTanarNeve: 'Fekete Lili' }), lesson('l2', thu12, { HelyettesTanarNeve: 'Kiss Ede' })],
    absences: [absence('a1', 'Igazolando'), absence('a2', 'Igazolando'), absence('a3', 'Igazolatlan')],
  })
  const { state } = changes(null, before, now)
  const after = data({
    grades: [grade('g1', 'irodalom', 4), grade('g2')],
    lessons: [lesson('l1', thu12, { HelyettesTanarNeve: 'Nagy Béla' }), lesson('l2', thu12, { HelyettesTanarNeve: 'Kiss Ede' })],
    absences: [absence('a1', 'Igazolatlan'), absence('a2', 'Igazolt'), absence('a3', 'Igazolatlan')],
  })
  const r = changes(state, after, now)
  assert.deepEqual(r.alerts.map((a) => a.id), ['edited', 'substituted', 'unexcused'])
  assert.deepEqual(lines(r.alerts), ['Módosult egy jegy', 'Irodalom: módosult', 'Helyettesítés', 'Matematika: Nagy Béla (csütörtök 12:00)',
    'Igazolatlan lett', 'Matematika: Igazolatlan hiányzás'])
  assert.deepEqual(lines(changes(state, after, now, { surprise: false }).alerts).slice(0, 2), ['Módosult egy jegy', 'Irodalom: 3 → 4'])
  assert.deepEqual(changes(r.state, after, now).alerts, [])
  assert.equal(link('unexcused'), 'firka://absences')
  assert.equal(link('messages'), 'firka://more/messages')
  assert.equal(link('homework'), 'firka://more/homework')
  assert.equal(link('tests'), 'firka://more/tests')
  assert.equal(link('edited'), 'firka://grades')
})

test('cancelled and substituted lessons: only future ones, only once', () => {
  const thu12 = '2026-11-26T12:00:00+01:00', thu08 = '2026-11-26T08:00:00+01:00'
  const { state } = changes(null, data({ lessons: [lesson('l1', thu12), lesson('l2', thu08), lesson('l3', thu12)] }), now)
  const d = data({ lessons: [
    lesson('l1', thu12, { Allapot: { Nev: 'Elmaradt' } }),
    lesson('l2', thu08, { Allapot: { Nev: 'Elmaradt' } }),            // already over: no news
    lesson('l3', thu12, { HelyettesTanarNeve: 'Kiss Anna' }),
  ] })
  const r = changes(state, d, now, { teachers: { 'Kiss Anna': 'Anna néni' } })
  assert.deepEqual(lines(r.alerts), ['Elmaradt óra', 'Matematika – csütörtök 12:00', 'Helyettesítés', 'Matematika: Anna néni (csütörtök 12:00)'])
  assert.deepEqual(changes(r.state, d, now).alerts, [])
})

test('lessons the user hid in the app are not announced', () => {
  const thu12 = '2026-11-26T12:00:00+01:00'
  const three = lesson('l1', '2026-11-26T10:00:00+01:00', { Oraszam: 3 })
  const { state } = changes(null, data({ lessons: [three, lesson('l2', thu12), lesson('l3', thu12, { Tantargy: subj('fizika') })] }), now)
  const d = data({ lessons: [
    lesson('l1', '2026-11-26T10:00:00+01:00', { Oraszam: 3, Allapot: { Nev: 'Elmaradt' } }),
    lesson('l2', thu12, { Allapot: { Nev: 'Elmaradt' } }),
    lesson('l3', thu12, { Tantargy: subj('fizika'), HelyettesTanarNeve: 'Kiss Anna' }),
  ] })
  assert.equal(changes(state, d, now).alerts.length, 2)
  // HideRule as the app encodes it: weekday 1 = Sunday, slot = lesson number or start time, subject = KRÉTA's name capitalised
  const hidden = [
    { kind: 'weekly', subject: 'Matematika', weekday: 5, slot: '3' },
    { kind: 'once', subject: 'Matematika', day: '2026-11-26', slot: '12:00' },
    { kind: 'subject', subject: 'Fizika' },
  ]
  assert.deepEqual(changes(state, d, now, { hidden }).alerts, [])
  assert.equal(changes(state, d, now, { hidden: [{ kind: 'weekly', subject: 'Matematika', weekday: 4, slot: '3' }] }).alerts.length, 2)
})

test('an endpoint that failed (null) keeps what was known and announces nothing', () => {
  const abs = { Uid: 'a1', Tantargy: subj('kémia'), IgazolasAllapota: 'Igazolando', Tipus: { Nev: 'hianyzas' } }
  const { state } = changes(null, data({ absences: [abs] }), now)
  const r = changes(state, data({ absences: null }), now)
  assert.deepEqual(r.alerts, [])
  assert.deepEqual(r.state.absences, ['a1'])
  const late = { Uid: 'a2', Tantargy: subj('kémia'), IgazolasAllapota: 'Igazolt', KesesPercben: 5 }
  assert.deepEqual(lines(changes(r.state, data({ absences: [abs, late] }), now).alerts), ['Új hiányzás/késés', 'Kémia: Igazolt késés (5 perc)'])
})

test('a tap on a notification opens Firka on the tab it is about', () => {
  assert.equal(link('grades'), 'firka://grades')
  assert.equal(link('cancelled'), 'firka://timetable')
  assert.equal(link('substituted'), 'firka://timetable')
  assert.equal(link('absences'), 'firka://absences')
  assert.equal(link(undefined), undefined)
})

test('a timetable change opens its school day: one alert per day, other alerts just their tab', () => {
  const { state } = changes(null, data({ lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now)
  const wed = lesson('l1', '2026-12-02T08:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna' })
  const tue = lesson('l2', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Nagy Béla' })
  const off = lesson('l3', '2026-12-03T07:15:00+01:00', { Allapot: { Nev: 'Elmaradt' } })
  const r = changes(state, data({ lessons: [wed, tue, off], grades: [] }), now)
  assert.deepEqual(r.alerts.map((a) => [a.id, a.day, a.lines.length]),
    [['cancelled', '2026-12-03', 1], ['substituted', '2026-12-01', 1], ['substituted', '2026-12-02', 1]])
  assert.match(r.alerts[1].lines[0], /Nagy Béla/)
  assert.match(r.alerts[2].lines[0], /Kiss Anna/)
  // 23:30 in Budapest is the next day in UTC: still the Monday it is held on
  const late = lesson('l4', '2026-11-30T23:30:00+01:00', { Allapot: { Nev: 'Elmaradt' } })
  assert.deepEqual(changes(state, data({ lessons: [late] }), now).alerts.map((a) => a.day), ['2026-11-30'])
  assert.equal(link('substituted', '2026-12-02'), 'firka://timetable/2026-12-02')
  assert.equal(link('grades'), 'firka://grades')
})

test('substitutions on Tuesday and Wednesday: two notifications; Wednesday failing is sent again next poll, Tuesday not', async (t) => {
  const tue = lesson('s1', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Nagy Béla' })
  const wed = lesson('s2', '2026-12-02T08:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna' })
  let down = true
  const f = await fakes({ lessons: [tue, wed], ntfyFails: (m) => down && m.click === 'firka://timetable/2026-12-02' }); t.after(f.close)
  const d = dir({ expired: false })
  const known = [grade('g1'), grade('g2', 'történelem')]
  writeFileSync(join(d, 'state.json'), JSON.stringify(changes(null, data({ grades: known, lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now).state))
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => [m.click, m.message]), [['firka://timetable/2026-12-01', 'Matematika: Nagy Béla (kedd 09:00)']])
  assert.deepEqual(JSON.parse(readFileSync(join(d, 'state.json'))).subst, { s1: 'Nagy Béla' }, "only Tuesday's is known")
  down = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.deepEqual(f.sent.map((m) => m.click), ['firka://timetable/2026-12-01', 'firka://timetable/2026-12-02'])
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok', 'nothing twice')
})

test('it polls every 5 minutes in the day and every 30 at night', () => {
  assert.equal(interval(new Date('2026-11-26T06:00:00+01:00')), 5 * 60e3)
  assert.equal(interval(new Date('2026-11-26T21:59:00+01:00')), 5 * 60e3)
  assert.equal(interval(new Date('2026-11-26T22:00:00+01:00')), 30 * 60e3)
  assert.equal(interval(new Date('2026-11-27T03:00:00+01:00')), 30 * 60e3)
})

// --- one poll against a fake KRÉTA and a fake ntfy ---

async function fakes({ idp = 200, first401 = false, homework = [], absences = [], ntfyFails = () => false, ntfySilent = false, onRequest = () => {}, lessons = [] } = {}) {
  const log = [], sent = []
  let refreshed = 0, denied = false
  const kreta = createServer((req, res) => {
    let body = ''
    req.on('data', (c) => (body += c))
    req.on('end', () => {
      const url = new URL(req.url, 'http://x')
      log.push(`${req.method} ${url.pathname} ${req.headers.authorization ?? ''}`)
      onRequest(url.pathname)
      const json = (s, o) => { res.writeHead(s, { 'content-type': 'application/json' }); res.end(JSON.stringify(o)) }
      if (url.pathname === '/connect/token') {
        const f = new URLSearchParams(body)
        if (idp !== 200 || f.get('refresh_token') !== `r${refreshed}`) return json(400, { error: 'invalid_grant' })
        refreshed++
        return json(200, { access_token: `a${refreshed}`, refresh_token: `r${refreshed}`, expires_in: 1800 })
      }
      if (first401 && !denied) { denied = true; return json(401, {}) }
      if (req.headers.authorization !== `Bearer a${refreshed}`) return json(401, {})
      if (url.pathname.endsWith('/Ertekelesek')) return json(200, [grade('g1'), grade('g2', 'történelem')])
      if (url.pathname.endsWith('/postaladaelemek/sajat')) return json(200, [])
      if (url.pathname.endsWith('/HaziFeladatok')) return json(200, homework)
      if (url.pathname.endsWith('/Mulasztasok')) return json(200, absences)
      if (url.pathname.endsWith('/OrarendElemek')) return json(200, lessons)
      return json(200, [])
    })
  })
  const ntfy = createServer((req, res) => {
    let body = ''
    req.on('data', (c) => (body += c))
    req.on('end', () => {
      if (ntfySilent) return                                   // never answers
      const msg = { auth: req.headers.authorization, ...JSON.parse(body) }
      if (ntfyFails(msg)) { res.writeHead(500); return res.end() }
      sent.push(msg); res.end('{}')
    })
  })
  await Promise.all([kreta, ntfy].map((s) => new Promise((ok) => s.listen(0, '127.0.0.1', ok))))
  const base = `http://127.0.0.1:${kreta.address().port}`
  const k = { idp: base, api: () => base, inbox: base, clientId: 'c', userAgent: 'u', apiKey: 'k' }
  const close = () => { kreta.close(); ntfy.close() }
  return { k, log, sent, close, ntfy: { url: `http://127.0.0.1:${ntfy.address().port}`, topic: 't', token: 'tk' } }
}

function dir({ expired = true } = {}) {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', accessToken: 'a0', refreshToken: 'r0', expiry: expired ? 0 : Date.now() + 60e3 }))
  writeFileSync(join(d, 'state.json'), JSON.stringify(changes(null, data({ grades: [grade('g1')] }), now).state))
  return d
}

test('a poll renews an expired token first, keeps the new one, and publishes what is new', async (t) => {
  const f = await fakes(); t.after(f.close)
  const d = dir()
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.equal(f.log[0], 'POST /connect/token ')
  assert.ok(f.log.slice(1).every((l) => l.endsWith('Bearer a1')))
  assert.equal(JSON.parse(readFileSync(join(d, 'token.json'))).refreshToken, 'r1')
  assert.deepEqual(f.sent, [{ auth: 'Bearer tk', topic: 't', title: 'Új jegy érkezett', message: 'Történelem: új jegy', click: 'firka://grades' }])
  assert.deepEqual(JSON.parse(readFileSync(join(d, 'state.json'))).grades, ['g1', 'g2'])
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok')       // nothing new the second time
})

test('a 401 from the API renews once and retries', async (t) => {
  const f = await fakes({ first401: true }); t.after(f.close)
  assert.equal(await pollOnce(dir({ expired: false }), { k: f.k, ntfy: f.ntfy, now }), '1 sent')
})

test('a session KRÉTA refuses stops polling and says so once', async (t) => {
  const f = await fakes({ idp: 400 }); t.after(f.close)
  const d = dir()
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'reauth')
  assert.equal(existsSync(join(d, 'token.json')), false)
  assert.equal(f.sent.length, 1)
  assert.match(f.sent[0].title, /kijelentkezett/)
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'no-login')
  assert.equal(f.sent.length, 1)
})

test('the logout alert survives ntfy being down: the session stays until the alert is out', async (t) => {
  const f = await fakes({ idp: 400 }); t.after(f.close)
  const d = dir()
  const down = { ...f.ntfy, url: 'http://127.0.0.1:9' }   // nothing listens there
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: down, now }))
  assert.equal(existsSync(join(d, 'token.json')), true, 'not given up while nobody was told')
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'reauth')
  assert.equal(f.sent.length, 1)
  assert.equal(existsSync(join(d, 'token.json')), false)
})

// --- the phone's settings, over the tailnet ---

test('the phone sends its settings; only the owner, as Tailscale names them', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 1800 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'diak' })
  const status = { lastPoll: '2026-11-26T21:39:32.027Z', result: 'ok' }
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const url = (p) => `http://127.0.0.1:${srv.address().port}${p}`
  const who = (login) => (login ? { 'tailscale-user-login': login } : {})
  const put = (body, login = 'owner@example.com') => fetch(url('/api/prefs'), { method: 'PUT', headers: who(login), body })
  const prefs = { kinds: { notifyGrades: false }, surprise: false, subjects: { Irodalom: 'Iroda' }, teachers: {}, hidden: [{ kind: 'subject', subject: 'Fizika' }],
    account: { iss: 'klik1', user: 'diak' }, client: 'phone1', version: 1 }

  assert.equal((await put(JSON.stringify(prefs), null)).status, 403)
  assert.equal((await put(JSON.stringify(prefs), 'someone@else.com')).status, 403)
  assert.equal((await put('{nope')).status, 400)
  assert.equal((await put('[]')).status, 400)
  for (const bad of [{ kinds: { notifyGrades: 'no' } }, { surprise: 1 }, { subjects: { Irodalom: 5 } }, { teachers: [] },
    { hidden: [{ subject: 'x' }] }, { hidden: {} }, { nope: true }]) {
    assert.equal((await put(JSON.stringify(bad))).status, 400, JSON.stringify(bad))
  }
  assert.equal((await put('{"subjects":{"a":"' + 'x'.repeat(1.1e6) + '"}}')).status, 413)
  assert.equal(existsSync(join(d, 'prefs.json')), false)
  assert.equal((await put(JSON.stringify(prefs))).status, 204)
  assert.deepEqual(JSON.parse(readFileSync(join(d, 'prefs.json'))), { ...prefs, generation: 0 }, "kept with its account")

  const st = await fetch(url('/api/status'), { headers: who('owner@example.com') })
  assert.deepEqual(await st.json(), { ...status, loggedIn: true, account: { iss: 'klik1', user: 'diak' }, generation: 0, healthy: false },
    'which account it polls, and whether it polled that login well (not yet here)')
  assert.equal((await fetch(url('/api/status'))).status, 403)
  assert.equal((await fetch(url('/nope'), { headers: who('owner@example.com') })).status, 404)
})

test('a test notification from Settings: only the owner; it opens Firka; a failing ntfy is a 502', async (t) => {
  const sent = []
  let ntfyDown = false
  const send = async (a) => { if (ntfyDown) throw new Error('ntfy: HTTP 500'); sent.push(a) }
  const srv = createServer(api(mkdtempSync(join(tmpdir(), 'firka-push-')), 'owner@example.com', {}, send))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const post = (login) => fetch(`http://127.0.0.1:${srv.address().port}/api/test`, { method: 'POST', headers: login ? { 'tailscale-user-login': login } : {} })
  assert.equal((await post(null)).status, 403)
  assert.equal(sent.length, 0)
  assert.equal((await post('owner@example.com')).status, 204)
  assert.equal(sent.length, 1)
  assert.equal(sent[0].id, 'test')
  assert.equal(link('test'), 'firka://home')
  ntfyDown = true
  assert.equal((await post('owner@example.com')).status, 502)
})

test('Uptime Kuma asks /health, no login needed: down when signed out or no good poll for an hour', async (t) => {
  const ok = { lastOk: new Date(now - 40 * 60e3).toISOString(), okLogin: 'L' }   // a 30-minute night interval plus a back-off still passes
  assert.equal(healthy(ok, { loginId: 'L' }, now), null)
  assert.match(healthy(ok, null, now), /not signed in/)
  assert.match(healthy({ ...ok, lastOk: new Date(now - 70 * 60e3).toISOString() }, { loginId: 'L' }, now), /no good poll since/)

  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const status = { lastOk: new Date().toISOString() }
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const health = () => fetch(`http://127.0.0.1:${srv.address().port}/health`)
  assert.equal((await health()).status, 503)   // no token.json
  writeFileSync(join(d, 'token.json'), '{}')
  const r = await health()
  assert.equal(r.status, 200)
  assert.equal(await r.text(), 'ok')
})

test('/api/status says health and account from one read of the login: a switch between two requests cannot pair them', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const login = (user, loginId) => writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', user, loginId }))
  const status = {}
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const get = async (p, h = { 'tailscale-user-login': 'owner@example.com' }) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: h })
  const st = async () => { const j = await (await get('/api/status')).json(); return [j.account?.user, j.healthy] }
  const ago = (min) => new Date(Date.now() - min * 60e3).toISOString()

  login('A', 'L1'); Object.assign(status, { lastOk: ago(1), okLogin: 'L1' })
  assert.deepEqual(await st(), ['A', true], "A's login polled well")
  login('B', 'L2')
  assert.deepEqual(await st(), ['B', false], 'signed in to B: its good poll is still to come')
  login('A', 'L3')
  assert.deepEqual(await st(), ['A', false], 'A again, a new login: the earlier good poll was another login')
  Object.assign(status, { lastOk: ago(70), okLogin: 'L3' })
  assert.deepEqual(await st(), ['A', false], 'stale: no good poll for an hour')
  assert.equal((await get('/health', {})).status, 503, 'Kuma sees the same')
  Object.assign(status, { lastOk: ago(1) })
  assert.deepEqual(await st(), ['A', true], 'recovered')
  assert.equal((await get('/health', {})).status, 200, 'and Kuma too')
})

test('/health is down until this process has polled well: a restart with KRÉTA failing must not silence the phone', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  writeFileSync(join(d, 'token.json'), '{}')
  const status = startStatus()   // what the running server starts with
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const health = async () => { const r = await fetch(`http://127.0.0.1:${srv.address().port}/health`); return [r.status, await r.text()] }

  const [code, why] = await health()
  assert.equal(code, 503, 'just started, nothing polled yet')
  assert.match(why, /no good poll yet/)
  record(status, new Error('KRÉTA 500'))
  assert.equal((await health())[0], 503, 'the first poll failed')
  record(status, 'reauth')
  assert.equal((await health())[0], 503, 'a reauth is not a good poll')
  record(status, 'ok')
  assert.deepEqual(await health(), [200, 'ok'], 'recovered')
  record(status, new Error('KRÉTA 500'))
  assert.equal((await health())[0], 200, 'one failure within the hour is fine')
  record(status, '2 sent', new Date(Date.now() - 61 * 60e3))
  assert.match((await health())[1], /no good poll since/, 'the last good one is over an hour old')
})

test('/health is ok only after a good poll of the current login: not a replaced poll, a reauth, or an older login', async (t) => {
  let loginDuringPoll = null
  const f = await fakes({ onRequest: () => { loginDuringPoll?.(); loginDuringPoll = null } }); t.after(f.close)
  const d = dir({ expired: false })
  const login = (id) => writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', loginId: id, accessToken: 'a0', refreshToken: 'r0', expiry: Date.now() + 60e3 }))
  login('L1')
  const status = startStatus()
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const health = async () => { const r = await fetch(`http://127.0.0.1:${srv.address().port}/health`); return [r.status, await r.text()] }
  const poll = () => step(d, status, { k: f.k, ntfy: f.ntfy, now })

  assert.equal((await health())[0], 503, 'started, nothing polled')
  loginDuringPoll = () => login('L2')   // login.mjs writes a new session while this poll runs
  await poll()
  assert.equal(status.result, 'replaced')
  assert.equal((await health())[0], 503, 'a replaced poll polled nothing to the end')
  record(status, new Error('KRÉTA 500'))
  assert.equal((await health())[0], 503, 'nor does an error after it')
  await poll()
  assert.deepEqual(await health(), [200, 'ok'], 'the new login polled well')
  login('L3')
  assert.match((await health())[1], /no good poll for this login/, 'a newer login: the good poll was the previous one\'s')
  await poll()
  assert.equal((await health())[0], 200, 'recovered')

  const g = await fakes({ idp: 400 }); t.after(g.close)
  writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', loginId: 'L4', accessToken: 'x', refreshToken: 'x', expiry: 0 }))
  await step(d, status, { k: g.k, ntfy: g.ntfy, now })
  assert.equal(status.result, 'reauth')
  assert.match((await health())[1], /not signed in/, 'KRÉTA refused the session')
  login('L5')
  assert.equal((await health())[0], 503, 'signed in again, not polled yet')
  await poll()
  assert.equal((await health())[0], 200)
})

test('two alerts, the second one failing: the next poll sends only the second, not the first again', async (t) => {
  let down = true
  const f = await fakes({ homework: [{ Uid: 'h1', Tantargy: subj('fizika') }], ntfyFails: (m) => down && m.title === 'Új házi feladat' })
  t.after(f.close)
  const d = dir()
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett'])
  down = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett', 'Új házi feladat'])
  // and after a restart (state read back from the file) nothing is sent again
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok')
})

test('a new absence already unexcused, its alert out, the "became unexcused" one failing: next poll it is not taken for a change', async (t) => {
  const abs = (uid, state) => ({ Uid: uid, Tantargy: subj('kémia'), IgazolasAllapota: state, Tipus: { Nev: 'hianyzas' } })
  let down = true
  const f = await fakes({ absences: [abs('y', 'Igazolatlan'), abs('x', 'Igazolatlan')], ntfyFails: (m) => down && m.title === 'Igazolatlan lett' })
  t.after(f.close)
  const d = dir()
  // known before: both grades, and y waiting to be excused
  writeFileSync(join(d, 'state.json'), JSON.stringify(changes(null, data({ grades: [grade('g1'), grade('g2', 'történelem')], absences: [abs('y', 'Igazolando')] }), now).state))
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => m.title), ['Új hiányzás/késés'])
  down = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.deepEqual(f.sent.slice(1).map((m) => [m.title, m.message]), [['Igazolatlan lett', 'Kémia: Igazolatlan hiányzás']], 'y only: x was new, already announced')
})

test('a publish that never answers times out instead of hanging the poll loop', async (t) => {
  const f = await fakes({ ntfySilent: true }); t.after(f.close)
  await assert.rejects(pollOnce(dir(), { k: f.k, ntfy: f.ntfy, now, timeout: 300 }), /timeout|abort/i)
})

test("a row without a subject name or with a broken date doesn't stop the valid rows", () => {
  const old = changes(null, data({ grades: [], lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now).state
  const { alerts } = changes(old, data({
    grades: [grade('g1'), { Uid: 'bad', ErtekFajta: { Nev: 'Osztalyzat' }, SzamErtek: 4 }],
    lessons: [lesson('l0', '2026-11-27T08:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } }), { Uid: 'x', KezdetIdopont: 'nonsense', VegIdopont: 'nonsense' }],
  }), now)
  const all = lines(alerts)
  assert.ok(all.includes('Irodalom: új jegy'))
  assert.ok(all.some((l) => l.startsWith('Matematika –')), 'the cancelled lesson is still announced')
})

test('a missing file is the default quietly; a broken one is the default too, but reported', (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const err = t.mock.method(console, 'error', () => {})
  assert.deepEqual(readJSON(join(d, 'none.json'), { a: 1 }), { a: 1 })
  assert.equal(err.mock.callCount(), 0)
  writeFileSync(join(d, 'bad.json'), '{oops')
  assert.deepEqual(readJSON(join(d, 'bad.json'), {}), {})
  assert.equal(err.mock.callCount(), 1)
  assert.match(String(err.mock.calls[0].arguments.join(' ')), /bad\.json/)
})

test('settings: an accented name split across chunks stays whole, the limit is in bytes, a failed write is a 500 and the server goes on', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 1800 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'diak' })
  const srv = createServer(api(d, 'owner@example.com', { lastOk: new Date().toISOString(), okLogin: readJSON(join(d, 'token.json')).loginId }))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const send = (chunks) => new Promise((ok, fail) => {
    const r = request({ host: '127.0.0.1', port: srv.address().port, path: '/api/prefs', method: 'PUT', headers: { 'tailscale-user-login': 'owner@example.com' } },
      (res) => { res.resume(); ok(res.statusCode) })
    r.on('error', fail)
    for (const c of chunks) r.write(c)
    r.end()
  })
  const account = { iss: 'klik1', user: 'diak' }
  const body = Buffer.from(JSON.stringify(numbered({ subjects: { Irodalom: 'Ágnes' }, account })))
  const cut = body.indexOf(0xc3) + 1                                  // in the middle of Á's two bytes
  assert.equal(await send([body.subarray(0, cut), body.subarray(cut)]), 204)
  assert.equal(JSON.parse(readFileSync(join(d, 'prefs.json'), 'utf8')).subjects.Irodalom, 'Ágnes')
  assert.equal(await send([JSON.stringify(numbered({ subjects: { a: 'ő'.repeat(6e5) }, account }))]), 413, '600 000 letters, 1.2 MB')
  chmodSync(d, 0o500)
  t.after(() => chmodSync(d, 0o700))
  t.mock.method(console, 'error', () => {})
  assert.equal(await send([JSON.stringify(numbered({ surprise: true, account }))]), 500)
  assert.equal((await fetch(`http://127.0.0.1:${srv.address().port}/health`)).status, 200, 'still answering (signed in)')
})

test("login: only the redirect address with this login's state gives a code; anything else says what is wrong", () => {
  const ok = `${REDIRECT}?code=c1&state=s1`
  assert.equal(codeFrom(ok, 's1'), 'c1')
  for (const [pasted, why] of [
    ['nem cím', /cím/], [`https://evil.example/oauthredirect?code=c1&state=s1`, /cím/], [`${REDIRECT}?code=c1&state=other`, /state|másik/i],
    [`${REDIRECT}?state=s1`, /code/], [`${REDIRECT}?error=access_denied&state=s1`, /access_denied/],
  ]) assert.throws(() => codeFrom(pasted, 's1'), why, pasted)
})

test("login: another user's login starts a new baseline (the old state.json isn't theirs); the same user's keeps it", () => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const claims = (user) => ({ 'kreta:institute_code': 'klik1', 'kreta:user_name': user })
  const grant = { access_token: 'a', refresh_token: 'r', expires_in: 1800 }
  saveLogin(d, grant, claims('diak'))
  writeFileSync(join(d, 'state.json'), '{"grades":["g1"]}')
  saveLogin(d, grant, claims('diak'))
  assert.ok(existsSync(join(d, 'state.json')), 'same user')
  saveLogin(d, grant, claims('masik'))
  assert.equal(existsSync(join(d, 'state.json')), false)
  assert.equal(JSON.parse(readFileSync(join(d, 'token.json'))).user, 'masik')
})

test('a renewal finishing after a new login (login.mjs) does not write the old session over it', async (t) => {
  const f = await fakes(); t.after(f.close)
  const d = dir()
  const poll = pollOnce(d, { k: f.k, ntfy: f.ntfy, now })   // reads the old session, then renews it over the network
  writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', user: 'masik', accessToken: 'new', refreshToken: 'newR', expiry: Date.now() + 60e3 }))
  await poll.catch(() => {})
  assert.equal(JSON.parse(readFileSync(join(d, 'token.json'))).refreshToken, 'newR')
})

test('an unreadable optional mailbox keeps its baseline while the poll completes', async (t) => {
  const d = dir({ expired: false })
  const state = readJSON(join(d, 'state.json'), {})
  state.messages = ['n1']
  state.sources = ['n']
  writeFileSync(join(d, 'state.json'), JSON.stringify(state))
  t.mock.method(globalThis, 'fetch', async (url) => Response.json(
    String(url).includes('FaliujsagElemek') ? [null] : []))
  const k = { api: () => 'https://fixture.test', inbox: 'https://fixture.test' }
  assert.equal(await pollOnce(d, { k, now }), 'ok')
  assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['n1'])
})

test('a login during a poll keeps the new baseline untouched', async (t) => {
  const d = dir({ expired: false })
  let replaced = false
  t.mock.method(globalThis, 'fetch', async () => {
    if (!replaced) {
      replaced = true
      saveLogin(d, { access_token: 'other', refresh_token: 'other-r', expires_in: 3600 },
        { 'kreta:institute_code': 'other-school', 'kreta:user_name': 'other-user' })
    }
    return Response.json([])
  })
  const k = { api: () => 'https://fixture.test', inbox: 'https://fixture.test' }
  assert.equal(await pollOnce(d, { k, now }), 'replaced')
  assert.equal(existsSync(join(d, 'state.json')), false)
})

test('reauth finishing after a separate login process preserves the new token', async (t) => {
  const d = dir()
  const k = { api: () => 'https://fixture.test', inbox: 'https://fixture.test', idp: 'https://fixture.test' }
  const ntfy = { url: 'https://notify.test', topic: 'test', token: 'test' }
  t.mock.method(globalThis, 'fetch', async (url) => {
    if (url !== ntfy.url) return new Response(null, { status: 401 })
    const moduleURL = new URL('./login.mjs', import.meta.url).href
    execFileSync(process.execPath, ['--input-type=module', '-e', `
      import { saveLogin } from ${JSON.stringify(moduleURL)}
      saveLogin(process.argv[1], {access_token:'new', refresh_token:'new-r', expires_in:3600},
        {'kreta:institute_code':'other', 'kreta:user_name':'other'})
    `, d])
    return new Response(null, { status: 204 })
  })
  assert.equal(await pollOnce(d, { k, ntfy, now }), 'replaced')
  assert.equal(readJSON(join(d, 'token.json'), {}).refreshToken, 'new-r')
  assert.equal(existsSync(join(d, 'token.dead.json')), false)
})

test("push settings belong to the account they were sent for: B starts on the defaults, A's late save can't land on B, B's own stay over a re-login", async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const grant = { access_token: 'a', refresh_token: 'r', expires_in: 1800 }
  const who = (user) => ({ 'kreta:institute_code': 'klik1', 'kreta:user_name': user })
  const srv = createServer(api(d, 'owner@example.com', {}))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const put = (p) => fetch(`http://127.0.0.1:${srv.address().port}/api/prefs`,
    { method: 'PUT', headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify(numbered(p)) })
  const aPrefs = { account: { iss: 'klik1', user: 'A' }, surprise: false, subjects: { Fizika: 'A saját neve' },
    hidden: [{ kind: 'subject', subject: 'Matematika' }] }
  const notify = (prefs) => {
    const base = changes(null, data({ grades: [], lessons: [lesson('l1', '2026-11-27T08:00:00+01:00')] }), now, prefs).state
    return lines(changes(base, data({ grades: [grade('g9', 'fizika', 4)],
      lessons: [lesson('l1', '2026-11-27T08:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } })] }), now, prefs).alerts)
  }

  saveLogin(d, grant, who('A'))
  assert.equal((await put(aPrefs)).status, 204)
  assert.ok(notify(prefsFor(d)).includes('A saját neve: 4'), "A's own settings apply to A")
  assert.ok(!notify(prefsFor(d)).some((l) => l.startsWith('Matematika')), "A's hidden lesson")

  saveLogin(d, grant, who('B'))
  const b = notify(prefsFor(d))
  assert.ok(b.includes('Fizika: új jegy'), `B on the defaults, got ${b}`)
  assert.ok(b.some((l) => l.startsWith('Matematika –')), "A's hidden lesson isn't hidden for B")

  assert.equal((await put(aPrefs)).status, 409, "A's save arriving after B's login")
  assert.ok(notify(prefsFor(d)).includes('Fizika: új jegy'))

  assert.equal((await put({ account: { iss: 'klik1', user: 'B' }, subjects: { Fizika: 'B fizikája' } })).status, 204)
  saveLogin(d, grant, who('B'))  // the same account again
  assert.ok(notify(prefsFor(d)).includes('B fizikája: új jegy'), "B's own settings stay over B's re-login")
})

test("a settings save that doesn't say its account (an older app's) is tied to no account: refused, and never given to whoever is logged in when it lands", async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const grant = { access_token: 'a', refresh_token: 'r', expires_in: 1800 }
  const who = (user) => ({ 'kreta:institute_code': 'klik1', 'kreta:user_name': user })
  const srv = createServer(api(d, 'owner@example.com', {}))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const put = (p) => fetch(`http://127.0.0.1:${srv.address().port}/api/prefs`,
    { method: 'PUT', headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify(numbered(p)) })
  const notify = () => {
    const prefs = prefsFor(d)
    const base = changes(null, data({ grades: [] }), now, prefs).state
    return lines(changes(base, data({ grades: [grade('g9', 'fizika', 4)] }), now, prefs).alerts)
  }
  const legacy = { surprise: false, subjects: { Fizika: 'A saját neve' } }  // A's, no account in it

  saveLogin(d, grant, who('A'))
  assert.equal((await put(legacy)).status, 409, 'whose? not known: refused')
  saveLogin(d, grant, who('B'))
  assert.equal((await put(legacy)).status, 409, "A's save started before B's login, landing after it")
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'], 'B on the defaults')
  assert.equal((await put({ ...legacy, account: { iss: 'klik1', user: 'A' } })).status, 409)
  assert.equal((await put({ subjects: { Fizika: 'B fizikája' }, account: { iss: 'klik1', user: 'B' } })).status, 204)
  saveLogin(d, grant, who('B'))
  assert.deepEqual(notify(), ['Új jegy érkezett', 'B fizikája: új jegy'], "B's own over a re-login")

  writeFileSync(join(d, 'prefs.json'), JSON.stringify(legacy))  // a file an older server wrote
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'], 'an ownerless file applies to nobody')
})

test('two saves of one account arriving in order: the later one is what the next notification follows', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 1800 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'B' })
  const srv = createServer(api(d, 'owner@example.com', {}))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const put = (p) => fetch(`http://127.0.0.1:${srv.address().port}/api/prefs`,
    { method: 'PUT', headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify(numbered({ ...p, account: { iss: 'klik1', user: 'B' } })) })
  assert.equal((await put({ surprise: false })).status, 204)   // the app sends one at a time (ServerPush.sync), the latest last
  assert.equal((await put({ surprise: true })).status, 204)
  assert.equal(JSON.parse(readFileSync(join(d, 'prefs.json'))).surprise, true)
  const base = changes(null, data({ grades: [] }), now, prefsFor(d)).state
  assert.deepEqual(lines(changes(base, data({ grades: [grade('g9', 'fizika', 4)] }), now, prefsFor(d)).alerts), ['Új jegy érkezett', 'Fizika: új jegy'])
})

// --- the real api() behind a proxy that has a save's whole body and forwards it only when told (a slow hop) ---

async function holdingProxy(t, target) {
  const held = [], reached = []
  const proxy = createServer((req, res) => {
    const chunks = []
    req.on('data', (c) => chunks.push(c))
    req.on('end', () => held.push(async () => {
      const body = Buffer.concat(chunks)
      reached.push(JSON.parse(body))
      const r = await fetch(target + req.url, { method: req.method, headers: { 'tailscale-user-login': 'owner@example.com' }, body })
      if (!res.destroyed) { res.writeHead(r.status); res.end() }
      return r.status
    }))
  })
  await new Promise((ok) => proxy.listen(0, '127.0.0.1', ok)); t.after(() => proxy.close())
  return { url: `http://127.0.0.1:${proxy.address().port}`, held, reached }
}

test("an older save landing late (the app timed out, or restarted, before it got through) can't undo a newer one: the user's latest choice stays", async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 1800 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'B' })
  const srv = createServer(api(d, 'owner@example.com', {}))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const proxy = await holdingProxy(t, `http://127.0.0.1:${srv.address().port}`)
  const B = { iss: 'klik1', user: 'B' }
  const put = (p, timeout) => fetch(`${proxy.url}/api/prefs`, { method: 'PUT', body: JSON.stringify({ account: B, ...p }),
    signal: timeout ? AbortSignal.timeout(timeout) : undefined }).then((r) => r.status, (e) => e.name)
  const until = async (f) => { while (!f()) await new Promise((ok) => setTimeout(ok, 5)) }
  const notify = () => {
    const base = changes(null, data({ grades: [] }), now, prefsFor(d)).state
    return lines(changes(base, data({ grades: [grade('g9', 'fizika', 4)] }), now, prefsFor(d)).alerts)
  }

  // the app times out on save 1; save 2 (the same app, or after a restart: the version is kept on the phone) gets through first
  const old = put({ client: 'phone1', version: 1, surprise: false }, 100)
  await until(() => proxy.held.length === 1)
  assert.equal(await old, 'TimeoutError', 'the app gave up on it')
  const newer = put({ client: 'phone1', version: 2, surprise: true })
  await until(() => proxy.held.length === 2)
  assert.equal(await proxy.held[1](), 204)
  assert.equal(await newer, 204)
  assert.equal(await proxy.held[0](), 204, 'the old one still reaches the server, late')
  assert.deepEqual(proxy.reached.map((p) => p.version), [2, 1])
  assert.equal(JSON.parse(readFileSync(join(d, 'prefs.json'))).surprise, true, 'the latest choice stays')
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'], 'the value stays hidden')

  const direct = (p) => fetch(`http://127.0.0.1:${srv.address().port}/api/prefs`, { method: 'PUT',
    headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify({ account: B, ...p }) }).then((r) => r.status)
  // a repeat of an older version (a retry) changes nothing; a newer one lands
  assert.equal(await direct({ client: 'phone1', version: 1, surprise: false }), 204)
  assert.equal(JSON.parse(readFileSync(join(d, 'prefs.json'))).surprise, true)
  assert.equal(await direct({ client: 'phone1', version: 3, subjects: { Fizika: 'Fizi' }, surprise: true }), 204)
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizi: új jegy'])
  // a reinstalled app (a new client id) writes only by taking over (its switch turned on); then its versions start again
  assert.equal(await direct({ client: 'phone2', version: 1, surprise: true }), 412)
  assert.equal(await direct({ client: 'phone2', version: 1, surprise: true, takeover: true, basis: 0 }), 204)
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'])
  // another account's save is still refused, whatever its version
  assert.equal(await direct({ client: 'phone2', version: 9, account: { iss: 'klik1', user: 'A' }, surprise: false }), 409)
  assert.equal(JSON.parse(readFileSync(join(d, 'prefs.json'))).surprise, true)
  // a save without a version can't be ordered: refused
  assert.equal(await direct({ surprise: false }), 400)
})

// --- one active installation per account; another one writes only after an explicit takeover ---

async function settingsServer(t) {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 1800 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'B' })
  const srv = createServer(api(d, 'owner@example.com', {}))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const put = (p) => fetch(`http://127.0.0.1:${srv.address().port}/api/prefs`, { method: 'PUT',
    headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify({ account: { iss: 'klik1', user: 'B' }, ...p }) }).then((r) => r.status)
  const surprise = () => JSON.parse(readFileSync(join(d, 'prefs.json'))).surprise
  const notify = () => {
    const base = changes(null, data({ grades: [] }), now, prefsFor(d)).state
    return lines(changes(base, data({ grades: [grade('g9', 'fizika', 4)] }), now, prefsFor(d)).alerts)
  }
  const gen = () => fetch(`http://127.0.0.1:${srv.address().port}/api/status`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
    .then((r) => r.json()).then((st) => st.generation)
  return { d, put, surprise, notify, gen }
}

test("a save the server already set aside can't come back after another installation took over: hidden stays hidden", async (t) => {
  const { put, surprise, notify } = await settingsServer(t)
  assert.equal(await put({ client: 'X', version: 2, surprise: true }), 204)
  assert.equal(await put({ client: 'X', version: 1, surprise: false }), 204, 'older: set aside')
  assert.equal(surprise(), true)
  assert.equal(await put({ client: 'Y', version: 1, surprise: true }), 412, 'another installation, without taking over')
  assert.equal(await put({ client: 'Y', version: 1, surprise: true, takeover: true, basis: 0 }), 204, 'Y takes over (its switch turned on)')
  assert.equal(await put({ client: 'X', version: 1, surprise: false }), 412, "X's old save again: X isn't the active one any more")
  assert.equal(surprise(), true)
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'])
})

test("an installation's save the server has never seen, sent before another one took over, lands after it: refused", async (t) => {
  const { put, surprise, notify } = await settingsServer(t)
  assert.equal(await put({ client: 'X', version: 2, surprise: true }), 204)
  const proxyHeld = { client: 'X', version: 3, surprise: false }              // X's, held on the way
  assert.equal(await put({ client: 'Y', version: 1, surprise: true, takeover: true, basis: 0 }), 204)
  assert.equal(await put(proxyHeld), 412, 'X lost the write when Y took over')
  assert.equal(surprise(), true)
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'])
})

test('a deliberate change from the other installation still works: it takes over again, and the one before it is out', async (t) => {
  const { put, surprise, notify } = await settingsServer(t)
  assert.equal(await put({ client: 'X', version: 2, surprise: true }), 204)
  assert.equal(await put({ client: 'Y', version: 1, surprise: true, takeover: true, basis: 0 }), 204)
  assert.equal(await put({ client: 'X', version: 3, surprise: false, takeover: true, basis: 1 }), 204, 'X takes over to change it')
  assert.equal(surprise(), false)
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: 4'], 'what X chose now')
  assert.equal(await put({ client: 'Y', version: 2, surprise: true }), 412, "Y's ordinary save after that is out")
  assert.equal(surprise(), false)
})

test("a prefs.json from before takeovers: its installation stays the active one; another needs to take over; none stored: the first one's", async (t) => {
  const { d, put, surprise } = await settingsServer(t)
  writeFileSync(join(d, 'prefs.json'), JSON.stringify({ account: { iss: 'klik1', user: 'B' }, client: 'X', version: 5, surprise: true }))
  assert.equal(await put({ client: 'X', version: 6, surprise: true, subjects: { Fizika: 'F' } }), 204, 'the stored installation goes on')
  assert.equal(await put({ client: 'Y', version: 1, surprise: false }), 412)
  assert.equal(surprise(), true)
  writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise: false }))   // an even older file: no account, nobody's
  assert.equal(await put({ client: 'Y', version: 1, surprise: true }), 204, 'no active installation: the first save claims it')
  assert.equal(await put({ client: 'X', version: 7, surprise: false }), 412)
  assert.equal(surprise(), true)
})

// --- a takeover is bound to the takeover generation the phone saw when the switch was turned on ---

const stored = (d) => { const p = JSON.parse(readFileSync(join(d, 'prefs.json'))); return { client: p.client, version: p.version, surprise: p.surprise } }

test('A: one phone: its own old takeover sent again can\'t take the version back; hidden stays hidden', async (t) => {
  const { d, put, notify } = await settingsServer(t)
  const first = { client: 'X', version: 1, takeover: true, basis: 0, surprise: false }
  assert.equal(await put(first), 204)
  assert.equal(await put({ client: 'X', version: 2, surprise: true }), 204)
  assert.equal(await put(first), 204, 'a repeat of what was taken: nothing changes')
  assert.deepEqual(stored(d), { client: 'X', version: 2, surprise: true })
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'])
})

test("B: the earlier phone's old takeover sent again after another took over: refused, the new one stays and saves on", async (t) => {
  const { d, put, notify } = await settingsServer(t)
  const xFirst = { client: 'X', version: 1, takeover: true, basis: 0, surprise: false }
  assert.equal(await put(xFirst), 204)
  assert.equal(await put({ client: 'Y', version: 1, takeover: true, basis: 1, surprise: true }), 204, 'Y took over generation 1')
  assert.equal(await put(xFirst), 412, "X's takeover was of generation 0: another one happened since")
  assert.deepEqual(stored(d), { client: 'Y', version: 1, surprise: true })
  assert.deepEqual(notify(), ['Új jegy érkezett', 'Fizika: új jegy'])
  assert.equal(await put({ client: 'Y', version: 2, surprise: true, subjects: { Fizika: 'F' } }), 204, "Y's next save")
  assert.deepEqual(notify(), ['Új jegy érkezett', 'F: új jegy'])
})

test("X's takeover accepted but its answer lost, Y takes over, X tries again (restarted or not): Y stays; a takeover held before it ever arrived: refused too", async (t) => {
  const { d, put } = await settingsServer(t)
  const xTakeover = { client: 'X', version: 5, takeover: true, basis: 0, surprise: false }
  assert.equal(await put(xTakeover), 204)                       // the answer never reached X
  assert.equal(await put({ client: 'Y', version: 1, takeover: true, basis: 1, surprise: true }), 204)
  assert.equal(await put(xTakeover), 412, 'the same operation again, as X keeps it across a restart')
  assert.deepEqual(stored(d), { client: 'Y', version: 1, surprise: true })

  const held = { client: 'X', version: 6, takeover: true, basis: 2, surprise: false }   // X's, decided on generation 2
  assert.equal(await put({ client: 'Y', version: 2, takeover: true, basis: 2, surprise: true }), 204)  // Y retakes first
  assert.equal(await put(held), 412)
  assert.equal(stored(d).client, 'Y')
})

test('X deliberately takes it back: a new switch-on, decided on the generation it reads now', async (t) => {
  const { d, put, gen } = await settingsServer(t)
  assert.equal(await put({ client: 'X', version: 1, takeover: true, basis: 0, surprise: false }), 204)
  assert.equal(await put({ client: 'Y', version: 1, takeover: true, basis: 1, surprise: true }), 204)
  assert.equal(await gen(), 2, 'what /api/status says now')
  assert.equal(await put({ client: 'X', version: 2, takeover: true, basis: await gen(), surprise: false }), 204)
  assert.deepEqual(stored(d), { client: 'X', version: 2, surprise: false })
  assert.equal(await put({ client: 'Y', version: 2, surprise: true }), 412, "Y's ordinary save after that")
  assert.equal(await put({ client: 'X', version: 1, takeover: true, basis: 0, surprise: true }), 204, "X's own oldest takeover again: nothing")
  assert.deepEqual(stored(d), { client: 'X', version: 2, surprise: false })
})
