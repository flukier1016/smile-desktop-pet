import assert from 'node:assert/strict'
import { once } from 'node:events'
import { readFile, readdir, stat } from 'node:fs/promises'
import { test } from 'node:test'
import { prerender } from '../scripts/prerender.mjs'
import { siteAddress, withSiteAddress } from '../scripts/site-address.mjs'
import { createStaticServer } from '../server.mjs'

test('production HTML contains the product and download link before JavaScript executes', async () => {
  const html = await readFile(new URL('../dist/index.html', import.meta.url), 'utf8')
  assert.match(html, /<h1[\s>]/)
  assert.match(html, /会懂你的搭子/)
  assert.match(html, /github.com\/flukier1016\/smile-desktop-pet\/releases\/download/)
  assert.doesNotMatch(html, /<div id="root"><\/div>/)
  assert.equal((html.match(/data-scene-index=/g) || []).length, 4)
  assert.doesNotMatch(html, /src="\/spritesheet.webp"/, 'The large sprite must remain lazy')
  assert.doesNotMatch(html, /[\u4e00-\u9fff，。；：] [\u4e00-\u9fff]/, 'A line break in the source must not leave a gap in a Chinese sentence')
})

test('every download is the same version, and one that is out', async () => {
  const html = await readFile(new URL('../dist/index.html', import.meta.url), 'utf8')
  const changes = await readFile(new URL('../../CHANGELOG.md', import.meta.url), 'utf8')
  const released = [...changes.matchAll(/^## ([\d.]+) - \d{4}-/gm)].map((match) => match[1])
  const downloads = [...html.matchAll(/releases\/download\/v([\d.]+)\/[A-Za-z]+-v([\d.]+?)(?=[-.][a-zA-Z])/g)].map((match) => match.slice(1))
  assert.ok(downloads.length > 0)
  const [version, ...others] = new Set(downloads.flat())
  assert.deepEqual(others, [])
  // The changelog gets its date first. The page follows once the files can be downloaded.
  assert.ok(released.slice(0, 2).includes(version), `v${version}, but the newest versions are ${released.slice(0, 2).join(' and ')}`)
})

test('production JavaScript stays under 16 KiB without shipping the template runtime', async () => {
  const assets = new URL('../dist/assets/', import.meta.url)
  const scripts = (await readdir(assets)).filter((file) => file.endsWith('.js'))
  assert.ok(scripts.length > 0)
  const sizes = await Promise.all(scripts.map(async (file) => (await stat(new URL(file, assets))).size))
  assert.ok(sizes.reduce((sum, size) => sum + size, 0) < 16 * 1024,
    `JavaScript budget exceeded: ${sizes.join(', ')} bytes`)
})

test('older browsers can use the styles, too', async () => {
  const assets = new URL('../dist/assets/', import.meta.url)
  const files = (await readdir(assets)).filter((file) => file.endsWith('.css'))
  const styles = (await Promise.all(files.map((file) => readFile(new URL(file, assets), 'utf8')))).join('')
  assert.match(styles, /@media \(max-width:640px\)/)
  assert.doesNotMatch(styles, /@media[^{]*[<>]/, 'Safari 16.3, Chrome 103, and older ones skip everything behind (width <= 640px)')
  const mixed = /border-right-color: ?color-mix\(/
  assert.match(styles, mixed)
  assert.doesNotMatch(styles.replace(/@supports ?\(color: ?color-mix\([^{]*\{[^{}]*\{[^{}]*\}\s*\}/g, ''), mixed,
    'Safari 16.1, Chrome 110, and older ones draw it in the color of the text')
})

test('the example scenes show and say what the app does', async () => {
  const app = await readFile(new URL('../../Sources/Awareness.swift', import.meta.url), 'utf8')
  const scenes = await readFile(new URL('../src/scenes.ts', import.meta.url), 'utf8')
  const sceneOf = (words) => app.split('\n').find((line) => line.includes(`"${words}"`))?.match(/case \.(\w+):/)?.[1]
  const examples = [...scenes.matchAll(/^ *(?:title|message): '(.+)'/gm)].map((match) => sceneOf(match[1]))
  assert.deepEqual(examples, ['coding', 'finance', 'meeting', 'entertainment'].flatMap((scene) => [scene, scene]))
})

test('link previews get complete addresses once the site has one', async () => {
  assert.equal(siteAddress({}), undefined)
  assert.equal(String(siteAddress({ RAILWAY_PUBLIC_DOMAIN: 'pet.up.railway.app' })), 'https://pet.up.railway.app/')
  const address = siteAddress({ SITE_URL: 'https://pet.example', RAILWAY_PUBLIC_DOMAIN: 'pet.up.railway.app' })
  const template = await readFile(new URL('../index.html', import.meta.url), 'utf8')
  assert.equal(withSiteAddress(template, undefined), template)
  const html = withSiteAddress(template, address)
  assert.match(html, /<link rel="canonical" href="https:\/\/pet\.example\/" \/>/)
  assert.match(html, /property="og:url" content="https:\/\/pet\.example\/"/)
  assert.match(html, /property="og:image" content="https:\/\/pet\.example\/og-image-1200\.png"/)
  assert.throws(() => withSiteAddress('<head></head>', address), /Missing preview image/)
  for (const incomplete of ['pet.example', 'pet.example:8080', 'https://', '/pet']) {
    assert.throws(() => siteAddress({ SITE_URL: incomplete }), /SITE_URL has to be a complete address/, incomplete)
  }
  const page = await prerender(template, { SITE_URL: 'https://pet.example' })
  assert.match(page, /<link rel="canonical" href="https:\/\/pet\.example\/" \/>/, 'The build has to use the address')
  assert.match(page, /<h1[\s>]/)
})

test('the picture for link previews is one that chat apps show', async (context) => {
  const html = await readFile(new URL('../dist/index.html', import.meta.url), 'utf8')
  const { pathname } = new URL(html.match(/property="og:image" content="([^"]+)"/)[1], 'https://pet.example')
  const server = await createStaticServer()
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  context.after(() => server.close())
  const { status, headers } = await fetch(`http://127.0.0.1:${server.address().port}${pathname}`, { method: 'HEAD' })
  assert.equal(status, 200)
  assert.equal(headers.get('content-type'), 'image/png')
  // WhatsApp documents a limit of 600 KB. In reports it is 300 KB.
  assert.ok(Number(headers.get('content-length')) < 300_000, `${headers.get('content-length')} bytes`)
})
