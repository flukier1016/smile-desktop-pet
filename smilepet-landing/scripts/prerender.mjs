import { readFile, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { createServer } from 'vite'
import { siteAddress, withSiteAddress } from './site-address.mjs'

// React only generates HTML at build time. Production ships that HTML and a
// small DOM controller, without a client template runtime or hydration work.
const placeholder = '<div id="root"></div>'

export async function prerender(template, environment) {
  if (!template.includes(placeholder)) throw new Error('Missing root placeholder')
  const address = siteAddress(environment)
  // The server only compiles App.tsx: no port, file watcher, or reload socket.
  const vite = await createServer({
    root: fileURLToPath(new URL('../', import.meta.url)),
    appType: 'custom',
    logLevel: 'warn',
    optimizeDeps: { noDiscovery: true },
    server: { middlewareMode: true, hmr: false, ws: false, watch: null },
  })
  try {
    const { default: App } = await vite.ssrLoadModule('/src/App.tsx')
    const rendered = renderToStaticMarkup(createElement(App))
    // A replacer function: "$&" or "$1" in the page must not be expanded.
    return withSiteAddress(template.replace(placeholder, () => `<div id="root">${rendered}</div>`), address)
  } finally {
    await vite.close()
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const path = new URL('../dist/index.html', import.meta.url)
  const page = await prerender(await readFile(path, 'utf8'), process.env)
  await writeFile(path, page)
  console.log(`Prerendered the page: ${Buffer.byteLength(page)} bytes`)
}
