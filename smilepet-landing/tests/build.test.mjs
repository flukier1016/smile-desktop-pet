import assert from 'node:assert/strict'
import { readFile, readdir, stat } from 'node:fs/promises'
import { test } from 'node:test'
import { siteAddress, withSiteAddress } from '../scripts/site-address.mjs'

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

test('production JavaScript stays under 16 KiB without shipping the template runtime', async () => {
  const assets = new URL('../dist/assets/', import.meta.url)
  const scripts = (await readdir(assets)).filter((file) => file.endsWith('.js'))
  assert.ok(scripts.length > 0)
  const sizes = await Promise.all(scripts.map(async (file) => (await stat(new URL(file, assets))).size))
  assert.ok(sizes.reduce((sum, size) => sum + size, 0) < 16 * 1024,
    `JavaScript budget exceeded: ${sizes.join(', ')} bytes`)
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
  assert.match(html, /property="og:image" content="https:\/\/pet\.example\/og-image\.png"/)
  assert.throws(() => withSiteAddress('<head></head>', address), /Missing preview image/)
})
