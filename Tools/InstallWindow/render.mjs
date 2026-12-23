// node Tools/InstallWindow/render.mjs: draws the install window's background (needs Playwright).
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
const { chromium } = createRequire(import.meta.url)('playwright')
const here = new URL('./', import.meta.url), out = new URL('../../Support/InstallWindow/', import.meta.url)
const city = JSON.parse(readFileSync(new URL('chicago.json', here)))
const browser = await chromium.launch()
const page = await browser.newPage()
await page.goto(new URL('background.html', here).href)
for (const [scale, name] of [[1, 'background.png'], [2, 'background@2x.png']]) {
  const url = await page.evaluate(([city, scale]) => { draw(city, scale); return document.getElementById('c').toDataURL('image/png') }, [city, scale])
  writeFileSync(new URL(name, out), Buffer.from(url.split(',')[1], 'base64'))
}
await browser.close()
