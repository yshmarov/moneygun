import { readFileSync, readdirSync } from 'node:fs'
import { DatabaseSync } from 'node:sqlite'

const migrations = new URL('../../../scripts/analytics/migrations/', import.meta.url)
const schema = readdirSync(migrations)
  .filter(file => file.endsWith('.sql'))
  .sort()
  .map(file => readFileSync(new URL(file, migrations), 'utf8'))
  .join('\n')

export const AGENT =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15'

// The D1 surface collect.ts uses, over a real SQLite database running the real migrations.
export function d1() {
  const db = new DatabaseSync(':memory:')
  db.exec(schema)
  const statement = (sql, args = []) => ({
    sql,
    args,
    bind: (...values) => statement(sql, values),
    run: async () => db.prepare(sql).run(...args),
    all: async () => ({ results: db.prepare(sql).all(...args) })
  })
  return {
    sqlite: db,
    prepare: sql => statement(sql),
    batch: async statements =>
      statements.map(s => (/^\s*select/i.test(s.sql) ? { results: db.prepare(s.sql).all(...s.args) } : db.prepare(s.sql).run(...s.args)))
  }
}

// What Cloudflare puts on a request to the collector, with a `cf` object for the geography.
export function hitRequest(payload, { ip = '203.0.113.7', agent = AGENT, host = 'example.com', asn = 3320, headers = {}, method = 'POST' } = {}) {
  const request = new Request(`https://${host}/p/e`, {
    method,
    headers: { 'content-type': 'text/plain', 'cf-connecting-ip': ip, 'user-agent': agent, cookie: 'session=abc', ...headers },
    ...(method === 'POST' && { body: typeof payload === 'string' ? payload : JSON.stringify(payload) })
  })
  Object.defineProperty(request, 'cf', {
    value: { country: 'DE', region: 'Bavaria', city: 'Munich', asn, asOrganization: 'Example Telecom AG' }
  })
  return request
}
