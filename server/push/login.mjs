// Signs the server in to KRÉTA with a session of its own (refresh tokens are single-use: sharing the phone's
// would sign one of them out). Run on the server:
//   docker compose run --rm push node login.mjs
// Open the printed address in a browser, sign in, and paste the address the browser lands on.
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { createInterface } from 'node:readline/promises'
import { existsSync, rmSync, realpathSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { KRETA, tokenRequest, writeJSON, readJSON, withSessionLock } from './poll.mjs'

export const REDIRECT = 'https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect'

/** The code from the pasted address: only KRÉTA's redirect address, with this login's own state. */
export function codeFrom(pasted, state) {
  let url
  try { url = new URL(pasted) } catch { throw new Error('Ez nem egy cím, próbáld újra.') }
  if (url.origin + url.pathname !== REDIRECT) throw new Error(`Nem a várt cím (${REDIRECT}…), próbáld újra.`)
  const p = url.searchParams
  if (p.get('error')) throw new Error(`A KRÉTA hibát adott: ${p.get('error')}`)
  if (p.get('state') !== state) throw new Error('Ez egy másik bejelentkezés címe (más a state), indítsd újra.')
  if (!p.get('code')) throw new Error('Nincs benne code=…, próbáld újra.')
  return p.get('code')
}

/** Keeps the new session; another user's (or one we can't tell) starts a new baseline: the old state.json isn't theirs. */
export function saveLogin(dir, g, claims) {
  const iss = claims['kreta:institute_code'], user = claims['kreta:user_name']
  withSessionLock(dir, () => {
    const before = readJSON(join(dir, 'token.json'), null) ?? readJSON(join(dir, 'token.dead.json'), null)
    if (!before || before.iss !== iss || !user || before.user !== user) {
      // another account (or one we can't tell): the previous one's baseline and push settings aren't theirs
      rmSync(join(dir, 'state.json'), { force: true })
      rmSync(join(dir, 'prefs.json'), { force: true })
    }
    writeJSON(join(dir, 'token.json'), { iss, user, loginId: randomUUID(), accessToken: g.access_token, refreshToken: g.refresh_token, expiry: Date.now() + (g.expires_in - 60) * 1000 })
    if (existsSync(join(dir, 'token.dead.json'))) rmSync(join(dir, 'token.dead.json'))
  })
}

if (process.argv[1] && import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {   // run, not imported
  const verifier = randomBytes(32).toString('base64url')
  const challenge = createHash('sha256').update(verifier).digest('base64url')
  const state = randomBytes(16).toString('base64url')
  const scope = 'openid email offline_access kreta-ellenorzo-webapi.public kreta-eugyintezes-webapi.public kreta-fileservice-webapi.public kreta-mobile-global-webapi.public kreta-dkt-webapi.public kreta-ier-webapi.public'
  const callback = '/connect/authorize/callback?' + new URLSearchParams({
    redirect_uri: REDIRECT, client_id: KRETA.clientId, response_type: 'code', prompt: 'login', state, nonce: state, scope,
    code_challenge: challenge, code_challenge_method: 'S256', suppressed_prompt: 'login',
  }).toString().replaceAll('+', '%20')   // spaces as %20, like the app's URL
  console.log('\n1. Nyisd meg böngészőben, és jelentkezz be:\n\n' + `${KRETA.idp}/Account/Login?` + new URLSearchParams({ ReturnUrl: callback }) + '\n')
  console.log('2. A bejelentkezés után a böngésző egy mobil.e-kreta.hu/…oauthredirect?code=… címre ugrik (az oldal lehet üres).')
  const rl = createInterface({ input: process.stdin, output: process.stdout })
  const pasted = (await rl.question('   Másold ide azt a teljes címet: ')).trim()
  rl.close()

  let code
  try { code = codeFrom(pasted, state) } catch (e) { console.error(e.message); process.exit(1) }
  const g = await tokenRequest({ code, code_verifier: verifier, redirect_uri: REDIRECT, client_id: KRETA.clientId, grant_type: 'authorization_code' })
  if (!g.id_token || !g.access_token || !g.refresh_token) { console.error('A KRÉTA válaszából hiányzik a token, próbáld újra.'); process.exit(1) }
  const claims = JSON.parse(Buffer.from(g.id_token.split('.')[1], 'base64url'))
  saveLogin(process.env.DATA_DIR ?? '/data', g, claims)
  console.log(`\nKész: ${claims['kreta:user_name'] ?? ''} (${claims['kreta:institute_code']}). A lekérdező egy percen belül indul.`)
}
