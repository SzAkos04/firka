// Run: node --test server/push   (the server's whole test suite; no dependencies)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createServer, request } from 'node:http'
import { mkdtempSync, readFileSync, writeFileSync, existsSync, chmodSync, mkdirSync, rmSync } from 'node:fs'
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
// an alert's kind as its title starts (Package 4: one change names its subject after a colon)
const kindOf = (title) => title.replace(/:.*$/, '')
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
  assert.deepEqual(lines(r.alerts), ['Módosult egy jegy', 'Irodalom: módosult', 'Helyettesítés: Matematika', 'Csütörtök · 12:00–12:45',
    'Helyettesít: Nagy Béla', 'Igazolatlan lett: Matematika', 'hiányzás'])
  assert.deepEqual(lines(changes(state, after, now, { surprise: false }).alerts).slice(0, 2), ['Módosult egy jegy', 'Irodalom: 3 → 4'])
  assert.deepEqual(changes(r.state, after, now).alerts, [])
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
  assert.deepEqual(lines(r.alerts), ['Elmarad: Matematika', 'Csütörtök · 12:00–12:45', 'Helyettesítés: Matematika', 'Csütörtök · 12:00–12:45',
    'Helyettesít: Anna néni'])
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
  assert.deepEqual(lines(changes(r.state, data({ absences: [abs, late] }), now).alerts), ['Új késés: Kémia', '5 perc · igazolt'])
})

test('#170a a lateness length as the app reads it: a whole 0–1440, else unknown; the lateness itself stays', () => {
  const { state } = changes(null, data({ absences: [] }), now)
  const other = { Uid: 'z', Tantargy: subj('fizika'), IgazolasAllapota: 'Igazolt' }
  const say = (extra) => lines(changes(state, data({ absences: [{ Uid: 'x', Tantargy: subj('kémia'), IgazolasAllapota: 'Igazolando', ...extra }, other] }), now).alerts)[1]
  const keses = { Tipus: { Nev: 'keses' } }
  for (const [minutes, explicit, plain] of [
    [undefined, 'Kémia: Igazolandó késés', 'Kémia: Igazolandó hiányzás'],
    ['öt', 'Kémia: Igazolandó késés', 'Kémia: Igazolandó hiányzás'],
    [-5, 'Kémia: Igazolandó késés', 'Kémia: Igazolandó hiányzás'],
    [3.5, 'Kémia: Igazolandó késés', 'Kémia: Igazolandó hiányzás'],
    [1441, 'Kémia: Igazolandó késés', 'Kémia: Igazolandó késés'],   // a whole number above 0: late (as the app), its length unknown
    [0, 'Kémia: Igazolandó késés (0 perc)', 'Kémia: Igazolandó hiányzás'],
    [5, 'Kémia: Igazolandó késés (5 perc)', 'Kémia: Igazolandó késés (5 perc)'],
    [1440, 'Kémia: Igazolandó késés (1440 perc)', 'Kémia: Igazolandó késés (1440 perc)'],
  ]) {
    assert.equal(say({ ...keses, KesesPercben: minutes }), explicit, `typed late, ${minutes}`)
    assert.equal(say({ KesesPercben: minutes }), plain, `untyped, ${minutes}`)
  }
})

test('Package 4: one change in its own words: a message by sender and subject only (#186), a test with its certain lesson, an exact link', () => {
  const { state } = changes(null, data({ messages: { n: [], f: [], p: [] } }), now)
  const m = changes(state, data({ messages: { n: [], f: [], p: [{ id: 'p7', title: 'Szülői értekezlet', from: 'Kovács Anna' }] } }), now).alerts[0]
  assert.deepEqual([m.title, m.lines, m.target], ['Új üzenet: Kovács Anna', ['Szülői értekezlet'], 'p7'])
  assert.equal(link(m.id, m.day, m.target), 'firka://more/messages/p7')
  const two = changes(state, data({ messages: { n: [], f: [], p: [{ id: 'p7', title: 'Szülői értekezlet', from: 'Kovács Anna' }, { id: 'p8', title: 'Kirándulás' }] } }), now).alerts[0]
  assert.deepEqual([two.title, two.lines, two.target], ['2 új üzenet', ['Kovács Anna: Szülői értekezlet', 'Kirándulás'], undefined], 'several: the list')
  // a test: its lesson's time only when certain (the day's only lesson of its subject, with its number)
  const day = '2026-12-01T09:00:00+01:00'
  const t = { Uid: 't3', Tantargy: subj('történelem'), Datum: day, OrarendiOraOraszama: 2, Temaja: 'Reformkor', Modja: { Leiras: 'Szóbeli felelet' } }
  const base = changes(null, data({ tests: [] }), now).state
  const lessons = [lesson('L2', day, { Tantargy: subj('történelem'), Oraszam: 2 })]
  const sure = changes(base, data({ tests: [t], lessons }), now).alerts[0]
  assert.deepEqual([sure.title, sure.lines, link(sure.id, sure.day, sure.target)],
    ['Új számonkérés: Történelem', ['Szóbeli felelet · Reformkor', 'Kedd, dec. 1., 2. óra · 9:00–9:45'], 'firka://more/tests/t3'])
  const unsure = changes(base, data({ tests: [t], lessons: [...lessons, lesson('L2b', day, { Tantargy: subj('történelem'), Oraszam: 2 })] }), now).alerts[0]
  assert.deepEqual(unsure.lines, ['Szóbeli felelet · Reformkor', 'Kedd, dec. 1., 2. óra'], 'two candidates: no time, KRÉTA\'s own number (#189)')
})

test('#190 #196 a test lesson only by real ids; an unusable date or time range is left out, never invented', () => {
  const day = '2026-12-01T08:00:00+01:00'
  const base = changes(null, data({ tests: [], homework: [] }), now).state
  const test1 = (extra = {}) => ({ Uid: 't1', Tantargy: { Nev: 'matematika' }, Datum: day, Temaja: 'Törtek', ...extra })
  const physics = (extra = {}) => lesson('L1', day, { Tantargy: { Nev: 'fizika' }, ...extra })
  const when = (t, ls) => changes(base, data({ tests: [t], lessons: ls }), now).alerts[0].lines[1]
  // #190 missing, null or empty subject ids (and links) are no identity: the day alone
  for (const id of [undefined, null, '', '  ']) {
    assert.equal(when(test1({ Tantargy: { Nev: 'matematika', Uid: id } }), [physics({ Tantargy: { Nev: 'fizika', Uid: id } })]), 'Kedd, dec. 1.', `subject id ${id}`)
    assert.equal(when(test1({ Uid: id }), [physics({ BejelentettSzamonkeresUid: id })]), 'Kedd, dec. 1.', `link ${id}`)
  }
  assert.equal(when(test1({ Tantargy: subj('matematika') }), [physics({ Tantargy: subj('fizika') })]), 'Kedd, dec. 1.', 'another subject')
  assert.equal(when(test1({ Tantargy: subj('matematika') }), [physics({ Tantargy: subj('matematika'), Oraszam: 1 })]), 'Kedd, dec. 1., 1. óra · 8:00–8:45', 'a real id')
  assert.equal(when(test1(), [physics({ BejelentettSzamonkeresUid: 't1', Oraszam: 1 })]), 'Kedd, dec. 1., 1. óra · 8:00–8:45', 'a real link')
  // #196 null end, an end before the start: no range
  const math = (extra) => lesson('L2', day, { Tantargy: subj('matematika'), Oraszam: 1, ...extra })
  assert.equal(when(test1({ Tantargy: subj('matematika') }), [math({ VegIdopont: null })]), 'Kedd, dec. 1., 1. óra')
  assert.equal(when(test1({ Tantargy: subj('matematika') }), [math({ VegIdopont: '2026-12-01T06:00:00+01:00' })]), 'Kedd, dec. 1., 1. óra')
  assert.equal(when(test1({ Datum: null }), []), undefined, 'a test without a date: no date line')
  // a homework deadline that is null, empty or not a date is unknown, not 1 January 1970
  for (const due of [null, '', 'soon', 0]) {
    const h = changes(base, data({ homework: [{ Uid: 'h1', Tantargy: subj('matematika'), HataridoDatuma: due }] }), now).alerts[0]
    assert.deepEqual(h.lines, ['Határidő: nem ismert'], `deadline ${due}`)
  }
  // a cancelled or substituted lesson without a usable end or start: no impossible range, and the poll goes on
  const { state } = changes(null, data({ lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now)
  const off = lesson('l1', '2026-12-02T08:00:00+01:00', { Allapot: { Nev: 'Elmaradt' }, Oraszam: 1 })
  const cancelledLines = (o) => changes(state, data({ lessons: [o] }), now).alerts.find((a) => a.id === 'cancelled')?.lines
  assert.deepEqual(cancelledLines(off), ['Szerda, 1. óra · 8:00–8:45'])
  assert.deepEqual(cancelledLines({ ...off, VegIdopont: '2026-12-02T06:00:00+01:00' }), ['Szerda, 1. óra · 8:00'], 'an end before the start')
  assert.equal(cancelledLines({ ...off, VegIdopont: null }), undefined, 'without an end it is not known to be ahead: not announced (as before)')
  const sub = lesson('l3', '2026-12-02T08:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna', KezdetIdopont: 'x' })
  assert.doesNotThrow(() => changes(state, data({ lessons: [sub, { ...sub, Uid: 'l4' }] }), now), 'several substitutions, one without a start')
})

test('#204 a line without a topic or mode has no empty separator; the first meaningful one counts; a blank room adds nothing', () => {
  const day = '2026-12-01T09:00:00+01:00'
  const base = changes(null, data({ tests: [] }), now).state
  const t = (Uid, extra) => ({ Uid, Tantargy: subj('matematika'), Datum: day, ...extra })
  const many = changes(base, data({ tests: [t('a', {}), t('b', { Temaja: '', Modja: { Leiras: 'Felelet' } }),
    t('c', { Temaja: 'Törtek', Modja: { Leiras: 'Felelet' } }), t('d', { Temaja: '  ', Modja: { Leiras: ' ' } })] }), now).alerts[0]
  assert.deepEqual(many.lines, ['Matematika · kedd, dec. 1.', 'Matematika: Felelet · kedd, dec. 1.', 'Matematika: Törtek · kedd, dec. 1.',
    'Matematika · kedd, dec. 1.'])
  const one = (extra) => changes(base, data({ tests: [t('x', extra)] }), now).alerts[0].lines[0]
  assert.equal(one({ Temaja: ' ', Modja: { Leiras: 'Felelet' } }), 'Felelet')
  assert.equal(one({ Temaja: '  ', Modja: { Leiras: ' ' } }), 'Számonkérés')
  const { state } = changes(null, data({ lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now)
  const sub = changes(state, data({ lessons: [lesson('s', '2026-12-01T08:55:00+01:00', { HelyettesTanarNeve: 'Kiss Anna', TeremNeve: '  ', Oraszam: 2 })] }), now).alerts[0]
  assert.equal(sub.lines[0], 'Kedd, 2. óra · 8:55–9:40')
})

test('a tap on a notification opens Firka on the tab it is about', () => {
  assert.equal(link(undefined), undefined)
})

test('a timetable change opens its school day: one alert per day, other alerts just their tab', () => {
  const { state } = changes(null, data({ lessons: [lesson('l0', '2026-11-27T08:00:00+01:00')] }), now)
  const wed = lesson('l1', '2026-12-02T08:00:00+01:00', { HelyettesTanarNeve: 'Kiss Anna' })
  const tue = lesson('l2', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Nagy Béla' })
  const off = lesson('l3', '2026-12-03T07:15:00+01:00', { Allapot: { Nev: 'Elmaradt' } })
  const r = changes(state, data({ lessons: [wed, tue, off], grades: [] }), now)
  assert.deepEqual(r.alerts.map((a) => [a.id, a.day, a.lines.length]),
    [['cancelled', '2026-12-03', 1], ['substituted', '2026-12-01', 2], ['substituted', '2026-12-02', 2]])  // a substitution: when, then who
  assert.match(r.alerts[1].lines.join('\n'), /Nagy Béla/)
  assert.match(r.alerts[2].lines.join('\n'), /Kiss Anna/)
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
  // a baseline with a lesson in the week the fake answers (a week answered empty where it had one would be held back)
  writeFileSync(join(d, 'state.json'), JSON.stringify(changes(null, data({ grades: known, lessons: [lesson('l0', '2026-11-30T08:00:00+01:00')] }), now).state))
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => [m.click, m.message]), [['firka://timetable/2026-12-01', 'Kedd · 9:00–9:45\nHelyettesít: Nagy Béla']])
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

test('a saved "private" from an earlier build changes nothing: Meglepetés jegyek alone decides what a grade alert says', () => {
  const { state } = changes(null, data({ grades: [grade('g1')] }), now)
  const d = data({ grades: [grade('g1'), grade('g2', 'irodalom', 4)] })
  assert.deepEqual(lines(changes(state, d, now, { surprise: true, private: true }).alerts), ['Új jegy érkezett', 'Irodalom: új jegy'])
  assert.deepEqual(lines(changes(state, d, now, { surprise: false, private: true }).alerts), ['Új jegy érkezett', 'Irodalom: 4'])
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
  assert.deepEqual(await st.json(), { ...status, loggedIn: true, account: { iss: 'klik1', user: 'diak' }, generation: 0, healthy: false,
    features: ['pause'], paused: false, state: 'starting' }, 'which account it polls, and whether it polled that login well (not yet here)')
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
  // round 11: a failed poll is unhealthy at once (it stopped before doing its work), no grace hour
  assert.deepEqual(await health(), [503, 'the last poll failed: KRÉTA 500'], 'a failure after a good poll: unhealthy at once')
  record(status, 'ok')
  assert.deepEqual(await health(), [200, 'ok'], 'a full poll clears it')
  // the hour still ends a good poll's health when polls stop coming (the loop stuck)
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
  const f = await fakes({ homework: [{ Uid: 'h1', Tantargy: subj('fizika') }], ntfyFails: (m) => down && m.title.startsWith('Új házi feladat') })
  t.after(f.close)
  const d = dir()
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett'])
  down = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.deepEqual(f.sent.map((m) => kindOf(m.title)), ['Új jegy érkezett', 'Új házi feladat'])
  // and after a restart (state read back from the file) nothing is sent again
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok')
})

test('a new absence already unexcused, its alert out, the "became unexcused" one failing: next poll it is not taken for a change', async (t) => {
  const abs = (uid, state) => ({ Uid: uid, Tantargy: subj('kémia'), IgazolasAllapota: state, Tipus: { Nev: 'hianyzas' } })
  let down = true
  const f = await fakes({ absences: [abs('y', 'Igazolatlan'), abs('x', 'Igazolatlan')], ntfyFails: (m) => down && m.title.startsWith('Igazolatlan lett') })
  t.after(f.close)
  const d = dir()
  // known before: both grades, and y waiting to be excused
  writeFileSync(join(d, 'state.json'), JSON.stringify(changes(null, data({ grades: [grade('g1'), grade('g2', 'történelem')], absences: [abs('y', 'Igazolando')] }), now).state))
  await assert.rejects(pollOnce(d, { k: f.k, ntfy: f.ntfy, now }))
  assert.deepEqual(f.sent.map((m) => kindOf(m.title)), ['Új hiányzás'])
  down = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), '1 sent')
  assert.deepEqual(f.sent.slice(1).map((m) => [m.title, m.message]), [['Igazolatlan lett: Kémia', 'hiányzás']], 'y only: x was new, already announced')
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
  assert.ok(all.includes('Elmarad: Matematika'), 'the cancelled lesson is still announced')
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

test('an unreadable optional mailbox keeps its baseline while the poll completes (partial: messages are on, so its coverage is missing)', async (t) => {
  const d = dir({ expired: false })
  const state = readJSON(join(d, 'state.json'), {})
  state.messages = ['n1']
  state.sources = ['n']
  writeFileSync(join(d, 'state.json'), JSON.stringify(state))
  t.mock.method(globalThis, 'fetch', async (url) => Response.json(
    String(url).includes('FaliujsagElemek') ? [null] : []))
  const k = { api: () => 'https://fixture.test', inbox: 'https://fixture.test' }
  assert.equal(await pollOnce(d, { k, now }), 'partial: ok')
  assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['n1'])
})

/** KRÉTA and ntfy behind a mocked fetch: `answer(path, query)` gives the JSON (or a number: that HTTP status). */
function kretaMock(t, answer, ntfyStatus = () => 200) {
  const sent = []
  t.mock.method(globalThis, 'fetch', async (url, opts) => {
    const u = new URL(String(url))
    if (u.host === 'ntfy.test') {
      const m = JSON.parse(opts.body), code = await ntfyStatus(m)   // a promise: answered when it settles
      // 'hang': no answer until the publish times out (whether ntfy took it is unknown)
      if (code === 'hang') return new Promise((_, fail) => (opts.signal.aborted ? fail(opts.signal.reason) : opts.signal.addEventListener('abort', () => fail(opts.signal.reason))))
      if (code >= 300) return new Response('', { status: code })
      sent.push(m); return Response.json({})
    }
    const a = answer(u.pathname, Object.fromEntries(u.searchParams))
    return typeof a === 'number' ? new Response('', { status: a }) : Response.json(a)
  })
  return { sent, k: { idp: 'https://kreta.test', api: () => 'https://kreta.test', inbox: 'https://kreta.test' }, ntfy: { url: 'https://ntfy.test', topic: 't', token: 'tk' } }
}
const freshDir = () => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', accessToken: 'a0', refreshToken: 'r0', expiry: Date.now() + 3600e3 }))
  return d
}

test('one timetable week failing holds back neither the grades nor the other week, and keeps its own baseline', async (t) => {
  // the current week is asked from Sunday the 22nd, next week from the 29th (KRÉTA filters by the UTC date)
  for (const [failing, other] of [['2026-11-29', '2026-11-22'], ['2026-11-22', '2026-11-29']]) {
    const d = freshDir()
    const base = { '2026-11-22': lesson('c1', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' }),   // Friday
      '2026-11-29': lesson('n1', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' }) }                // next Tuesday
    const sub = (week, name) => ({ ...base[week], HelyettesTanarNeve: name })
    // poll by poll: grades, and each week's answer (a number is an HTTP error)
    const polls = [
      { grades: ['old'], weeks: { [failing]: base[failing], [other]: base[other] } },
      { grades: ['old', 'new'], weeks: { [failing]: 500, [other]: sub(other, 'Kiss Anna') } },
      { grades: ['old', 'new'], weeks: { [failing]: base[failing], [other]: sub(other, 'Kiss Anna') } },   // back, unchanged
      { grades: ['old', 'new'], weeks: { [failing]: sub(failing, 'Nagy Béla'), [other]: sub(other, 'Kiss Anna') } },
    ]
    let n = 0
    const f = kretaMock(t, (path, q) => {
      if (path.endsWith('/Ertekelesek')) return polls[n].grades.map((g) => grade(g, g === 'new' ? 'fizika' : 'irodalom'))
      if (path.endsWith('/OrarendElemek')) { const w = polls[n].weeks[q.datumTol]; return typeof w === 'number' ? w : [w] }
      return []
    })
    const poll = async () => { const r = await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }); n++; return r }
    assert.equal(await poll(), 'ok', 'the baseline')
    const r = await poll()
    assert.match(r, /^partial/, `${failing} failing: said to be partial: ${r}`)
    assert.deepEqual(f.sent.map((m) => kindOf(m.title)), ['Új jegy érkezett', 'Helyettesítés'], `${failing} failing: the grade and the other week`)
    const saved = readJSON(join(d, 'state.json'), {})
    assert.deepEqual(saved.grades, ['old', 'new'])
    assert.deepEqual(saved.subst, { c1: other === '2026-11-22' ? 'Kiss Anna' : 'Demo', n1: other === '2026-11-29' ? 'Kiss Anna' : 'Demo' },
      `${failing} failing: its baseline stays`)
    assert.equal(await poll(), 'ok', `${failing} back unchanged: no news`)
    assert.equal(await poll(), '1 sent', `${failing}: a real change later is news`)
    assert.match(f.sent.at(-1).message, /Nagy Béla/)
    t.mock.restoreAll()
  }
  const status = startStatus()
  record(status, 'partial: 1 sent', new Date(now), null)
  assert.equal(status.lastOk, null, "a partial poll doesn't make /health ok: the phone keeps its own timetable alerts")
})

test('an empty timetable after a full one is suspect: the substitution and cancellation baselines stay, so nothing comes back as news', () => {
  for (const [kind, extra, id] of [['substitution', { HelyettesTanarNeve: 'Demo' }, 'substituted'], ['cancellation', { Allapot: { Nev: 'Elmaradt' } }, 'cancelled']]) {
    const L = lesson('L', '2026-11-27T09:00:00+01:00', extra)
    const first = changes(null, data({ lessons: [L] }), now)
    const second = changes(first.state, data({ lessons: [] }), now)   // KRÉTA answered empty (a stale session)
    assert.deepEqual(second.alerts, [])
    assert.deepEqual([second.state.subst, second.state.cancelled], [first.state.subst, first.state.cancelled], `${kind}: kept`)
    const back = changes(second.state, data({ lessons: [L] }), now)
    assert.deepEqual(back.alerts, [], `${kind}: unchanged, not announced again`)
    const other = { ...L, HelyettesTanarNeve: 'Kiss Anna', Allapot: undefined }
    if (id === 'substituted') assert.deepEqual(changes(second.state, data({ lessons: [other] }), now).alerts.map((a) => a.id), ['substituted'], 'a real change is')
    // a state.json from before weeks were kept apart: the first poll after the update answered empty
    const { weeks, ...older } = first.state
    const timetable = { '2026-11-23': [], '2026-11-30': [] }
    const blank = changes(older, data({ timetable, lessons: [] }), now)
    const full = changes(blank.state, data({ timetable: { ...timetable, '2026-11-23': [L] }, lessons: [L] }), now)
    assert.deepEqual(full.alerts, [], `${kind}: an older state.json keeps it too`)
  }
})

test('a week leaving the polling window leaves the state; a week entering it announces its changes, as the phone does for lessons it never had', () => {
  const thisWeek = lesson('a', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' })
  const nextWeek = lesson('b', '2026-12-01T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' })
  const timetable = (weeks) => ({ timetable: weeks, lessons: Object.values(weeks).flat() })
  const first = changes(null, data(timetable({ '2026-11-23': [thisWeek], '2026-11-30': [nextWeek] })), now)
  const monday = new Date('2026-11-30T10:00:00+01:00')   // a week on: the window is 30 Nov and 7 Dec
  const later = lesson('c', '2026-12-08T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' })
  const r = changes(first.state, data(timetable({ '2026-11-30': [nextWeek], '2026-12-07': [later] })), monday)
  assert.deepEqual(r.alerts.map((a) => [a.id, a.day, a.uids]), [['substituted', '2026-12-08', ['c']]], "the new week's substitution is news, b isn't")
  assert.deepEqual(Object.keys(r.state.subst).sort(), ['b', 'c'], "the week that left isn't kept")
  assert.deepEqual(Object.keys(r.state.weeks).sort(), ['2026-11-30', '2026-12-07'])
})

test('a poll answered empty for both weeks keeps the saved substitution: the next full answer announces nothing', async (t) => {
  const d = freshDir()
  const L = lesson('L', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' })
  let empty = false
  const f = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (empty || q.datumTol !== '2026-11-22' ? [] : [L])
    : path.endsWith('/Ertekelesek') ? [grade('g1')] : [])
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok')
  empty = true
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'partial: ok', 'held back: not a full poll')
  assert.deepEqual(readJSON(join(d, 'state.json'), {}).subst, { L: 'Demo' }, 'saved through the empty answer')
  empty = false
  assert.equal(await pollOnce(d, { k: f.k, ntfy: f.ntfy, now }), 'ok')
  assert.equal(f.sent.length, 0)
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
  assert.ok(!notify(prefsFor(d)).some((l) => l.includes('Matematika')), "A's hidden lesson")

  saveLogin(d, grant, who('B'))
  const b = notify(prefsFor(d))
  assert.ok(b.includes('Fizika: új jegy'), `B on the defaults, got ${b}`)
  assert.ok(b.includes('Elmarad: Matematika'), "A's hidden lesson isn't hidden for B")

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

test('a partial poll after a good one is not healthy: the phone takes over until a full poll, the last good time stays', async (t) => {
  const d = mkdtempSync(join(tmpdir(), 'firka-push-'))
  writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', user: 'diak', loginId: 'L' }))
  const status = startStatus()
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const get = (p) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
  const verdict = async () => [(await get('/health')).status, (await (await get('/api/status')).json()).healthy]
  const at = (min) => new Date(Date.now() - min * 60e3)

  record(status, 'ok', at(10), 'L')
  assert.deepEqual(await verdict(), [200, true], 'a good poll')
  const good = status.lastOk
  record(status, 'partial: 1 sent', at(5), 'L')
  assert.deepEqual(await verdict(), [503, false], 'a week missed: the phone announces (all kinds, as when the server is down)')
  assert.match(healthy(status, { loginId: 'L' }, at(5)), /timetable week/)
  assert.equal(status.lastOk, good, 'the last full poll is still told, for diagnosis')
  record(status, new Error('KRÉTA: HTTP 500'), at(3), 'L')
  assert.deepEqual(await verdict(), [503, false], 'an error after it: the week is still missing')
  record(status, 'ok', at(1), 'L')
  assert.deepEqual(await verdict(), [200, true], 'a full poll again: the server serves')
})

test('a delivery failing midway keeps the old baseline of every week: a retry sends only what is still news', async (t) => {
  const kinds = { substitution: { known: { HelyettesTanarNeve: 'Demo' }, news: { HelyettesTanarNeve: 'Kiss Anna' } },
    cancellation: { known: { Allapot: { Nev: 'Elmaradt' } }, news: { Allapot: { Nev: 'Elmaradt' } } } }
  // the delivered alert's day and the failing one's: in two weeks, or two days of one week
  const layouts = { 'across weeks': ['2026-11-27', '2026-12-01'], 'one week': ['2026-11-26', '2026-11-27'] }
  for (const [kind, x] of Object.entries(kinds)) for (const [layout, [dayA, dayB]] of Object.entries(layouts)) for (const from of ['legacy', 'migrated', 'migrated, uneven weeks']) {
    const what = `${kind}, ${layout}, ${from} state.json`
    const at = (day, h) => `${day}T${h}:00:00+01:00`
    const L = (uid, day, h, extra) => lesson(uid, at(day, h), { Tantargy: subj(uid), ...extra })
    // uneven: the first week has two lessons it knew, the second one
    const known = [L('known-a', dayA, 11, x.known), L('known-b', dayB, 11, x.known), ...(from.includes('uneven') ? [L('known-c', dayA, '08', {})] : [])]
    const all = [...known, L('new-a', dayA, 12, x.news), L('new-b', dayB, 12, x.news)]
    let lessons = known, ntfyDown = false
    const d = freshDir()
    const f = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek')
      ? lessons.filter((o) => weekStart(o) === q.datumTol) : [],
    (m) => (ntfyDown && /new-b/i.test(`${m.title}\n${m.message}`) ? 500 : 200))
    const poll = () => pollOnce(d, { k: f.k, ntfy: f.ntfy, now })
    if (from === 'legacy') {
      writeFileSync(join(d, 'state.json'), JSON.stringify({ grades: [], homework: [], tests: [], absences: [], lessons: 2,
        cancelled: kind === 'cancellation' ? ['known-a', 'known-b'] : [], subst: kind === 'substitution' ? { 'known-a': 'Demo', 'known-b': 'Demo' } : {} }))
    } else {
      assert.equal(await poll(), 'ok', `${what}: the baseline`)
    }
    lessons = all; ntfyDown = true
    await assert.rejects(poll(), /ntfy: HTTP 500/, `${what}: the second alert fails`)
    assert.equal(f.sent.length, 1, `${what}: the first alert went out`)
    assert.match(`${f.sent[0].title}\n${f.sent[0].message}`, /new-a/i)
    ntfyDown = false
    assert.equal(await poll(), '1 sent', `${what}: the retry`)
    assert.equal(f.sent.length, 2)
    assert.match(`${f.sent[1].title}\n${f.sent[1].message}`, /new-b/i, `${what}: the one that failed`)
    assert.doesNotMatch(f.sent[1].message, /known/i, `${what}: nothing known before`)
    assert.equal(await poll(), 'ok', `${what}: then nothing`)
    const counts = Object.fromEntries(Object.entries(Object.groupBy(all, weekStart)).map(([k, ls]) => [day1(k), ls.length]))
    assert.deepEqual(Object.fromEntries(Object.entries(readJSON(join(d, 'state.json'), {}).weeks).map(([k, w]) => [k, w.lessons]).filter(([, n]) => n)),
      counts, `${what}: each week's own count`)
    t.mock.restoreAll()
  }
})
/** The Monday after a YYYY-MM-DD Sunday. */
const day1 = (sunday) => { const t = new Date(`${sunday}T12:00`); t.setDate(t.getDate() + 1); return t.toISOString().slice(0, 10) }
/** The Sunday (UTC date) KRÉTA is asked a lesson's week from, as fetchAll asks it. */
function weekStart(o) {
  const t = new Date(o.KezdetIdopont), monday = new Date(t)
  monday.setDate(t.getDate() - ((t.getDay() + 6) % 7))
  monday.setDate(monday.getDate() - 1)
  return `${monday.getFullYear()}-${String(monday.getMonth() + 1).padStart(2, '0')}-${String(monday.getDate()).padStart(2, '0')}`
}

test('a week new to the window answered empty is recorded empty, also when a delivery fails midway: no lessons are made up for it', async (t) => {
  for (const next of ['empty', 'unavailable']) {
    const d = freshDir()
    writeFileSync(join(d, 'state.json'), JSON.stringify({ grades: [], homework: [], tests: [], absences: [], lessons: 1, cancelled: [], subst: {},
      weeks: { '2026-11-23': { lessons: 1, cancelled: [], subst: {} } } }))   // already migrated; nothing of 30 Nov yet
    let ntfyDown = true
    const f = kretaMock(t, (path, q) => {
      if (path.endsWith('/OrarendElemek')) return q.datumTol === '2026-11-22' ? [lesson('L', '2026-11-27T09:00:00+01:00')] : next === 'empty' ? [] : 500
      if (path.endsWith('/Ertekelesek')) return [grade('g', 'fizika')]
      if (path.endsWith('/HaziFeladatok')) return [{ Uid: 'h', Tantargy: subj('kemia') }]
      return []
    }, (m) => (ntfyDown && m.title.startsWith('Új házi feladat') ? 500 : 200))
    const poll = () => pollOnce(d, { k: f.k, ntfy: f.ntfy, now })
    const week = () => readJSON(join(d, 'state.json'), {}).weeks?.['2026-11-30']
    await assert.rejects(poll(), /ntfy: HTTP 500/, `${next}: the homework alert fails`)
    assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett'])
    assert.ok(!week()?.lessons, `${next}: saved midway, the new week has no lessons it never had: ${JSON.stringify(week())}`)
    ntfyDown = false
    assert.equal(await poll(), next === 'empty' ? '1 sent' : 'partial: 1 sent', `${next}: the retry`)
    assert.deepEqual(f.sent.map((m) => kindOf(m.title)), ['Új jegy érkezett', 'Új házi feladat'], `${next}: the grade once, the homework once`)
    if (next === 'empty') assert.equal(week()?.lessons, 0, 'the confirmed empty week is recorded as such')
    else assert.ok(!week()?.lessons, 'unavailable: nothing known of it')
    assert.equal(readJSON(join(d, 'state.json'), {}).weeks['2026-11-23'].lessons, 1)
    t.mock.restoreAll()
  }
})

test('a week answered empty where it had lessons is held back: the poll is partial and not healthy until a full one; a known empty week, and one confirmed empty while the session answers lessons, are not', async (t) => {
  const d = freshDir()
  const status = startStatus()
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const get = (p) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
  const L = lesson('L', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' })   // this week, substituted
  const M = lesson('M', '2026-12-01T09:00:00+01:00')                                   // next week
  let weeks, grades = ['g1']
  const f = { sent: [] }   // what ntfy got, all polls
  const step = async (w, what) => {
    weeks = w
    const m = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? weeks[0] : weeks[1])
      : path.endsWith('/Ertekelesek') ? grades.map((g) => grade(g)) : [])
    // the api server is reached through the real fetch: restore it around the HTTP checks
    const r = await pollOnce(d, { k: m.k, ntfy: m.ntfy, now })
    f.sent.push(...m.sent)
    record(status, r, new Date(), null)
    t.mock.restoreAll()
    const verdict = [(await get('/health')).status, (await (await get('/api/status')).json()).healthy]
    return { r, verdict, saved: readJSON(join(d, 'state.json'), {}), what }
  }
  let s = await step([[L], []], 'baseline: lessons this week, next week known empty')
  assert.deepEqual([s.r, s.verdict], ['ok', [200, true]], s.what)
  grades = ['g1', 'g2']
  s = await step([[], []], 'KRÉTA answers both weeks empty (a stale session)')
  assert.match(s.r, /^partial/, `${s.what}: ${s.r}`)
  assert.deepEqual(s.verdict, [503, false], `${s.what}: the phone takes over`)
  assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett'], `${s.what}: the new grade still goes`)
  assert.deepEqual(s.saved.grades, ['g1', 'g2'], `${s.what}: and is saved`)
  assert.deepEqual([s.saved.weeks['2026-11-23'].lessons, s.saved.subst], [1, { L: 'Demo' }], `${s.what}: the baseline kept`)
  s = await step([[], []], 'the same again')
  assert.match(s.r, /^partial/, `${s.what}: never confirmed without lessons answered anywhere`)
  s = await step([[L], []], 'back')
  assert.deepEqual([s.r, s.verdict], ['ok', [200, true]], `${s.what}: unchanged substitution not announced, healthy`)
  assert.equal(f.sent.length, 1)
  s = await step([[], [M]], 'this week emptied, next week answers a lesson')
  assert.match(s.r, /^partial/, `${s.what}: suspect the first time`)
  s = await step([[], [M]], 'the same on the next poll')
  assert.deepEqual([s.r, s.verdict], ['ok', [200, true]], `${s.what}: confirmed: accepted and healthy`)
  assert.equal(s.saved.weeks['2026-11-23'].lessons, 0, `${s.what}: recorded empty`)
  s = await step([[], [M]], 'and stays so')
  assert.equal(s.r, 'ok')
  assert.equal(f.sent.length, 1, 'nothing announced along the way')
})

test('a poll whose delivery fails still tells that timetable weeks were held back: not healthy until a full poll; the alerts are retried, each sent once', async (t) => {
  const L = lesson('L', '2026-11-27T09:00:00+01:00')
  // [what, the alert ntfy refuses, this week's and next week's answer in the bad poll]
  for (const [what, refused, bad] of [['grade refused, both weeks empty', 'Új jegy érkezett', [[], []]],
    ['homework refused after the grade went, both weeks empty', 'Új házi feladat', [[], []]],
    ['grade refused, next week HTTP 500', 'Új jegy érkezett', [[L], 500]]]) {
    const d = freshDir()
    const status = startStatus()
    const srv = createServer(api(d, 'owner@example.com', status))
    await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
    const get = (p) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
    let weeks = [[L], []], grades = ['g1'], homework = [], refusing = false
    const sent = []
    const poll = async () => {
      const m = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? weeks[0] : weeks[1])
        : path.endsWith('/Ertekelesek') ? grades.map((g) => grade(g)) : path.endsWith('/HaziFeladatok') ? homework.map((h) => ({ Uid: h, Tantargy: subj('kemia') })) : [],
      (msg) => (refusing && msg.title.startsWith(refused) ? 500 : 200))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now })
      sent.push(...m.sent.map((x) => x.title))
      t.mock.restoreAll()   // the api is asked through the real fetch
      return [(await get('/health')).status, (await (await get('/api/status')).json()).healthy]
    }
    assert.deepEqual(await poll(), [200, true], `${what}: the baseline, healthy`)
    weeks = bad; grades = ['g1', 'g2']; homework = what.startsWith('homework') ? ['h'] : []; refusing = true
    assert.deepEqual(await poll(), [503, false], `${what}: held back and ntfy failing: not healthy (${status.result})`)
    assert.match(status.result, /ntfy: HTTP 500/)
    refusing = false
    assert.deepEqual(await poll(), [503, false], `${what}: delivered now, the timetable still held back`)
    const expected = what.startsWith('homework') ? ['Új jegy érkezett', 'Új házi feladat: Kemia'] : ['Új jegy érkezett']
    assert.deepEqual(sent, expected, `${what}: each alert once`)
    weeks = [[L], []]
    assert.deepEqual(await poll(), [200, true], `${what}: a full poll: healthy again`)
    assert.deepEqual(sent, expected, `${what}: nothing more`)
  }
})

test('a week is accepted as emptied only after two empty answers in a row with lessons answered elsewhere: an unavailable or all-empty answer breaks the run, the baseline stays', () => {
  const A = '2026-11-23', B = '2026-11-30'
  const L = lesson('L', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' }), M = lesson('M', '2026-12-01T09:00:00+01:00')
  const tt = (a, b) => data({ timetable: { [A]: a, [B]: b }, lessons: [...(a ?? []), ...(b ?? [])] })
  let st
  const poll = (a, b) => { const r = changes(st, tt(a, b), now); st = r.state; return r }
  const kept = (what) => assert.deepEqual([st.weeks[A].lessons, st.weeks[A].subst], [1, { L: 'Demo' }], `${what}: A's baseline kept`)

  st = changes(null, tt([L], [M]), now).state
  assert.deepEqual(poll([], []).held, [A, B], 'all empty: both held')
  assert.deepEqual(poll(null, [M]).held, [A], 'A unavailable')
  assert.deepEqual(poll([], [M]).held, [A], 'the first qualifying empty answer after the break: still held')
  kept('after one qualifying answer')
  const r = poll([], [M])
  assert.deepEqual([r.held, r.alerts], [[], []], 'the second one in a row: accepted, nothing announced')
  assert.equal(st.weeks[A].lessons, 0)

  st = changes(null, tt([L], [M]), now).state
  poll([], [M])
  assert.deepEqual(poll([], []).held, [A, B], 'an all-empty answer in between')
  assert.deepEqual(poll([], [M]).held, [A], 'breaks the run too')
  kept('after the break')

  st = changes(null, tt([L], [M]), now).state
  poll([], [M])
  const back = poll([L], [M])
  assert.deepEqual([back.held, back.alerts], [[], []], 'lessons back: accepted, the unchanged substitution not announced')
  assert.equal(st.weeks[A].suspect, undefined, 'and the run is over')
  assert.deepEqual(poll([], [M]).held, [A], 'a new empty answer starts a new run')
})

test('the run of empty answers counts only polls whose state was saved: one with a failed delivery adds nothing', async (t) => {
  const d = freshDir()
  const L = lesson('L', '2026-11-27T09:00:00+01:00'), M = lesson('M', '2026-12-01T09:00:00+01:00')
  let weeks = [[L], [M]], grades = ['g1'], refusing = false
  const f = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? weeks[0] : weeks[1])
    : path.endsWith('/Ertekelesek') ? grades.map((g) => grade(g)) : [], () => (refusing ? 500 : 200))
  const poll = () => pollOnce(d, { k: f.k, ntfy: f.ntfy, now })
  const weekA = () => readJSON(join(d, 'state.json'), {}).weeks['2026-11-23']
  assert.equal(await poll(), 'ok')
  weeks = [[], [M]]; grades = ['g1', 'g2']; refusing = true
  await assert.rejects(poll(), /ntfy: HTTP 500/)
  assert.deepEqual([weekA().lessons, weekA().suspect], [1, undefined], 'not saved: not counted')
  refusing = false
  assert.equal(await poll(), 'partial: 1 sent', 'the first counted empty answer, the grade sent now')
  assert.equal(weekA().lessons, 1)
  assert.equal(await poll(), 'ok', 'the second in a row: accepted')
  assert.equal(weekA().lessons, 0)
  assert.deepEqual(f.sent.map((m) => m.title), ['Új jegy érkezett'])
})

test("a saved suspect marker is evidence only as a count: an older server's true/false, or none, counts nothing", async (t) => {
  const L = lesson('L', '2026-11-27T09:00:00+01:00', { HelyettesTanarNeve: 'Demo' }), M = lesson('M', '2026-12-01T09:00:00+01:00')
  for (const marker of [true, false, undefined, 0, 1]) {
    for (const end of ['emptied', 'back']) {
      const what = `suspect: ${marker}, ${end}`
      const d = freshDir()
      const A = { lessons: 1, cancelled: [], subst: { L: 'Demo' }, ...(marker === undefined ? {} : { suspect: marker }) }
      writeFileSync(join(d, 'state.json'), JSON.stringify({ grades: [], homework: [], tests: [], absences: [], lessons: 2, cancelled: [],
        subst: { L: 'Demo' }, weeks: { '2026-11-23': A, '2026-11-30': { lessons: 1, cancelled: [], subst: {} } } }))
      let first = []
      const f = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? first : [M]) : [])
      const poll = () => pollOnce(d, { k: f.k, ntfy: f.ntfy, now })
      const weekA = () => readJSON(join(d, 'state.json'), {}).weeks['2026-11-23']
      if (marker === 1) {
        assert.equal(await poll(), 'ok', `${what}: a counted empty answer before: this second one is accepted`)
        assert.equal(weekA().lessons, 0)
      } else {
        assert.equal(await poll(), 'partial: ok', `${what}: the first counted empty answer is held`)
        assert.deepEqual([weekA().lessons, weekA().subst], [1, { L: 'Demo' }], `${what}: the baseline kept`)
        if (end === 'emptied') {
          assert.equal(await poll(), 'ok', `${what}: the second is accepted`)
          assert.equal(weekA().lessons, 0)
        } else {
          first = [L]
          assert.equal(await poll(), 'ok', `${what}: lessons back`)
          assert.deepEqual(f.sent, [], `${what}: the known substitution isn't announced again`)
        }
      }
      t.mock.restoreAll()
    }
  }
})

test('a delivery refused or timed out on a full poll: not healthy at once (the phone announces), Kuma sees the same; healthy again when a poll delivers all', async (t) => {
  const L = lesson('L', '2026-11-27T09:00:00+01:00'), M = lesson('M', '2026-12-01T09:00:00+01:00')
  for (const [what, refused, how] of [['grade refused', 'Új jegy érkezett', 500], ['grade timed out', 'Új jegy érkezett', 'hang'],
    ['homework refused after the grade went', 'Új házi feladat', 500]]) {
    const d = freshDir()
    const status = startStatus()
    const srv = createServer(api(d, 'owner@example.com', status))
    await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
    const get = (p) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
    let grades = ['g1'], homework = [], refusing = false
    const sent = []
    const poll = async () => {
      const m = kretaMock(t, (path, q) => path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? [L] : [M])
        : path.endsWith('/Ertekelesek') ? grades.map((g) => grade(g)) : path.endsWith('/HaziFeladatok') ? homework.map((h) => ({ Uid: h, Tantargy: subj('kemia') })) : [],
      (msg) => (refusing && msg.title.startsWith(refused) ? how : 200))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 50 })
      sent.push(...m.sent.map((x) => x.title))
      t.mock.restoreAll()
      return [(await get('/health')).status, (await (await get('/api/status')).json()).healthy]
    }
    assert.deepEqual(await poll(), [200, true], `${what}: the baseline`)
    const lastOk = status.lastOk
    grades = ['g1', 'g2']; homework = what.startsWith('homework') ? ['h'] : []; refusing = true
    assert.deepEqual(await poll(), [503, false], `${what}: a known delivery failure: the phone takes over at once (${status.result})`)
    assert.equal(status.missing, false, `${what}: the timetable was complete`)
    assert.equal(status.lastOk, lastOk, `${what}: the last good poll is still told`)
    assert.match(healthy(status, {}, new Date()), /deliver/, `${what}: said why`)
    refusing = false
    assert.deepEqual(await poll(), [200, true], `${what}: the next poll delivers: the server serves again`)
    const expected = what.startsWith('homework') ? ['Új jegy érkezett', 'Új házi feladat: Kemia'] : ['Új jegy érkezett']
    assert.deepEqual(sent, expected, `${what}: the refused one retried, the delivered one not repeated`)
    assert.deepEqual(await poll(), [200, true])
    assert.deepEqual(sent, expected)
  }
})

test('KRÉTA refusing the session: unhealthy at once, while the warning is still out and after it; a refused or timed-out warning is retried; a new login meanwhile keeps its token and health', async (t) => {
  for (const what of ['warning delivered', 'warning refused', 'warning timed out', 'new login while the warning is out, then refused', 'new login while the warning is out, then delivered']) {
    const d = freshDir()
    const login = (id) => writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', loginId: id, accessToken: `a-${id}`, refreshToken: `r-${id}`, expiry: Date.now() + 3600e3 }))
    login('L1')
    const status = startStatus()
    const srv = createServer(api(d, 'owner@example.com', status))
    await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
    // the endpoints as the phone (/api/status) and Uptime Kuma (/health) see them; the real fetch, not the mocked one
    const real = globalThis.fetch
    const look = async () => {
      const at = (p) => real(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
      const st = await (await at('/api/status')).json()
      return [(await at('/health')).status, st.healthy, st.loggedIn]
    }
    let expired = false, warn = () => 200
    const sent = []
    // a poll whose sign-out warning is held until `release(code)`; `look()` meanwhile sees the server mid-poll
    const poll = async (hold) => {
      let release, started
      const out = new Promise((r) => (started = r))
      const m = kretaMock(t, (path) => (path === '/connect/token' ? 400 : expired ? 401 : []),
        (msg) => (!/kijelentkezett/.test(msg.title) ? 200 : hold ? new Promise((ok) => { release = ok; started() }) : warn()))
      const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      if (hold) { await out; await hold(release) }
      await done
      sent.push(...m.sent.map((x) => x.title))
      t.mock.restoreAll()
      return look()
    }
    assert.deepEqual(await poll(), [200, true, true], `${what}: the baseline`)
    expired = true
    const code = what.endsWith('refused') ? 500 : what.endsWith('timed out') ? 'hang' : 200
    if (what.startsWith('new login')) {
      const after = await poll(async (release) => {
        assert.deepEqual(await look(), [503, false, true], `${what}: refused, the warning still out: unhealthy already`)
        login('L2')   // L2 signs in while L1's warning is out
        assert.deepEqual(await look(), [503, false, true], `${what}: L2 not polled yet`)
        release(code)
      })
      assert.deepEqual(after, [503, false, true], `${what}: L1's warning answered: L2 still not polled`)
      assert.equal(status.result, 'replaced', `${what}: the old login's late work is dropped`)
      assert.equal(readJSON(join(d, 'token.json'), {}).loginId, 'L2', `${what}: L2's token stays`)
      assert.match(healthy(status, { loginId: 'L2' }, new Date()), /no good poll for this login yet/, `${what}: nothing of L1's failure on L2`)
      expired = false
      assert.deepEqual(await poll(), [200, true, true], `${what}: L2's first good poll: healthy`)
      continue
    }
    const after = await poll(async (release) => {
      assert.deepEqual(await look(), [503, false, true], `${what}: refused, the warning still out: unhealthy already`)
      release(code)
    })
    if (what === 'warning delivered') {
      assert.deepEqual(after, [503, false, false], `${what}: signed out: unhealthy, the phone announces`)
      assert.equal(status.result, 'reauth')
      assert.ok(existsSync(join(d, 'token.dead.json')), `${what}: the token archived`)
      assert.deepEqual(sent, ['A Firka szerver kijelentkezett'])
      continue
    }
    assert.deepEqual(after, [503, false, true], `${what}: the warning failed: still unhealthy (${status.result})`)
    assert.equal(readJSON(join(d, 'token.json'), {}).loginId, 'L1', `${what}: kept, so the next poll tells again`)
    warn = () => code
    assert.deepEqual(await poll(), [503, false, true], `${what}: failing again: still unhealthy`)
    warn = () => 200
    assert.deepEqual(await poll(), [503, false, false], `${what}: told now, and signed out`)
    assert.ok(existsSync(join(d, 'token.dead.json')), `${what}: the token archived`)
    assert.deepEqual(sent, ['A Firka szerver kijelentkezett'], `${what}: the warning once`)
  }
})

test('a notification source unavailable, or answered empty where items were known, is missing coverage for an enabled kind: not healthy (the phone announces) until it answers; an empty source and a kind turned off are not', async (t) => {
  const L = lesson('L', '2026-11-24T09:00:00+01:00'), M = lesson('M', '2026-12-01T09:00:00+01:00')
  const letter = (n) => ({ azonosito: n, tipus: { kod: 'BEERKEZETT' }, uzenet: { targy: `Levél ${n}` } })
  const INBOX = '/postaladaelemek/sajat'
  const setup = (prefs) => {
    const d = freshDir()
    if (prefs) writeFileSync(join(d, 'prefs.json'), JSON.stringify({ kinds: prefs, account: { iss: 'klik1' }, client: 'c', version: 1 }))
    const status = startStatus()
    const srv = createServer(api(d, 'owner@example.com', status))
    t.after(() => srv.close())
    const sent = []
    const poll = async (answers) => {
      await new Promise((r) => (srv.listening ? r() : srv.listen(0, '127.0.0.1', r)))
      const m = kretaMock(t, (path, q) => {
        const hit = Object.keys(answers).find((k) => path.endsWith(k))
        if (hit) return answers[hit]
        return path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? [L] : [M]) : []
      })
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 50 })
      sent.push(...m.sent.map((x) => ({ title: x.title, message: x.message })))
      t.mock.restoreAll()
      const at = (p) => fetch(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
      const h = await at('/health')
      return [h.status, (await (await at('/api/status')).json()).healthy, await h.text()]
    }
    return { d, status, sent, poll }
  }

  // the reported sequence: the inbox fails while a grade comes; it comes back with a new letter
  {
    const { d, sent, poll, status } = setup()
    const g1 = grade('g1'), g2 = grade('g2', 'fizika')
    assert.deepEqual((await poll({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] })).slice(0, 2), [200, true], 'inbox: the baseline')
    const [code, ok, why] = await poll({ '/Ertekelesek': [g1, g2], [INBOX]: 500 })
    assert.deepEqual([code, ok], [503, false], `inbox down: not healthy, the phone announces (${why}; ${status.result})`)
    assert.match(why, /inbox/, 'inbox down: said which')
    assert.ok(readJSON(join(d, 'state.json'), {}).messages.includes('p1'), 'inbox down: its known letter kept')
    assert.deepEqual(sent, [{ title: 'Új jegy érkezett', message: 'Fizika: új jegy' }], 'inbox down: the grade still sent')
    assert.deepEqual((await poll({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1), letter(2)] })).slice(0, 2), [200, true], 'inbox back: healthy')
    assert.deepEqual(sent.slice(1), [{ title: 'Új üzenet', message: 'Levél 2' }], 'inbox back: the new letter once, the grade not again')
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['p1', 'p2'])
  }

  // every other source: failed (HTTP 500 or rows that aren't KRÉTA's) or empty where items were known; and what isn't missing
  const one = { Uid: 'x1', Tantargy: subj('kemia') }
  for (const [what, base, bad, expected, prefs] of [
    ['grades answered empty', { '/Ertekelesek': [grade('g1')] }, { '/Ertekelesek': [] }, /grades/],
    ['homework unavailable', { '/HaziFeladatok': [one] }, { '/HaziFeladatok': 500 }, /homework/],
    ['tests unavailable', { '/BejelentettSzamonkeresek': [one] }, { '/BejelentettSzamonkeresek': 500 }, /tests/],
    ['absences answered empty', { '/Mulasztasok': [one] }, { '/Mulasztasok': [] }, /absences/],
    ['notices unavailable', { '/FaliujsagElemek': [one] }, { '/FaliujsagElemek': 500 }, /notices/],
    ['notes not KRÉTA rows', { '/Feljegyzesek': [one] }, { '/Feljegyzesek': [null] }, /notes/],
    ['inbox answered empty', { [INBOX]: [letter(1)] }, { [INBOX]: [] }, /inbox/],
    ['inbox empty, as it was', { [INBOX]: [] }, { [INBOX]: [] }, null],
    ['inbox unavailable, messages turned off', { [INBOX]: [letter(1)] }, { [INBOX]: 500 }, null, { notifyMessages: false }],
    ['homework unavailable, homework turned off', { '/HaziFeladatok': [one] }, { '/HaziFeladatok': 500 }, null, { notifyHomework: false }],
  ]) {
    const { poll } = setup(prefs)
    assert.deepEqual((await poll(base)).slice(0, 2), [200, true], `${what}: the baseline`)
    const [code, ok, why] = await poll(bad)
    if (expected) {
      assert.deepEqual([code, ok], [503, false], `${what}: not healthy (${why})`)
      assert.match(why, expected, `${what}: said which`)
    } else assert.deepEqual([code, ok], [200, true], `${what}: nothing missing (${why})`)
    assert.deepEqual((await poll(base)).slice(0, 2), [200, true], `${what}: answered again: healthy`)
  }
})

test('a source that is really empty now stops being missing coverage after two empty answers beside other rows; its ids stay known, and a stale session, empty everywhere, never counts', () => {
  const G = [grade('g1')], one = (uid) => ({ Uid: uid, Tantargy: subj('kemia') }), msg = (id) => ({ id, title: `Cím ${id}` })
  const mail = (p = [], n = []) => ({ n, f: [], p })
  const run = (first) => {
    let { state } = changes(null, data(first), now)
    return (o, prefs) => { const r = changes(state, data(o), now, prefs); state = JSON.parse(JSON.stringify(r.state)); return r }
  }
  // the only announced test withdrawn, the only absence deleted, September's homework, the mailbox emptied
  for (const [what, full, empty] of [
    ['tests', { tests: [one('t1')] }, {}], ['absences', { absences: [one('a1')] }, {}], ['homework', { homework: [one('h1')] }, {}],
    ['inbox', { messages: mail([msg('p1')]) }, { messages: mail() }], ['notices', { messages: mail([], [msg('n1')]) }, { messages: mail() }],
  ]) {
    const poll = run({ grades: G, ...full })
    assert.deepEqual(poll({ grades: G, ...empty }).lacking, [what], `${what}: the first empty answer is suspect`)
    const accepted = poll({ grades: G, ...empty })
    assert.deepEqual([accepted.lacking, accepted.alerts], [[], []], `${what}: the second one, while grades came: really empty`)
    assert.deepEqual(poll({ grades: G, ...empty }).lacking, [], `${what}: and stays so`)
    assert.deepEqual(poll({ ...empty }).lacking, ['grades'], `${what}: known empty, also when nothing else answers`)
    assert.deepEqual(poll({ grades: G, ...full }).alerts, [], `${what}: what comes back was known`)
    assert.deepEqual(poll({ grades: G, ...empty }).lacking, [what], `${what}: emptied again: suspect again`)
  }
  {
    const poll = run({ grades: G, tests: [one('t1')] })
    poll({ grades: G }); poll({ grades: G })
    assert.deepEqual(lines(poll({ grades: G, tests: [one('t1'), one('t2')] }).alerts).slice(0, 1), ['Új számonkérés: Kemia'], 'a new one after it is news')
  }
  {
    const poll = run({ grades: G, tests: [one('t1')], absences: [one('a1')], messages: mail([msg('p1')]) })
    for (let i = 0; i < 5; i++) assert.deepEqual(poll({ grades: [], messages: mail([msg('p1')]) }).lacking, ['grades', 'tests', 'absences'], 'the inbox has its own host: its rows prove nothing of the school')
    for (let i = 0; i < 5; i++) assert.deepEqual(poll({}).lacking, ['grades', 'tests', 'absences', 'inbox'], 'empty everywhere')
  }
  {
    const poll = run({ grades: G, tests: [one('t1')] })
    poll({ grades: G })
    assert.deepEqual(poll({ grades: G, tests: null }).lacking, ['tests'], 'failed')
    assert.deepEqual(poll({ grades: G }).lacking, ['tests'], 'a failure breaks the run')
    assert.deepEqual(poll({ grades: G }).lacking, [])
    assert.deepEqual(poll({ grades: G, tests: null }).lacking, ['tests'], 'one that fails is missing, accepted as empty or not')
    assert.deepEqual(poll({ grades: G }).lacking, [], 'and empty again: known')
  }
})

test('both watched weeks empty (summer, a two-week break): coverage again after about a day of it beside other rows; what was known of them stays', () => {
  const L = lesson('L', '2026-11-27T09:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } }), G = [grade('g1')]
  const tt = (a, b, grades = G) => data({ grades, lessons: [...(a ?? []), ...(b ?? [])], timetable: { '2026-11-23': a, '2026-11-30': b } })
  let { state } = changes(null, tt([L], []), now)
  const poll = (d) => { const r = changes(state, d, now); state = JSON.parse(JSON.stringify(r.state)); return r }
  assert.deepEqual(poll(tt([], [])).lacking, ['the timetable week of 2026-11-23'], 'the first time: suspect')
  for (let i = 0; i < 198; i++) assert.equal(poll(tt([], [])).lacking.length, 1, 'not yet: the session may answer grades and no lessons')
  assert.deepEqual(poll(tt([], [])).lacking, [], 'a day later: no lessons these weeks')
  assert.equal(poll(tt([], null)).lacking.length, 2, 'a week that fails is missing, and leaves the other in doubt')
  assert.deepEqual(poll(tt([], [])).lacking, [])
  const back = poll(tt([L], []))
  assert.deepEqual([back.lacking, back.alerts], [[], []], 'the lesson back: its cancellation was known')
  ;({ state } = changes(null, tt([L], []), now))
  for (let i = 0; i < 300; i++) assert.deepEqual(poll(tt([], [], [])).lacking, ['the timetable week of 2026-11-23', 'grades'], 'nothing else either: a stale session')
})

test('several substitutions on one day: the hour as the app writes it, 9:50', () => {
  const at = (uid, time, sub) => lesson(uid, `2026-11-27T${time}:00+01:00`, sub && { HelyettesTanarNeve: sub })
  const { state } = changes(null, data({ lessons: [at('A', '09:50'), at('B', '10:45')] }), now)
  const { alerts } = changes(state, data({ lessons: [at('A', '09:50', 'Fekete Lili'), at('B', '10:45', 'Kiss Dóra')] }), now)
  assert.deepEqual(lines(alerts), ['2 helyettesítés', 'Matematika · péntek 9:50: Fekete Lili', 'Matematika · péntek 10:45: Kiss Dóra'])
})

/** A temp server dir signed in as `L1`, the real api() on a port, and `look()`: [/health, /api/status healthy, loggedIn, /health text]. */
async function served(t, prefs) {
  const d = freshDir()
  const login = (id) => writeFileSync(join(d, 'token.json'), JSON.stringify({ iss: 'klik1', loginId: id, accessToken: `a-${id}`, refreshToken: `r-${id}`, expiry: Date.now() + 3600e3 }))
  login('L1')
  if (prefs) writeFileSync(join(d, 'prefs.json'), JSON.stringify({ kinds: prefs, account: { iss: 'klik1' }, client: 'c', version: 1 }))
  const status = startStatus()
  const srv = createServer(api(d, 'owner@example.com', status))
  await new Promise((r) => srv.listen(0, '127.0.0.1', r)); t.after(() => srv.close())
  const real = globalThis.fetch
  const look = async () => {
    const at = (p) => real(`http://127.0.0.1:${srv.address().port}${p}`, { headers: { 'tailscale-user-login': 'owner@example.com' } })
    const st = await (await at('/api/status')).json(), h = await at('/health')
    return [h.status, st.healthy, st.loggedIn, await h.text()]
  }
  // the phone's settings save, as the app sends it (204 written or already had, 409 another account, 412 not its turn)
  const put = async (body) => (await real(`http://127.0.0.1:${srv.address().port}/api/prefs`,
    { method: 'PUT', headers: { 'tailscale-user-login': 'owner@example.com' }, body: JSON.stringify({ account: { iss: 'klik1' }, ...body }) })).status
  return { d, login, status, look, put }
}
const letter = (n) => ({ azonosito: n, tipus: { kod: 'BEERKEZETT' }, uzenet: { targy: `Levél ${n}` } })
const INBOX = '/postaladaelemek/sajat'
const weeksOk = (path, q) => (path.endsWith('/OrarendElemek') ? (q.datumTol === '2026-11-22' ? [lesson('L', '2026-11-24T09:00:00+01:00')] : [lesson('M', '2026-12-01T09:00:00+01:00')]) : [])
const answering = (answers) => (path, q) => {
  const hit = Object.keys(answers).find((k) => path.endsWith(k))
  return hit ? (typeof answers[hit] === 'function' ? answers[hit](q) : answers[hit]) : weeksOk(path, q)
}

test('missing coverage is told before the poll delivers: unhealthy while a notification is still out, for the login that saw it only', async (t) => {
  const g1 = grade('g1'), g2 = grade('g2', 'fizika')
  for (const what of ['delivered', 'L2 signs in meanwhile, then delivered', 'L2 signs in meanwhile, then refused']) {
    const { d, login, status, look } = await served(t)
    const sent = []
    const poll = async (answers, hold) => {
      let release, started
      const out = new Promise((r) => (started = r))
      const m = kretaMock(t, answering(answers), (msg) => (hold && msg.title === 'Új jegy érkezett' ? new Promise((ok) => { release = ok; started() }) : 200))
      const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      if (hold) { await out; await hold(release) }
      await done
      sent.push(...m.sent.map((x) => ({ title: x.title, message: x.message })))
      t.mock.restoreAll()
      return look()
    }
    assert.deepEqual((await poll({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] })).slice(0, 3), [200, true, true], `${what}: the baseline`)
    const after = await poll({ '/Ertekelesek': [g1, g2], [INBOX]: 500 }, async (release) => {
      const [code, ok, , why] = await look()
      assert.deepEqual([code, ok], [503, false], `${what}: the inbox missing, the grade still out: unhealthy already (${why})`)
      assert.match(why, /inbox/, `${what}: said which`)
      if (what.startsWith('L2')) {
        login('L2')
        assert.deepEqual((await look()).slice(0, 3), [503, false, true], `${what}: L2 not polled yet`)
        assert.match(healthy(status, { loginId: 'L2' }, new Date()), /no good poll for this login yet/, `${what}: L1's missing inbox isn't L2's`)
      }
      release(what.endsWith('refused') ? 500 : 200)
    })
    assert.equal(readJSON(join(d, 'state.json'), {}).messages.join(), 'p1', `${what}: the inbox baseline kept`)
    if (what.startsWith('L2')) {
      assert.equal(status.result, 'replaced', `${what}: L1's late work dropped`)
      assert.equal(readJSON(join(d, 'token.json'), {}).loginId, 'L2', `${what}: L2's token stays`)
      assert.deepEqual(after.slice(0, 3), [503, false, true], `${what}: L2 still not polled`)
      assert.match(healthy(status, { loginId: 'L2' }, new Date()), /no good poll for this login yet/, `${what}: still nothing of L1's on L2`)
    } else {
      assert.deepEqual(after.slice(0, 3), [503, false, true], `${what}: the poll done: still unhealthy (${after[3]})`)
      assert.deepEqual(sent, [{ title: 'Új jegy érkezett', message: 'Fizika: új jegy' }], `${what}: the grade went`)
    }
    assert.deepEqual((await poll({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1)] })).slice(0, 3), [200, true, true], `${what}: a complete poll: healthy`)
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['p1'])
  }
})

test('the grade list failing is missing grade coverage, not a failed poll: the other sources advance, the grade baseline stays; a whole-poll transport failure is unhealthy at once', async (t) => {
  const g1 = grade('g1'), g3 = grade('g3', 'fizika')
  for (const [what, bad, expected, prefs] of [
    ['grades HTTP 500', 500, /grades/],
    ['grades not KRÉTA rows', [null], /grades/],
    ['grades not a list', { hiba: 'x' }, /grades/],
    ['grades HTTP 500, grade notifications off', 500, null, { notifyGrades: false }],
  ]) {
    const { d, status, look } = await served(t, prefs)
    const sent = []
    const poll = async (answers) => {
      const m = kretaMock(t, answering(answers))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      sent.push(...m.sent.map((x) => ({ title: x.title, message: x.message })))
      t.mock.restoreAll()
      return look()
    }
    assert.deepEqual((await poll({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] })).slice(0, 2), [200, true], `${what}: the baseline`)
    const [code, ok, , why] = await poll({ '/Ertekelesek': bad, [INBOX]: [letter(1), letter(2)] })
    if (expected) {
      assert.deepEqual([code, ok], [503, false], `${what}: not healthy (${why}; ${status.result})`)
      assert.match(why, expected, `${what}: said which`)
    } else assert.deepEqual([code, ok], [200, true], `${what}: nothing missing (${why}; ${status.result})`)
    const st = readJSON(join(d, 'state.json'), {})
    assert.deepEqual([st.grades, st.values], [['g1'], { g1: '5' }], `${what}: the grade baseline kept`)
    assert.deepEqual(st.messages, ['p1', 'p2'], `${what}: the inbox advanced`)
    assert.deepEqual(sent, [{ title: 'Új üzenet', message: 'Levél 2' }], `${what}: the letter once`)
    assert.deepEqual((await poll({ '/Ertekelesek': [g1, g3], [INBOX]: [letter(1), letter(2)] })).slice(0, 2), [200, true], `${what}: grades back: healthy`)
    assert.deepEqual(sent.slice(1), prefs ? [] : [{ title: 'Új jegy érkezett', message: 'Fizika: új jegy' }], `${what}: the new grade, once`)
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).grades, ['g1', 'g3'])
  }

  // KRÉTA unreachable for the whole poll (every request fails in transport): nothing usable, unhealthy at once
  {
    const { d, status, look } = await served(t)
    const m = kretaMock(t, answering({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] }))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
    assert.deepEqual((await look()).slice(0, 2), [200, true], 'transport: the baseline')
    const lastOk = status.lastOk, before = readFileSync(join(d, 'state.json'), 'utf8')
    t.mock.method(globalThis, 'fetch', async () => { throw new TypeError('fetch failed') })
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
    const [code, ok, , why] = await look()
    assert.deepEqual([code, ok], [503, false], `transport: unhealthy at once, not after the hour (${why}; ${status.result})`)
    assert.match(why, /grades/, 'transport: said what')
    assert.equal(status.lastOk, lastOk, 'transport: the last full poll still told')
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).grades, JSON.parse(before).grades, 'transport: the baseline kept')
  }
})

test('a row with a known id but an unusable display field is announced with a plain label: the poll goes on, the other sources advance', async (t) => {
  const g1 = grade('g1'), kemia = subj('kemia'), future = '2026-11-27T09:00:00+01:00'
  const base = { '/Ertekelesek': [g1], [INBOX]: [letter(1)], '/Mulasztasok': [{ Uid: 'a1', Tantargy: kemia }], '/HaziFeladatok': [{ Uid: 'h1', Tantargy: kemia }] }
  for (const [what, bad, expected] of [
    ['grade subject a number', { '/Ertekelesek': [g1, grade('g2', 42)] }, { title: 'Új jegy érkezett', message: 'Tantárgy: új jegy' }],
    ['homework subject an object', { '/HaziFeladatok': [{ Uid: 'h1', Tantargy: kemia }, { Uid: 'h2', Tantargy: { Nev: {} } }] }, { title: 'Új házi feladat: Tantárgy', message: 'Határidő: nem ismert' }],
    ['absence type a number', { '/Mulasztasok': [{ Uid: 'a1', Tantargy: kemia }, { Uid: 'a2', Tantargy: kemia, Tipus: { Nev: 42 } }] }, { title: 'Új hiányzás: Kemia', message: 'igazolandó' }],
    ['lesson state a number', { '/OrarendElemek': [lesson('L', future, { Allapot: { Nev: 42 } }), lesson('M', '2026-12-01T09:00:00+01:00')] }, null],
    ['substituted lesson subject a number', { '/OrarendElemek': [lesson('L', future, { Tantargy: { Nev: 42 }, HelyettesTanarNeve: 'Demo' }), lesson('M', '2026-12-01T09:00:00+01:00')] }, { title: 'Helyettesítés: Óra', message: 'Péntek · 9:00–9:45\nHelyettesít: Demo' }],
  ]) {
    const { d, status, look } = await served(t)
    const sent = []
    const poll = async (answers) => {
      const m = kretaMock(t, answering(answers))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      sent.push(...m.sent.map((x) => ({ title: x.title, message: x.message })))
      t.mock.restoreAll()
      return look()
    }
    assert.deepEqual((await poll(base)).slice(0, 2), [200, true], `${what}: the baseline`)
    const [code, ok, , why] = await poll({ ...base, [INBOX]: [letter(1), letter(2)], ...bad })
    assert.deepEqual([code, ok], [200, true], `${what}: a full poll (${why}; ${status.result})`)
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['p1', 'p2'], `${what}: the inbox advanced`)
    assert.deepEqual(sent, [...(expected ? [expected] : []), { title: 'Új üzenet', message: 'Levél 2' }], `${what}: the row announced plainly, the letter too`)
  }
})

test('any failed poll is unhealthy at once for its own login: a checkpoint failing after a delivery; the delivery may come again (at least once); a late failure of an old login leaves the new one alone', async (t) => {
  const g1 = grade('g1'), g2 = grade('g2', 'fizika')
  {
    const { d, status, look } = await served(t)
    const sent = []
    const poll = async (answers) => {
      const m = kretaMock(t, answering(answers))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      sent.push(m.sent.map((x) => x.message).join(' | '))
      t.mock.restoreAll()
      return look()
    }
    assert.deepEqual((await poll({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] })).slice(0, 3), [200, true, true], 'checkpoint: the baseline')
    const lastOk = status.lastOk
    mkdirSync(join(d, 'state.json.tmp'))   // the per-alert save after the grade goes out fails (EISDIR)
    const [code, ok, , why] = await poll({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual([code, ok], [503, false], `checkpoint failed: unhealthy at once (${why}; ${status.result})`)
    assert.match(why, /EISDIR/, 'checkpoint failed: said why')
    assert.equal(status.lastOk, lastOk, 'checkpoint failed: the last good poll still told')
    const st = readJSON(join(d, 'state.json'), {})
    assert.deepEqual([st.grades, st.messages], [['g1'], ['p1']], 'checkpoint failed: the saved baseline is the old one, whole')
    rmSync(join(d, 'state.json.tmp'), { recursive: true })
    assert.deepEqual((await poll({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1), letter(2)] })).slice(0, 3), [200, true, true], 'saved again: healthy')
    // at least once: ntfy took the grade, its save failed, so it goes again with the letter
    assert.deepEqual(sent, ['', 'Fizika: új jegy', 'Fizika: új jegy | Levél 2'])
    const after = readJSON(join(d, 'state.json'), {})
    assert.deepEqual([after.grades, after.messages], [['g1', 'g2'], ['p1', 'p2']])
  }
  {
    // L1's poll fails (its save) only after L2 signed in: L2's verdict is its own
    const { d, login, status, look } = await served(t)
    let release, started
    const out = new Promise((r) => (started = r))
    let m = kretaMock(t, answering({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] }))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
    m = kretaMock(t, answering({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1)] }), () => new Promise((ok) => { release = ok; started() }))
    const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    await out
    login('L2'); mkdirSync(join(d, 'state.json.tmp'))
    release(200); await done
    t.mock.restoreAll()
    rmSync(join(d, 'state.json.tmp'), { recursive: true })
    assert.equal(status.result, 'replaced', 'late failure: the old login\'s')
    assert.match(healthy(status, { loginId: 'L2' }, new Date()), /no good poll for this login yet/, 'late failure: not L2\'s')
    m = kretaMock(t, answering({ '/Ertekelesek': [g1, g2], [INBOX]: [letter(1)] }))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
    assert.deepEqual((await look()).slice(0, 3), [200, true, true], 'L2\'s own poll: healthy')
    // and an old login's failure recorded after the new one's good poll changes nothing for the new one
    record(status, new Error('L1, late'), new Date(), 'L1')
    assert.equal(healthy(status, { loginId: 'L2' }, new Date()), null, 'a late L1 failure: L2 stays healthy')
    record(status, new Error('L2 failing'), new Date(), 'L2')
    assert.match(healthy(status, { loginId: 'L2' }, new Date()), /L2 failing/, 'L2\'s own failure: unhealthy')
  }
})

/** Polls `d` through the real step with `answers`, collecting what ntfy got; [/health, healthy] after each. */
const poller = (t, d, status, look) => {
  const sent = []
  const poll = async (answers) => {
    const m = kretaMock(t, answering(answers))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    sent.push(...m.sent.map((x) => ({ title: x.title, message: x.message })))
    t.mock.restoreAll()
    return (await look()).slice(0, 2)
  }
  return { sent, poll }
}
const BAD = () => ({ toString: null })   // no text of any kind: `${x}`, String(x), x + '' and a property key all throw

test('grade values are compared as text: an unusable value neither makes an edit nor replaces the baseline; a real edit is announced once', async (t) => {
  const textual = (v) => grade('g1', 'Fizika', null, { ErtekFajta: { Nev: 'Szoveges' }, SzamErtek: null, SzovegesErtekelesRovidNev: v })
  const values = (d) => readJSON(join(d, 'state.json'), {}).values
  {
    // the same object in three fresh answers: nothing changed
    const { d, status, look } = await served(t), { sent, poll } = poller(t, d, status, look)
    for (const n of [1, 2, 3]) assert.deepEqual(await poll({ '/Ertekelesek': [textual({ value: 'Aláírva' })] }), [200, true], `identical object, poll ${n}`)
    assert.deepEqual(sent, [], 'identical object: no edit')
    assert.equal(values(d).g1, undefined, 'identical object: no value known')
    assert.deepEqual(await poll({ '/Ertekelesek': [textual('Aláírva')] }), [200, true])
    assert.deepEqual(sent, [], 'its first usable value: nothing to compare it with, no edit')
    assert.equal(values(d).g1, 'Aláírva')
  }
  {
    // an older state.json with an object value; a usable baseline that an unusable answer must not replace
    const { d, status, look } = await served(t), { sent, poll } = poller(t, d, status, look)
    await poll({ '/Ertekelesek': [textual('Aláírva')] })
    const st = readJSON(join(d, 'state.json'), {}); st.values.g1 = { value: 'Aláírva' }; writeFileSync(join(d, 'state.json'), JSON.stringify(st))
    assert.deepEqual(await poll({ '/Ertekelesek': [textual('Aláírva')] }), [200, true])
    assert.deepEqual(sent, [], 'object in state.json: no edit against it')
    assert.equal(values(d).g1, 'Aláírva', 'object in state.json: replaced by the text')
    for (const bad of [{ value: 'x' }, BAD(), 7, ['Aláírva']]) {
      assert.deepEqual(await poll({ '/Ertekelesek': [textual(bad)] }), [200, true])
      assert.equal(values(d).g1, 'Aláírva', `unusable ${JSON.stringify(bad) ?? 'BAD'}: the baseline stays`)
    }
    assert.deepEqual(await poll({ '/Ertekelesek': [textual('Aláírva')] }), [200, true])
    assert.deepEqual(sent, [], 'unusable answers, then the same text: no edit')
    assert.deepEqual(await poll({ '/Ertekelesek': [textual('Megfelelt')] }), [200, true])
    assert.deepEqual(sent, [{ title: 'Módosult egy jegy', message: 'Fizika: módosult' }], 'a real textual edit, once')
    await poll({ '/Ertekelesek': [textual('Megfelelt')] })
    assert.equal(sent.length, 1, 'not again')
  }
  for (const surprise of [true, false]) {
    // numeric: 4 → unusable → 5; with values hidden (surprise) or shown
    const { d, status, look } = await served(t), { sent, poll } = poller(t, d, status, look)
    writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise, account: { iss: 'klik1' }, client: 'c', version: 1 }))
    await poll({ '/Ertekelesek': [grade('g1', 'Fizika', 4)] })
    assert.deepEqual(await poll({ '/Ertekelesek': [grade('g1', 'Fizika', BAD())] }), [200, true], `surprise ${surprise}: an unusable number`)
    assert.equal(values(d).g1, '4')
    assert.deepEqual(await poll({ '/Ertekelesek': [grade('g1', 'Fizika', 5)] }), [200, true])
    assert.deepEqual(sent, [{ title: 'Módosult egy jegy', message: surprise ? 'Fizika: módosult' : 'Fizika: 4 → 5' }], `surprise ${surprise}: the edit once`)
    assert.equal(values(d).g1, '5')
  }
})

test('a message with a known id but an unusable title is delivered with a plain title, saved, and not sent again; the others with it too', async (t) => {
  for (const [what, path, base, bad, expected] of [
    ['inbox', INBOX, [letter(1)], [letter(1), { ...letter(2), uzenet: { targy: BAD() } }, letter(3)], { title: '2 új üzenet', message: 'Üzenet\nLevél 3' }],
    ['notice', '/FaliujsagElemek', [{ Uid: 1, Cim: 'Hirdetmény' }], [{ Uid: 1, Cim: 'Hirdetmény' }, { Uid: 2, Cim: BAD() }], { title: 'Új üzenet', message: 'Üzenet' }],
    ['note', '/Feljegyzesek', [{ Uid: 1, Cim: 'Dicséret' }], [{ Uid: 1, Cim: 'Dicséret' }, { Uid: 2, Cim: { a: 1 }, Tipus: { Leiras: BAD() } }], { title: 'Új üzenet', message: 'Feljegyzés' }],
  ]) {
    const { d, status, look } = await served(t), { sent, poll } = poller(t, d, status, look)
    assert.deepEqual(await poll({ [path]: base }), [200, true], `${what}: the baseline`)
    assert.deepEqual(await poll({ [path]: bad }), [200, true], `${what}: delivered (${status.result})`)
    assert.deepEqual(sent, [expected], `${what}: a plain title`)
    const ids = readJSON(join(d, 'state.json'), {}).messages
    assert.deepEqual(ids, bad.map((x) => (what === 'inbox' ? 'p' + x.azonosito : what === 'notice' ? 'n' + x.Uid : 'f' + x.Uid)), `${what}: saved`)
    assert.deepEqual(await poll({ [path]: bad }), [200, true])
    assert.equal(sent.length, 1, `${what}: not sent again`)
  }
})

test('other raw fields reaching a notification are text or a plain fallback: the poll goes on, a repeat sends nothing new', async (t) => {
  const kemia = subj('kemia'), future = '2026-11-27T09:00:00+01:00', M = lesson('M', '2026-12-01T09:00:00+01:00')
  const base = { '/Ertekelesek': [grade('g1')], '/Mulasztasok': [{ Uid: 'a1', Tantargy: kemia }], '/BejelentettSzamonkeresek': [{ Uid: 't1', Tantargy: kemia }],
    '/OrarendElemek': [lesson('L', future), M] }
  for (const [what, bad, expected] of [
    ['test topic', { '/BejelentettSzamonkeresek': [{ Uid: 't1', Tantargy: kemia }, { Uid: 't2', Tantargy: kemia, Temaja: BAD(), Modja: { Leiras: BAD() } }] },
      { title: 'Új számonkérés: Kemia', message: 'Számonkérés' }],
    ['minutes late', { '/Mulasztasok': [{ Uid: 'a1', Tantargy: kemia }, { Uid: 'a2', Tantargy: kemia, Tipus: { Nev: 'keses' }, KesesPercben: BAD() }] },
      { title: 'Új késés: Kemia', message: 'igazolandó' }],
    ['excuse state', { '/Mulasztasok': [{ Uid: 'a1', Tantargy: kemia }, { Uid: 'a2', Tantargy: kemia, IgazolasAllapota: BAD() }] },
      { title: 'Új hiányzás: Kemia', message: 'igazolandó' }],
    ['lesson number', { '/OrarendElemek': [lesson('L', future, { Oraszam: BAD() }), M] }, null],
    ['substitute name', { '/OrarendElemek': [lesson('L', future, { HelyettesTanarNeve: BAD() }), M] },
      { title: 'Helyettesítés: Matematika', message: 'Péntek · 9:00–9:45\nHelyettesít: helyettes tanár' }],
    ['substitute name an object', { '/OrarendElemek': [lesson('L', future, { HelyettesTanarNeve: { nev: 'Demo' } }), M] },
      { title: 'Helyettesítés: Matematika', message: 'Péntek · 9:00–9:45\nHelyettesít: helyettes tanár' }],
    ['grade recorded at', { '/Ertekelesek': [grade('g1'), grade('g2', 'fizika', 5, { RogzitesDatuma: BAD() })] },
      { title: 'Új jegy érkezett', message: 'Fizika: új jegy' }],
  ]) {
    const { d, status, look } = await served(t), { sent, poll } = poller(t, d, status, look)
    assert.deepEqual(await poll({ ...base, [INBOX]: [letter(1)] }), [200, true], `${what}: the baseline`)
    const answers = { ...base, ...bad, [INBOX]: [letter(1), letter(2)] }
    assert.deepEqual(await poll(answers), [200, true], `${what}: a full poll (${status.result})`)
    assert.deepEqual(sent, [...(expected ? [expected] : []), { title: 'Új üzenet', message: 'Levél 2' }], `${what}: announced plainly`)
    assert.deepEqual(readJSON(join(d, 'state.json'), {}).messages, ['p1', 'p2'], `${what}: the inbox advanced`)
    assert.deepEqual(await poll(answers), [200, true])
    assert.equal(sent.length, expected ? 2 : 1, `${what}: a repeat sends nothing new`)
  }
})

/** Like poller, with ntfy refusing (HTTP 500) the messages `refuse(message)` picks; the publish sequence is kept as 'title / message'. */
const refusingPoller = (t, d, status, look) => {
  const sent = []
  let refuse = () => false
  const poll = async (answers) => {
    const m = kretaMock(t, answering(answers), (msg) => (refuse(msg) ? 500 : 200))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    sent.push(...m.sent.map((x) => `${x.title} / ${x.message}`))
    t.mock.restoreAll()
    const st = readJSON(join(d, 'state.json'), {})
    return { health: (await look()).slice(0, 2), grades: st.grades, values: st.values, messages: st.messages }
  }
  return { sent, poll, refusing: (f) => { refuse = f } }
}

test('a new grade checkpointed after its alert keeps its value: a later failure in the same poll loses no edit', async (t) => {
  for (const [what, first] of [['usable', 4], ['unusable', BAD()]]) {
    const { d, status, look } = await served(t), { sent, poll, refusing } = refusingPoller(t, d, status, look)
    writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise: false, account: { iss: 'klik1' }, client: 'c', version: 1 }))
    const g1 = grade('g1', 'Fizika', 5)
    assert.deepEqual((await poll({ '/Ertekelesek': [g1], [INBOX]: [letter(1)] })).health, [200, true], `${what}: the baseline`)
    refusing((m) => m.message === 'Levél 2')
    const cut = await poll({ '/Ertekelesek': [g1, grade('g2', 'Fizika', first)], [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual(cut, { health: [503, false], grades: ['g1', 'g2'], values: what === 'usable' ? { g1: '5', g2: '4' } : { g1: '5' }, messages: ['p1'] },
      `${what}: the checkpoint after the grade went: its id with its value (none when unusable)`)
    refusing(() => false)
    const retry = await poll({ '/Ertekelesek': [g1, grade('g2', 'Fizika', 5)], [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual(retry, { health: [200, true], grades: ['g1', 'g2'], values: { g1: '5', g2: '5' }, messages: ['p1', 'p2'] }, `${what}: the retry`)
    const edit = what === 'usable' ? ['Módosult egy jegy / Fizika: 4 → 5'] : []   // no value before: no made-up correction
    assert.deepEqual(sent, [`Új jegy érkezett / Fizika: ${what === 'usable' ? '4' : '–'}`, ...edit, 'Új üzenet / Levél 2'], `${what}: the publish sequence`)
    await poll({ '/Ertekelesek': [g1, grade('g2', 'Fizika', 5)], [INBOX]: [letter(1), letter(2)] })
    assert.equal(sent.length, 2 + edit.length, `${what}: an identical poll is silent`)
  }
})

test('a new grade going out does not acknowledge an edit whose alert failed: the edit comes once on the retry', async (t) => {
  const { d, status, look } = await served(t), { sent, poll, refusing } = refusingPoller(t, d, status, look)
  writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise: false, account: { iss: 'klik1' }, client: 'c', version: 1 }))
  await poll({ '/Ertekelesek': [grade('g1', 'Fizika', 4)] })
  refusing((m) => m.title === 'Módosult egy jegy')
  const answers = { '/Ertekelesek': [grade('g1', 'Fizika', 5), grade('g2', 'Kemia', 3)] }
  const cut = await poll(answers)
  assert.deepEqual([cut.health, cut.grades, cut.values], [[503, false], ['g1', 'g2'], { g1: '4', g2: '3' }], 'the checkpoint: the new grade with its value, the edit still to do')
  refusing(() => false)
  const retry = await poll(answers)
  assert.deepEqual([retry.health, retry.values], [[200, true], { g1: '5', g2: '3' }])
  assert.deepEqual(sent, ['Új jegy érkezett / Kemia: 3', 'Módosult egy jegy / Fizika: 4 → 5'], 'the edit once, the new grade not again')
  await poll(answers)
  assert.equal(sent.length, 2, 'then silence')
})

test('a per-alert checkpoint adds what its alert announced and keeps the rest: an item missing from that answer is not forgotten; a complete poll still removes it', async (t) => {
  const kemia = subj('kemia'), x = (uid, extra = {}) => ({ Uid: uid, Tantargy: kemia, ...extra })
  const W1 = '2026-11-23', M = lesson('M', '2026-12-01T09:00:00+01:00')
  const L = lesson('L', '2026-11-27T08:00:00+01:00'), C0 = lesson('C0', '2026-11-27T09:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } })
  const X = lesson('X', '2026-11-27T11:00:00+01:00', { Allapot: { Nev: 'Elmaradt' } })
  const week = (...ls) => (q) => (q.datumTol === '2026-11-22' ? ls : [M])
  const grades = (...g) => ({ '/Ertekelesek': g })
  const pickGrades = (st) => ({ grades: st.grades, values: st.values })
  // [what, baseline, cut (the known item missing, another announced), checkpoint expected, retry (it is back), alerts on the retry, gone (a complete answer without it), after that]
  const rows = [
    ['new grade; the missing one back corrected', grades(grade('g1', 'Fizika', 4)), grades(grade('g2', 'Kemia', 3)), pickGrades,
      { grades: ['g1', 'g2'], values: { g1: '4', g2: '3' } }, grades(grade('g1', 'Fizika', 5), grade('g2', 'Kemia', 3)),
      ['Módosult egy jegy / Fizika: 4 → 5'], grades(grade('g2', 'Kemia', 3)), { grades: ['g2'], values: { g2: '3' } }],
    ['new grade; the missing one back unchanged', grades(grade('g1', 'Fizika', 4)), grades(grade('g2', 'Kemia', 3)), pickGrades,
      { grades: ['g1', 'g2'], values: { g1: '4', g2: '3' } }, grades(grade('g1', 'Fizika', 4), grade('g2', 'Kemia', 3)),
      [], grades(grade('g2', 'Kemia', 3)), { grades: ['g2'], values: { g2: '3' } }],
    ['edited grade; the missing one back corrected', grades(grade('g1', 'Fizika', 4), grade('g2', 'Kemia', 4)), grades(grade('g2', 'Kemia', 5)), pickGrades,
      { grades: ['g1', 'g2'], values: { g1: '4', g2: '5' } }, grades(grade('g1', 'Fizika', 5), grade('g2', 'Kemia', 5)),
      ['Módosult egy jegy / Fizika: 4 → 5'], grades(grade('g2', 'Kemia', 5)), { grades: ['g2'], values: { g2: '5' } }],
    ...[['homework', '/HaziFeladatok'], ['tests', '/BejelentettSzamonkeresek'], ['absences', '/Mulasztasok']].map(([kind, path]) =>
      [`new ${kind}`, { [path]: [x('x1')] }, { [path]: [x('x2')] }, (st) => st[kind], ['x1', 'x2'], { [path]: [x('x1'), x('x2')] },
        [], { [path]: [x('x2')] }, ['x2']]),
    ['seven new homework, five lines: the title counts and acknowledges all', { '/HaziFeladatok': [x('x1')] },
      { '/HaziFeladatok': ['x2', 'x3', 'x4', 'x5', 'x6', 'x7', 'x8'].map((u) => x(u)) }, (st) => st.homework, ['x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7', 'x8'],
      { '/HaziFeladatok': ['x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7', 'x8'].map((u) => x(u)) }, [], { '/HaziFeladatok': [x('x8')] }, ['x8']],
    ['absence became unexcused', { '/Mulasztasok': [x('a1', { IgazolasAllapota: 'Igazolatlan' }), x('a2')] },
      { '/Mulasztasok': [x('a2', { IgazolasAllapota: 'Igazolatlan' })] }, (st) => ({ absences: st.absences, unexcused: st.unexcused }),
      { absences: ['a1', 'a2'], unexcused: ['a1', 'a2'] }, { '/Mulasztasok': [x('a1', { IgazolasAllapota: 'Igazolatlan' }), x('a2', { IgazolasAllapota: 'Igazolatlan' })] },
      [], { '/Mulasztasok': [x('a2', { IgazolasAllapota: 'Igazolatlan' })] }, { absences: ['a2'], unexcused: ['a2'] }],
    ['cancelled lesson, by day', { '/OrarendElemek': week(C0, L) }, { '/OrarendElemek': week(L, X) }, (st) => st.weeks[W1].cancelled, ['C0', 'X'],
      { '/OrarendElemek': week(C0, L, X) }, [], { '/OrarendElemek': week(L, X) }, ['X']],
  ]
  const announcedIn = { 'new grade; the missing one back corrected': 'Új jegy érkezett / Kemia: 3', 'new grade; the missing one back unchanged': 'Új jegy érkezett / Kemia: 3',
    'edited grade; the missing one back corrected': 'Módosult egy jegy / Kemia: 4 → 5', 'new homework': 'Új házi feladat: Kemia / Határidő: nem ismert', 'new tests': 'Új számonkérés: Kemia / Számonkérés',
    'new absences': 'Új hiányzás: Kemia / igazolandó', 'seven new homework, five lines: the title counts and acknowledges all': '7 új házi feladat / Kemia\nKemia\nKemia\nKemia\nKemia',
    'absence became unexcused': 'Igazolatlan lett: Kemia / hiányzás', 'cancelled lesson, by day': 'Elmarad: Matematika / Péntek · 11:00–11:45' }
  for (const [what, base, cut, pick, checkpoint, retry, alerts, gone, after] of rows) {
    const { d, status, look } = await served(t)
    writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise: false, account: { iss: 'klik1' }, client: 'c', version: 1 }))
    const sent = []
    let refuse = false
    const poll = async (answers) => {
      const m = kretaMock(t, answering(answers), (msg) => (refuse && msg.message === 'Levél 2' ? 500 : 200))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      const out = m.sent.map((x) => `${x.title} / ${x.message}`)
      sent.push(...out)
      t.mock.restoreAll()
      return { health: (await look()).slice(0, 2), out, st: readJSON(join(d, 'state.json'), {}) }
    }
    assert.deepEqual((await poll({ ...base, [INBOX]: [letter(1)] })).health, [200, true], `${what}: the baseline`)
    refuse = true
    const c = await poll({ ...cut, [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual([c.health, c.out, c.st.messages], [[503, false], [announcedIn[what]], ['p1']], `${what}: the cut poll: its alert out, the letter refused`)
    assert.deepEqual(pick(c.st), checkpoint, `${what}: the checkpoint keeps the missing item`)
    refuse = false
    const r = await poll({ ...retry, [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual([r.health, r.out], [[200, true], [...alerts, 'Új üzenet / Levél 2']], `${what}: the retry: only what is still news`)
    assert.deepEqual((await poll({ ...retry, [INBOX]: [letter(1), letter(2)] })).out, [], `${what}: then silence`)
    const g = await poll({ ...gone, [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual([g.health, g.out, pick(g.st)], [[200, true], [], after], `${what}: a complete answer without it: removed`)
  }

  // an absence excused in a complete poll, then unexcused again: a real transition, announced
  const { d, status, look } = await served(t)
  const sent = []
  const poll = async (answers) => {
    const m = kretaMock(t, answering(answers))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    sent.push(...m.sent.map((x) => `${x.title} / ${x.message}`))
    t.mock.restoreAll()
    return (await look()).slice(0, 2)
  }
  await poll({ '/Mulasztasok': [x('a1', { IgazolasAllapota: 'Igazolatlan' })] })
  assert.deepEqual(await poll({ '/Mulasztasok': [x('a1', { IgazolasAllapota: 'Igazolt' })] }), [200, true])
  assert.deepEqual(readJSON(join(d, 'state.json'), {}).unexcused, [], 'excused: recorded')
  await poll({ '/Mulasztasok': [x('a1', { IgazolasAllapota: 'Igazolatlan' })] })
  assert.deepEqual(sent, ['Igazolatlan lett: Kemia / hiányzás'], 'unexcused again: announced')
})

test('lessons turned off: a timetable week failing is no missing coverage (the phone keeps quiet); turned on, it is; the baseline stays either way', async (t) => {
  const L = lesson('L', '2026-11-24T09:00:00+01:00'), M = lesson('M', '2026-12-01T09:00:00+01:00')
  for (const lessons of [false, true]) {
    const { d, status, look } = await served(t, { notifyLessons: lessons })
    const sent = []
    const poll = async (answers) => {
      const m = kretaMock(t, answering(answers))
      await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
      sent.push(...m.sent.map((x) => `${x.title} / ${x.message}`))
      t.mock.restoreAll()
      return look()
    }
    const ok = { '/OrarendElemek': (q) => (q.datumTol === '2026-11-22' ? [L] : [M]) }
    assert.deepEqual((await poll({ ...ok, [INBOX]: [letter(1)] })).slice(0, 2), [200, true], `lessons ${lessons}: the baseline`)
    const [code, healthyNow, , why] = await poll({ '/OrarendElemek': (q) => (q.datumTol === '2026-11-22' ? 500 : [M]), [INBOX]: [letter(1), letter(2)] })
    assert.deepEqual([code, healthyNow], lessons ? [503, false] : [200, true], `lessons ${lessons}: a week failing (${why}; ${status.result})`)
    if (lessons) assert.match(why, /timetable week of 2026-11-23/)
    assert.deepEqual(sent, ['Új üzenet / Levél 2'], `lessons ${lessons}: the letter went`)
    assert.equal(readJSON(join(d, 'state.json'), {}).weeks['2026-11-23'].lessons, 1, `lessons ${lessons}: the week's baseline kept`)
    assert.deepEqual((await poll({ ...ok, [INBOX]: [letter(1), letter(2)] })).slice(0, 2), [200, true], `lessons ${lessons}: the week back`)
  }
})

test('settings saved while a poll delivers apply to what it has not sent yet: the one already out is as it was, the rest is built again', async (t) => {
  const answers = { '/Ertekelesek': [grade('g1', 'Fizika', 5), grade('g2', 'Kemia', 3)] }
  for (const [what, save, code, rest, saved] of [
    ['grade values hidden meanwhile', { client: 'X', version: 2, surprise: true }, 204, ['Módosult egy jegy / Fizika: módosult'], { version: 2, surprise: true }],
    ['grades turned off meanwhile', { client: 'X', version: 2, surprise: false, kinds: { notifyGrades: false } }, 204, [], { version: 2, surprise: false }],
    ['the same settings saved again', { client: 'X', version: 2, surprise: false }, 204, ['Módosult egy jegy / Fizika: 4 → 5'], { version: 2, surprise: false }],
    ['a stale save (an older version)', { client: 'X', version: 1, surprise: true }, 204, ['Módosult egy jegy / Fizika: 4 → 5'], { version: 1, surprise: false }],
    ['another phone without a takeover', { client: 'Y', version: 5, surprise: true }, 412, ['Módosult egy jegy / Fizika: 4 → 5'], { version: 1, surprise: false }],
  ]) {
    const { d, status, look, put } = await served(t)
    writeFileSync(join(d, 'prefs.json'), JSON.stringify({ surprise: false, account: { iss: 'klik1' }, client: 'X', version: 1, generation: 0 }))
    let m = kretaMock(t, answering({ '/Ertekelesek': [grade('g1', 'Fizika', 4)] }))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
    const started = []
    let release, out
    const first = new Promise((r) => (out = r))
    m = kretaMock(t, answering(answers), (msg) => {
      started.push(`${msg.title} / ${msg.message}`)
      return started.length === 1 ? new Promise((ok) => { release = ok; out() }) : 200
    })
    const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    await first
    assert.deepEqual(started, ['Új jegy érkezett / Kemia: 3'], `${what}: only the first is out`)
    assert.equal(await put(save), code, `${what}: the save's answer`)
    const p = readJSON(join(d, 'prefs.json'), {})
    assert.deepEqual({ version: p.version, surprise: p.surprise }, saved, `${what}: prefs.json`)
    release(200); await done
    t.mock.restoreAll()
    assert.deepEqual(started.slice(1), rest, `${what}: what went after the save`)
    const st = readJSON(join(d, 'state.json'), {})
    assert.deepEqual([st.grades, st.values], [['g1', 'g2'], { g1: '5', g2: '3' }], `${what}: the saved state`)
    assert.deepEqual((await look()).slice(0, 2), [200, true], `${what}: healthy`)
    m = kretaMock(t, answering(answers))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    assert.deepEqual(m.sent, [], `${what}: an identical poll is silent`)
    t.mock.restoreAll()
  }
})

test('missing coverage counts against the settings in force when asked: a category turned on or off changes /health and /api/status at once; other failures stay', async (t) => {
  const L = lesson('L', '2026-11-24T09:00:00+01:00'), M = lesson('M', '2026-12-01T09:00:00+01:00')
  const weekOk = { '/OrarendElemek': (q) => (q.datumTol === '2026-11-22' ? [L] : [M]) }
  const weekDown = { '/OrarendElemek': (q) => (q.datumTol === '2026-11-22' ? 500 : [M]) }
  const { d, status, look, put } = await served(t, { notifyLessons: false })
  let version = 1, refuse = () => false
  const save = (kinds) => put({ client: 'c', version: ++version, kinds })
  const poll = async (answers) => {
    const m = kretaMock(t, answering(answers), (msg) => (refuse(msg) ? 500 : 200))
    await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
    t.mock.restoreAll()
  }
  const verdict = async () => { const [code, ok, , why] = await look(); return [code, ok, why] }
  const healthyNow = async (msg) => assert.deepEqual((await verdict()).slice(0, 2), [200, true], msg)
  const unhealthy = async (msg, why) => { const v = await verdict(); assert.deepEqual(v.slice(0, 2), [503, false], `${msg} (${v[2]})`); assert.match(v[2], why, msg) }

  await poll({ ...weekOk, [INBOX]: [letter(1)] })
  await healthyNow('lessons off: the baseline')
  await poll({ ...weekDown, [INBOX]: [letter(1)] })
  await healthyNow('lessons off, the week failing: no lesson alerts to miss')
  assert.equal(readJSON(join(d, 'state.json'), {}).weeks['2026-11-23'].lessons, 1, 'the week kept')
  assert.equal(await save({ notifyLessons: true }), 204)
  await unhealthy('lessons turned on, before another poll: the week the last poll missed counts', /timetable week of 2026-11-23/)
  await poll({ ...weekDown, [INBOX]: [letter(1)] })
  await unhealthy('the next poll, still failing', /timetable week of 2026-11-23/)
  assert.equal(await save({ notifyLessons: false }), 204)
  await healthyNow('lessons turned off again, at once')

  // a list source the same way; turning one category off leaves another's failure
  assert.equal(await save({ notifyLessons: false, notifyMessages: false }), 204)
  await poll({ ...weekOk, [INBOX]: 500 })
  await healthyNow('messages off, the inbox failing')
  assert.equal(await save({ notifyLessons: false, notifyMessages: true }), 204)
  await unhealthy('messages turned on: the inbox the last poll missed', /inbox/)
  assert.equal(await save({ notifyLessons: false, notifyMessages: false }), 204)
  await healthyNow('messages off again')
  assert.equal(await save({ notifyLessons: true, notifyMessages: true }), 204)
  await poll({ ...weekDown, [INBOX]: 500 })
  await unhealthy('both on, both failing', /timetable week of 2026-11-23, inbox/)
  assert.equal(await save({ notifyLessons: false, notifyMessages: true }), 204)
  await unhealthy('lessons off: the inbox still counts', /^no usable answer from inbox /)

  // a delivery failure and a failed poll aren't coverage: turning a category off doesn't clear them
  assert.equal(await save({}), 204)
  refuse = (m) => /jegy érkezett/.test(m.title)
  await poll({ ...weekOk, [INBOX]: [letter(1)], '/Ertekelesek': [grade('g1'), grade('g9', 'fizika')] })
  await unhealthy('a grade refused', /could not be delivered/)
  assert.equal(await save({ notifyLessons: false }), 204)
  await unhealthy('lessons off: the refused grade still counts', /could not be delivered/)
  refuse = () => false
  await poll({ ...weekOk, [INBOX]: [letter(1)], '/Ertekelesek': [grade('g1'), grade('g9', 'fizika')] })
  await healthyNow('delivered: healthy')
  mkdirSync(join(d, 'state.json.tmp'))
  await poll({ ...weekOk, [INBOX]: [letter(1), letter(3)], '/Ertekelesek': [grade('g1'), grade('g9', 'fizika')] })
  await unhealthy('a poll failing', /the last poll failed: EISDIR/)
  assert.equal(await save({ notifyLessons: true }), 204)
  await unhealthy('lessons on: still the failed poll', /the last poll failed/)
  rmSync(join(d, 'state.json.tmp'), { recursive: true })
  await poll({ ...weekOk, [INBOX]: [letter(1), letter(3)], '/Ertekelesek': [grade('g1'), grade('g9', 'fizika')] })
  await healthyNow('a full poll: healthy, lessons on and the week fine')
  assert.equal(await save({ notifyLessons: true, notifyMessages: true }), 204)
  await healthyNow('a category turned on that the last poll covered: still healthy')

  // settings saved while a poll waits on a publish: its end doesn't bring back the earlier verdict
  let release, out
  const first = new Promise((r) => (out = r))
  const m = kretaMock(t, answering({ ...weekDown, [INBOX]: [letter(1), letter(3), letter(4)], '/Ertekelesek': [grade('g1'), grade('g9', 'fizika')] }),
    () => new Promise((ok) => { release = ok; out() }))
  const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
  await first
  await unhealthy('lessons on, the week failing, the letter still out', /timetable week of 2026-11-23/)
  assert.equal(await save({ notifyLessons: false, notifyMessages: true }), 204)
  await healthyNow('lessons turned off while the letter is out: healthy at once')
  release(200); await done
  t.mock.restoreAll()
  await healthyNow('the poll done: still healthy under the settings in force')
})

test('settings saved while the last alert is out apply before the poll is saved: a category turned on is announced once, nothing repeats', async (t) => {
  const { d, status, look, put } = await served(t)
  writeFileSync(join(d, 'prefs.json'), JSON.stringify({ kinds: { notifyMessages: false }, surprise: false, account: { iss: 'klik1' }, client: 'c', version: 1 }))
  let m = kretaMock(t, answering({ '/Ertekelesek': [], [INBOX]: [letter('p1')] }))
  await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
  t.mock.restoreAll()
  const answers = { '/Ertekelesek': [grade('g1', 'Kemia', 3)], [INBOX]: [letter('p1'), letter('p2')] }
  const started = []
  let release, out
  const first = new Promise((r) => (out = r))
  m = kretaMock(t, answering(answers), (msg) => {
    started.push(`${msg.title} / ${msg.message}`)
    return started.length === 1 ? new Promise((ok) => { release = ok; out() }) : 200
  })
  const done = step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
  await first
  assert.deepEqual(started, ['Új jegy érkezett / Kemia: 3'], 'the only alert is out')
  assert.equal(await put({ client: 'c', version: 2, surprise: false, kinds: { notifyMessages: true } }), 204, 'messages turned on meanwhile')
  release(200); await done
  t.mock.restoreAll()
  assert.deepEqual(started, ['Új jegy érkezett / Kemia: 3', 'Új üzenet / Levél p2'], 'the letter after the switch, once')
  const st = readJSON(join(d, 'state.json'), {})
  assert.deepEqual([st.grades, st.messages], [['g1'], ['pp1', 'pp2']], 'the saved state')
  assert.deepEqual((await look()).slice(0, 2), [200, true], 'healthy')
  m = kretaMock(t, answering(answers))
  await step(d, status, { k: m.k, ntfy: m.ntfy, now, timeout: 300 })
  assert.deepEqual(m.sent, [], 'an identical poll is silent: no repeated grade, no repeated letter')
  t.mock.restoreAll()
})

// links.json: every alert the server sends and where its tap opens the app. FirkaTests' AppLinkTests reads the
// same file and checks that AppTab opens that tab, list and day, so the two sides can't drift apart.
test('every alert links where links.json says (the contract the app checks too)', () => {
  const cases = JSON.parse(readFileSync(new URL('./links.json', import.meta.url), 'utf8'))
  assert.ok(cases.length > 0)
  for (const c of cases) {
    assert.equal(link(c.alert, c.day), c.url, c.alert)
    // the same destination as the app reads it (AppTab): the host is the tab, then a list or a Budapest day
    const u = new URL(c.url)
    assert.equal(u.protocol, 'firka:', c.alert)
    assert.equal(u.host, c.tab, c.alert)
    const rest = u.pathname.replace(/^\//, '') || undefined
    assert.equal(rest, c.page ?? c.day, c.alert)
    if (c.day) assert.match(c.day, /^\d{4}-\d{2}-\d{2}$/, c.alert)
  }
  assert.ok(cases.some((c) => c.page), 'a list destination')
  assert.ok(cases.some((c) => c.day), 'a dated timetable destination')
  assert.equal(link('nope'), undefined, 'an alert without a link opens nothing in particular')
})
