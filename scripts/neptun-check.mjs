// Is a university's Neptun Web still the way Firka expects it? Public files only, no login.
// Reads the config file and the JS bundles, and lists which endpoints and token keys Firka relies on are still there.
// It proves only that the public client still names them: not the answers' fields, nor what a student may call.
// Run before a release: node scripts/neptun-check.mjs [web address]   (default: BME)
import { realpathSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

/** A bundle's address as the page names it (relative, root-relative or absolute). */
export const bundleURL = (f, base) => new URL(f, base).href

/** The scripts the page loads; a page with none (maintenance, an error page) can't be checked. */
export function bundles(html) {
  const found = [...html.matchAll(/<script[^>]*\ssrc="([^"]+\.js)"/g)].map((m) => m[1])
  if (!found.length) throw new Error('No bundle on the page (maintenance or an error page?): nothing to check')
  return found
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {   // run, not imported
  const web = (process.argv[2] ?? 'https://neptun.bme.hu/hallgatoi/').replace(/\/?$/, '/')
  const get = async (u) => { const r = await fetch(u, { headers: { 'user-agent': 'Mozilla/5.0' } }); if (!r.ok) throw new Error(`${u}: HTTP ${r.status}`); return r }

  const page = await get(web)
  const base = page.url.endsWith('/') ? page.url : page.url.replace(/[^/]*$/, '')
  const html = await page.text()
  const config = JSON.parse((await (await get(base + 'assets/config/config.json')).text()).replace(/^﻿/, '').trim())
  console.log(`${base}\n  API: ${new URL(config.apiServer.url, base)}`)

  // every bundle the page loads, and the lazy chunks they name
  const seen = new Set(), queue = bundles(html).map((f) => bundleURL(f, base))
  let code = ''
  while (queue.length) {
    const u = queue.shift()
    if (seen.has(u)) continue
    seen.add(u)
    const js = await (await get(u)).text()
    code += js
    for (const m of js.matchAll(/chunk-[A-Z0-9]+\.js/g)) queue.push(bundleURL(m[0], u))
  }
  console.log(`  ${seen.size} bundles read`)

  const expected = [
    'Account/Authenticate', 'Account/GetNewTokens', 'access_token', 'access_token_expiration_date', 'withCredentials',
    'TakenSubjects/Terms', 'SubjectCourse/GetSubjectDetails', 'Calendar/GetCalendarEvents', 'Message/GetReceivedMessages',
    'ExamRegisteredExams/GetRegisteredExamsList', 'ExamResults/GetExamResultsList', 'Advancement/GetTermAveragesByTraining',
  ]
  let missing = 0
  for (const k of expected) {
    const ok = code.includes(k)
    if (!ok) missing++
    console.log(`  ${ok ? 'ok     ' : 'MISSING'} ${k}`)
  }
  process.exit(missing ? 1 : 0)
}
