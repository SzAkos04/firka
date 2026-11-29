// Builds Firka/Institutions.json: the universities whose new Neptun Web answers, for the login's list.
// Source: GreGamingHUN/Neptun-API's Institutes.json (MIT): names, OM codes and the old mobile addresses
// (…/MobileService.svc). Dropping that gives a candidate web address; each one is checked the way the app does it
// (Institution.discover: page, following a move, then assets/config/config.json) and only working ones are kept.
// A check that couldn't decide (timeout, 5xx) keeps the last good entry; only a clear "not there" removes one.
// Run: node scripts/neptun-institutions.mjs   (public files only, no login)
import { readFileSync, writeFileSync, realpathSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

/** ok: its web address; gone: it clearly isn't a Neptun Web (any more); unsure: couldn't tell this time. */
async function check(web) {
  const get = (u) => fetch(u, { redirect: 'follow', signal: AbortSignal.timeout(10_000), headers: { 'user-agent': 'Mozilla/5.0' } })
  const verdict = (r) => (r.status === 404 || r.status === 410 ? { gone: `HTTP ${r.status}` } : { unsure: `HTTP ${r.status}` })
  try {
    const page = await get(web)
    if (page.status !== 200) return verdict(page)
    const base = page.url.endsWith('/') ? page.url : page.url.replace(/[^/]*$/, '')
    const r = await get(base + 'assets/config/config.json')
    if (r.status !== 200) return verdict(r)
    try {
      const config = JSON.parse((await r.text()).replace(/^﻿/, '').trim())
      return config?.apiServer?.url ? { ok: base } : { gone: 'no apiServer' }
    } catch { return { gone: 'not a Neptun config' } }
  } catch (e) { return { unsure: e.name } }
}

/**
 * The new list from the last one and this run's checks. null when nothing checked out: an outage (or an empty
 * source) must not empty the login's list. One address listed once.
 */
export function merge(previous, checked) {
  const before = new Map(previous.map((i) => [i.name, i]))
  const list = [], removed = [], unsure = [], duplicates = []
  for (const c of [...checked].sort((a, b) => a.name.localeCompare(b.name, 'hu'))) {
    if (c.result.ok) list.push({ name: c.name, omCode: c.omCode, web: c.result.ok })
    else if (c.result.gone) { if (before.has(c.name)) removed.push(c.name) }
    else if (before.has(c.name)) { list.push(before.get(c.name)); unsure.push(c.name) }
  }
  if (!checked.some((c) => c.result.ok)) return { list: null, removed, unsure, duplicates }
  const reported = new Set(checked.map((i) => i.name))
  for (const entry of previous) {
    if (!reported.has(entry.name)) { list.push(entry); unsure.push(entry.name) }
  }
  const seen = new Set()
  const unique = list.filter((i) => (seen.has(i.web) ? (duplicates.push(i.name), false) : seen.add(i.web)))
  return { list: unique.sort((a, b) => a.name.localeCompare(b.name, 'hu')), removed, unsure, duplicates }
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {   // run, not imported
  const source = 'https://raw.githubusercontent.com/GreGamingHUN/Neptun-API/main/Institutes.json'
  const list = JSON.parse((await (await fetch(source)).text()).replace(/^﻿/, ''))
  // New Neptun Webs that moved away from the old address (checked like the rest)
  const moved = {
    'Debreceni Egyetem': 'https://www-h-ng.neptun.unideb.hu/hallgato_ng/',
    'Óbudai Egyetem': 'https://neptun.uni-obuda.hu/ujhallgato/',
  }
  const file = new URL('../Firka/Institutions.json', import.meta.url)
  const previous = JSON.parse(readFileSync(file, 'utf8'))
  const checked = []
  const todo = list.filter((i) => i.Url)
  for (let i = 0; i < todo.length; i += 6) {   // a few at a time
    await Promise.all(todo.slice(i, i + 6).map(async (inst) => {
      const web = moved[inst.Name.trim()] ?? inst.Url.replace(/MobileService\.svc\/?$/i, '')
      const result = await check(web)
      console.log(result.ok ? 'ok    ' : result.gone ? 'gone  ' : 'unsure', inst.Name, result.ok ?? web, result.gone ?? result.unsure ?? '')
      checked.push({ name: inst.Name.trim(), omCode: inst.OMCode, result })
    }))
  }
  const r = merge(previous, checked)
  if (!r.list) { console.error('Nothing checked out: the list stays as it was.'); process.exit(1) }
  writeFileSync(file, JSON.stringify(r.list, null, 1) + '\n')
  console.log(`${r.list.length} kept; removed: ${r.removed.join(', ') || '–'}; kept though unsure: ${r.unsure.join(', ') || '–'}; one address twice: ${r.duplicates.join(', ') || '–'}`)
}
