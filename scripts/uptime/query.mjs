// Runs SQL against the monitor's D1 database through the wrangler CLI, which
// needs CLOUDFLARE_API_TOKEN (D1 edit access) and CLOUDFLARE_ACCOUNT_ID in the
// environment, or `npx wrangler login`. Run from anywhere: it reads
// wrangler.jsonc next to this file.
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { parseSettings } from './src/config.ts'

const here = fileURLToPath(new URL('.', import.meta.url))

// wrangler.jsonc allows comments and trailing commas. Strings are skipped so a
// "//" inside a URL survives.
export function parseJsonc(text) {
  const bare = text.replace(/"(?:[^"\\]|\\.)*"|\/\/[^\n]*|\/\*[\s\S]*?\*\//g, match => (match.startsWith('"') ? match : ''))
  return JSON.parse(bare.replace(/,(\s*[}\]])/g, '$1'))
}

export function readConfig(file = new URL('wrangler.jsonc', `file://${here}`)) {
  const config = parseJsonc(readFileSync(file, 'utf8'))
  return { databaseName: config.d1_databases?.[0]?.database_name, domain: config.routes?.[0]?.pattern, settings: parseSettings(config.vars ?? {}) }
}

// `wrangler d1 execute` takes no bound parameters, so values are written into the
// statement as SQL literals: numbers as themselves, text in single quotes with
// quotes doubled. Callers pass user text only through `params`.
export function literal(value) {
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) throw new Error(`Not a number: ${value}`)
    return String(value)
  }
  const text = String(value)
  if (/[\u0000-\u0008\u000b-\u001f]/.test(text)) throw new Error('Control characters are not allowed')
  return `'${text.replaceAll("'", "''")}'`
}

export function bind(sql, params = []) {
  let index = 0
  const bound = sql.replace(/\?/g, () => {
    if (index >= params.length) throw new Error('Fewer parameters than placeholders')
    return literal(params[index++])
  })
  if (index !== params.length) throw new Error('More parameters than placeholders')
  return bound
}

export async function query(sql, params = []) {
  const { databaseName } = readConfig()
  const out = execFileSync('npx', ['--no-install', 'wrangler', 'd1', 'execute', databaseName, '--remote', '--json', '--command', bind(sql, params)], {
    cwd: here,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'inherit']
  })
  const json = JSON.parse(out.slice(out.search(/^\[/m)))
  return json[0]?.results ?? json
}
