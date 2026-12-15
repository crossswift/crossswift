// node Tests/WebBackend/embed.cjs build/Build/Products/Debug/WindowScenes
// Exercise a custom shell with no template IDs, served outside the product path.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const http = require('node:http')
const path = require('node:path')
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright')

async function test(product) {
  const browser = await chromium.launch({ channel: 'chrome', headless: true })
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://localhost')
    res.setHeader('Content-Type', 'text/html')
    if (url.pathname === '/') {
      return res.end(`
        <title>Host</title>
        <script type="importmap">
          {"imports":{"@bjorn3/browser_wasi_shim":"/product/app/node_modules/@bjorn3/browser_wasi_shim/dist/index.js"}}
        </script>
        <div id="mount" style="height:480px;width:720px"></div>
        <script type="module">
          import { prepareApp, startApp } from '/product/crossswift.js'
          const options = { embedded: true, root: document.querySelector('#mount') }
          window.app = await startApp(options)
          window.prepare = async () => {
            const prepared = await prepareApp({ windowMode: 'desktop' })
            window.mount = params => prepared.mount({ ...options, ...params })
          }
        </script>`)
    }
    const mime = { '.js': 'text/javascript', '.wasm': 'application/wasm', '.css': 'text/css', '.json': 'application/json' }
    const file = path.resolve(product, url.pathname.slice('/product/'.length))
    if (!url.pathname.startsWith('/product/') || !file.startsWith(product + path.sep) ||
        !fs.existsSync(file) || !fs.statSync(file).isFile()) return res.writeHead(404).end()
    res.setHeader('Content-Type', mime[path.extname(file)] || 'application/octet-stream')
    fs.createReadStream(file).pipe(res)
  })
  try {
    const page = await browser.newPage()
    const errors = []
    let requests = 0
    page.on('request', req => { if (req.url().endsWith('.wasm')) requests++ })
    page.on('pageerror', error => errors.push(error.message))
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve))
    await page.goto(`http://127.0.0.1:${server.address().port}/`)
    page.setDefaultTimeout(10000)
    assert.deepEqual(errors, [])
    const root = page.locator('#mount')
    const frames = root.locator('.nativeapi-frame')
    await root.getByText('Open inspector', { exact: true }).first().click()
    await frames.nth(1).waitFor()
    assert.equal(await page.title(), 'Host')
    assert.equal(await page.locator('iframe').count(), 0)
    const size = await frames.first().boundingBox()
    assert.equal(size.width, 720)
    assert.equal(size.height, 480)
    await root.evaluate(el => { el.style.width = '640px' })
    await page.waitForFunction(() => document.querySelector('.nativeapi-frame').offsetWidth === 640)
    assert.deepEqual(errors, [])
    await page.evaluate(() => window.app.unmount())
    assert.equal(await frames.count(), 0)
    assert.equal(await page.locator('[data-crossswift-styles]').count(), 0)
    await page.evaluate(async () => {
      await window.prepare()
      window.app = await window.mount({
        initialWindow: 'inspector', onEmpty: () => { window.empty = true },
      })
    })
    await frames.first().locator('.nativeapi-bar').waitFor()
    assert.equal(await frames.count(), 1)
    assert.equal(await page.evaluate(() => window.app.openWindow('inspector')), true)
    assert.equal(await frames.count(), 1)
    assert.equal(await page.title(), 'Host')
    await frames.first().locator('.nativeapi-close').click()
    await page.waitForFunction(() => window.empty)
    await page.evaluate(() => window.app.unmount())
    const previous = requests
    await page.evaluate(async () => { window.app = await window.mount({}) })
    await root.getByText('Open inspector', { exact: true }).first().waitFor()
    assert.equal(await frames.count(), 1)
    assert.equal(requests, previous)
    await page.evaluate(() => window.app.unmount())
    assert.deepEqual(errors, [])
    console.log('PASS: DOM mount, desktop mode, named window, resize and teardown')
  } finally {
    await browser.close()
    server.close()
  }
}

test(path.resolve(process.argv[2])).catch(error => {
  console.error(error)
  process.exitCode = 1
})
