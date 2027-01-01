// Duplicate records, changes of what is already known (rooms, times, tests, deadlines) and the pause, through
// the real poll and API against a fake KRÉTA and ntfy. Synthetic data only.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { createServer } from 'node:http'
import { mkdtempSync, readFileSync, writeFileSync, existsSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { changes, pollOnce, api, readJSON, startStatus, step } from './poll.mjs'
import { saveLogin } from './login.mjs'

const NOW = new Date('2026-11-26T10:00:00+01:00')   // a Thursday; the polled weeks start on 23 and 30 November
const OWNER = 'owner@example.com', ACCOUNT = { iss: 'klik1', user: 'diak' }
const subj = (nev, uid = nev) => ({ Uid: uid, Nev: nev })
const grade = (uid, n = 5, extra = {}) => ({ Uid: uid, Tantargy: subj('irodalom'), ErtekFajta: { Nev: 'Osztalyzat' }, SzamErtek: n, ...extra })
const lesson = (uid, start, extra = {}) => ({ Uid: uid, KezdetIdopont: new Date(start).toISOString(),
  VegIdopont: new Date(+new Date(start) + 45 * 60e3).toISOString(), Tantargy: subj('matematika'), Tipus: { Nev: 'OrarendiOra' }, ...extra })
const exam = (uid, extra = {}) => ({ Uid: uid, Tantargy: subj('matematika'), Datum: '2026-12-01T00:00:00+01:00', OrarendiOraOraszama: 2,
  Temaja: 'Törtek', Modja: { Leiras: 'Írásbeli témazáró dolgozat' }, ...extra })
const task = (uid, due, extra = {}) => ({ Uid: uid, Tantargy: subj('magyar nyelv'), HataridoDatuma: due, Szoveg: 'titkos leírás', ...extra })
const letter = (n, targy = `Levél ${n}`, extra = {}) => ({ azonosito: n, tipus: { kod: 'BEERKEZETT' }, uzenet: { targy, feladoNev: 'Kovács Anna' }, ...extra })
const L0 = lesson('w1', '2026-11-27T12:00:00+01:00', { Tantargy: subj('ének') }), M0 = lesson('w2', '2026-12-04T12:00:00+01:00', { Tantargy: subj('ének') })

/** One server with its KRÉTA (`a`: what each source answers, a number is an HTTP error) and ntfy (`refuse`). */
function school(t, { state } = {}) {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  saveLogin(d, { access_token: 'a', refresh_token: 'r', expires_in: 3600 }, { 'kreta:institute_code': ACCOUNT.iss, 'kreta:user_name': ACCOUNT.user })
  if (state) writeFileSync(join(d, 'state.json'), JSON.stringify(state))
  const s = { d, sent: [], now: NOW, refuse: () => false, during: null, idp: 200, status: startStatus(),
    a: { Ertekelesek: [], Mulasztasok: [], HaziFeladatok: [], BejelentettSzamonkeresek: [], FaliujsagElemek: [], Feljegyzesek: [], sajat: [], lessons: [L0, M0] } }
  const real = globalThis.fetch
  t.mock.method(globalThis, 'fetch', async (url, opts) => {
    const u = new URL(String(url))
    if (u.hostname === '127.0.0.1') return real(url, opts)
    if (u.host === 'ntfy.test') {
      const m = JSON.parse(opts.body)
      if (s.refuse(m)) return new Response('', { status: 500 })
      s.sent.push(m)
      return Response.json({})
    }
    if (u.pathname === '/connect/token') return new Response('', { status: s.idp })
    s.during?.(u)
    let a = s.a[u.pathname.split('/').at(-1)]
    if (u.pathname.endsWith('/OrarendElemek')) {
      const from = u.searchParams.get('datumTol')
      a = s.week?.[from] ?? s.a.lessons.filter((o) => { const x = new Date(o.KezdetIdopont) - new Date(`${from}T00:00:00+01:00`); return x >= 0 && x < 8 * 86400e3 })
    }
    return typeof a === 'number' ? new Response('', { status: a }) : Response.json(a)
  })
  const opts = () => ({ k: { idp: 'https://kreta.test', api: () => 'https://kreta.test', inbox: 'https://kreta.test' }, ntfy: { url: 'https://ntfy.test', topic: 't', token: 'tk' }, now: s.now })
  s.poll = async () => { s.sent.length = 0; const r = await pollOnce(d, opts()); return r }
  s.step = async () => { s.sent.length = 0; await step(d, s.status, opts()); return s.status.result }
  s.said = () => s.sent.map((m) => [m.title, m.message])
  s.state = () => readJSON(join(d, 'state.json'), {})
  s.prefs = (p) => writeFileSync(join(d, 'prefs.json'), JSON.stringify({ account: ACCOUNT, client: 'X', version: 1, ...p }))
  return s
}
/** The settings API of that server. */
async function served(t, s) {
  const srv = createServer(api(s.d, OWNER, s.status, async (a) => { s.sent.push(a) }))
  await new Promise((ok) => srv.listen(0, '127.0.0.1', ok)); t.after(() => srv.close())
  const at = (p, o = {}) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': OWNER }, ...o })
  let version = 0
  return { put: async (p) => (await at('/api/prefs', { method: 'PUT', body: JSON.stringify({ account: ACCOUNT, client: 'X', version: ++version, ...p }) })).status,
    status: async () => (await at('/api/status')).json(), test: async () => (await at('/api/test', { method: 'POST' })).status,
    health: async () => { const r = await at('/health'); return [r.status, await r.text()] } }
}

// --- #214 one record per identifier ---

test('#214 a grade listed twice counts once; two different ones under one id make the list unreliable until it is clean again', async (t) => {
  const s = school(t)
  s.a.Ertekelesek = [grade('g1')]
  s.prefs({ surprise: false })
  assert.equal(await s.poll(), 'ok')
  s.a.Ertekelesek = [grade('g1'), grade('g2', 4), grade('g2', 4)]
  await s.poll()
  assert.deepEqual(s.said(), [['Új jegy érkezett', 'Irodalom: 4']], 'an identical repeat is one grade')
  s.a.Ertekelesek = [grade('g1'), grade('g2', 4), grade('g2', 3)]
  s.a.sajat = [letter(1)]
  for (const n of [1, 2, 3]) {
    const r = await s.poll()
    assert.match(r, /^partial/, `poll ${n}: missing coverage, so the phone announces`)
    assert.deepEqual(s.said().filter(([x]) => /jegy/.test(x)), [], `poll ${n}: no winner is picked, nothing is made up`)
  }
  assert.deepEqual(s.state().values, { g1: '5', g2: '4' }, 'the last trustworthy values stay')
  assert.deepEqual(s.state().messages, ['p1'], 'the other sources went on')
  s.a.Ertekelesek = [grade('g1'), grade('g2', 3)]
  assert.equal(await s.poll(), '1 sent')
  assert.deepEqual(s.said(), [['Módosult egy jegy', 'Irodalom: 4 → 3']], 'recovered: the real correction, once')
  assert.equal(await s.poll(), 'ok')
})

test('#214 the first answer already conflicting is no baseline; differences that say nothing are no conflict', async (t) => {
  const s = school(t)
  s.a.Ertekelesek = [grade('g1'), grade('g2', 4), grade('g2', 2)]
  assert.match(await s.poll(), /^partial/)
  s.a.Ertekelesek = [grade('g1'), grade('g2', 2)]
  assert.equal(await s.poll(), 'ok', 'the first clean list is the baseline, not news')
  const at = { RogzitesDatuma: '2026-11-26T08:00:00Z', ErtekeloTanarNeve: 'Kiss Ede' }
  s.a.Ertekelesek = [grade('g1'), grade('g2', 2), grade('g3', 5, { ...at, Tema: 'Vers ' }),
    { ...grade('g3', 5, { ErtekeloTanarNeve: ' Kiss  Ede', RogzitesDatuma: '2026-11-26T09:00:00+01:00', Tema: 'Vers', LattamozasDatuma: null, SortIndex: 4 }) }]
  assert.equal(await s.poll(), '1 sent', 'spaces, a time written another way and unused fields are the same record')
  assert.equal(s.said()[0][0], 'Új jegy érkezett')
})

test('#214 every source by its own rule: a repeat counts once, a conflict holds back that source alone, recovery says it once', async (t) => {
  const abs = (uid, state, extra = {}) => ({ Uid: uid, Tantargy: subj('kémia'), Datum: '2026-11-25T00:00:00+01:00', IgazolasAllapota: state, ...extra })
  const note = (uid, cim) => ({ Uid: uid, Cim: cim, KeszitoTanarNeve: 'Nagy Béla' }), board = (uid, cim) => ({ Uid: uid, Cim: cim, RogzitoNeve: 'Iroda' })
  const math = (sub) => lesson('l9', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: sub })
  for (const [key, one, other, title] of [
    ['Mulasztasok', abs('a2', 'Igazolando'), abs('a2', 'Igazolt'), 'Új hiányzás: Kémia'],
    ['HaziFeladatok', task('h2', '2026-12-02T22:59:59Z'), task('h2', '2026-12-09T22:59:59Z'), 'Új házi feladat: Magyar nyelv'],
    ['BejelentettSzamonkeresek', exam('t2'), exam('t2', { Temaja: 'Egyenletek' }), 'Új számonkérés: Matematika'],
    ['FaliujsagElemek', board('5', 'Szünet'), board('5', 'Kirándulás'), 'Új üzenet: Iroda'],
    ['Feljegyzesek', note('5', 'Dicséret'), note('5', 'Figyelmeztető'), 'Új üzenet: Nagy Béla'],
    ['sajat', letter(5, 'Szülői'), letter(5, 'Másik'), 'Új üzenet: Kovács Anna'],
    ['lessons', math('Kiss Anna'), math('Nagy Béla'), 'Helyettesítés: Matematika'],
  ]) {
    const s = school(t), base = key === 'lessons' ? s.a.lessons : []
    assert.equal(await s.poll(), 'ok', `${key}: the baseline`)
    s.a[key] = [...base, one, other]
    s.a.Ertekelesek = [grade('g1')]
    for (const n of [1, 2]) {
      assert.match(await s.poll(), /^partial/, `${key}: conflicting, poll ${n}`)
      assert.deepEqual(s.said().map(([x]) => x), n === 1 ? ['Új jegy érkezett'] : [], `${key}: only the healthy source speaks`)
    }
    s.a[key] = [...base, one, structuredClone(one)]
    assert.equal(await s.poll(), '1 sent', `${key}: repeated identically`)
    assert.equal(s.said()[0][0], title)
    assert.equal(await s.poll(), 'ok', `${key}: once`)
    t.mock.restoreAll()
  }
})

test('#214 a blank id identifies nothing: the source is unreliable; one id in two sources or on two days is two records', async (t) => {
  const s = school(t)
  await s.poll()
  s.a.Ertekelesek = [grade(' ')]
  assert.match(await s.poll(), /^partial/)
  s.a.Ertekelesek = []
  // the notice board's 5, a note's 5 and the inbox's 5 are three messages; KRÉTA uses one id for a lesson on several days
  s.a.FaliujsagElemek = [{ Uid: '5', Cim: 'Szünet' }]; s.a.Feljegyzesek = [{ Uid: '5', Cim: 'Dicséret' }]; s.a.sajat = [letter(5)]
  const twice = [lesson('t', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna' }), lesson('t', '2026-12-03T09:00:00+01:00', { HelyettesTanarNeve: 'Nagy Béla' })]
  s.a.lessons = [L0, M0, ...twice]
  await s.poll()
  assert.deepEqual(s.said().map(([x]) => x), ['Helyettesítés: Matematika', 'Helyettesítés: Matematika', '3 új üzenet'])
  assert.equal(await s.poll(), 'ok', 'unchanged: neither day is announced again')
  // the inbox lists sent letters too: a sent one with a received one's number is another record, not a conflict
  s.a.sajat = [letter(5), letter(6, 'Válasz'), letter(6, 'Re: Válasz', { tipus: { kod: 'ELKULDOTT' } })]
  assert.equal(await s.poll(), '1 sent')
  assert.deepEqual(s.said(), [['Új üzenet: Kovács Anna', 'Válasz']])
  s.a.lessons = [L0, M0, lesson(undefined, '2026-12-01T09:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } })]
  for (const n of [1, 2]) { assert.match(await s.poll(), /^partial/, `a lesson without an id, poll ${n}`); assert.deepEqual(s.said(), []) }
})

// --- #215 room changes ---

const MATH = '2026-12-01T08:55:00+01:00'   // a Tuesday
const math = (extra = {}) => lesson('m', MATH, { Oraszam: 2, TeremNeve: '112', ...extra })
/** Polls the lessons one after the other; what each poll said. */
async function sequence(s, polls) {
  const out = []
  for (const ls of polls) { s.a.lessons = [L0, M0, ...ls]; await s.poll(); out.push(s.said()) }
  return out
}

test('#215 another room for a known lesson: said once, opens its day; spaces, case and a missing room are no change', async (t) => {
  const s = school(t)
  const said = await sequence(s, [[math()], [math({ TeremNeve: ' 112 ' })], [math({ TeremNeve: null })], [math({ TeremNeve: 7 })], [math()], [math({ TeremNeve: '204' })]])
  assert.deepEqual(said, [[], [], [], [], [], [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]])
  assert.equal(s.sent[0].click, 'firka://timetable/2026-12-01')
  assert.deepEqual(await sequence(s, [[math({ TeremNeve: '204' })], [math({ TeremNeve: '' })], [math({ TeremNeve: '301' })]]),
    [[], [], [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n204 → 301']]], 'from the last known room, across an answer without one')
  assert.deepEqual(await sequence(s, [[math({ Uid: 'n', KezdetIdopont: '2026-12-02T07:00:00Z', VegIdopont: '2026-12-02T07:45:00Z', TeremNeve: null })],
    [math({ Uid: 'n', KezdetIdopont: '2026-12-02T07:00:00Z', VegIdopont: '2026-12-02T07:45:00Z' })]]), [[], []], 'a room first learnt is no change')
})

test('#252 a room of only dashes or spaces is no room, as in the app: never shown, compared or saved; one saved earlier is no change', async (t) => {
  const s = school(t), rooms = () => Object.values(s.state().weeks['2026-11-30'].rows).filter((r) => r.n === 2).map((r) => r.room)
  // each on a server that knows nothing yet
  const anew = (polls) => { rmSync(join(s.d, 'state.json'), { force: true }); return sequence(s, polls) }
  const change = [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]
  for (const none of ['-', '–', ' - ', '— —', '\u2010\u2011\u2012―−']) {
    assert.deepEqual(await anew([[math()], [math({ TeremNeve: none })], [math({ TeremNeve: '204' })]]), [[], [], change], `"${none}": the last known room stays`)
    const sub = { HelyettesTanarNeve: 'Kiss Anna', TeremNeve: none }
    assert.deepEqual(await anew([[math({ TeremNeve: none })], [math(sub)]]),
      [[], [['Helyettesítés: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Kiss Anna']]], `"${none}": a substitution without a room`)
    assert.deepEqual(rooms(), [null], `"${none}": not saved`)
    const [, moved] = await anew([[math({ TeremNeve: none })], [math({ TeremNeve: none, KezdetIdopont: '2026-12-01T09:50:00+01:00', VegIdopont: '2026-12-01T10:35:00+01:00' })]])
    assert.deepEqual(moved, [['Áthelyezett óra: Matematika', 'Kedd, dec. 1., 8:55 → 9:50']], `"${none}": a move without a room`)
    // the same lesson listed twice, once with dashes and once without a room: one record
    assert.deepEqual(await anew([[math({ TeremNeve: none }), math({ TeremNeve: null })]]), [[]])
    assert.deepEqual(rooms(), [null], `"${none}": both rows say the same`)
  }
  // an earlier version saved it
  for (const next of ['-', '112']) {
    await anew([[math()]])
    const st = s.state()
    for (const row of Object.values(st.weeks['2026-11-30'].rows)) if (row.n === 2) row.room = '-'
    writeFileSync(join(s.d, 'state.json'), JSON.stringify(st))
    s.a.lessons = [L0, M0, math({ TeremNeve: next })]
    assert.equal(await s.poll(), 'ok')
    assert.deepEqual([s.said(), rooms()], [[], [next === '-' ? null : '112']], `"-" saved, now ${next}`)
  }
  assert.deepEqual(await anew([[math()], [math({ TeremNeve: 'A-1' })]]), [[], [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → A-1']]], 'a dash in a name is a name')
})

test('#215 silent: a finished or hidden lesson, timetable alerts off; a cancellation says only that; renamed subjects; one alert with a substitution', async (t) => {
  const done = (r) => lesson('d', '2026-11-26T08:00:00+01:00', { TeremNeve: r })
  for (const [what, before, after, prefs, expected] of [
    ['finished', done('1'), done('2'), {}, []],
    ['hidden', math(), math({ TeremNeve: '204' }), { hidden: [{ kind: 'weekly', subject: 'Matematika', weekday: 3, slot: '2' }] }, []],
    ['off', math(), math({ TeremNeve: '204' }), { kinds: { notifyLessons: false } }, []],
    ['cancelled', math(), math({ TeremNeve: '204', Allapot: { Nev: 'Elmaradt' } }), {}, [['Elmarad: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40']]],
    ['renamed', math(), math({ TeremNeve: '204' }), { subjects: { Matematika: 'Matek' } }, [['Teremváltozás: Matek', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]],
    ['substituted', math(), math({ TeremNeve: '204', HelyettesTanarNeve: 'Kiss Anna' }), {},
      [['Helyettesítés: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Kiss Anna\nTerem: 112 → 204']]],
  ]) {
    const s = school(t)
    s.prefs(prefs)
    const said = await sequence(s, [[before], [after], [after]])
    assert.deepEqual(said, [[], expected, []], what)
    t.mock.restoreAll()
  }
})

test('#215 no flood: several on a day are one alert, a change repeating next week is told once', async (t) => {
  const s = school(t)
  const week = (room) => ['2026-11-27', '2026-12-04'].flatMap((day) => [lesson('p', `${day}T08:00:00+01:00`, { TeremNeve: room, Oraszam: 1, Tantargy: subj('fizika') }),
    lesson('q', `${day}T09:00:00+01:00`, { TeremNeve: room, Oraszam: 2 })])
  assert.deepEqual(await sequence(s, [week('1'), week('2'), week('2')]),
    [[], [['2 teremváltozás', 'Fizika · péntek 8:00: 1 → 2\nMatematika · péntek 9:00: 1 → 2']], []])
})

// --- #216 rescheduling ---

test('#216 the same lesson at another time: same day, another day, next week; the room and the substitute in the same alert', async (t) => {
  const phys = (start, extra = {}) => lesson('f', start, { Tantargy: subj('fizika'), TeremNeve: '204', ...extra })
  const from = '2026-12-01T09:50:00+01:00'
  for (const [what, before, after, title, body, day] of [
    ['same day', phys(from), phys('2026-12-01T11:40:00+01:00'), 'Áthelyezett óra: Fizika', 'Kedd, dec. 1., 9:50 → 11:40\nTerem: 204', '2026-12-01'],
    ['another day', phys(from), phys('2026-12-02T11:40:00+01:00'), 'Áthelyezett óra: Fizika', 'Kedd, dec. 1., 9:50 → szerda, dec. 2., 11:40\nTerem: 204', '2026-12-02'],
    ['another week', phys('2026-11-27T09:50:00+01:00'), phys('2026-12-02T11:40:00+01:00'), 'Áthelyezett óra: Fizika',
      'Péntek, nov. 27., 9:50 → szerda, dec. 2., 11:40\nTerem: 204', '2026-12-02'],
    ['room and substitute too', phys(from), phys('2026-12-02T11:40:00+01:00', { TeremNeve: '301', HelyettesTanarNeve: 'Kiss Anna' }), 'Áthelyezett óra: Fizika',
      'Kedd, dec. 1., 9:50 → szerda, dec. 2., 11:40\nTerem: 204 → 301\nHelyettesít: Kiss Anna', '2026-12-02'],
    ['no room', phys(from, { TeremNeve: null }), phys('2026-12-02T11:40:00+01:00', { TeremNeve: null }), 'Áthelyezett óra: Fizika', 'Kedd, dec. 1., 9:50 → szerda, dec. 2., 11:40', '2026-12-02'],
    ['and cancelled', phys(from), phys('2026-12-02T11:40:00+01:00', { Allapot: { Nev: 'Elmaradt' } }), 'Elmarad: Fizika', 'Szerda, dec. 2. · 11:40–12:25', '2026-12-02'],
  ]) {
    const s = school(t)
    s.a.lessons = [L0, M0, before]; await s.poll()
    s.a.lessons = [L0, M0, after]
    assert.equal(await s.poll(), '1 sent', what)
    assert.deepEqual([...s.said()[0], s.sent[0].click], [title, body, `firka://timetable/${day}`], what)
    assert.equal(await s.poll(), 'ok', `${what}: once`)
    t.mock.restoreAll()
  }
})

test('#216 no move is guessed: another id, another subject, an id on several days, a week failed, new or gone, the same instant', async (t) => {
  const at = (uid, start, extra) => lesson(uid, start, extra)
  const tue = '2026-12-01T09:00:00+01:00', wed = '2026-12-02T09:00:00+01:00', fri = '2026-11-27T09:00:00+01:00'
  for (const [what, before, after, set, first] of [
    ['one gone, another there', [at('x', tue)], [at('y', wed)]],
    ['the id reused for another subject', [at('x', tue)], [at('x', wed, { Tantargy: subj('fizika') })]],
    ['no subject id on either side', [at('x', tue, { Tantargy: { Nev: 'matematika' } })], [at('x', wed, { Tantargy: { Nev: 'matematika' } })]],
    ['an id on several days, one day gone', [at('x', tue), at('x', wed)], [at('x', '2026-12-03T09:00:00+01:00'), at('x', wed)]],
    ['its old week failed', [at('x', fri)], [at('x', wed)], (s) => { s.week = { '2026-11-22': 500 } }],
    ['its new week was not known', [at('x', fri)], [at('x', wed)], null, (s) => { s.week = { '2026-11-29': 500 } }],
    ['the same instant written otherwise', [at('x', tue)], [{ ...at('x', tue), KezdetIdopont: tue, VegIdopont: '2026-12-01T09:45:00+01:00' }]],
    ['the hidden lesson', [at('x', tue, { Oraszam: 2 })], [at('x', wed, { Oraszam: 2 })], (s) => s.prefs({ hidden: [{ kind: 'weekly', subject: 'Matematika', weekday: 3, slot: '2' }] })],
  ]) {
    const s = school(t)
    first?.(s)
    s.a.lessons = [L0, M0, ...before]; await s.poll()
    s.week = undefined
    set?.(s)
    s.a.lessons = [L0, M0, ...after]
    await s.poll()
    assert.deepEqual(s.said(), [], what)
    t.mock.restoreAll()
  }
  // the window moving on: a fortnightly lesson's next date is not a move of its last one
  const s = school(t)
  s.a.lessons = [L0, M0, at('x', '2026-11-24T09:00:00+01:00')]; await s.poll()
  s.now = new Date('2026-11-30T10:00:00+01:00')
  s.a.lessons = [M0, at('x', '2026-12-08T09:00:00+01:00')]; await s.poll()
  assert.deepEqual(s.said(), [])
})

test('#216 across the clock change and at midnight: Budapest days and times', async (t) => {
  // summer time ends on Sunday 25 October 2026: 9:00 is 7:00Z on Friday, 8:00Z on Monday
  const s = school(t)
  s.now = new Date('2026-10-22T10:00:00+02:00')
  const base = [lesson('a', '2026-10-22T12:00:00+02:00'), lesson('b', '2026-10-29T12:00:00+01:00')]
  s.a.lessons = [...base, lesson('x', '2026-10-23T07:00:00Z', { Tantargy: subj('fizika') })]; await s.poll()
  s.a.lessons = [...base, lesson('x', '2026-10-26T08:00:00Z', { Tantargy: subj('fizika') })]; await s.poll()
  assert.deepEqual(s.said(), [['Áthelyezett óra: Fizika', 'Péntek, okt. 23., 9:00 → hétfő, okt. 26., 9:00']])
  assert.equal(s.sent[0].click, 'firka://timetable/2026-10-26')
})

// --- #217 assessments ---

test('#217 a known test changed: its date, lesson, type or topic in one alert, opening the test; its lesson\'s time only when certain', async (t) => {
  const hist = (start, n, extra = {}) => lesson(`h${n}${start}`, start, { Oraszam: n, ...extra })
  for (const [what, after, lessons, title, body] of [
    ['date', { Datum: '2026-12-03T00:00:00+01:00' }, [hist('2026-12-03T08:55:00+01:00', 2)], 'Módosult a dolgozat időpontja: Matematika', 'Dec. 1. → dec. 3.\n2. óra · 8:55–9:40'],
    ['date, no certain lesson', { Datum: '2026-12-03T00:00:00+01:00' }, [], 'Módosult a dolgozat időpontja: Matematika', 'Dec. 1. → dec. 3.\n2. óra'],
    ['lesson', { OrarendiOraOraszama: 4 }, [hist('2026-12-01T10:45:00+01:00', 4)], 'Módosult a dolgozat időpontja: Matematika', 'Kedd, dec. 1. · 2. óra → 4. óra\n10:45–11:30'],
    ['topic', { Temaja: 'A reformkor' }, [], 'Módosult a dolgozat: Matematika', 'Kedd, dec. 1., 2. óra\nÚj témakör: A reformkor'],
    ['type', { Modja: { Leiras: 'Szóbeli felelet' } }, [], 'Módosult a felelet: Matematika', 'Kedd, dec. 1., 2. óra\nÚj típus: Szóbeli felelet'],
    ['date and topic', { Datum: '2026-12-03T00:00:00+01:00', Temaja: 'A reformkor' }, [], 'Módosult a dolgozat időpontja: Matematika',
      'Dec. 1. → dec. 3.\n2. óra\nÚj témakör: A reformkor'],
    ['an unnamed type', { Modja: { Leiras: 'Projektmunka' }, Datum: '2026-12-03T00:00:00+01:00' }, [], 'Módosult a számonkérés időpontja: Matematika',
      'Dec. 1. → dec. 3.\n2. óra\nÚj típus: Projektmunka'],
  ]) {
    const s = school(t)
    s.a.BejelentettSzamonkeresek = [exam('t1')]; s.a.lessons = [L0, M0, ...lessons]
    assert.equal(await s.poll(), 'ok')
    s.a.BejelentettSzamonkeresek = [exam('t1', after)]
    assert.equal(await s.poll(), '1 sent', what)
    assert.deepEqual([...s.said()[0], s.sent[0].click], [title, body, 'firka://more/tests/t1'], what)
    assert.equal(await s.poll(), 'ok', `${what}: once`)
    t.mock.restoreAll()
  }
})

test('#217 no made-up test change: only the timetable moved, unusable or missing fields, a past test, one gone from the list, alerts off', async (t) => {
  const run = async (what, polls, prefs) => {
    const s = school(t)
    if (prefs) s.prefs(prefs)
    const out = []
    for (const p of polls) { Object.assign(s.a, p); await s.poll(); out.push(...s.said()) }
    assert.deepEqual(out, [], what)
    t.mock.restoreAll()
  }
  const T = (...x) => ({ BejelentettSzamonkeresek: x }), keep = exam('t0')
  await run('the lesson number changed in the timetable only', [{ ...T(exam('t1')), lessons: [L0, M0, math()] }, { lessons: [L0, M0, math({ Uid: 'm2', Oraszam: 3 })] }])
  await run('a field missing or unusable for a while', [T(exam('t1')), T(exam('t1', { Datum: null, Temaja: null, OrarendiOraOraszama: 'x', Modja: null })), T(exam('t1'))])
  await run('the same said otherwise', [T(exam('t1')), T(exam('t1', { Datum: '2026-11-30T23:00:00Z', Temaja: ' Törtek ', Modja: { Leiras: 'Írásbeli  témazáró dolgozat' } }))])
  await run('moved into the past', [T(exam('t1')), T(exam('t1', { Datum: '2026-11-20T00:00:00+01:00' }))])
  await run('an old test edited', [T(exam('t1', { Datum: '2026-11-20T00:00:00+01:00' })), T(exam('t1', { Datum: '2026-11-20T00:00:00+01:00', Temaja: 'Más' }))])
  await run('gone from the list: not known to be cancelled', [T(exam('t1'), keep), T(keep), T(keep), T(exam('t1'), keep)].slice(0, 3))
  await run('homework and tests off', [T(exam('t1')), T(exam('t1', { Temaja: 'Más' }))], { kinds: { notifyHomework: false } })
})

// --- #218 homework deadlines ---

test('#218 a known homework\'s deadline moved: which way, opening it; never its text; no change for another time of the day, a missing or past one, or one already done', async (t) => {
  const s = school(t)
  const due = async (...list) => { s.a.HaziFeladatok = list; await s.poll(); return s.said() }
  assert.deepEqual(await due(task('h1', '2026-12-04T22:59:59Z')), [])
  assert.deepEqual(await due(task('h1', '2026-12-04T08:00:00+01:00')), [], 'the same Budapest day')
  assert.deepEqual(await due(task('h1', '2026-12-07T22:59:59Z')), [['Módosult a határidő: Magyar nyelv', 'Dec. 4. → dec. 7. (3 nappal később)']])
  assert.equal(s.sent[0].click, 'firka://more/homework/h1')
  assert.deepEqual(await due(task('h1', '2026-12-07T23:00:00Z')), [['Módosult a határidő: Magyar nyelv', 'Dec. 7. → dec. 8. (1 nappal később)']], 'midnight in Budapest is the next day')
  assert.deepEqual(await due(task('h1', null)), [])
  assert.deepEqual(await due(task('h1', 'hamarosan')), [])
  assert.deepEqual(await due(task('h1', '2026-12-02T22:59:59Z', { Szoveg: 'más' })), [['Módosult a határidő: Magyar nyelv', 'Dec. 8. → dec. 2. (6 nappal korábban)']])
  assert.deepEqual(await due(task('h1', '2026-11-20T22:59:59Z')), [], 'into the past')
  assert.deepEqual(await due(task('h1', '2026-12-02T22:59:59Z', { IsMegoldva: true })), [], 'done: its deadline no longer matters')
  const two = [task('h1', '2026-12-02T22:59:59Z'), task('h2', '2026-12-02T22:59:59Z', { Tantargy: subj('fizika') })]
  await due(...two)
  assert.deepEqual(await due(...two.map((h) => ({ ...h, HataridoDatuma: '2026-12-03T22:59:59Z' }))),
    [['2 határidő módosult', 'Magyar nyelv · dec. 2. → dec. 3.\nFizika · dec. 2. → dec. 3.']])
  assert.ok(!readFileSync(join(s.d, 'state.json'), 'utf8').includes('titkos'))
})

// --- #221 delivery and older states ---

test('#221 a refused alert is sent again alone, the delivered ones not; the state keeps what is still news', async (t) => {
  const s = school(t)
  const phys = lesson('f', '2026-12-01T09:50:00+01:00', { Tantargy: subj('fizika'), TeremNeve: '1' })
  const chem = lesson('c', '2026-12-03T09:50:00+01:00', { Tantargy: subj('kémia'), TeremNeve: '1' })
  Object.assign(s.a, { lessons: [L0, M0, math(), phys, chem], HaziFeladatok: [task('h1', '2026-12-04T22:59:59Z')], BejelentettSzamonkeresek: [exam('t1')] })
  await s.poll()
  Object.assign(s.a, { lessons: [L0, M0, math({ TeremNeve: '204' }), { ...phys, KezdetIdopont: '2026-12-02T10:40:00Z', VegIdopont: '2026-12-02T11:25:00Z' }, { ...chem, Allapot: { Nev: 'Elmaradt' } }],
    HaziFeladatok: [task('h1', '2026-12-05T22:59:59Z')], BejelentettSzamonkeresek: [exam('t1', { Temaja: 'Más' })] })
  const seen = []
  for (const failing of ['Áthelyezett', 'Teremváltozás', 'Módosult a határidő', 'Módosult a dolgozat']) {
    s.refuse = (m) => m.title.startsWith(failing)
    await assert.rejects(s.poll(), /ntfy: HTTP 500/, failing)
    seen.push(...s.said().map(([x]) => x))
  }
  s.refuse = () => false
  assert.equal(await s.poll(), '1 sent')
  seen.push(...s.said().map(([x]) => x))
  assert.deepEqual(seen, ['Elmarad: Kémia', 'Áthelyezett óra: Fizika', 'Teremváltozás: Matematika', 'Módosult a határidő: Magyar nyelv', 'Módosult a dolgozat: Matematika'])
  assert.equal(await s.poll(), 'ok')
})

test('an older server\'s state: no flood, the new comparisons start from the first poll, the old ones go on; rolled back, its fields are still there', async (t) => {
  const older = { grades: ['g1'], values: { g1: '5' }, homework: ['h1'], tests: ['t1'], absences: [], unexcused: [], messages: [], sources: ['n', 'f', 'p'], lessons: 5 }
  const weeks = { '2026-11-23': { lessons: 1, cancelled: [], subst: {} }, '2026-11-30': { lessons: 4, cancelled: ['off'], subst: { sub: 'Kiss Anna' } } }
  for (const state of [{ ...older, cancelled: ['off'], subst: { sub: 'Kiss Anna' }, weeks }, { ...older, cancelled: ['off'], subst: { sub: 'Kiss Anna' } }, { ...older, cancelled: ['off'], subst: ['sub'] }]) {
    const s = school(t, { state })
    const known = [lesson('off', '2026-12-01T10:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } }), lesson('sub', '2026-12-01T11:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna' })]
    Object.assign(s.a, { Ertekelesek: [grade('g1')], HaziFeladatok: [task('h1', '2026-12-04T22:59:59Z')], BejelentettSzamonkeresek: [exam('t1')], lessons: [L0, M0, ...known, math()] })
    assert.equal(await s.poll(), 'ok', 'nothing is news after the upgrade')
    const st = s.state()
    assert.deepEqual([st.cancelled, st.subst, st.weeks['2026-11-30'].cancelled, st.weeks['2026-11-30'].subst], [['off'], { sub: 'Kiss Anna' }, ['off'], { sub: 'Kiss Anna' }])
    s.a.lessons = [L0, M0, ...known, math({ TeremNeve: '204' })]
    s.a.HaziFeladatok = [task('h1', '2026-12-05T22:59:59Z')]
    assert.equal(await s.poll(), '2 sent')
    t.mock.restoreAll()
  }
})

test('an upgrade whose first poll has a delivery failing midway announces nothing old on the retry', async (t) => {
  const s = school(t, { state: { grades: ['g1'], values: { g1: '5' }, homework: [], tests: [], absences: [], unexcused: [], messages: [], sources: ['n', 'f', 'p'], lessons: 4,
    cancelled: ['off'], subst: {}, weeks: { '2026-11-23': { lessons: 1, cancelled: [], subst: {} }, '2026-11-30': { lessons: 3, cancelled: ['off'], subst: {} } } } })
  s.a.Ertekelesek = [grade('g1'), grade('g2')]
  s.a.lessons = [L0, M0, lesson('off', '2026-12-01T10:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } }), math({ HelyettesTanarNeve: 'Kiss Anna' })]
  s.a.sajat = [letter(1)]
  s.refuse = (m) => m.title.startsWith('Új üzenet')
  await assert.rejects(s.poll())
  assert.deepEqual(s.said().map(([x]) => x), ['Új jegy érkezett', 'Helyettesítés: Matematika'])
  s.refuse = () => false
  await s.poll()
  assert.deepEqual(s.said().map(([x]) => x), ['Új üzenet: Kovács Anna'])
})

// --- #219 the pause ---

test('#219 paused: polled and up to date but silent; resumed: only what changed since, no backlog', async (t) => {
  const s = school(t), srv = await served(t, s)
  s.a.Ertekelesek = [grade('g1')]
  assert.equal(await srv.put({}), 204)
  await s.step()
  assert.deepEqual((await srv.status()).features, ['pause'], 'an app asks this before it sends the new field')
  assert.equal(await srv.put({ paused: true }), 204)
  s.a.Ertekelesek = [grade('g1'), grade('g2'), grade('g3')]
  s.a.lessons = [L0, M0, math({ HelyettesTanarNeve: 'Kiss Anna' })]
  assert.equal(await s.step(), 'ok')
  assert.deepEqual(s.sent, [], 'nothing goes out')
  const st = await srv.status()
  assert.deepEqual([st.paused, st.healthy, st.state], [true, false, 'paused'], 'not relied on by any phone, an older app included')
  assert.deepEqual(await srv.health(), [200, 'ok (paused)'], 'monitoring: paused on purpose is not broken')
  assert.equal(await srv.test(), 204, 'the test button asked for one')
  assert.equal(s.sent.length, 1)
  assert.equal(await srv.put({}), 204, 'a save without it resumes (an older app\'s switch-on too)')
  s.a.Ertekelesek = [grade('g1'), grade('g2'), grade('g3'), grade('g4')]
  assert.equal(await s.step(), '1 sent')
  assert.deepEqual(s.said(), [['Új jegy érkezett', 'Irodalom: új jegy']])
  assert.deepEqual([(await srv.status()).paused, (await srv.health())[1]], [false, 'ok'])
})

test('#219 pausing or resuming while a poll runs applies to it; a broken paused server is still broken', async (t) => {
  const s = school(t), srv = await served(t, s)
  s.a.Ertekelesek = [grade('g1')]
  await srv.put({}); await s.step()
  s.prefs({ paused: true, version: 900 })
  s.a.Ertekelesek = [grade('g1'), grade('g2')]
  s.during = () => { s.prefs({ version: 901 }) }
  assert.equal(await s.step(), '1 sent', 'resumed during the poll: its news goes out')
  s.a.Ertekelesek = [grade('g1'), grade('g2'), grade('g3')]
  s.a.sajat = [letter(1)]
  s.during = null
  s.refuse = () => { s.prefs({ paused: true, version: 902 }); return false }   // lands while the first alert is out
  assert.equal(await s.step(), '1 sent', 'paused after the first alert: the second stays in')
  assert.deepEqual(s.state().messages, ['p1'], 'and is not kept for later')
  s.a.Mulasztasok = 500
  s.refuse = () => false
  await s.step()
  const [code, why] = await srv.health()
  assert.equal(code, 503); assert.match(why, /absences/)
  assert.equal((await srv.status()).state, 'paused')
})

test('#219 only the installation in charge and the polled account pause it; a lost or late pause changes nothing newer', async (t) => {
  const s = school(t), srv = await served(t, s), paused = async () => (await srv.status()).paused
  assert.equal(await srv.put({ client: 'X', version: 1, takeover: true, basis: 0 }), 204)
  assert.equal(await srv.put({ client: 'Y', version: 1, paused: true }), 412, 'another installation')
  assert.equal(await srv.put({ client: 'X', version: 2, paused: true, account: { iss: 'klik1', user: 'másik' } }), 409, 'another account')
  assert.equal(await paused(), false)
  assert.equal(await srv.put({ client: 'X', version: 3, paused: true }), 204)
  assert.equal(await srv.put({ client: 'X', version: 1, takeover: true, basis: 0 }), 204, 'its old switch-on landing late')
  assert.equal(await paused(), true, 'off stays off')
  assert.equal(await srv.put({ client: 'X', version: 5, takeover: true, basis: 1 }), 204)
  assert.equal(await srv.put({ client: 'X', version: 4, paused: true }), 204, 'an old pause landing after the switch-on')
  assert.equal(await paused(), false, 'on stays on')
  assert.equal(await srv.put({ client: 'X', version: 6, paused: 'yes' }), 400)
  assert.equal(await srv.put({ client: 'X', version: 7, paused: true }), 204)
  // signing the server in again: the same student stays paused, another starts with nothing of theirs
  const claims = (user) => ({ 'kreta:institute_code': 'klik1', 'kreta:user_name': user }), g = { access_token: 'a', refresh_token: 'r', expires_in: 3600 }
  saveLogin(s.d, g, claims('diak'))
  assert.equal(await paused(), true)
  saveLogin(s.d, g, claims('másik'))
  assert.equal(await paused(), false)
  assert.equal(existsSync(join(s.d, 'prefs.json')), false)
})

test('#219 a session KRÉTA refuses while paused: no notification, the status and monitoring say it', async (t) => {
  const s = school(t), srv = await served(t, s)
  await srv.put({ paused: true })
  const token = readJSON(join(s.d, 'token.json'), null)
  writeFileSync(join(s.d, 'token.json'), JSON.stringify({ ...token, expiry: 0 }))
  s.idp = 400
  assert.equal(await s.step(), 'reauth')
  assert.deepEqual(s.sent, [])
  const st = await srv.status()
  assert.deepEqual([st.loggedIn, st.state], [false, 'loggedOut'])
  assert.equal((await srv.health())[0], 503)
})

// --- #220 what the status says ---

test('#220 /api/status says which state it is in and when KRÉTA was last checked in full, for the login polled now', async (t) => {
  const s = school(t), srv = await served(t, s)
  const state = async () => (await srv.status()).state
  assert.equal(await state(), 'starting')
  await s.step()
  const good = (await srv.status()).lastOk
  assert.equal(await state(), 'ok'); assert.ok(good)
  s.a.Ertekelesek = 500; await s.step()
  assert.equal(await state(), 'partial')
  assert.equal((await srv.status()).lastOk, good, 'a partial poll is no full check')
  s.a.Ertekelesek = [grade('g1')]; await s.step()
  s.a.Ertekelesek = [grade('g1'), grade('g2')]; s.refuse = () => true; await s.step()
  assert.equal(await state(), 'undelivered')
  s.refuse = () => false; await s.step()
  assert.equal(await state(), 'ok')
  Object.assign(s.status, { done: '2026-01-01T00:00:00Z' })
  assert.equal(await state(), 'stale')
  s.status.failed = { login: readJSON(join(s.d, 'token.json'), null).loginId, why: 'EACCES' }
  assert.equal(await state(), 'failed')
  saveLogin(s.d, { access_token: 'a', refresh_token: 'r', expires_in: 3600 }, { 'kreta:institute_code': 'klik1', 'kreta:user_name': 'másik' })
  const other = await srv.status()
  assert.deepEqual([other.state, other.lastOk], ['starting', null], "the previous login's check isn't this one's")
})

test('the state kept is bounded: two weeks of lessons, no topics, texts or teachers beyond the substitutes', async (t) => {
  const s = school(t)
  Object.assign(s.a, { BejelentettSzamonkeresek: [exam('t1')], HaziFeladatok: [task('h1', '2026-12-04T22:59:59Z')], lessons: [L0, M0, math({ TanarNeve: 'Kovács Anna' })] })
  await s.poll()
  s.now = new Date('2026-12-07T10:00:00+01:00'); s.a.lessons = [lesson('z', '2026-12-08T09:00:00+01:00'), lesson('zz', '2026-12-15T09:00:00+01:00')]
  await s.poll()
  assert.deepEqual(Object.keys(s.state().weeks).sort(), ['2026-12-07', '2026-12-14'])
  const raw = readFileSync(join(s.d, 'state.json'), 'utf8')
  for (const word of ['Törtek', 'titkos', 'Kovács']) assert.ok(!raw.includes(word), word)
  assert.deepEqual(changes(s.state(), { grades: [], lessons: [], timetable: {}, absences: [], homework: null, tests: null, messages: { n: [], f: [], p: [] } }, s.now).alerts, [])
})

// --- #222–#230 ---

const off = { Allapot: { Nev: 'Elmaradt' } }
const T2 = '2026-12-01T08:55:00+01:00', T3 = '2026-12-01T09:50:00+01:00', T4 = '2026-12-01T10:45:00+01:00'

test('#222 a test alert never carries the time of a lesson its own number contradicts, nor that it is cancelled', async (t) => {
  const linked = (start, n, extra = {}) => lesson(`L${n}`, start, { Oraszam: n, BejelentettSzamonkeresUid: 't1', ...extra })
  const thu = { Datum: '2026-12-03T00:00:00+01:00' }, title = 'Módosult a dolgozat időpontja: Matematika'
  for (const [what, after, lessons, body] of [
    ['the number alone', { OrarendiOraOraszama: 4 }, [linked(T2, 2)], 'Kedd, dec. 1. · 2. óra → 4. óra'],
    ['a stale cancelled lesson', { OrarendiOraOraszama: 4 }, [linked(T2, 2, off)], 'Kedd, dec. 1. · 2. óra → 4. óra'],
    ['a linked lesson without a number', { OrarendiOraOraszama: 4 }, [linked(T2, null)], 'Kedd, dec. 1. · 2. óra → 4. óra'],
    ['they agree', { OrarendiOraOraszama: 4 }, [linked(T4, 4)], 'Kedd, dec. 1. · 2. óra → 4. óra\n10:45–11:30'],
    ['the date, another lesson linked', thu, [linked('2026-12-03T10:45:00+01:00', 4)], 'Dec. 1. → dec. 3.\n2. óra'],
    ['the date, agreeing', thu, [linked('2026-12-03T08:55:00+01:00', 2)], 'Dec. 1. → dec. 3.\n2. óra · 8:55–9:40'],
    ['the date, its new lesson cancelled', thu, [linked('2026-12-03T08:55:00+01:00', 2, off)], 'Dec. 1. → dec. 3.\n2. óra · az óra elmarad'],
    ['date and number', { ...thu, OrarendiOraOraszama: 4 }, [linked('2026-12-03T08:55:00+01:00', 2)], 'Dec. 1. → dec. 3.\n4. óra'],
    ['the date, the number unknown', { ...thu, OrarendiOraOraszama: null }, [linked('2026-12-03T08:55:00+01:00', 2)], 'Dec. 1. → dec. 3.\n2. óra · 8:55–9:40'],
  ]) {
    const s = school(t)
    s.a.lessons = [L0, M0, ...lessons]; s.a.BejelentettSzamonkeresek = [exam('t1')]
    await s.poll()
    s.a.BejelentettSzamonkeresek = [exam('t1', after)]
    await s.poll()
    assert.deepEqual(s.said(), [[title, body]], what)
    s.a.lessons = [L0, M0, linked(T4, 4)]   // the timetable catches up: no news of the test
    await s.poll()
    assert.deepEqual(s.said().filter(([x]) => /dolgozat|számonkérés/.test(x)), [], `${what}: recovered`)
    t.mock.restoreAll()
  }
  // a new test, and one whose topic changed
  const s = school(t)
  s.a.lessons = [L0, M0, linked(T2, 2)]
  await s.poll()
  s.a.BejelentettSzamonkeresek = [exam('t1', { OrarendiOraOraszama: 4 })]; await s.poll()
  assert.equal(s.said()[0][1], 'Írásbeli témazáró dolgozat · Törtek\nKedd, dec. 1., 4. óra')
  s.a.BejelentettSzamonkeresek = [exam('t1', { OrarendiOraOraszama: 4, Temaja: 'Más' })]; await s.poll()
  assert.equal(s.said()[0][1], 'Kedd, dec. 1., 4. óra\nÚj témakör: Más')
})

test('#223 a week with an unreadable lesson is not known: its baseline stays, a real change comes once when it is readable', async (t) => {
  for (const [what, bad] of [['no end', { VegIdopont: null }], ['an unreadable end', { VegIdopont: 'később' }], ['an end before the start', { VegIdopont: '2026-12-01T07:00:00Z' }],
    ['an end at the start', { VegIdopont: new Date(MATH).toISOString() }], ['no start', { KezdetIdopont: null }], ['an unreadable start', { KezdetIdopont: 'reggel' }]]) {
    const s = school(t)
    s.a.lessons = [L0, M0, math()]
    assert.equal(await s.poll(), 'ok')
    s.week = { '2026-11-29': [M0, math({ TeremNeve: '204', ...bad })] }
    s.a.Ertekelesek = [grade('g1')]
    assert.equal(await s.poll(), 'partial: 1 sent', `${what}: the phone is told to announce`)
    assert.deepEqual(s.said().map(([x]) => x), ['Új jegy érkezett'], `${what}: the other sources go on`)
    s.week = undefined
    s.a.lessons = [L0, M0, math({ TeremNeve: '204' })]
    assert.equal(await s.poll(), '1 sent', what)
    assert.deepEqual(s.said(), [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']], what)
    assert.equal(await s.poll(), 'ok', `${what}: once`)
    t.mock.restoreAll()
  }
  // an unreadable lesson of the other week, or a calendar event without a length, holds nothing back
  const s = school(t), event = { Uid: 'e', Tipus: { Nev: 'TanevRendjeEsemeny' }, Nev: 'Szünet', KezdetIdopont: '2026-12-01T00:00:00+01:00', VegIdopont: '2026-12-01T00:00:00+01:00' }
  s.a.lessons = [L0, M0, math(), event]
  assert.equal(await s.poll(), 'ok', 'an event')
  s.week = { '2026-11-22': [L0, lesson('x', '2026-11-27T08:00:00+01:00', { VegIdopont: null })] }
  s.a.lessons = [M0, math({ TeremNeve: '204' }), event]
  assert.equal(await s.poll(), 'partial: 1 sent')
  assert.equal(s.said()[0][0], 'Teremváltozás: Matematika')
})

test('#225 no move while the id is ambiguous; a genuine one stays; a blank id is none', async (t) => {
  const m = (start, room) => lesson('m', start, { TeremNeve: room }), a = m(T2, '112')
  for (const rows of [[m(T2, '112'), m(T2, '113'), m('2026-12-01T11:40:00+01:00', '112')], [m('2026-12-01T11:40:00+01:00', '112'), m(T2, '113'), m(T2, '112')]]) {
    const s = school(t)
    assert.deepEqual(await sequence(s, [[a], rows, [a]]), [[], [], []], 'the first occurrence is still there')
    t.mock.restoreAll()
  }
  const s = school(t)
  assert.deepEqual(await sequence(s, [[a], [m(T2, '112'), m(T2, '113')], [m('2026-12-01T11:40:00+01:00', '112')]]),
    [[], [], [['Áthelyezett óra: Matematika', 'Kedd, dec. 1., 8:55 → 11:40\nTerem: 112']]], 'against the last usable answer')
})

test('#226 a room belongs to its subject: another subject under the same id is no room change, and inherits none', async (t) => {
  const phys = (extra = {}) => math({ Tantargy: subj('fizika'), ...extra }), none = (extra = {}) => math({ Tantargy: null, Nev: 'matematika', ...extra })
  for (const [what, polls, expected] of [
    ['another subject', [math(), phys({ TeremNeve: '204' }), phys({ TeremNeve: '301' })], [[], [], [['Teremváltozás: Fizika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n204 → 301']]]],
    ['another subject, its room later', [math(), phys({ TeremNeve: null }), phys({ TeremNeve: '204' })], [[], [], []]],
    ['the subject missing for a while', [math(), none({ TeremNeve: '204' }), math({ TeremNeve: '204' })], [[], [], [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]]],
    ['the subject missing, then another', [math(), none({ TeremNeve: '204' }), phys({ TeremNeve: '204' })], [[], [], []]],
    ['no subject ever', [none(), none({ TeremNeve: '204' })], [[], [['Teremváltozás: Matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]]],
    ['renamed in KRÉTA, the same subject', [math(), math({ TeremNeve: '204', Tantargy: subj('emelt matematika', 'matematika') })],
      [[], [['Teremváltozás: Emelt matematika', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]]],
    ['another subject, substituted', [math(), phys({ TeremNeve: '204', HelyettesTanarNeve: 'Kiss Anna' })], [[], [['Helyettesítés: Fizika', 'Kedd, dec. 1., 2. óra · 8:55–9:40 · 204\nHelyettesít: Kiss Anna']]]],
  ]) {
    const s = school(t)
    assert.deepEqual(await sequence(s, polls.map((l) => [l])), expected, what)
    t.mock.restoreAll()
  }
})

test('#227 a weekly change is told once only when it says the same: another room or substitute is its own alert, delivered and retried', async (t) => {
  const days = ['2026-11-27', '2026-12-04']
  const at = (time, extra = [{}, {}]) => days.map((d, i) => lesson('p', `${d}T${time}:00+01:00`, { TeremNeve: '112', ...extra[i] }))
  const said = [['Áthelyezett óra: Matematika', 'Péntek, 8:00 → 10:00\nTerem: 112\nHelyettesít: Kiss Anna'], ['Áthelyezett óra: Matematika', 'Péntek, dec. 4., 8:00 → 10:00\nTerem: 303\nHelyettesít: Nagy Béla']], before = at('08:00', [{}, { TeremNeve: '303' }])
  const after = at('10:00', [{ HelyettesTanarNeve: 'Kiss Anna' }, { HelyettesTanarNeve: 'Nagy Béla', TeremNeve: '303' }])
  let s = school(t)
  assert.deepEqual(await sequence(s, [before, after]), [[], said])
  assert.deepEqual(s.sent.map((m) => m.click), days.map((d) => `firka://timetable/${d}`))
  assert.equal(await s.poll(), 'ok')
  t.mock.restoreAll()
  s = school(t)   // the second one refused: it alone comes again
  await sequence(s, [before])
  s.a.lessons = [L0, M0, ...after]
  s.refuse = (m) => m.message.includes('303')
  await assert.rejects(s.poll())
  assert.deepEqual(s.said(), said.slice(0, 1))
  s.refuse = () => false
  await s.poll()
  assert.deepEqual(s.said(), said.slice(1))
  assert.equal(await s.poll(), 'ok')
  t.mock.restoreAll()
  s = school(t)   // rooms that were unknown before: the new ones differ all the same
  const bare = at('08:00', [{ TeremNeve: null }, { TeremNeve: null }])
  assert.equal((await sequence(s, [bare, at('10:00', [{ TeremNeve: '1' }, { TeremNeve: '2' }])]))[1].length, 2)
  t.mock.restoreAll()
  s = school(t)
  assert.deepEqual(await sequence(s, [at('08:00'), at('10:00'), at('10:00')]), [[], [['Áthelyezett óra: Matematika', 'Péntek, 8:00 → 10:00\nTerem: 112']], []], 'the same change: once')
})

test('#228 one identity however an id is written, in every source, the state and the checkpoint', async (t) => {
  const ways = [23, '23', ' 23 ', 23]
  const start = '2026-12-01T09:00:00+01:00'
  for (const [key, row, title] of [
    ['Ertekelesek', (u) => grade(u), 'Új jegy érkezett'],
    ['Mulasztasok', (u) => ({ Uid: u, Tantargy: subj('kémia'), IgazolasAllapota: 'Igazolatlan' }), 'Új hiányzás: Kémia'],
    ['HaziFeladatok', (u) => task(u, '2026-12-04T22:59:59Z'), 'Új házi feladat: Magyar nyelv'],
    ['BejelentettSzamonkeresek', (u) => exam(u), 'Új számonkérés: Matematika'],
    ['FaliujsagElemek', (u) => ({ Uid: u, Cim: 'Szünet' }), 'Új üzenet'],
    ['Feljegyzesek', (u) => ({ Uid: u, Cim: 'Dicséret' }), 'Új üzenet'],
    ['sajat', (u) => letter(u, 'Levél'), 'Új üzenet: Kovács Anna'],
    ['lessons', (u) => lesson(u, start, { ...off }), 'Elmarad: Matematika'],
  ]) {
    const s = school(t), base = key === 'lessons' ? s.a.lessons : []
    await s.poll()
    const out = []
    for (const u of ways) { s.a[key] = [...base, row(u)]; await s.poll(); out.push(...s.said().map(([x]) => x)) }
    assert.deepEqual(out, [title], key)
    s.a[key] = [...base, row(23), row('23')]
    assert.equal(await s.poll(), 'ok', `${key}: listed twice, written two ways`)
    s.a[key] = [...base, row('23'), row('023')]
    assert.equal(await s.poll(), '1 sent', `${key}: another id`)
    t.mock.restoreAll()
  }
})

test('#228 a state saved with raw ids: no flood, a correction found once, also when the first alert is refused; links open the item', async (t) => {
  const state = { grades: [23, ' 24 '], values: { 23: '4', ' 24 ': '3' }, homework: [5], due: { 5: '2026-12-04' }, tests: [6], absences: [7], unexcused: [], messages: ['n 8'], sources: ['n', 'f', 'p'], lessons: 3,
    cancelled: [9], subst: {}, weeks: { '2026-11-23': { lessons: 1, cancelled: [], subst: {} }, '2026-11-30': { lessons: 2, cancelled: [9], subst: {} } } }
  const s = school(t, { state })
  s.prefs({ surprise: false })
  Object.assign(s.a, { Ertekelesek: [grade('23', 4), grade('24', 3)], HaziFeladatok: [task('5', '2026-12-04T22:59:59Z')], BejelentettSzamonkeresek: [exam('6')],
    Mulasztasok: [{ Uid: '7', Tantargy: subj('kémia'), IgazolasAllapota: 'Igazolando' }], FaliujsagElemek: [{ Uid: '8', Cim: 'Szünet' }], lessons: [L0, M0, lesson('9', '2026-12-01T09:00:00+01:00', off)] })
  assert.equal(await s.poll(), 'ok')
  writeFileSync(join(s.d, 'state.json'), JSON.stringify(state))
  s.a.Ertekelesek = [grade(23, 5), grade(24, 3), grade(25, 2)]
  s.a.HaziFeladatok = [task(5, '2026-12-05T22:59:59Z')]
  s.refuse = (m) => m.title.startsWith('Módosult egy')
  await assert.rejects(s.poll())
  assert.deepEqual(s.said(), [['Új jegy érkezett', 'Irodalom: 2']])
  s.refuse = () => false
  await s.poll()
  assert.deepEqual(s.said(), [['Módosult egy jegy', 'Irodalom: 4 → 5'], ['Módosult a határidő: Magyar nyelv', 'Dec. 4. → dec. 5. (1 nappal később)']])
  assert.equal(s.sent[1].click, 'firka://more/homework/5')
  assert.equal(await s.poll(), 'ok')
})

test('#229 a lesson listed with two different tests proves neither: the same words in both orders', async (t) => {
  const two = (link, extra = {}) => lesson('l2', T2, { Oraszam: 2, BejelentettSzamonkeresUid: link, ...extra }), three = lesson('l3', T3, { Oraszam: 3 })
  const words = async (lessons) => {
    const s = school(t)
    await s.poll()
    s.a.lessons = [L0, M0, ...lessons]; s.a.BejelentettSzamonkeresek = [exam('X', { OrarendiOraOraszama: null })]
    const result = await s.poll(), body = s.said()[0]?.[1].split('\n')[1]
    t.mock.restoreAll()
    return [body, /^partial/.test(result)]
  }
  const exact = 'Kedd, dec. 1., 2. óra · 8:55–9:40'
  for (const [what, lessons, expected] of [
    ['X, Y', [two('X'), two('Y'), three], ['Kedd, dec. 1.', false]], ['Y, X', [two('Y'), two('X'), three], ['Kedd, dec. 1.', false]],
    ['the same link twice', [two('X'), two('X'), three], [exact, false]], ['one link', [two('X'), three], [exact, false]],
    ['one row without it', [two('X'), two(null), three], [exact, false]], ['one row without it first', [two(null), two('X'), three], [exact, false]],
    ['no link', [two(null), two(null), three], ['Kedd, dec. 1.', false]],
    ['the only lesson of the subject', [two('X'), two('Y')], [exact, false]],
    ['cancelled and not', [two('X', off), two('X'), three], ['Kedd, dec. 1.', true]], ['not and cancelled', [two('X'), two('X', off), three], ['Kedd, dec. 1.', true]],
  ]) assert.deepEqual(await words(lessons), expected, what)
})

test('#230 what a paused poll could not read is news after the resume; what it read is not', async (t) => {
  const s = school(t), srv = await served(t, s)
  s.a.Ertekelesek = [grade('g1')]
  await srv.put({}); await s.step()
  await srv.put({ paused: true })
  s.a.Ertekelesek = 500; s.a.sajat = [letter(1)]
  await s.step()
  assert.deepEqual(s.sent, [])
  await srv.put({})
  s.a.Ertekelesek = [grade('g1'), grade('g2')]
  await s.step()
  assert.deepEqual(s.said().map(([x]) => x), ['Új jegy érkezett'])
})

test('#224 the backups server/README.md once made next to data/ are ignored too (synthetic paths, nothing is created)', () => {
  const root = new URL('../../', import.meta.url).pathname
  const { status, stdout } = spawnSync('git', ['check-ignore', '--no-index', 'server/data/token.json',
    ...['token.json', 'prefs.json', 'publish-token', 'state.json', 'data/token.json'].map((f) => `server/data.backup-2026-12-22/${f}`), 'server/push/poll.mjs'], { cwd: root, encoding: 'utf8' })
  assert.equal(status, 0)
  assert.equal(stdout.trim().split('\n').length, 6, stdout)
  assert.ok(!stdout.includes('poll.mjs'))
})

test('#226a without a subject id a room is its source name\'s: another name is no room change, a missing one leaves what was known', async (t) => {
  const n = (Nev, TeremNeve, extra = {}) => math({ Tantargy: null, Nev, TeremNeve, ...extra })
  const change = (title, rooms) => [[`Teremváltozás: ${title}`, `Kedd, dec. 1., 2. óra · 8:55–9:40\n${rooms}`]]
  for (const [what, polls, expected, prefs] of [
    ['different names', [n('matematika', '112'), n('fizika', '204'), n('fizika', '301')], [[], [], change('Fizika', '204 → 301')]],
    ['different names, renamed alike', [n('matematika', '112'), n('fizika', '204')], [[], []], { subjects: { Matematika: 'Óra', Fizika: 'Óra' } }],
    ['another name, its room later', [n('matematika', '112'), n('fizika', null), n('fizika', '204')], [[], [], []]],
    ['the same name', [n('matematika', '112'), n('matematika', '204')], [[], change('Matematika', '112 → 204')]],
    ['spaces and case', [n('emelt matematika', '112'), n(' Emelt  Matematika ', '204')], [[], [['Teremváltozás:  Emelt  Matematika ', 'Kedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204']]]],
    ['the subject\'s name without an id', [n(null, '112', { Tantargy: { Nev: 'matematika' } }), n(null, '204', { Tantargy: { Nev: 'fizika', Uid: ' ' } })], [[], []]],
    ['no name either time', [n(null, '112'), n(' ', '204')], [[], []]],
    ['the name missing for a while', [n('matematika', '112'), n(null, '204'), n('matematika', '204')], [[], [], change('Matematika', '112 → 204')]],
    ['the name missing, then another', [n('matematika', '112'), n(null, '204'), n('fizika', '204')], [[], [], []]],
    ['the subject missing under another name, then back', [math(), n('fizika', '204'), math({ TeremNeve: '204' })], [[], [], change('Matematika', '112 → 204')]],
    ['the id first learnt', [n('matematika', '112'), math({ TeremNeve: '204' }), math({ TeremNeve: '301' })], [[], [], change('Matematika', '204 → 301')]],
  ]) {
    const s = school(t)
    if (prefs) s.prefs(prefs)
    const said = await sequence(s, polls.map((l) => [l]))
    assert.deepEqual(said, expected, what)
    assert.equal(await s.poll(), 'ok', `${what}: once`)
    assert.ok(!/matematika|fizika/i.test(JSON.stringify(Object.values(s.state().weeks['2026-11-30'].rows).map((r) => r.name ?? ''))), `${what}: the state keeps no name`)
    t.mock.restoreAll()
  }
})

// --- ntfy's limits: a message over 4096 bytes is refused every time, and what is queued behind it never goes out ---

test('a long alert is cut to what ntfy takes: five lines still, and what is behind it goes out too', async (t) => {
  const s = school(t)
  s.prefs({ surprise: false })
  s.refuse = (m) => Buffer.byteLength(m.message) > 4096
  assert.equal(await s.poll(), 'ok')
  const long = 'Szépen fejlődött, önállóan dolgozik. '.repeat(30)
  s.a.Ertekelesek = [1, 2, 3, 4, 5].map((n) => grade(`g${n}`, null, { ErtekFajta: { Nev: 'Szoveges' }, SzovegesErtek: `${n}. ${long}` }))
  s.a.sajat = [letter(1)]
  assert.equal(await s.poll(), '2 sent')
  const lines = s.sent[0].message.split('\n')
  assert.deepEqual(lines.map((l) => l.slice(0, 12)), [1, 2, 3, 4, 5].map((n) => `Irodalom: ${n}.`))
  assert.ok(lines.every((l) => l.endsWith('…')))
  assert.deepEqual(s.said()[1], ['Új üzenet: Kovács Anna', 'Levél 1'], 'a short one is as it was')
  assert.equal(s.state().values.g1, `1. ${long}`, 'the saved value is whole')
  assert.equal(await s.poll(), 'ok')
})

test('a cut leaves no broken character, keeps the last line and the whole request within ntfy\'s limits', async (t) => {
  const s = school(t)
  await s.poll()
  for (const [n, long] of ['😀'.repeat(1500), `a${'😀'.repeat(1500)}`, 'ű'.repeat(3000), `a${'ű'.repeat(3000)}`, '"'.repeat(5000), 'x\n'.repeat(3000)].entries()) {
    s.a.BejelentettSzamonkeresek = [exam(`t${n}`, { Temaja: long })]
    s.a.sajat = [letter(n + 1, long, { uzenet: { targy: long, feladoNev: long } })]
    assert.equal(await s.poll(), '2 sent')
    assert.equal(s.sent[0].message.split('\n').at(-1), 'Kedd, dec. 1., 2. óra', 'the test\'s date stays')
    assert.match(s.sent[0].message, /…\nKedd/)
    for (const m of s.sent) {
      assert.ok(m.title.isWellFormed() && m.message.isWellFormed(), 'whole characters')
      assert.ok(Buffer.byteLength(m.title) <= 250 && Buffer.byteLength(m.message) < 4096 && Buffer.byteLength(JSON.stringify(m)) < 8192)
    }
    assert.match(s.sent[1].title, /^Új üzenet: .*…$/s)
  }
})

// --- a planned lesson gets a new id once the teacher logs it ---

test('a lesson logged under a new id is the known one: only what really changed is said', async (t) => {
  const off = { Allapot: { Nev: 'Elmaradt' } }, kiss = { HelyettesTanarNeve: 'Kiss Anna' }, nagy = { HelyettesTanarNeve: 'Nagy Béla' }
  const at = 'Kedd, dec. 1., 2. óra · 8:55–9:40', gone = ['Elmarad: Matematika', at], by = (who) => ['Helyettesítés: Matematika', `${at} · 112\nHelyettesít: ${who}`]
  const logged = (extra) => math({ Uid: 'logged', ...extra }), other = (extra) => math({ Uid: 'other', ...extra })
  const phys = (extra) => math({ Uid: 'f', Tantargy: subj('fizika'), ...extra }), none = { Tantargy: { Nev: 'matematika' } }
  for (const [what, polls, expected] of [
    ['the same substitute', [[math()], [math(kiss)], [logged(kiss)], [logged(kiss)]], [[], [by('Kiss Anna')], [], []]],
    ['the same cancellation', [[math()], [math(off)], [logged(off)]], [[], [gone], []]],
    ['another substitute', [[math(kiss)], [logged(nagy)], [logged(nagy)]], [[], [by('Nagy Béla')], []]],
    ['cancelled only now', [[math()], [logged(off)], [logged(off)]], [[], [gone], []]],
    ['its room, also through an answer without one', [[math()], [logged({ TeremNeve: null })], [logged({ TeremNeve: '204' })]],
      [[], [], [['Teremváltozás: Matematika', `${at}\n112 → 204`]]]],
    ['another subject in parallel', [[math(kiss), phys()], [logged(kiss), phys()]], [[], []]],
    // not certain: as a lesson never seen
    ['two known then', [[math(kiss), other()], [logged(kiss)]], [[], [by('Kiss Anna')]]],
    ['two now', [[math(kiss)], [logged(kiss), other()]], [[], [by('Kiss Anna')]]],
    ['the known one is still there', [[math(kiss)], [math(kiss), logged(kiss)]], [[], [by('Kiss Anna')]]],
    ['its id is another subject\'s there now', [[math(kiss)], [logged(kiss), math({ Tantargy: subj('fizika') })]], [[], [by('Kiss Anna')]]],
    ['another subject', [[math(off)], [phys(off)]], [[], [['Elmarad: Fizika', at]]]],
    ['no subject id', [[math({ ...off, ...none })], [logged({ ...off, ...none })]], [[], [gone]]],
  ]) await t.test(what, async (t) => assert.deepEqual(await sequence(school(t), polls), expected))
})

test('a change under a new id whose alert went out isn\'t sent again when a later delivery failed', async (t) => {
  const s = school(t)
  await sequence(s, [[math()]])
  s.a.lessons = [L0, M0, math({ Uid: 'logged', Allapot: { Nev: 'Elmaradt' } })]
  s.a.sajat = [letter(1)]
  s.refuse = (m) => m.title.startsWith('Új üzenet')
  await assert.rejects(s.poll())
  assert.deepEqual(s.said().map(([x]) => x), ['Elmarad: Matematika'])
  s.refuse = () => false
  await s.poll()
  assert.deepEqual(s.said().map(([x]) => x), ['Új üzenet: Kovács Anna'])
})

test("another week's change carries its date, this week's doesn't; a weekly one is still told once", async (t) => {
  const at = (uid, day, room, from = '08:55') => lesson(uid, `${day}T${from}:00+01:00`, { Oraszam: 2, TeremNeve: room })
  const anew = async (lessons) => {
    const s = school(t), said = []
    for (const room of ['112', '204']) { s.a.lessons = [L0, M0, ...lessons(room)]; await s.poll(); said.push(...s.said()) }
    return said
  }
  assert.deepEqual(await anew((r) => [at('a', '2026-11-27', r), at('b', '2026-12-04', r)]),
    [['Teremváltozás: Matematika', 'Péntek, 2. óra · 8:55–9:40\n112 → 204']])
  assert.deepEqual(await anew((r) => [at('b', '2026-12-04', r)]),
    [['Teremváltozás: Matematika', 'Péntek, dec. 4., 2. óra · 8:55–9:40\n112 → 204']])
  assert.deepEqual(await anew((r) => [at('a', '2026-12-01', r), at('c', '2026-12-01', r, '09:50')]),
    [['2 teremváltozás', 'Matematika · kedd, dec. 1. 8:55: 112 → 204\nMatematika · kedd, dec. 1. 9:50: 112 → 204']])
})
