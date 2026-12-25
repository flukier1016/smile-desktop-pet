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

let chrome, profile, server, address
let lastId = 0
const replies = new Map()
const listeners = new Map()

function send(method, params = {}, sessionId) {
  const id = ++lastId
  chrome.stdio[3].write(`${JSON.stringify({ id, method, params, sessionId })}\0`)
  return new Promise((resolve, reject) => replies.set(id, { resolve, reject, method }))
}

function receive({ id, method, params, sessionId, result, error }) {
  if (id === undefined) return listeners.get(sessionId)?.(method, params)
  const reply = replies.get(id)
  replies.delete(id)
  if (error) reply.reject(new Error(`${reply.method}: ${error.message}`))
  else reply.resolve(result)
}

before(async () => {
  if (options.skip) return
  assert.ok(chromePath, 'These tests need Chrome. Set CHROME_PATH if it is somewhere else.')
  server = await createStaticServer()
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  address = `http://127.0.0.1:${server.address().port}/`
  profile = await mkdtemp(join(tmpdir(), 'rouyu-chrome-'))
  chrome = spawn(chromePath, [
    '--headless=new', '--remote-debugging-pipe', `--user-data-dir=${profile}`, '--no-first-run',
    '--disable-background-networking', '--disable-component-update', '--disable-sync', '--mute-audio',
    ...(process.env.CI ? ['--no-sandbox'] : []),
  ], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] })
  let rest = ''
  chrome.stdio[4].setEncoding('utf8').on('data', (chunk) => {
    const messages = (rest + chunk).split('\0')
    rest = messages.pop()
    for (const message of messages) receive(JSON.parse(message))
  })
})

after(async () => {
  if (!chrome) return
  const exit = once(chrome, 'exit')
  send('Browser.close').catch(() => {})
  await exit
  server.closeAllConnections()
  server.close()
  await rm(profile, { recursive: true, maxRetries: 10, retryDelay: 100 })
})

/** `url` other than the page itself is only used as a place to run code. */
async function open(context, { width = 1366, reducedMotion = false, scripts = true, url = address } = {}) {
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
  // The scenes change every 3.6 seconds. Here it is 20 times as fast.
  await call('Page.addScriptToEvaluateOnNewDocument', {
    source: '{ const start = setInterval; window.setInterval = (run, time) => start(run, time / 20) }',
  })
  if (url !== 'about:blank') {
    await call('Page.navigate', { url })
    await load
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

const shownScene = () => ({
  titles: ['.speech-bubble > span', '.scene-panel strong', '.scene-readout h3'].map((part) => document.querySelector(part).textContent),
  pressed: [...document.querySelectorAll('.scene-tabs button')].map((button) => button.getAttribute('aria-pressed')),
})
const countMoving = () => document.getAnimations().filter((animation) => animation.playState === 'running').length
const click = (selector) => document.querySelector(selector).click()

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
    assert.deepEqual(first.pressed, ['true', 'false', 'false', 'false'])
    await until(async () => (await run(shownScene)).titles[0] !== first.titles[0], 'the next scene')
    await run(choose, '.scene-tabs button:nth-child(3)')
    const chosen = await run(shownScene)
    await delay(700)
    assert.deepEqual(await run(shownScene), chosen, 'A chosen scene must stay')
    assert.equal(new Set(chosen.titles).size, 1, 'Every part of the page must show the same scene')
    if (choose === click) assert.deepEqual(chosen.pressed, ['false', 'false', 'true', 'false'])
  }
})

test('everything that moves can be paused', options, async (context) => {
  const { run } = await open(context)
  await until(async () => await run(countMoving) > 0, 'the first animations')
  await run(click, '.motion-toggle')
  await until(async () => await run(countMoving) === 0, 'the animations to pause')
  const scene = await run(shownScene)
  assert.equal(await run(() => document.querySelector('.motion-toggle').getAttribute('aria-pressed')), 'true')
  await run(() => document.querySelector('.sprite-pet').scrollIntoView({ block: 'center', behavior: 'instant' }))
  await until(() => run(() => document.querySelector('.sprite-sheet')?.complete), 'the frames of the Codex pet')
  await delay(700)
  assert.equal(await run(countMoving), 0, 'Scrolling must not start anything')
  assert.deepEqual(await run(shownScene), scene, 'The scenes must pause as well')
  await run(click, '.motion-toggle')
  await until(async () => await run(countMoving) > 0, 'the animations to go on')
})

test('no text is cut off, at any width', options, async (context) => {
  const { resize, run } = await open(context, { reducedMotion: true })
  for (const width of [320, 360, 390, 640, 641, 820, 960, 961, 1000, 1180, 1181, 1366, 1920]) {
    await resize(width)
    const outside = await run(() => [...document.querySelectorAll('main *')].filter((element) => {
      const hasText = [...element.childNodes].some((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim())
      if (!hasText || element.closest('.marquee, [aria-hidden=true]') || !element.checkVisibility()) return false
      const { left, right } = element.getBoundingClientRect()
      return left < -0.5 || right > innerWidth + 0.5 || element.scrollWidth > element.clientWidth + 1 && getComputedStyle(element).overflowX === 'hidden'
    }).map((element) => `${element.className || element.localName}: ${element.textContent.slice(0, 20)}`))
    assert.deepEqual(outside, [], `At ${width} px`)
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
  for (const width of [320, 360, 390, 430, 820, 961, 1024, 1180, 1181, 1366, 1600, 1920]) {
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

test('the page is complete without JavaScript', options, async (context) => {
  const { run } = await open(context, { scripts: false })
  assert.deepEqual(await run(() => ({
    title: document.querySelector('h1').checkVisibility(),
    progress: document.querySelector('.progress-track i').getBoundingClientRect().width > 100,
    codexPet: getComputedStyle(document.querySelector('.sprite-pet')).backgroundImage.includes('spritesheet.webp'),
    uselessButton: getComputedStyle(document.querySelector('.motion-toggle')).visibility,
  })), { title: true, progress: true, codexPet: true, uselessButton: 'hidden' })
})

test('text stands out from its background (WCAG AA)', options, async (context) => {
  const { call, resize, run } = await open(context, { reducedMotion: true })
  const canvas = await open(context, { url: 'about:blank' })
  await run(() => document.querySelectorAll('img').forEach((image) => { image.loading = 'eager' }))
  // Every scene brings its own color.
  for (const [width, scene] of [[390, 1], [1366, 1], [1366, 2], [1366, 3], [1366, 4]]) {
    await resize(width)
    await run(click, `.scene-tabs button:nth-child(${scene})`)
    await until(() => run(() => [...document.images].every((image) => image.complete)), 'the pictures')
    // Where each text is and which color it has. Then the text goes, and the picture shows what is behind it.
    const texts = await run(() => {
      const found = []
      for (const element of document.querySelectorAll('main *')) {
        const text = [...element.childNodes].find((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim())
        if (!text || element.closest('.huge-scene-number, [aria-hidden=true]') || !element.checkVisibility()) continue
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
    assert.deepEqual(faint, [], `At ${width} px, scene ${scene}`)
    await run(() => document.querySelectorAll('main *').forEach((element) => element.style.removeProperty('color')))
  }
})
