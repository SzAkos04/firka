// Run: node --test scripts/app-size.test.mjs   (builds nothing; the first test needs Xcode)
// Keeps the installed app small: `xcodebuild build` (what the phone gets) strips nothing unless told to.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'

const root = new URL('..', import.meta.url).pathname

const noXcode = process.platform !== 'darwin' && 'needs Xcode'   // GitHub runs the Node tests on Linux
test('a Release build strips the symbols of the app and the widget, and keeps them in a dSYM', { skip: noXcode }, () => {
  for (const target of ['Firka', 'FirkaWidgetExtension']) {
    const out = execFileSync('xcodebuild', ['-project', 'Firka.xcodeproj', '-target', target, '-configuration', 'Release',
      '-showBuildSettings'], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })
    const setting = (name) => out.match(new RegExp(`^ +${name} = (.*)$`, 'm'))?.[1]
    assert.equal(setting('DEPLOYMENT_POSTPROCESSING'), 'YES', target)
    assert.equal(setting('STRIP_INSTALLED_PRODUCT'), 'YES', target)
    assert.equal(setting('DEBUG_INFORMATION_FORMAT'), 'dwarf-with-dsym', target)
  }
})

test("the login screen's logo is no larger than it is shown: 120 pt, 360 px at 3x", () => {
  const png = readFileSync(`${root}Firka/Assets.xcassets/Logo.imageset/logo.png`)
  assert.equal(png.readUInt32BE(16), 360)
  assert.equal(png.readUInt32BE(20), 360)
})
