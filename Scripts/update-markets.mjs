#!/usr/bin/env node
// Rebuilds Pantessa/Resources/markets.json from the website repo's static market list
// (lib/markets.ts + lib/robinhood-tickers.ts on origin/main), then drops every symbol the
// live quotes route does not chart. The site has no market-list API, so the app ships a copy.
//
//   node Scripts/update-markets.mjs [path-to-website-checkout]
import { execFileSync } from 'node:child_process'
import { writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const website = process.argv[2] ?? join(here, '..', '..', 'website')
const show = (path) => execFileSync('git', ['-C', website, 'show', `origin/main:${path}`], { encoding: 'utf8', maxBuffer: 1 << 26 })

const markets = show('lib/markets.ts')
const tickers = show('lib/robinhood-tickers.ts')

const listOf = (src, name) => {
  const m = src.match(new RegExp(`const ${name} = \\[([^\\]]*)\\]`))
  if (!m) throw new Error(`missing ${name}`)
  return [...m[1].matchAll(/'([A-Z0-9]+)'/g)].map((x) => x[1])
}

const coinNames = Object.fromEntries(
  [...markets.slice(markets.indexOf('COIN_NAMES'), markets.indexOf('const CRYPTO_ORDER')).matchAll(/^\s+([A-Z0-9]+): '([^']+)'/gm)].map((m) => [m[1], m[2]]),
)
const cryptoOrder = listOf(markets, 'CRYPTO_ORDER')
const perpOrder = listOf(markets, 'PERP_ORDER')
const featuredEquities = [...markets.slice(markets.indexOf('FEATURED')).match(/equities: \[([^\]]+)\]/)[1].matchAll(/'([A-Z0-9]+)'/g)].map((m) => m[1])

const table = tickers.slice(tickers.indexOf('ROBINHOOD_TICKERS'), tickers.indexOf('\n]', tickers.indexOf('ROBINHOOD_TICKERS')))
let equities = [...table.matchAll(/^\s+\["([^"]+)", "([^"]+)"\],/gm)].map((m) => ({ symbol: m[1], name: m[2] }))
equities = [
  ...featuredEquities.map((s) => equities.find((e) => e.symbol === s)).filter(Boolean),
  ...equities.filter((e) => !featuredEquities.includes(e.symbol)),
]

const sections = [
  { id: 'equities', title: 'Stocks', rows: equities },
  { id: 'crypto', title: 'Crypto', rows: cryptoOrder.map((s) => ({ symbol: s, name: coinNames[s] ?? s })) },
  { id: 'perps', title: 'Perps', rows: perpOrder.map((s) => ({ symbol: s, name: coinNames[s] ?? s })) },
]

// Keep only what the live site charts today.
const all = sections.flatMap((s) => s.rows.map((r) => r.symbol))
const chartable = new Set()
for (let i = 0; i < all.length; i += 200) {
  const res = await fetch(`https://www.pantessa.com/api/quotes?symbols=${all.slice(i, i + 200).join(',')}`)
  if (!res.ok) throw new Error(`quotes ${res.status}`)
  const { quotes } = await res.json()
  for (const [sym, q] of Object.entries(quotes)) if (q.chartable) chartable.add(sym)
}
for (const s of sections) {
  const before = s.rows.length
  s.rows = s.rows.filter((r) => chartable.has(r.symbol))
  console.log(`${s.id}: ${s.rows.length} of ${before} chart today`)
}

const out = join(here, '..', 'Pantessa', 'Resources', 'markets.json')
writeFileSync(out, JSON.stringify({ generatedAt: new Date().toISOString().slice(0, 10), sections }, null, 1) + '\n')
console.log(`wrote ${out}`)
