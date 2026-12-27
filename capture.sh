#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory.}"
: "${RUNTIME_DIR:?RUNTIME_DIR must point to the OMGithub runtime.}"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node --input-type=module <<'NODE'
import { createRequire } from 'node:module'
import { join } from 'node:path'
import { mkdirSync, readFileSync } from 'node:fs'

const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()
mkdirSync(output, { recursive: true })
try {
  const parsed = new URL(url)
  if (!['http:', 'https:'].includes(parsed.protocol)) throw new Error('CAPTURE_URL must use HTTP or HTTPS.')
} catch (error) {
  console.error(`Invalid CAPTURE_URL: ${error.message}`)
  process.exit(1)
}

let browser
const transient = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 })
try {
  if (!process.exitCode) {
    try {
      browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 })
    } catch (error) {
      throw transient(error)
    }
  }
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height } }).catch(error => { throw transient(error) })
    const pageErrors = []
    page.on('pageerror', error => pageErrors.push(error.message))
    try {
      let response
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 })
      } catch (error) {
        throw transient(error)
      }
      if (!response?.ok()) {
        const status = response?.status()
        throw Object.assign(new Error(`Preview navigation failed${status ? ` with HTTP ${status}` : ''}.`), {
          exitCode: !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1
        })
      }
      // Validate actual game content rather than body visibility alone.
      await page.locator('.brand').waitFor({ state: 'visible', timeout: 30000 })
      await page.waitForFunction(() => {
        const canvas = document.querySelector('#world canvas')
        return canvas && canvas.width > 0 && canvas.height > 0 && document.fonts.status === 'loaded'
      }, undefined, { timeout: 30000 })
      await page.waitForTimeout(1200)
      if (pageErrors.length) throw new Error(`JavaScript rendering error: ${pageErrors.join('; ')}`)
      await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 })
      console.log(`Captured ${name} at ${url} -> ${join(output, `final-${name}.png`)}`)
    } catch (error) {
      if (error.exitCode === 75) throw error
      if (!browser?.isConnected()) throw transient(error)
      throw error
    } finally {
      await page.close().catch(error => {
        if (browser?.isConnected()) console.error(`Could not close capture page: ${error.message}`)
      })
    }
  }
} catch (error) {
  console.error(error)
  process.exitCode ||= error.exitCode || 1
} finally {
  if (browser) {
    try { await browser.close() }
    catch (error) { console.error(`Could not close capture browser: ${error.message}`); process.exitCode ||= 75 }
  }
}
NODE
