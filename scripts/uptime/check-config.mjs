#!/usr/bin/env node
// Refuses a wrangler.jsonc that still holds the template's example values, so a
// deploy cannot watch example.com or bind a database that does not exist.
//   node scripts/uptime/check-config.mjs
import { readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { parseJsonc } from './query.mjs'

const example = host => host === 'example.com' || host.endsWith('.example.com')

export function placeholders(config) {
  const found = []
  const route = config.routes?.[0]?.pattern ?? ''
  if (!route || example(route)) found.push(`routes: the status page domain is "${route}"`)
  const url = config.vars?.BASE_URL ?? ''
  let host = ''
  try {
    host = new URL(url).hostname
  } catch {}
  if (!host || example(host)) found.push(`vars.BASE_URL is "${url}"`)
  const id = config.d1_databases?.[0]?.database_id ?? ''
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))
    found.push(`d1_databases: database_id is "${id}", not an ID from "wrangler d1 create"`)
  return found
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = new URL('wrangler.jsonc', import.meta.url)
  const found = placeholders(parseJsonc(readFileSync(file, 'utf8')))
  for (const line of found) console.error(`scripts/uptime/wrangler.jsonc ${line}`)
  if (found.length) {
    console.error('Replace these values first (see docs/uptime.md).')
    process.exitCode = 1
  }
}
