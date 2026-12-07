// The real entry point (`node poll.mjs`, as the container runs it) on a fresh, throwaway DATA_DIR, with a fake ntfy:
// the order server/README.md gives for a new installation. No KRÉTA, no real ntfy, no credentials.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createServer } from 'node:http'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const entry = fileURLToPath(new URL('./poll.mjs', import.meta.url))

const listening = (server) => new Promise((ok) => server.listen(0, '127.0.0.1', () => ok(server.address().port)))
const freePort = async () => { const s = createServer(); const p = await listening(s); await new Promise((ok) => s.close(ok)); return p }

/** The poller as `docker compose up push` starts it, pointed at `ntfyURL`. */
function start(dir, port, ntfyURL) {
  const child = spawn(process.execPath, [entry], {
    env: { PATH: process.env.PATH, DATA_DIR: dir, NTFY_URL: ntfyURL, NTFY_TOPIC: 'firka-test', OWNER_LOGIN: 'owner@example', PORT: String(port) },
    stdio: ['ignore', 'pipe', 'pipe'],
  })
  let out = ''
  child.stdout.on('data', (c) => { out += c })
  child.stderr.on('data', (c) => { out += c })
  const exited = new Promise((ok) => child.on('exit', (code) => ok({ code, out })))
  return { child, exited, output: () => out }
}

async function until(f, ms = 5000) {
  const end = Date.now() + ms
  for (;;) {
    try { return await f() } catch (e) { if (Date.now() > end) throw e }
    await new Promise((ok) => setTimeout(ok, 50))
  }
}

test('a fresh DATA_DIR without publish-token: the poller stops at once, naming the file (provision it first)', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'firka-push-'))
  try {
    const { exited } = start(dir, await freePort(), 'http://127.0.0.1:9')
    const { code, out } = await exited
    assert.notEqual(code, 0)
    assert.match(out, /ENOENT.*publish-token/)
  } finally { rmSync(dir, { recursive: true, force: true }) }
})

test('with only publish-token provisioned: it serves /health, waits for the KRÉTA login, and publishes with that token', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'firka-push-'))
  const got = []
  const ntfy = createServer((req, res) => {
    let body = ''
    req.on('data', (c) => { body += c })
    req.on('end', () => { got.push({ method: req.method, url: req.url, auth: req.headers.authorization, body: JSON.parse(body) }); res.end('{}') })
  })
  const ntfyPort = await listening(ntfy)
  writeFileSync(join(dir, 'publish-token'), 'tk_fixture000000000000000000000\n', { mode: 0o600 })   // as `ntfy token add` prints it, newline and all
  const port = await freePort()
  const { child, exited, output } = start(dir, port, `http://127.0.0.1:${ntfyPort}`)
  try {
    const health = await until(() => fetch(`http://127.0.0.1:${port}/health`))
    assert.equal(health.status, 503, 'not signed in to KRÉTA yet: unhealthy, but running')
    assert.match(await health.text(), /./)
    const r = await fetch(`http://127.0.0.1:${port}/api/test`, { method: 'POST', headers: { 'tailscale-user-login': 'owner@example' } })
    assert.equal(r.status, 204, output())
    assert.equal(got.length, 1)
    assert.equal(got[0].method, 'POST')
    assert.equal(got[0].url, '/', 'JSON goes to ntfy\'s root URL')
    assert.equal(got[0].auth, 'Bearer tk_fixture000000000000000000000', 'the token from the file, trimmed')
    assert.equal(got[0].body.topic, 'firka-test')
    assert.equal(got[0].body.click, 'firka://home')
    assert.equal(child.exitCode, null, 'still running')
  } finally {
    child.kill()
    await exited
    ntfy.close()
    rmSync(dir, { recursive: true, force: true })
  }
})
