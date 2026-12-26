import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { existsSync } from 'node:fs'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, before, test } from 'node:test'
import { setTimeout as delay } from 'node:timers/promises'
import { createStaticServer } from '../server.mjs'

// Looks at the built page in the Chrome of this computer. Chrome is driven through its
// debugging pipe, so no package has to download another browser.
const chromePath = [
  process.env.CHROME_PATH,
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
].find((path) => path && existsSync(path))
const options = { skip: !chromePath && !process.env.CI && 'Chrome is not installed', timeout: 60_000 }

let chrome, profile, server, address, isReady
let lastId = 0
const replies = new Map()
const listeners = new Map()
// Whoever waits for Chrome has to hear about its end, or the tests would never finish.
let isGone = false
let reportEnd
const end = new Promise((_, reject) => {
  reportEnd = (reason) => {
    isGone = true
    reject(new Error(`Chrome has ended: ${reason}`))
  }
})
end.catch(() => {})

function send(method, params = {}, sessionId) {
  const id = ++lastId
  const reply = new Promise((resolve, reject) => replies.set(id, { resolve, reject, method }))
  if (!isGone) chrome.stdio[3].write(`${JSON.stringify({ id, method, params, sessionId })}\0`)
  return Promise.race([reply, end])
}

function receive({ id, method, params, sessionId, result, error }) {
  if (id === undefined) return listeners.get(sessionId)?.(method, params)
  const reply = replies.get(id)
  replies.delete(id)
  if (error) reply.reject(new Error(`${reply.method}: ${error.message}`))
  else reply.resolve(result)
}

const start = async () => {
  if (options.skip) return
  assert.ok(chromePath, 'These tests need Chrome. Set CHROME_PATH if it is somewhere else.')
  server = await createStaticServer()
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  address = `http://127.0.0.1:${server.address().port}/`
  profile = await mkdtemp(join(tmpdir(), 'rouyu-chrome-'))
  chrome = spawn(chromePath, [
    '--headless=new', '--remote-debugging-pipe', `--user-data-dir=${profile}`, '--no-first-run',
    // Linux has wide ones, but not in pictures, where everything would then stand elsewhere.
    '--hide-scrollbars',
    // Every computer has a mouse here, and none a graphics card, like those of GitHub Actions.
    '--blink-settings=primaryHoverType=2,availableHoverTypes=2,primaryPointerType=4,availablePointerTypes=4', '--disable-gpu',
    '--disable-background-networking', '--disable-component-update', '--disable-sync', '--mute-audio',
    ...(process.env.CI ? ['--no-sandbox'] : []),
  ], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] })
  chrome.once('error', (error) => reportEnd(error.message))
  chrome.once('exit', (code, signal) => reportEnd(signal ?? `exit code ${code}`))
  chrome.stdio[3].on('error', () => {})
  let rest = ''
  chrome.stdio[4].setEncoding('utf8').on('data', (chunk) => {
    const messages = (rest + chunk).split('\0')
    rest = messages.pop()
    for (const message of messages) receive(JSON.parse(message))
  })
}
before(() => isReady = start())
after(async () => {
  // Node does not wait for it if no test has the name that somebody asked for.
  await isReady
  if (!chrome) return
  send('Browser.close').catch(() => {})
  await end.catch(() => {})
  server.closeAllConnections()
  server.close()
  await rm(profile, { recursive: true, maxRetries: 10, retryDelay: 100 })
})

/**
 * `url` other than the page itself is only used as a place to run code. In a busy browser,
 * whatever comes into view has just left it: it reports several changes at once.
 */
async function open(context, { width = 1366, reducedMotion = false, scripts = true, isBusy = false, url = address } = {}) {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', newWindow: true })
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true })
  const call = (method, params) => send(method, params, sessionId)
  const problems = []
  let loaded
  const load = new Promise((resolve) => { loaded = resolve })
  listeners.set(sessionId, (method, params) => {
    if (method === 'Page.loadEventFired') loaded()
    if (method === 'Runtime.exceptionThrown') problems.push(params.exceptionDetails.exception?.description)
    if (method === 'Log.entryAdded' && params.entry.level === 'error') problems.push(`${params.entry.text} ${params.entry.url ?? ''}`)
  })
  const resize = (newWidth) => call('Emulation.setDeviceMetricsOverride', {
    width: newWidth, height: 900, deviceScaleFactor: 1, mobile: false,
  })
  await Promise.all(['Page.enable', 'Runtime.enable', 'Log.enable'].map((method) => call(method)))
  await resize(width)
  await call('Emulation.setEmulatedMedia', {
    features: [{ name: 'prefers-reduced-motion', value: reducedMotion ? 'reduce' : 'no-preference' }],
  })
  await call('Emulation.setScriptExecutionDisabled', { value: !scripts })
  // The scenes change every 3.6 seconds. Here it is 20 times as fast, but only once a test
  // starts the clock.
  await call('Page.addScriptToEvaluateOnNewDocument', {
    source: `{
      const { setInterval, IntersectionObserver } = window
      window.setInterval = (run, time) => setInterval(() => window.clockRuns && run(), time / 20)
      if (${isBusy}) window.IntersectionObserver = class extends IntersectionObserver {
        constructor(report, options) {
          super((entries) => report(entries.flatMap(({ target, isIntersecting }) => [
            { target, isIntersecting: !isIntersecting }, { target, isIntersecting },
          ])), options)
        }
      }
    }`,
  })
  if (url !== 'about:blank') {
    await call('Page.navigate', { url })
    await Promise.race([load, end])
  }
  const run = async (action, ...values) => {
    const { result, exceptionDetails } = await call('Runtime.evaluate', {
      expression: `(${action})(...${JSON.stringify(values)})`, awaitPromise: true, returnByValue: true,
    })
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text)
    return result.value
  }
  context.after(async () => {
    listeners.delete(sessionId)
    await send('Target.closeTarget', { targetId })
    assert.deepEqual(problems, [], 'The page must work without errors')
  })
  return { call, resize, run }
}

async function until(condition, message) {
  for (let tries = 0; tries < 200; tries += 1) {
    if (await condition()) return
    await delay(50)
  }
  assert.fail(`Timed out: ${message}`)
}

/** Every place that shows something about the scene, by what it shows. */
const shownScene = () => {
  const text = (selector) => document.querySelector(selector).textContent
  const color = (selector, property) => {
    const sample = document.body.appendChild(document.createElement('i'))
    sample.style.color = document.querySelector(selector).style.getPropertyValue(property)
    const { color: result } = getComputedStyle(sample)
    sample.remove()
    return result
  }
  return {
    title: [text('.speech-bubble > span'), text('.scene-panel strong'), text('.scene-readout h3')],
    message: [text('.speech-bubble > strong'), text('.console-message strong').replace(/[“”]/g, '')],
    number: [text('.scene-chip-top span').match(/\d+/)[0], text('.huge-scene-number')],
    subtitle: [text('.scene-readout > span')],
    note: [text('.console-aside .event-entry p')],
    color: [color('.hero-stage', '--scene-color'), color('.scene-console', '--scene-color'), color('.scene-panel .mini-icon', 'background-color')],
    icon: ['.scene-panel .mini-icon > svg', '.scene-readout > svg'].map((part) => document.querySelector(part).innerHTML),
    tab: [[...document.querySelectorAll('.scene-tabs button')].findIndex((button) => button.getAttribute('aria-pressed') === 'true')],
  }
}
const startClock = () => { window.clockRuns = true }
/** After four changes, the same scene is back. So the changes have to be counted. */
const countChanges = () => {
  window.changes = 0
  new MutationObserver(() => { window.changes += 1 }).observe(document.querySelector('.scene-tabs'), { attributes: true, subtree: true })
}
const changes = () => window.changes
const moving = () => document.getAnimations().filter((animation) => animation.playState === 'running')
  .map((animation) => animation.effect.target.className || animation.effect.target.localName)
const click = (selector) => document.querySelector(selector).click()
const show = (selector) => document.querySelector(selector).scrollIntoView({ block: 'center', behavior: 'instant' })
const isShown = (selector) => document.querySelector(selector).checkVisibility()
const barWidth = () => document.querySelector('.progress-track i').getBoundingClientRect().width
/** Text with a box that is too small for it, behind the edge of another box, or beside the window. */
const cutOff = () => [...document.querySelectorAll('main *')].filter((element) => {
  const texts = [...element.childNodes].filter((node) => node.nodeType === Node.TEXT_NODE && node.data.trim())
  if (!texts.length || element.closest('.marquee, [aria-hidden=true], .visually-hidden') || !element.checkVisibility()) return false
  const { left, right } = element.getBoundingClientRect()
  if (left < -0.5 || right > innerWidth + 0.5 || element.scrollWidth > element.clientWidth + 1 && getComputedStyle(element).overflowX === 'hidden') return true
  const lines = texts.flatMap((node) => {
    const range = document.createRange()
    range.selectNodeContents(node)
    return [...range.getClientRects()]
  })
  for (let box = element; box !== document.body; box = box.parentElement) {
    if (getComputedStyle(box).overflowY === 'visible') continue
    const edge = box.getBoundingClientRect()
    // Headlines on this page are nearly as tall as their line, so the whole line counts.
    if (lines.some((line) => line.left < edge.left - 1 || line.right > edge.right + 1
      || line.top < edge.top - 1 || line.bottom > edge.bottom + 1)) return true
  }
  return false
}).map((element) => `${element.className || element.localName}: ${element.textContent.slice(0, 20)}`)
/** Lines of text on top of each other. */
const covered = () => {
  const lines = [...document.querySelectorAll('main *')]
    .filter((element) => !element.closest('.marquee, [aria-hidden=true], .visually-hidden') && element.checkVisibility())
    .flatMap((element) => [...element.childNodes].filter((node) => node.nodeType === Node.TEXT_NODE && node.data.trim()).flatMap((node) => {
      const range = document.createRange()
      range.selectNodeContents(node)
      // The letters fill about three fifths of the height.
      return [...range.getClientRects()].map(({ left, right, top, bottom, height }) => ({
        element, text: node.data.trim().slice(0, 20), left, right, top: top + height / 5, bottom: bottom - height / 5,
      }))
    }))
  return lines.flatMap((one, index) => lines.slice(index + 1).filter((other) => one.element !== other.element
    && Math.min(one.right, other.right) - Math.max(one.left, other.left) > 1
    && Math.min(one.bottom, other.bottom) - Math.max(one.top, other.top) > 1).map((other) => `${one.text} / ${other.text}`))
}
/** Browsers can make the text larger, and nothing else. */
const enlarge = () => {
  const elements = [...document.querySelectorAll('body *')]
  for (const element of elements) element.style.removeProperty('font-size')
  const sizes = elements.map((element) => getComputedStyle(element).fontSize)
  elements.forEach((element, index) => { element.style.fontSize = `calc(2 * ${sizes[index]})` })
}
const frame = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)))
const lookAway = (hidden) => {
  Object.defineProperty(document, 'hidden', { configurable: true, get: () => hidden })
  document.dispatchEvent(new Event('visibilitychange'))
}
const lean = () => {
  const stage = document.querySelector('.hero-stage')
  for (const animation of stage.getAnimations()) animation.finish()
  return getComputedStyle(stage).transform
}
/** How the picture leans while the mouse is over it. */
const tilt = async (call, run) => {
  const [x, y] = await run(() => {
    const { left, top, width, height } = document.querySelector('.hero-stage-wrap').getBoundingClientRect()
    return [left + width * 0.8, top + height * 0.4]
  })
  await call('Input.dispatchMouseEvent', { type: 'mouseMoved', x: x - 30, y })
  await call('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y })
  await run(frame)
  return run(lean)
}

test('Chinese characters have their real width on this computer', options, async (context) => {
  const { run } = await open(context, { url: 'about:blank' })
  assert.equal(await run(() => {
    const drawing = document.createElement('canvas').getContext('2d')
    drawing.font = '100px sans-serif'
    return Math.round(drawing.measureText('肉鱼').width)
  }), 200, 'The layout tests need a Chinese font, for example fonts-noto-cjk')
})

test('the scenes take turns until somebody chooses one', options, async (context) => {
  for (const choose of [click, (selector) => document.querySelector(selector).focus()]) {
    const { run } = await open(context)
    const first = await run(shownScene)
    assert.deepEqual(first.tab, [0])
    await run(startClock)
    await until(async () => (await run(shownScene)).tab[0] !== 0, 'the next scene')
    await run(choose, '.scene-tabs button:nth-child(3)')
    if (choose === click) assert.deepEqual((await run(shownScene)).tab, [2])
    await run(countChanges)
    await delay(700)
    assert.equal(await run(changes), 0, 'A chosen scene must stay')
  }
})

test('a scene changes everywhere at once', options, async (context) => {
  const { run } = await open(context)
  const scenes = []
  for (const number of [1, 2, 3, 4]) {
    await run(click, `.scene-tabs button:nth-child(${number})`)
    scenes.push(await run(shownScene))
    for (const [part, places] of Object.entries(scenes.at(-1))) {
      assert.equal(new Set(places).size, 1, `Scene ${number}: not the same ${part} everywhere: ${places.join(' | ')}`)
    }
  }
  for (const part of Object.keys(scenes[0])) {
    assert.equal(new Set(scenes.map((scene) => scene[part][0])).size, 4, `Every scene needs its own ${part}`)
  }
})

test('everything that moves can be paused', options, async (context) => {
  const { call, run } = await open(context)
  const nameOfButton = async () => (await call('Accessibility.getFullAXTree')).nodes
    .find((node) => node.role?.value === 'button' && node.name.value.includes('动画')).name.value
  const upright = await run(lean)
  await run(startClock)
  await until(async () => (await run(moving)).length > 0, 'the first animations')
  assert.equal(await nameOfButton(), 'LIVE 暂停动画')
  assert.notEqual(await tilt(call, run), upright, 'The picture follows the mouse')
  await run(click, '.motion-toggle')
  await until(async () => (await run(moving)).length === 0, 'the animations to pause')
  assert.equal(await nameOfButton(), 'PAUSED 暂停动画')
  assert.deepEqual(await run(() => [document.querySelector('.motion-toggle').ariaPressed, document.querySelector('.motion-toggle').title]), ['true', '继续播放动画'])
  assert.equal(await tilt(call, run), upright, 'The picture must not follow the mouse during a pause')
  await run(countChanges)
  await run(show, '.progress-track')
  await run(frame)
  assert.ok(await run(barWidth) > 100, 'The bar stands for four out of four, so it must not stay empty')
  await run(show, '.sprite-pet')
  await until(() => run(() => document.querySelector('.sprite-sheet')?.complete), 'the frames of the Codex pet')
  await delay(700)
  assert.deepEqual(await run(moving), [], 'Scrolling must not start anything')
  assert.equal(await run(changes), 0, 'The scenes must pause as well')
  await run(click, '.motion-toggle')
  await until(async () => (await run(moving)).length > 0, 'the animations to go on')
})

test('nothing moves where nobody looks', options, async (context) => {
  const { resize, run } = await open(context, { isBusy: true })
  const farAway = () => document.getAnimations().filter((animation) => {
    const { top, bottom } = animation.effect.target.closest('[data-motion-region], .sprite-pet').getBoundingClientRect()
    return animation.playState === 'running' && (bottom < -90 || top > innerHeight + 90)
  }).map((animation) => animation.effect.target.className || animation.effect.target.localName)
  await run(startClock)
  for (const place of ['.sprite-pet', '.final-copy', '.hero-copy']) {
    await run(show, place)
    await until(async () => (await run(farAway)).length === 0 && (await run(moving)).length > 0, `only what is near ${place} to move`)
    if (place !== '.final-copy') continue
    await run(countChanges)
    await delay(500)
    assert.equal(await run(changes), 0, 'The scenes wait until they are visible')
  }
  // On phones, the decoration stands still everywhere.
  await resize(390)
  await run(show, '.final-copy')
  await until(async () => (await run(moving)).includes('final-pet'), 'the pet at the end of the page')
  assert.deepEqual((await run(moving)).filter((name) => /orbit|reticle|halo/.test(name)), [])

  await run(lookAway, true)
  await until(async () => (await run(moving)).length === 0, 'everything to stop in a hidden tab')
})

test('the bar fills up once', options, async (context) => {
  const { run } = await open(context)
  await run(show, '.progress-track')
  await until(async () => await run(barWidth) > 0, 'the bar to grow')
  const full = await run(() => document.querySelector('.progress-track').getBoundingClientRect().width)
  assert.ok(await run(barWidth) < full, 'It must not be full at once')
  await run(() => document.querySelector('.progress-track i').getAnimations().forEach((animation) => animation.finish()))
  await run(frame)
  for (const action of [lookAway, () => document.querySelector('.motion-toggle').click()]) {
    for (const isAway of [true, false]) {
      await run(action, isAway)
      await run(frame)
      assert.equal(await run(barWidth), full, 'It must stay full during a look at another tab, or a pause, and after it')
    }
  }
})

test('whoever prefers reduced motion gets none', options, async (context) => {
  const { call, run } = await open(context, { reducedMotion: true })
  const upright = await run(lean)
  await run(startClock)
  assert.equal(await tilt(call, run), upright, 'The picture must not follow the mouse')
  await run(countChanges)
  for (const place of ['.hero-copy', '.scene-console', '.progress-track', '.sprite-pet', '.final-copy']) {
    await run(show, place)
    await delay(150)
    assert.deepEqual(await run(moving), [], `Nothing may move at ${place}`)
  }
  assert.equal(await run(changes), 0, 'The scenes must not take turns')
  assert.ok(await run(barWidth) > 100, 'The bar must be full')
  assert.deepEqual(await run(() => [...document.querySelectorAll('*')].filter((element) => {
    const { transitionDuration, scrollBehavior } = getComputedStyle(element)
    return scrollBehavior !== 'auto' || transitionDuration.split(',').some((time) => parseFloat(time) > 0.001)
  }).map((element) => element.className || element.localName)), [], 'Buttons and scrolling must not glide either')
  assert.equal(await run(() => getComputedStyle(document.querySelector('.motion-toggle')).visibility), 'hidden', 'There is nothing to pause')

  // The setting can change while the page is open.
  await call('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'no-preference' }] })
  await until(async () => (await run(moving)).length > 0, 'the animations after the setting has changed')
})

test('the Codex pet shows whole frames, all 88 of them', options, async (context) => {
  for (const isBusy of [false, true]) {
    const { run } = await open(context, { isBusy })
    await until(() => run(() => document.querySelector('.hero-section').dataset.active === 'true'), 'the first look around')
    assert.ok(await run(() => !document.querySelector('.sprite-sheet')), 'Half a megabyte has to wait until somebody comes near')
    await run(show, '.sprite-pet')
    await until(() => run(() => document.querySelector('.sprite-sheet')?.getAnimations().length === 1), 'the Codex pet')
    const { window: size, places } = await run(() => {
      const { clientWidth, clientHeight } = document.querySelector('.sprite-pet')
      const frames = document.querySelector('.sprite-sheet').getAnimations()[0].effect.getKeyframes()
      return { window: [clientWidth, clientHeight], places: frames.map((frame) => frame.transform.match(/-?[\d.]+(?=px)/g).map(Number)) }
    })
    assert.deepEqual(size, [192, 208])
    assert.ok(places.every(([x, y]) => -x % 192 === 0 && -y % 208 === 0 && x <= 0 && x > -1536 && y <= 0 && y > -2288), 'Each step must show one frame')
    assert.equal(new Set(places.map(String)).size, 88)
  }
})

test('the ribbon never runs empty', options, async (context) => {
  const { resize, run } = await open(context)
  for (const width of [390, 1366, 1920, 2560, 3840, 5120]) {
    await resize(width)
    assert.ok(await run(() => {
      const track = document.querySelector('.marquee-track')
      const [animation] = track.getAnimations()
      return [0, 0.5, 0.9999].every((part) => {
        animation.currentTime = animation.effect.getComputedTiming().duration * part
        const { left, right } = track.getBoundingClientRect()
        return left <= 0 && right >= innerWidth
      })
    }), `At ${width} px`)
  }
})

test('the cards around the pet keep clear of each other, and nothing shines through', options, async (context) => {
  const { resize, run } = await open(context, { reducedMotion: true })
  for (const width of [320, 340, 351, 390, 640, 641, 820, 960, 961, 1000, 1095, 1120, 1121, 1180, 1181, 1366, 1920]) {
    await resize(width)
    for (const number of [1, 2, 3, 4]) {
      await run(click, `.scene-tabs button:nth-child(${number})`)
      assert.deepEqual(await run(() => {
        const cards = ['.window-bar', '.scene-chip-top', '.speech-bubble', '.scene-chip-bottom', '.scene-panel', '.privacy-panel']
          .map((name) => ({ name, element: document.querySelector(name) })).filter(({ element }) => element.checkVisibility())
          .map(({ name, element }) => ({ name, box: element.getBoundingClientRect(), color: getComputedStyle(element).backgroundColor }))
        return cards.filter(({ color }) => !color.startsWith('rgb(')).map(({ name, color }) => `${name}: ${color}`).concat(cards.flatMap((one, index) => cards.slice(index + 1).filter((other) => one.box.left < other.box.right
          && other.box.left < one.box.right && one.box.top < other.box.bottom && other.box.top < one.box.bottom)
          .map((other) => `${one.name} and ${other.name}`)))
      }), [], `At ${width} px, scene ${number}`)
    }
  }
})

test('the navigation never covers what has the focus', options, async (context) => {
  const { run } = await open(context, { reducedMotion: true })
  const covered = await run(async () => {
    const nav = document.querySelector('.nav-shell').getBoundingClientRect()
    const found = []
    for (const element of document.querySelectorAll('main a, main button')) {
      if (element.closest('.nav-shell') || !element.checkVisibility({ visibilityProperty: true })) continue
      // As far down as it takes to put it right below the navigation.
      window.scrollBy(0, element.getBoundingClientRect().top - nav.top)
      element.focus()
      await new Promise((done) => requestAnimationFrame(done))
      const { top, bottom } = element.getBoundingClientRect()
      if (top < nav.bottom || bottom > innerHeight) found.push(element.textContent)
      element.blur()
    }
    return found
  })
  assert.deepEqual(covered, [])
})

test('whoever uses the keyboard sees where they are (WCAG 2.4.13)', options, async (context) => {
  const { call, run } = await open(context, { reducedMotion: true })
  const canvas = await open(context, { url: 'about:blank' })
  await call('Emulation.setFocusEmulationEnabled', { enabled: true })
  const press = async (type) => call('Input.dispatchKeyEvent', { type, key: 'Tab', code: 'Tab', windowsVirtualKeyCode: 9 })
  const take = async (box) => (await call('Page.captureScreenshot', { clip: { ...box, scale: 1 } })).data
  const names = []
  const unclear = []
  for (;;) {
    await press('rawKeyDown')
    await press('keyUp')
    const target = await run(() => {
      const { activeElement } = document
      if (activeElement === document.body) return null
      const { x, y, width, height } = activeElement.getBoundingClientRect()
      const [left, top] = [Math.floor(x + scrollX) - 9, Math.floor(y + scrollY) - 9]
      return {
        name: activeElement.textContent, needed: 4 * (width + height) - 16,
        box: { x: left, y: top, width: Math.ceil(width) + 18, height: Math.ceil(height) + 18 },
      }
    })
    if (!target) break
    names.push(target.name)
    const withFocus = await take(target.box)
    await run(() => document.activeElement.blur())
    const changed = await canvas.run(async (...pictures) => {
      const [one, other] = await Promise.all(pictures.map(async (picture) => {
        const image = new Image()
        image.src = `data:image/png;base64,${picture}`
        await image.decode()
        const drawing = Object.assign(document.createElement('canvas'), { width: image.width, height: image.height }).getContext('2d')
        drawing.drawImage(image, 0, 0)
        const { data } = drawing.getImageData(0, 0, image.width, image.height)
        const linear = (value) => value <= 10 ? value / 3294.6 : ((value / 255 + 0.055) / 1.055) ** 2.4
        return Float64Array.from({ length: data.length / 4 }, (_, index) => 0.2126 * linear(data[index * 4])
          + 0.7152 * linear(data[index * 4 + 1]) + 0.0722 * linear(data[index * 4 + 2]))
      }))
      return one.filter((light, index) => (Math.max(light, other[index]) + 0.05) / (Math.min(light, other[index]) + 0.05) >= 3).length
    }, withFocus, await take(target.box))
    if (changed < target.needed) unclear.push(`${target.name}: ${changed} of ${Math.ceil(target.needed)} pixels`)
  }
  assert.deepEqual(unclear, [])
  assert.equal(names.length, await run(() => [...document.querySelectorAll('a, button')].filter((element) =>
    element.checkVisibility({ visibilityProperty: true })).length), 'Every link and button must be reachable')
})

test('no text is cut off, at any width', options, async (context) => {
  const { resize, run } = await open(context, { reducedMotion: true })
  for (const width of [320, 360, 390, 640, 641, 820, 960, 961, 1000, 1180, 1181, 1366, 1920]) {
    await resize(width)
    assert.deepEqual(await run(cutOff), [], `At ${width} px`)
    const missing = await run(() => [
      'h1', '.hero-lede', '.hero-actions .button-primary', '.hero-pet', '.speech-bubble', '.scene-tabs', '.control-window img', '.final-copy .button-dark',
    ].filter((part) => !document.querySelector(part).checkVisibility({ opacityProperty: true, visibilityProperty: true })))
    assert.deepEqual(missing, [], `At ${width} px, hidden`)
  }
})

test('text that is twice as large hides nothing (WCAG 1.4.4)', options, async (context) => {
  const { resize, run } = await open(context, { reducedMotion: true })
  for (const width of [390, 820, 961, 1366, 1920]) {
    await resize(width)
    await run(enlarge)
    assert.deepEqual([...await run(cutOff), ...await run(covered)], [], `At ${width} px`)
  }
})

test('the pet never covers the last headline and its buttons', options, async (context) => {
  for (const reducedMotion of [false, true]) {
    const { resize, run } = await open(context, { reducedMotion })
    for (const width of [360, 430, 520, 640, 641, 820, 960, 961, 1366, 1920]) {
      await resize(width)
      const covered = await run(() => {
        const pet = document.querySelector('.final-pet').getBoundingClientRect()
        // The picture has an empty margin, and the breathing tilts it a little.
        const margin = pet.width * 0.06
        return [...document.querySelectorAll('.final-copy h2, .final-copy .button')].filter((element) => {
          const { left, right, top, bottom } = element.getBoundingClientRect()
          return left < pet.right - margin && right > pet.left + margin && top < pet.bottom && bottom > pet.top
        }).map((element) => element.textContent)
      })
      assert.deepEqual(covered, [], `At ${width} px`)
    }
  }
})

test('no headline ends with a stray character', options, async (context) => {
  const { resize, run } = await open(context, { reducedMotion: true })
  for (const width of [320, 360, 390, 430, 820, 961, 1024, 1180, 1181, 1366, 1600, 1920, 2560, 3440, 5120]) {
    await resize(width)
    const strays = await run(() => [...document.querySelectorAll('main h1, main h2, .statement-copy p, .speech-bubble strong')].map((headline) => {
      const lines = []
      const nodes = document.createTreeWalker(headline, NodeFilter.SHOW_TEXT)
      while (nodes.nextNode()) {
        for (let index = 0; index < nodes.currentNode.length; index += 1) {
          const range = document.createRange()
          range.setStart(nodes.currentNode, index)
          range.setEnd(nodes.currentNode, index + 1)
          const { top, height } = range.getBoundingClientRect()
          const line = lines.at(-1)
          if (line && Math.abs(line.top - top) < height / 2) line.text += range.toString()
          else lines.push({ top, text: range.toString() })
        }
      }
      return lines.map((line) => line.text)
    }).filter((lines) => lines.some((line) => line.replace(/[，。\s]/g, '').length < 3)))
    assert.deepEqual(strays, [], `At ${width} px`)
  }
})

test('without JavaScript, the page shows everything and no button that does nothing', options, async (context) => {
  const { call, resize, run } = await open(context, { scripts: false })
  for (const width of [390, 820, 1000, 1366]) {
    await resize(width)
    assert.deepEqual(await run(() => {
      const console = document.querySelector('.scene-console')
      const [main, aside] = ['.console-main', '.console-aside'].map((part) => document.querySelector(part).getBoundingClientRect().width)
      return {
        title: document.querySelector('h1').checkVisibility(),
        progress: document.querySelector('.progress-track i').getBoundingClientRect().width > 100,
        codexPet: getComputedStyle(document.querySelector('.sprite-pet')).backgroundImage.includes('spritesheet.webp'),
        buttons: [...document.querySelectorAll('button')].filter((button) => button.checkVisibility({ visibilityProperty: true })).length,
        // The room of the buttons may not stay empty, or go to the wrong part.
        empty: Math.round(console.clientWidth - main - aside),
        isWide: main > aside && main > 300,
        cutOff: console.scrollWidth - console.clientWidth,
      }
    }), { title: true, progress: true, codexPet: true, buttons: 0, empty: 0, isWide: true, cutOff: 0 }, `At ${width} px`)
  }
  await call('Emulation.setEmulatedMedia', { media: 'print' })
  const { backgroundImage, backgroundPosition, printColorAdjust } = await run(() => {
    const { backgroundImage, backgroundPosition, printColorAdjust } = getComputedStyle(document.querySelector('.sprite-pet'))
    return { backgroundImage, backgroundPosition, printColorAdjust }
  })
  assert.match(backgroundImage, /spritesheet\.webp/, 'The Codex pet is on paper, too')
  assert.deepEqual([backgroundPosition, printColorAdjust], ['0px -624px', 'exact'])
})

test('on paper, the text is dark, the bar is full, the chosen scene shows, and the navigation covers nothing', options, async (context) => {
  const { call, run } = await open(context)
  await call('Emulation.setEmulatedMedia', { media: 'print' })
  assert.ok(await run(barWidth) > 100)
  // Browsers leave out backgrounds on paper, or paint them white. The marker and the bar are nothing else.
  const { backgrounds, colors } = await run(() => {
    const styles = [...document.querySelectorAll('html, body, body *')]
      .flatMap((element) => [undefined, '::before', '::after'].map((part) => [element, getComputedStyle(element, part)]))
    return {
      backgrounds: styles.filter(([, style]) => style.backgroundImage !== 'none' || !/^(rgba\(0, 0, 0, 0|rgb\(255, 255, 255)\)$/.test(style.backgroundColor))
        .map(([element]) => element.className || element.parentElement?.className || element.localName),
      colors: [...new Set(styles.map(([, style]) => style.color))],
    }
  })
  assert.deepEqual(backgrounds, ['active', 'progress-track', 'progress-track'])
  assert.deepEqual(colors, ['rgb(33, 27, 24)'])
  assert.equal(await run(isShown, '.huge-scene-number'), false, 'Almost invisible on the screen, and black on paper')
  const printed = (parts, pseudo) => parts.map((part) => getComputedStyle(document.querySelector(part), pseudo))
    .map((style) => `${style.printColorAdjust} ${style.backgroundColor}`)
  assert.deepEqual(await run(printed, ['.scene-tabs .active'], '::after'), ['exact rgb(33, 27, 24)'])
  assert.deepEqual(await run(printed, ['.progress-track', '.progress-track i']), ['exact rgba(33, 27, 24, 0.14)', 'exact rgb(33, 27, 24)'])
  const cards = await run(printed, ['.speech-bubble', '.scene-chip', '.scene-panel', '.privacy-panel', '.floating-badge'])
  assert.deepEqual([...new Set(cards)], ['exact rgb(255, 255, 255)'], 'The cards lie on top of the picture')
  assert.deepEqual(await run(() => {
    const nav = document.querySelector('.nav-shell')
    const { left, right, bottom } = nav.getBoundingClientRect()
    return [getComputedStyle(nav).position, left >= 0 && right <= innerWidth, bottom <= document.querySelector('.hero-copy').getBoundingClientRect().top]
  }), ['static', true, true], 'A fixed navigation would be on top of every page')
})

test('in the colors of the system, too, the chosen scene and the bar show, and every headline is complete', options, async (context) => {
  const { call, resize, run } = await open(context, { reducedMotion: true })
  const canvas = await open(context, { url: 'about:blank' })
  await call('Emulation.setEmulatedMedia', {
    features: [{ name: 'prefers-reduced-motion', value: 'reduce' }, { name: 'forced-colors', value: 'active' }],
  })
  /** How much of each headline is letters, in pixels. */
  const letters = async () => {
    const found = []
    const names = await run(() => [...document.querySelectorAll('main h1, main h2')].map((headline) => headline.textContent))
    for (const name of names) {
      // A picture taken past the viewport keeps the page colors, even in the colors of the system.
      const box = await run((text) => {
        const headline = [...document.querySelectorAll('main h1, main h2')].find((item) => item.textContent === text)
        headline.scrollIntoView({ block: 'center', behavior: 'instant' })
        const { x, y, width, height } = headline.getBoundingClientRect()
        return { x: x + scrollX, y: y + scrollY, width, height }
      }, name)
      const { data } = await call('Page.captureScreenshot', { clip: { ...box, scale: 1 } })
      found.push({ name, pixels: await canvas.run(async (picture) => {
        const image = new Image()
        image.src = `data:image/png;base64,${picture}`
        await image.decode()
        const drawing = Object.assign(document.createElement('canvas'), { width: image.width, height: image.height }).getContext('2d')
        drawing.drawImage(image, 0, 0)
        const { data } = drawing.getImageData(0, 0, image.width, image.height)
        const light = Uint8Array.from({ length: data.length / 4 }, (_, index) => 0.3 * data[index * 4] + 0.6 * data[index * 4 + 1] + 0.1 * data[index * 4 + 2])
        return light.filter((value) => Math.abs(value - light[0]) > 60).length
      }, data) })
    }
    return found
  }
  // The system puts a plate below every line, and that may cover the line above.
  const setPlates = (hasPlates) => document.querySelectorAll('main :is(h1, h2), main :is(h1, h2) *').forEach((element) => {
    element.style.setProperty('forced-color-adjust', hasPlates ? '' : 'none')
    element.style.setProperty('color', hasPlates ? '' : 'CanvasText')
  })
  for (const width of [390, 1366]) {
    await resize(width)
    const found = await letters()
    await run(setPlates, false)
    const complete = await letters()
    await run(setPlates, true)
    assert.ok(complete.filter(({ pixels }) => pixels > 1000).length > 4, JSON.stringify(complete))
    assert.deepEqual(found.map(({ name, pixels }, index) => ({ name, share: pixels / complete[index].pixels }))
      .filter(({ share }) => share < 0.99), [], `At ${width} px`)
  }
  const [plain, ...colors] = await run(() => {
    const sample = document.body.appendChild(document.createElement('i'))
    sample.style.color = 'CanvasText'
    return [...new Set([sample, ...document.querySelectorAll('main :is(h1, h2), main :is(h1, h2) *')].map((element) => getComputedStyle(element).color))]
  })
  assert.deepEqual(colors, [], `Every headline has the color ${plain}`)
  assert.deepEqual(await run(() => [...new Set([...document.querySelectorAll('main h1, main h2')].map((element) => getComputedStyle(element).forcedColorAdjust))]), ['none'],
    'Each headline keeps its own painting, so the next line cannot cover it')
  const [chosen, marker, bar] = await run(() => {
    const sample = document.body.appendChild(document.createElement('i'))
    sample.style.background = 'Highlight'
    return [getComputedStyle(sample), getComputedStyle(document.querySelector('.scene-tabs .active'), '::after'),
      getComputedStyle(document.querySelector('.progress-track i'))].map((style) => style.backgroundColor)
  })
  assert.deepEqual([marker, bar], [chosen, chosen])
  assert.equal(await run(isShown, '.huge-scene-number'), false, 'Almost invisible as a rule, and here as clear as any text')
})

test('text stands out from its background (WCAG AA)', options, async (context) => {
  const { call, resize, run } = await open(context, { reducedMotion: true })
  const canvas = await open(context, { url: 'about:blank' })
  await run(() => document.querySelectorAll('img').forEach((image) => { image.loading = 'eager' }))
  await call('DOM.enable')
  await call('CSS.enable')
  const { root } = await call('DOM.getDocument')
  const { nodeIds } = await call('DOM.querySelectorAll', { nodeId: root.nodeId, selector: 'a, button' })
  // Every scene brings its own color, and most links and buttons change below the mouse.
  for (const [width, scene, forcedPseudoClasses = []] of [[390, 1], [1366, 1], [1366, 2], [1366, 3], [1366, 4], [1366, 1, ['hover']]]) {
    await resize(width)
    for (const nodeId of nodeIds) await call('CSS.forcePseudoState', { nodeId, forcedPseudoClasses })
    await run(click, `.scene-tabs button:nth-child(${scene})`)
    await until(() => run(() => [...document.images].every((image) => image.complete)), 'the pictures')
    // Where each text is and which color it has. Then the text goes, and the picture shows what is behind it.
    const texts = await run(() => {
      const found = []
      for (const element of document.querySelectorAll('main *')) {
        const text = [...element.childNodes].find((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim())
        if (!text || element.closest('[aria-hidden=true]') || !element.checkVisibility()) continue
        const range = document.createRange()
        range.selectNodeContents(text)
        const { x, y, width: w, height: h } = range.getBoundingClientRect()
        if (x < 0 || x + w > innerWidth) continue
        const style = getComputedStyle(element)
        let opacity = 1
        for (let parent = element; parent; parent = parent.parentElement) opacity *= getComputedStyle(parent).opacity
        const isLarge = parseFloat(style.fontSize) >= 24 || parseFloat(style.fontSize) >= 18.66 && style.fontWeight >= 700
        found.push({
          name: `${element.className || element.localName} in ${element.parentElement.className || element.parentElement.localName}`,
          text: text.textContent.trim().slice(0, 20), color: style.color, opacity, needed: isLarge ? 3 : 4.5,
          box: [x + scrollX, y + scrollY, w, h],
        })
      }
      document.querySelectorAll('main *').forEach((element) => element.style.setProperty('color', 'transparent', 'important'))
      return found
    })
    const { cssContentSize } = await call('Page.getLayoutMetrics')
    const { data } = await call('Page.captureScreenshot', {
      captureBeyondViewport: true, optimizeForSpeed: true, clip: { x: 0, y: 0, width, height: cssContentSize.height, scale: 1 },
    })
    const faint = await canvas.run(async (picture, items) => {
      const image = new Image()
      image.src = `data:image/png;base64,${picture}`
      await image.decode()
      const context2d = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true })
      const luminance = (color) => {
        const [red, green, blue] = color.map((value) => value / 255).map((value) => value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
      }
      context2d.imageSmoothingQuality = 'high'
      return items.map((item) => {
        context2d.globalAlpha = 1
        context2d.drawImage(image, ...item.box, 0, 0, 1, 1)
        const back = luminance([...context2d.getImageData(0, 0, 1, 1).data].slice(0, 3))
        context2d.globalAlpha = item.opacity
        context2d.fillStyle = item.color
        context2d.fillRect(0, 0, 1, 1)
        const front = luminance([...context2d.getImageData(0, 0, 1, 1).data].slice(0, 3))
        return { ...item, ratio: (Math.max(front, back) + 0.05) / (Math.min(front, back) + 0.05) }
      }).filter((item) => item.ratio < item.needed)
        .map((item) => `${item.ratio.toFixed(2)} of ${item.needed}: ${item.name}: ${item.text}`)
    }, data, texts)
    assert.ok(texts.length > 100)
    assert.deepEqual(faint, [], `At ${width} px, scene ${scene} ${forcedPseudoClasses}`)
    await run(() => document.querySelectorAll('main *').forEach((element) => element.style.removeProperty('color')))
  }
})
