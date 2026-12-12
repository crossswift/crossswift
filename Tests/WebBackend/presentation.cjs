// Usage: PLAYWRIGHT_PATH=... node Tests/WebBackend/presentation.cjs <Release fixture directory>
// Report only clicks paired with a changed DOM and a matching Chrome frame.
// Headless compositor timestamps exclude physical input and display scanout.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright')

function summary(samples) {
  assert(samples.length > 0 && samples.every(n => Number.isFinite(n) && n >= 0))
  const sorted = [...samples].sort((a, b) => a - b)
  const percentile = q => sorted[Math.ceil(q * samples.length) - 1]
  return {
    samples: samples.length, mean: samples.reduce((a, b) => a + b, 0) / samples.length,
    p50: percentile(.5), p95: percentile(.95), p99: percentile(.99), max: sorted.at(-1),
    over8ms33: samples.filter(n => n > 8.33).length,
    over16ms67: samples.filter(n => n > 16.67).length
  }
}

async function record(page, action) {
  const session = await page.context().newCDPSession(page)
  const events = []
  const names = new Set(['EventTiming', 'EventLatency', 'AnimationFrame::Presentation',
    'csInput', 'csMutation', 'csScroll', 'ScrollJankV4', 'Presentation'])
  session.on('Tracing.dataCollected', ({ value }) => {
    for (const event of value) if (names.has(event.name)) events.push(event)
  })
  const done = new Promise(resolve => session.once('Tracing.tracingComplete', resolve))
  await session.send('Tracing.start', {
    categories: 'devtools.timeline,blink.user_timing,benchmark,input',
    options: 'record-as-much-as-possible'
  })
  try {
    await action(session)
    await page.waitForTimeout(150)
  } finally {
    await session.send('Tracing.end')
    const trace = await done
    await session.detach()
    assert(!trace.dataLossOccurred, 'Lost trace data')
  }
  return events.sort((a, b) => a.ts - b.ts)
}

async function clicks(page) {
  const button = page.getByRole('button', { name: /^Count / })
  const bounds = await button.boundingBox()
  assert(bounds && bounds.width > 0 && bounds.height > 0)
  await button.evaluate(el => {
    el.addEventListener('click', e => { if (e.isTrusted) performance.mark('csInput') }, true)
    new MutationObserver(() => performance.mark('csMutation'))
      .observe(el, { characterData: true, childList: true, subtree: true })
  })
  const warmup = 10, count = 100
  const trace = await record(page, async () => {
    for (let i = 1; i <= warmup + count; i++) {
      await page.mouse.click(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2)
      await page.waitForFunction(i => document.querySelector('button').textContent === 'Count ' + i,
        i, { timeout: 3000 })
      // Avoid always sampling a single refresh phase.
      await page.waitForTimeout(35 + (i * 13) % 31)
    }
  })
  const events = trace.filter(e => e.name === 'EventTiming' && e.args.data?.type === 'click')
  const starts = trace.filter(e => e.name === 'csInput')
  const changes = trace.filter(e => e.name === 'csMutation')
  for (const series of [events, starts, changes]) assert.equal(series.length, count + warmup)
  const frames = new Set(trace.filter(e => e.name === 'AnimationFrame::Presentation')
    .map(e => e.pid + '/' + e.ts))
  const rows = events.map(({ ts, pid, args: { data } }, i) => {
    const end = ts + Math.round(data.duration * 1000)
    assert(data.interactionId && frames.has(pid + '/' + end), 'No matching compositor frame')
    assert(ts <= starts[i].ts && starts[i].ts <= changes[i].ts && changes[i].ts <= end,
      'DOM update missed the reported click frame')
    const commit = data.commitFinishTime - data.timeStamp
    assert(commit > 0 && commit <= data.duration)
    return [data.duration, (starts[i].ts - ts) / 1000, (changes[i].ts - ts) / 1000, commit]
  })
  const summarize = index => summary(rows.slice(warmup).map(row => row[index]))
  return { warmup, clickToPresentation: summarize(0), clickToListener: summarize(1),
    clickToDOM: summarize(2), clickToCommit: summarize(3), firstClickMs: rows[0][0],
    samplesMs: rows.slice(warmup) }
}

async function scroll(page) {
  const view = page.locator('[data-kind="ScrollView"]')
  const distance = 20000, speed = 1000
  const bounds = await view.boundingBox()
  assert(bounds && bounds.height > 0 && bounds.width > 0)
  const available = await view.evaluate(el => {
    el.addEventListener('scroll', () => performance.mark('csScroll'), { passive: true })
    return el.scrollHeight - el.clientHeight
  })
  assert(available >= distance && await view.evaluate(el => el.scrollTop) === 0)
  const trace = await record(page, session => session.send('Input.synthesizeScrollGesture', {
    x: Math.round(bounds.x + bounds.width / 2), y: Math.round(bounds.y + bounds.height / 2),
    yDistance: -distance, speed, gestureSourceType: 'mouse', preventFling: true
  }))
  const end = await view.evaluate(el => el.scrollTop)
  assert(Math.abs(end - distance) <= 1, 'Unexpected scroll distance')
  const scrolls = trace.filter(e => e.name === 'csScroll')
  assert(scrolls.length > 1)
  const frameEvents = trace.filter(e => e.pid === scrolls[0].pid && e.args.scroll_jank_v4)
  const frames = frameEvents.filter(e => e.name === 'Presentation' && e.ph === 'n').map(e => e.ts)
  const results = frameEvents.filter(e => e.name === 'ScrollJankV4' && e.ph === 'b')
    .map(e => e.args.scroll_jank_v4)
  assert(frames.length > 1 && results.length > 1 && results.every(r => typeof r.is_janky === 'boolean'))
  // A gesture may produce more than one input event per compositor frame.
  const intervalsMs = frames.slice(1).map((t, i) => (t - frames[i]) / 1000)
  assert(intervalsMs.every(n => n > 0))
  const vsyncMs = summary(trace.filter(e => e.name === 'EventLatency' &&
    e.args.event_latency?.event_type?.endsWith('GESTURE_SCROLL_UPDATE'))
    .map(e => e.args.event_latency.vsync_interval_ms).filter(n => n > 0)).p50
  const missed = intervalsMs.reduce((n, ms) => n + Math.max(0, Math.round(ms / vsyncMs) - 1), 0)
  return { distance: end, speed, scrollEvents: scrolls.length, presentations: frames.length,
    observedHz: 1e6 * intervalsMs.length / (frames.at(-1) - frames[0]), vsyncMs,
    chromeJankEvaluations: results.length, chromeJanky: results.filter(r => r.is_janky).length,
    estimatedMissedIntervals: missed, interval: summary(intervalsMs), intervalsMs }
}

async function main() {
  assert(process.argv[2], 'Release fixture directory required')
  const root = path.resolve(process.argv[2])
  const origin = 'https://crossswift.test'
  const browser = await chromium.launch({ channel: process.env.CHROME_CHANNEL || 'chrome', headless: true })
  try {
    const page = await browser.newPage({ viewport: { width: 960, height: 800 } })
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    await page.route('**/*', route => {
      const url = new URL(route.request().url())
      const file = path.resolve(root, '.' + decodeURIComponent(url.pathname))
      if (url.origin !== origin || !file.startsWith(root + path.sep) || !fs.existsSync(file)) {
        return route.abort()
      }
      return route.fulfill({ path: file, headers: {
        'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp'
      } })
    })
    await page.goto(origin + '/index.html')
    await page.getByRole('button', { name: 'Count 0' }).waitFor()
    const clickResults = await clicks(page)
    const scrollResults = await scroll(page)
    assert.deepEqual(errors, [])
    console.log(JSON.stringify({ browser: browser.version(), clickResults, scrollResults }))
  } finally {
    await browser.close()
  }
}
main().catch(error => { console.error(error); process.exitCode = 1 })
