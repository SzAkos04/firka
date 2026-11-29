// Run: node --test scripts   (the Neptun scripts' own tests; no network)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { merge } from './neptun-institutions.mjs'
import { bundleURL, bundles } from './neptun-check.mjs'

const old = [{ name: 'A Egyetem', omCode: 'A1', web: 'https://a.test/h/' }, { name: 'B Egyetem', omCode: 'B1', web: 'https://b.test/h/' }]

test('an outage keeps the last good entry; only a real "not there" removes one; both are reported apart', () => {
  const r = merge(old, [
    { name: 'A Egyetem', omCode: 'A1', result: { unsure: 'timeout' } },
    { name: 'B Egyetem', omCode: 'B1', result: { gone: 'HTTP 404' } },
    { name: 'C Egyetem', omCode: 'C1', result: { ok: 'https://c.test/h/' } },
  ])
  assert.deepEqual(r.list.map((i) => i.name), ['A Egyetem', 'C Egyetem'])
  assert.deepEqual(r.removed, ['B Egyetem'])
  assert.deepEqual(r.unsure, ['A Egyetem'])
})

test('nothing checked out (a full outage, or an empty source) writes nothing', () => {
  assert.equal(merge(old, old.map((i) => ({ ...i, result: { unsure: 'offline' } }))).list, null)
  assert.equal(merge(old, []).list, null)
})

test('two universities at one address: kept once, and reported', () => {
  const r = merge([], [
    { name: 'B Kar', omCode: 'B2', result: { ok: 'https://same.test/h/' } },
    { name: 'A Kar', omCode: 'A2', result: { ok: 'https://same.test/h/' } },
  ])
  assert.deepEqual(r.list.map((i) => i.name), ['A Kar'])
  assert.deepEqual(r.duplicates, ['B Kar'])
})

test('bundle addresses: relative, root-relative and absolute ones all resolve; a page with none is an error', () => {
  const base = 'https://neptun.test/hallgatoi/'
  assert.equal(bundleURL('main.js', base), 'https://neptun.test/hallgatoi/main.js')
  assert.equal(bundleURL('/hallgatoi/chunk-AB.js', base), 'https://neptun.test/hallgatoi/chunk-AB.js')
  assert.equal(bundleURL('https://cdn.test/x.js', base), 'https://cdn.test/x.js')
  assert.deepEqual(bundles('<script src="main.js"></script><script type="module" src="/hallgatoi/polyfills.js"></script>'), ['main.js', '/hallgatoi/polyfills.js'])
  assert.throws(() => bundles('<html>maintenance</html>'), /no bundle/i)
})

test('a partial source preserves the omitted institution and reports it', () => {
  const r = merge(old, [{ ...old[0], result: { ok: old[0].web } }])
  assert.deepEqual(r.list, old)
  assert.deepEqual(r.unsure, [old[1].name])
})
