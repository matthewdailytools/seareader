import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { copyFile, mkdir, readdir, readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { extname, join, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'
import { buildSite } from '../src/build.mjs'
import { languages, sitePath } from '../src/i18n.mjs'

// From the repository root, run scripts/with-scratch.sh node website/test/browser-flow.mjs.
// Seeds authenticated cookies in disposable local D1. No login endpoint or mail service is required.
const scratch = process.env.SEAREADER_SCRATCH
if (!scratch) throw new Error('Run this check through scripts/with-scratch.sh.')
const work = join(scratch, 'browser-flow')
const dist = join(work, 'dist')
const source = fileURLToPath(new URL('../worker/', import.meta.url))
const email = 'browser-reader@example.test'
const otherEmail = 'second-reader@example.test'
const exchange = fileURLToPath(new URL('../../native/tests/FormatFeed/epub-exchange/from-ios.json', import.meta.url))
const original = fileURLToPath(new URL('../../native/tests/FormatFeed/epub-exchange/en.epub', import.meta.url))

function runNpm(args) {
  return new Promise((done, reject) => {
    const child = spawn('npm', args, { cwd: work, stdio: 'inherit', shell: process.platform === 'win32' })
    child.on('error', reject)
    child.on('close', (code, signal) => {
      if (code === 0) done()
      else reject(new Error(`npm ${args[0]} exited with ${signal ?? code}`))
    })
  })
}

await mkdir(work)
await Promise.all([
  ...['package.json', 'package-lock.json'].map(file => copyFile(new URL(`../${file}`, import.meta.url), join(work, file))),
  buildSite(dist),
])
await runNpm(['ci', '--prefer-offline', '--no-audit', '--no-fund'])
await runNpm(['install', '--prefer-offline', '--no-audit', '--no-fund', '--no-save', '--package-lock=false', 'playwright-core@1.58.2'])
const require = createRequire(join(work, 'package.json'))
const { Miniflare, convertV4MiniflareOptions } = require('miniflare')
const { chromium, devices } = require('playwright-core')

const entry = `
import app from './index.mjs'
export default {
  fetch(request, env, context) {
    const EMAIL = { async send(message) {
      await env.CAPTURE_MAIL.fetch('https://mail.test/capture', { method: 'POST', body: JSON.stringify(message) })
    } }
    return app.fetch(request, { ...env, EMAIL }, context)
  }
}
`
let emailRequests = 0
const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.mjs': 'text/javascript', '.png': 'image/png' }
const staticHeaders = Object.fromEntries((await readFile(join(dist, '_headers'), 'utf8')).trim().split('\n').slice(1)
  .map(line => { const separator = line.indexOf(':'); return [line.slice(0, separator).trim(), line.slice(separator + 1).trim()] }))
const worker = new Miniflare(convertV4MiniflareOptions({
  cf: false,
  modulesRoot: source,
  modules: [
    { type: 'ESModule', path: join(source, 'browser-test-entry.mjs'), contents: entry },
    ...(await readdir(source)).filter(file => file.endsWith('.mjs'))
      .map(file => ({ type: 'ESModule', path: join(source, file) })),
  ],
  compatibilityDate: '2026-12-10',
  host: '127.0.0.1',
  port: 0,
  https: true,
  d1Databases: { DB: 'seareader-browser-test' },
  r2Buckets: { ORIGINALS: 'seareader-browser-originals-test' },
  bindings: { ALLOWED_EMAILS: `${email},${otherEmail}`, AUTH_FROM: 'test@example.test', AUTH_SECRET: 'local-browser-check-auth-secret-not-for-production' },
  serviceBindings: {
    async CAPTURE_MAIL() {
      emailRequests++
      return new Response('Unexpected email request in a simulated session test.', { status: 503 })
    },
    async ASSETS(request) {
      const path = new URL(request.url).pathname
      const file = resolve(dist, `.${path}${path.endsWith('/') ? 'index.html' : ''}`)
      if (!file.startsWith(`${dist}${sep}`)) return new Response(null, { status: 404 })
      try {
        return new Response(await readFile(file), { headers: { ...staticHeaders, 'Content-Type': types[extname(file)] ?? 'application/octet-stream' } })
      }
      catch (error) {
        if (error.code === 'ENOENT') return new Response(null, { status: 404 })
        throw error
      }
    },
  },
}))

async function seedAccount(db, address) {
  const id = randomUUID()
  await db.prepare('INSERT INTO accounts (id, email, created_at) VALUES (?, ?, ?)').bind(id, address, Date.now()).run()
  return id
}

async function seedDevice(db, accountId, name, base, context) {
  const deviceId = randomUUID()
  const token = randomBytes(32).toString('hex')
  const hash = createHash('sha256').update(token).digest('hex')
  const now = Date.now()
  await db.prepare(`INSERT INTO devices (id, account_id, name, session_hash, created_at, last_seen_at, expires_at)
    VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(deviceId, accountId, name, hash, now, now, now + 60 * 60_000).run()
  await context.addCookies([{ name: '__Host-seareader', value: token, url: base, secure: true, httpOnly: true, sameSite: 'Lax' }])
  return deviceId
}

async function showDashboard(page, address) {
  await page.goto(address)
  await page.locator('#account-dashboard').waitFor({ state: 'visible' })
  await page.locator('#account-last-sync').filter({ hasText: 'Last refreshed' }).waitFor()
}

async function verifyPublicPages(page, base, viewport) {
  const pages = ['home', 'download', 'sync', 'account', 'privacy']
  for (const locale of Object.keys(languages)) {
    for (const name of pages) {
      const path = sitePath(locale, name)
      const response = await page.goto(new URL(path, base).href)
      assert.equal(response.status(), 200, path)
      assert.equal(await page.locator('html').getAttribute('lang'), locale, path)
      assert.equal(await page.getByRole('main').getByRole('heading', { level: 1 }).count(), 1, path)
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
      assert.ok(overflow < 2, `${viewport} ${path} overflows by ${overflow}px`)
      assert.equal(await page.locator('footer').locator(`a[href="${sitePath(locale, 'privacy')}"]`).count(), 1)
      if (name === 'home') {
        await page.keyboard.press('Tab')
        assert.equal(await page.locator(':focus').getAttribute('href'), '#main')
        await page.keyboard.press('Enter')
        assert.equal(await page.locator(':focus').getAttribute('id'), 'main')
      }
      if (name === 'account') await page.locator('#account-email-form').waitFor({ state: 'visible' })
    }
  }
  console.log(`All ${pages.length * Object.keys(languages).length} localized pages passed in ${viewport} Chrome.`)
}

async function verifyNativeResults(context, base) {
  const page = await context.newPage()
  for (const [width, colorScheme, scale] of [[390, 'light', 100], [320, 'dark', 200]]) {
    await page.setViewportSize({ width, height: 640 })
    await page.emulateMedia({ colorScheme })
    for (const locale of Object.keys(languages)) {
      const headings = new Set()
      for (const status of ['success', 'retry', 'failed']) {
        const path = `/auth/native/result?locale=${locale}&status=${status}`
        const response = await page.goto(new URL(path, base).href)
        assert.equal(response.status(), 200, path)
        assert.equal(await page.locator('html').getAttribute('lang'), locale, path)
        assert.equal(await page.locator('script, form, a, button').count(), 0, path)
        headings.add(await page.getByRole('heading', { level: 1 }).innerText())
        const layout = await page.evaluate(percent => {
          const root = document.documentElement
          root.style.fontSize = percent + '%'
          const body = getComputedStyle(document.body)
          return {
            textSize: parseFloat(getComputedStyle(document.querySelector('main p')).fontSize),
            overflow: root.scrollWidth - innerWidth,
            scheme: body.colorScheme,
            logo: document.querySelector('main img').naturalWidth > 0,
            top: document.querySelector('main').getBoundingClientRect().top,
          }
        }, scale)
        assert.equal(layout.scheme, colorScheme, path)
        assert.equal(layout.logo, true, path)
        assert.ok(layout.textSize >= 16 * scale / 100 && layout.overflow < 2 && layout.top >= 0, path)
      }
      assert.equal(headings.size, 3, locale)
    }
  }
  await page.close()
  console.log('Native sign-in pages passed on mobile Chrome at 390px and 320px with 200% text in dark mode.')
}

async function attemptDownload(page, button) {
  const [download] = await Promise.all([page.waitForEvent('download'), button.click()])
  return readFile(await download.path())
}

let browser
try {
  const db = await worker.getD1Database('DB')
  const migrations = (await readdir(new URL('../migrations/', import.meta.url))).filter(file => file.endsWith('.sql')).sort()
  for (const file of migrations) {
    const sql = await readFile(new URL(`../migrations/${file}`, import.meta.url), 'utf8')
    await db.batch(sql.split(';').map(statement => statement.trim()).filter(Boolean).map(statement => db.prepare(statement)))
  }
  const base = (await worker.ready).href
  browser = await chromium.launch({ channel: 'chrome', headless: true })
  const aContext = await browser.newContext({ viewport: { width: 1440, height: 900 }, acceptDownloads: true, ignoreHTTPSErrors: true })
  const bContext = await browser.newContext({ ...devices['Pixel 7'], acceptDownloads: true, ignoreHTTPSErrors: true })
  const a = await aContext.newPage()
  const b = await bContext.newPage()
  const pageErrors = []
  for (const page of [a, b]) {
    page.setDefaultTimeout(16_000)
    page.on('pageerror', error => pageErrors.push(error.message))
  }
  const origin = new URL(base).origin
  const address = new URL('/en/account/', base).href
  await Promise.all([verifyPublicPages(a, base, 'desktop'), verifyPublicPages(b, base, 'mobile')])
  await verifyNativeResults(bContext, base)

  const accountId = await seedAccount(db, email)
  await seedDevice(db, accountId, 'Desktop test device', base, aContext)
  await seedDevice(db, accountId, 'Mobile test device', base, bContext)
  await Promise.all([showDashboard(a, address), showDashboard(b, address)])
  const aIdentity = await aContext.request.get(new URL('/api/v1/me', base).href)
  const bIdentity = await bContext.request.get(new URL('/api/v1/me', base).href)
  assert.equal(aIdentity.status(), 200)
  assert.equal(bIdentity.status(), 200)
  const aDevice = await aIdentity.json()
  const bDevice = await bIdentity.json()
  assert.equal(aDevice.accountId, bDevice.accountId)
  assert.notEqual(aDevice.deviceId, bDevice.deviceId)
  assert.equal(await aContext.cookies().then(cookies => cookies[0]?.httpOnly), true)
  assert.equal(await bContext.cookies().then(cookies => cookies[0]?.secure), true)
  console.log('Desktop and mobile Chrome authenticated with independent simulated device sessions.')

  const bLibrary = b.locator('#account-library')
  await bLibrary.getByText('Your cloud library is empty.', { exact: false }).waitFor()
  await b.bringToFront()
  await a.locator('summary').filter({ hasText: 'Import reading data' }).click()
  await a.locator('#account-import-file').setInputFiles(exchange)
  await a.locator('#account-import-summary').filter({ hasText: /1 books? and 2 records/ }).waitFor()
  assert.equal((await (await aContext.request.get(new URL('/api/v1/sync/snapshot', base).href)).json()).books.length, 0)
  await a.locator('#account-import-confirm').click()
  await bLibrary.locator('.account-book > blockquote').filter({ hasText: 'English closing marker.' }).waitFor()
  console.log('Browser A imported a native EPUB export after preview. Browser B pulled its book and position automatically.')

  await a.locator('summary').filter({ hasText: 'Upload book file' }).click()
  await a.locator('#account-upload input').setInputFiles(original)
  await a.locator('#account-upload button').click()
  const originalButton = b.getByRole('button', { name: 'Download book file', exact: true })
  await originalButton.waitFor()
  assert.deepEqual(await attemptDownload(b, originalButton), await readFile(original))
  console.log('Browser B downloaded the original from local R2 and matched it byte for byte.')

  const otherContext = await browser.newContext({ ignoreHTTPSErrors: true })
  const otherId = await seedAccount(db, otherEmail)
  await seedDevice(db, otherId, 'Different account', base, otherContext)
  const endpoints = path => new URL(`/api/v1${path}`, base).href
  const otherSnapshot = await otherContext.request.get(endpoints('/sync/snapshot'))
  assert.equal(otherSnapshot.status(), 200)
  assert.deepEqual(await otherSnapshot.json(), { books: [], progress: [], bookmarks: [], conflicts: [], cursor: 0 })
  const bookId = (await (await aContext.request.get(endpoints('/sync/snapshot'))).json()).books[0].id
  assert.equal((await otherContext.request.get(endpoints(`/books/${encodeURIComponent(bookId)}/original`))).status(), 404)
  const staleHeaders = { Origin: origin, 'X-SeaReader-Device': aDevice.deviceId }
  const wrongSession = await otherContext.request.post(endpoints('/sync/push'), { headers: staleHeaders, data: { operations: [] } })
  assert.equal(wrongSession.status(), 409)
  assert.deepEqual(await wrongSession.json(), { error: 'session_changed' })
  const staleLogout = await otherContext.request.post(endpoints('/auth/logout'), { headers: staleHeaders })
  assert.equal(staleLogout.status(), 409)
  assert.equal((await (await otherContext.request.get(endpoints('/me'))).json()).accountId, otherId)
  await otherContext.close()
  console.log('Separate accounts cannot read each other’s records or files, and stale tabs cannot write or sign out a replacement session.')

  const bookB = bLibrary.locator('.account-book')
  await bookB.locator('summary').filter({ hasText: 'Update reading position' }).click()
  await bookB.locator('input[name="chapter"]').fill('1')
  await bookB.locator('input[name="offset"]').fill('0')
  await bookB.locator('input[name="context"]').fill('English opening marker.')
  await bContext.setOffline(true)
  await bookB.getByRole('button', { name: 'Update reading position', exact: true }).click()
  await b.locator('#account-retry').waitFor({ state: 'visible' })
  await bContext.setOffline(false)
  await b.locator('#account-retry').click()
  const aLibrary = a.locator('#account-library')
  await a.bringToFront()
  await aLibrary.getByText('English opening marker.', { exact: true }).waitFor()
  await bookB.locator('summary').filter({ hasText: 'Bookmarks' }).click()
  await bookB.locator('input[name="label"]').fill('A shared bookmark note')
  await bookB.getByRole('button', { name: 'Save bookmark', exact: true }).click()
  await b.locator('#account-status').filter({ hasText: /^Saved\.$/ }).waitFor()
  await aLibrary.locator('summary').filter({ hasText: 'Bookmarks' }).click()
  await a.waitForFunction(() => [...document.querySelectorAll('#account-library input[name="label"]')]
    .some(field => field.value === 'A shared bookmark note'))
  console.log('Browser B retried an offline update. Browser A pulled the saved position and bookmark note.')

  const exportBytes = await attemptDownload(a, a.getByRole('button', { name: 'Export cloud reading data' }))
  const exported = JSON.parse(exportBytes)
  assert.equal(exported.schema, 'seareader.cloud.export')
  assert.ok(exported.bookmarks.some(({ label }) => label === 'A shared bookmark note'))

  const restoreContext = await browser.newContext({ ignoreHTTPSErrors: true })
  const restoreDevice = await seedDevice(db, otherId, 'Data restore test device', base, restoreContext)
  const restorePage = await restoreContext.newPage()
  restorePage.on('pageerror', error => pageErrors.push(error.message))
  await showDashboard(restorePage, address)
  await restorePage.locator('summary').filter({ hasText: 'Import reading data' }).click()
  await restorePage.locator('#account-import-file').setInputFiles({
    name: 'seareader-cloud-data.json', mimeType: 'application/json', buffer: exportBytes,
  })
  await restorePage.locator('#account-import-summary').filter({ hasText: '1 book' }).waitFor()
  assert.deepEqual((await (await restoreContext.request.get(endpoints('/sync/snapshot'))).json()).books, [])
  await restorePage.locator('#account-import-confirm').click()
  await restorePage.locator('#account-library .account-book').waitFor()
  const restored = await (await restoreContext.request.get(endpoints('/sync/snapshot'))).json()
  assert.deepEqual(restored.books.map(({ id, hasOriginal }) => ({ id, hasOriginal })), [{ id: bookId, hasOriginal: false }])
  assert.deepEqual(restored.progress.map(({ anchor }) => anchor), exported.progress.map(({ anchor }) => anchor))
  assert.deepEqual(restored.bookmarks.map(({ label }) => label), exported.bookmarks.map(({ label }) => label))
  assert.equal((await restoreContext.request.get(endpoints(`/books/${encodeURIComponent(bookId)}/original`))).status(), 404)
  await db.prepare('UPDATE devices SET reauth_at = ? WHERE id = ?').bind(Date.now(), restoreDevice).run()
  const removedRestore = await restoreContext.request.delete(endpoints('/account'), {
    headers: { Origin: origin, 'X-SeaReader-Device': restoreDevice },
  })
  assert.equal(removedRestore.status(), 200)
  await restoreContext.close()
  console.log('A cloud export imported into a separate account after explicit confirmation. No original file transferred.')

  await b.bringToFront()
  a.once('dialog', dialog => dialog.accept())
  await aLibrary.getByRole('button', { name: 'Delete from cloud library', exact: true }).click()
  await bLibrary.getByText('Your cloud library is empty.', { exact: false }).waitFor()
  await a.locator('#account-upload input').setInputFiles(original)
  a.once('dialog', dialog => dialog.accept())
  await a.locator('#account-upload button').click()
  await a.locator('#account-status').filter({ hasText: /^Book file uploaded\.$/ }).waitFor()
  await originalButton.waitFor()
  await bLibrary.getByText('No reading position yet.', { exact: true }).waitFor()
  assert.deepEqual(await attemptDownload(b, originalButton), await readFile(original))
  console.log('A deleted book could be deliberately added back from its original file with a fresh reading record.')

  await a.locator('#account-refresh').click()
  const revoke = a.getByRole('button', { name: 'Revoke access', exact: true })
  await revoke.waitFor()
  a.once('dialog', dialog => dialog.accept())
  await revoke.click()
  await a.locator('#account-status').filter({ hasText: 'Device access revoked.' }).waitFor()
  assert.equal((await bContext.request.get(new URL('/api/v1/me', base).href)).status(), 401)
  await b.bringToFront()
  await b.locator('#account-email-form').waitFor({ state: 'visible' })
  console.log('Browser A revoked Browser B. The revoked session lost API and UI access.')

  const sessionHeaders = { Origin: origin, 'X-SeaReader-Device': aDevice.deviceId }
  const needsVerification = await aContext.request.delete(endpoints('/account'), { headers: sessionHeaders })
  assert.equal(needsVerification.status(), 403)
  assert.deepEqual(await needsVerification.json(), { error: 'reauth_required' })
  await db.prepare('UPDATE devices SET reauth_at = ? WHERE id = ?').bind(Date.now(), aDevice.deviceId).run()
  assert.equal((await aContext.request.delete(endpoints('/account'), { headers: sessionHeaders })).status(), 200)
  await a.bringToFront()
  await a.locator('#account-email-form').waitFor({ state: 'visible' })
  assert.equal((await aContext.request.get(new URL('/api/v1/sync/snapshot', base).href)).status(), 401)
  assert.equal((await db.prepare('SELECT COUNT(*) AS count FROM sync_records').first()).count, 0)
  const originalBucket = await worker.getR2Bucket('ORIGINALS')
  for (let attempt = 0; attempt < 50 && (await originalBucket.list()).objects.length; attempt++) {
    await new Promise(done => setTimeout(done, 100))
  }
  assert.deepEqual((await originalBucket.list()).objects, [])
  assert.deepEqual(pageErrors, [])
  assert.equal(emailRequests, 0)
  console.log('Deletion requires recent verification. Simulated re-verification removed D1 reading records and the R2 original without sending email.')
} finally {
  try { await browser?.close() } finally { await worker.dispose() }
}
