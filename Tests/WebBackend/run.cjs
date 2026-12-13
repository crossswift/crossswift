// From the repository root with a Release crossxcodebuild, the Wasm SDK,
// local Chrome and Playwright (optionally set PLAYWRIGHT_PATH to its module):
//   WEB_BUILD_DIR=.build/perf/web15 node Tests/WebBackend/run.cjs
//   node Tests/WebBackend/run.cjs <baseline-product-dir> <candidate-product-dir>
//   node Tests/WebBackend/run.cjs --demo <staged-XcodeDemo> [second-staged-XcodeDemo]
// With two builds, use two same-origin frames to reduce scheduler drift.
const assert = require('node:assert/strict')
const { execFileSync } = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright')

function buildFixture() {
  // Reuse the example entry point and a package-free synchronized Xcode project.
  const output = process.env.WEB_BUILD_DIR || '.build/perf/wasm'
  const fixture = path.join(output, 'fixture')
  const derived = path.resolve(output, 'probe')
  const project = path.join(fixture, 'XcodeDemo.xcodeproj')
  const sources = path.join(fixture, 'XcodeDemo')
  fs.mkdirSync(project, { recursive: true })
  fs.mkdirSync(sources, { recursive: true })
  const template = fs.readFileSync('Examples/NotesApp/NotesApp.xcodeproj/project.pbxproj', 'utf8')
  fs.writeFileSync(path.join(project, 'project.pbxproj'), template.replaceAll('NotesApp', 'XcodeDemo'))
  fs.copyFileSync('Examples/XcodeDemo/XcodeDemo/XcodeDemoApp.swift', path.join(sources, 'XcodeDemoApp.swift'))
  fs.copyFileSync(path.join(__dirname, 'ContentView.swift'), path.join(sources, 'ContentView.swift'))
  execFileSync('.build/release/crossxcodebuild', [
    '-project', project, '-scheme', 'XcodeDemo', '-configuration', 'Release',
    '-destination', 'generic/platform=Wasm', '-derivedDataPath', derived,
    '--scratch-path', path.join(derived, 'scratch'), 'build'
  ], { stdio: ['ignore', 'inherit', 'inherit'] })
  return path.join(derived, 'Build/Products/Release/XcodeDemo')
}

async function measure(demo) {
  function check(value, message) {
    if (!value) throw Error(message)
  }
  const root = document.getElementById('swiftui-root')
  const button = prefix => [...root.querySelectorAll('button')].find(el => el.textContent.startsWith(prefix))
  const text = prefix => [...root.querySelectorAll('[data-kind="Text"]')].filter(el => el.textContent.startsWith(prefix))
  const initialNodes = root.querySelectorAll('[data-node]').length
  const [last] = text('Static 999')
  const target = button(demo ? 'Parse .xcodeproj' : 'Count ')
  check(target, 'Missing control')
  if (!demo) check(last && text('Static ').length === 1000, 'Missing static subtree')
  const originalText = demo ? root.textContent : null

  // Time synchronous event dispatch plus the real Wasm render callback.
  // Excludes refresh wait and subsequent paint and display presentation.
  let duration = 0, callbacks = 0, mutations = 0
  const raf = window.requestAnimationFrame.bind(window)
  const frame = () => new Promise(raf)
  window.requestAnimationFrame = fn => raf(t => {
    const start = performance.now()
    fn(t)
    duration += performance.now() - start
    callbacks++
  })
  const watcher = new MutationObserver(records => { mutations += records.length })
  watcher.observe(root, { attributes: true, childList: true, characterData: true, subtree: true })
  await frame()
  await frame()
  const times = [], dispatches = [], renders = []
  let totalMutations = 0
  for (let i = 1; i <= 220; i++) {
    duration = callbacks = mutations = 0
    const start = performance.now()
    target.click()
    const dispatch = performance.now() - start
    await frame()
    const updated = demo ? (root.textContent === originalText) === (i % 2 === 0) : target.textContent === 'Count ' + i
    check(callbacks === 1 && updated, 'Expected one render per activation')
    if (i > 20) {
      times.push(dispatch + duration)
      dispatches.push(dispatch)
      renders.push(duration)
      totalMutations += mutations
    }
  }
  callbacks = mutations = 0
  const idle = { requestAnimationFrame: 0, setTimeout: 0, setInterval: 0 }
  const wake = window.setTimeout.bind(window)
  const originals = {}
  for (const key of Object.keys(idle)) {
    originals[key] = window[key]
    window[key] = (...args) => {
      idle[key]++
      return originals[key].apply(window, args)
    }
  }
  await new Promise(resolve => wake(resolve, 1000))
  Object.assign(window, originals)
  idle.callbacks = callbacks
  idle.mutations = mutations
  check(Object.values(idle).every(count => count === 0), 'Unexpected idle work: ' + JSON.stringify(idle))
  watcher.disconnect()
  window.requestAnimationFrame = raf
  if (!demo) {
    const [wrapped] = text('Wrapped')
    check(wrapped.textContent.includes('\n') && wrapped.scrollWidth <= wrapped.clientWidth + 1,
      'Measured line breaks lost during DOM rendering')
    check(last.isConnected, 'Static row remounted')
    const items = text('Item ')
    check(items.length === 3, 'Missing keyed items')
    button('Reverse').click()
    await frame()
    check(root.querySelector('input').value === 'Updated', 'Same-size editor update was skipped')
    check(text('Item ').length === 3 && text('Item ').every((el, i) => el === items[2 - i]), 'Reorder lost identity')
    button('Remove').click()
    await frame()
    check(text('Item ').length === 2 && !items[0].isConnected && !text('Detail 1').length, 'Stale subtree')
    button('Show').click()
    await frame()
    button('Dismiss').click()
    await frame()
    check(!button('Dismiss') && last.isConnected, 'Broken presentation teardown')
    const ids = [...root.querySelectorAll('[data-node]')].map(el => el.dataset.node)
    check(new Set(ids).size === ids.length && ids.length === initialNodes - 3, 'Unexpected DOM identity or count')
    for (let i = 0; i < 2; i++) {
      button('Remove').click()
      await frame()
    }
    check(!text('Item ').length && !text('Detail ').length && last.isConnected, 'Empty list retained stale rows')
  }
  function summary(values) {
    values.sort((a, b) => a - b)
    const quantile = p => values[Math.ceil(values.length * p) - 1]
    return {
      samples: values.length, mean: values.reduce((a, b) => a + b) / values.length,
      p50: quantile(0.50), p95: quantile(0.95), p99: quantile(0.99), max: values.at(-1)
    }
  }
  const wasm = performance.getEntriesByType('resource').find(entry => entry.name.endsWith('.wasm'))
  // FCP may reflect the HTML startup status. Track the first real button separately.
  const fcpMs = performance.getEntriesByType('paint').find(e => e.name === 'first-contentful-paint')?.startTime
  return {
    fcpMs: fcpMs ?? null, firstButtonMs: window.firstButtonMs, initialNodes, totalMutations, idle,
    // These are timestamps from frame navigation. Streaming and transfer overlap.
    wasm: {
      requestMs: wasm?.startTime, responseEndMs: wasm?.responseEnd, bytes: wasm?.decodedBodySize,
      streamingStartMs: window.streamingStartMs, streamingEndMs: window.streamingEndMs
    },
    dispatch: summary(dispatches), renderCallback: summary(renders), ...summary(times)
  }
}

async function verifyInputAndTeardown(demo) {
  const root = document.getElementById('swiftui-root')
  const frame = () => new Promise(requestAnimationFrame)
  const prefix = demo ? 'Parse .xcodeproj' : 'Count '
  const target = [...root.querySelectorAll('button')].find(el => el.textContent.startsWith(prefix))
  const input = root.querySelector('input')
  if (input.getAttribute('aria-label') !== (demo ? 'Enter release note' : 'Input')) throw Error('Missing field label')
  input.focus()
  input.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }))
  input.value = '編集中'
  target.click()
  await frame()
  if (document.activeElement !== input || input.value !== '編集中') throw Error('Composition lost')
  input.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true }))
  await frame()
  window.__crossSwiftUIHotReload.unmount()
  if (root.childElementCount) throw Error('Detached DOM survived')
}

async function run() {
  const demo = process.argv[2] === '--demo'
  const products = process.argv.slice(demo ? 3 : 2).map(p => path.resolve(p))
  if (demo) assert(products.length, 'Expected a staged XcodeDemo product')
  if (!products.length) products.push(buildFixture())
  assert(products.length <= 2)
  const browser = await chromium.launch({ channel: process.env.CHROME_CHANNEL || 'chrome', headless: true })
  const errors = []
  try {
    const page = await browser.newPage({ viewport: { width: 2000, height: 850 } })
    const origin = 'https://crossswift.test'
    const headers = { 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp' }
    // Serve only the selected builds. No HTTP server or network access.
    await page.route('**/*', route => {
      const url = new URL(route.request().url())
      if (url.origin !== origin) return route.abort()
      if (url.pathname === '/') {
        const body = products.map((_, i) => '<iframe width="960" height="800" src="/' + i + '/index.html"></iframe>').join('')
        return route.fulfill({ body, headers, contentType: 'text/html' })
      }
      const [, index, ...rest] = decodeURIComponent(url.pathname).split('/')
      const root = products[Number(index)]
      if (!root) return route.abort()
      const file = path.resolve(root, ...rest)
      if (!file.startsWith(root + path.sep) || !fs.existsSync(file)) return route.abort()
      return route.fulfill({ path: file, headers })
    })
    page.on('pageerror', e => errors.push(e.message))
    await page.addInitScript(() => {
      const stream = WebAssembly.instantiateStreaming
      if (stream) {
        WebAssembly.instantiateStreaming = (...args) => {
          window.streamingStartMs = performance.now()
          const result = stream(...args)
          result.then(() => { window.streamingEndMs = performance.now() }, () => {})
          return result
        }
      }
      const observer = new MutationObserver(() => {
        if (document.querySelector('#swiftui-root button[data-node]')) {
          window.firstButtonMs = performance.now()
          observer.disconnect()
        }
      })
      observer.observe(document, { childList: true, subtree: true })
    })
    await page.goto(origin)
    const frames = page.mainFrame().childFrames().sort((a, b) => a.url().localeCompare(b.url()))
    assert.equal(frames.length, products.length)
    await Promise.all(frames.map(frame => frame.waitForSelector('button[data-node]', { state: 'attached' })))
    const results = await Promise.all(frames.map(frame => frame.evaluate(measure, demo)))
    // Only one frame can own keyboard focus at a time.
    for (const frame of frames) await frame.evaluate(verifyInputAndTeardown, demo)
    assert.deepEqual(errors, [])
    console.log(JSON.stringify({ browser: browser.version(), products, results }))
  } finally {
    await browser.close()
  }
}
run().catch(error => { console.error(error); process.exitCode = 1 })
