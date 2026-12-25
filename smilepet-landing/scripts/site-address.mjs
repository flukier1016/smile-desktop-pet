/** Set by hand, or by Railway while it builds a service with a public domain. */
export function siteAddress({ SITE_URL, RAILWAY_PUBLIC_DOMAIN }) {
  const address = SITE_URL || (RAILWAY_PUBLIC_DOMAIN && `https://${RAILWAY_PUBLIC_DOMAIN}`)
  return address ? new URL('/', address) : undefined
}

/** Chat apps and social networks show the preview image only for a complete address. */
export function withSiteAddress(html, address) {
  if (!address) return html
  const image = '<meta property="og:image" content="/og-image.png" />'
  if (!html.includes(image)) throw new Error('Missing preview image')
  return html.replace(image, () => [
    `<link rel="canonical" href="${address}" />`,
    `<meta property="og:url" content="${address}" />`,
    `<meta property="og:image" content="${new URL('/og-image.png', address)}" />`,
  ].join('\n    '))
}
