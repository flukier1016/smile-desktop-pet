import { readFile, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { createServer } from 'vite'
import { siteAddress, withSiteAddress } from './site-address.mjs'

// React only generates HTML at build time. Production ships that HTML and a
// small DOM controller, without a client template runtime or hydration work.
const placeholder = '<div id="root"></div>'
const root = fileURLToPath(new URL('../', import.meta.url))
// The server only compiles App.tsx: no port, file watcher, or reload socket.
const vite = await createServer({
  root,
  appType: 'custom',
  logLevel: 'warn',
  optimizeDeps: { noDiscovery: true },
  server: { middlewareMode: true, hmr: false, ws: false, watch: null },
})
try {
  const { default: App } = await vite.ssrLoadModule('/src/App.tsx')
  const path = new URL('../dist/index.html', import.meta.url)
  const template = await readFile(path, 'utf8')
  const rendered = renderToStaticMarkup(createElement(App))
  if (!template.includes(placeholder)) throw new Error('Missing root placeholder')
  // A replacer function: "$&" or "$1" in the page must not be expanded.
  const page = template.replace(placeholder, () => `<div id="root">${rendered}</div>`)
  await writeFile(path, withSiteAddress(page, siteAddress(process.env)))
  console.log(`Prerendered ${Buffer.byteLength(rendered)} bytes of visible content`)
} finally {
  await vite.close()
}
