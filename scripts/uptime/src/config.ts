// Reads and validates the Worker's settings (the `vars` in wrangler.jsonc). A
// mistake here throws, so a bad edit fails the first scheduled run and the
// status page loudly instead of probing the wrong thing quietly.

export interface ProbeSetting {
  name: string
  // Names the page's history in the database. Defaults to the name in lower case
  // with hyphens; set it before renaming a page to keep its history.
  key?: string
  path: string
  contains?: string
  about?: string
}

export interface Surface {
  key: string
  name: string
  path: string
  contains: string | null
  about: string | null
}

export interface RawSettings {
  APP_NAME?: string
  BASE_URL: string
  PROBES?: ProbeSetting[] | string
  MAINTENANCE_NOTICE_HOURS?: number | string
  TARGET_PERCENT?: number | string
}

export interface Settings {
  appName: string
  baseUrl: string
  surfaces: Surface[]
  noticeHours: number
  targetPercent: number
}

// What every Moneygun app has: the home page redirects to sign-in, and the
// sign-in page holds the form that posts to /session.
export const DEFAULT_PROBES: ProbeSetting[] = [
  { name: 'Home page', path: '/' },
  { name: 'Sign-in page', path: '/session/new', contains: 'action="/session"' }
]

// Workers on the free plan allow 50 D1 queries and 50 subrequests per run. In
// the worst minute (every page opening an incident, /health failing and the
// nightly prune) a run needs 5 queries per page and 14 more: six pages is 44.
export const MAX_PROBES = 6
export const DEFAULT_NOTICE_HOURS = 48
export const DEFAULT_TARGET_PERCENT = 99.5
// The application's own checks are recorded under this key, never as a surface.
export const HEALTH = 'health'

export function parseSettings(raw: RawSettings): Settings {
  const baseUrl = String(raw.BASE_URL ?? '').replace(/\/+$/, '')
  if (!/^https?:\/\/[^/\s]+$/.test(baseUrl)) throw new Error(`BASE_URL must be an origin like https://app.example.com, not "${raw.BASE_URL}"`)

  const probes = parseProbes(raw.PROBES)
  if (probes.length === 0 || probes.length > MAX_PROBES) throw new Error(`PROBES must list between 1 and ${MAX_PROBES} pages`)
  const surfaces = probes.map(probe => toSurface(probe))
  const keys = new Set(surfaces.map(surface => surface.key))
  if (keys.size !== surfaces.length) throw new Error('PROBES names must be different from each other')
  if (keys.has(HEALTH)) throw new Error(`"${HEALTH}" is reserved: name the probe something else`)

  const noticeHours = Number(raw.MAINTENANCE_NOTICE_HOURS ?? DEFAULT_NOTICE_HOURS)
  if (!Number.isInteger(noticeHours) || noticeHours < 0 || noticeHours > 24 * 30)
    throw new Error('MAINTENANCE_NOTICE_HOURS must be a whole number of hours, 0 to 720')

  const targetPercent = Number(raw.TARGET_PERCENT ?? DEFAULT_TARGET_PERCENT)
  if (!(targetPercent > 0 && targetPercent <= 100)) throw new Error('TARGET_PERCENT must be above 0 and at most 100')

  return { appName: String(raw.APP_NAME ?? '').trim() || 'This app', baseUrl, surfaces, noticeHours, targetPercent }
}

function parseProbes(value: RawSettings['PROBES']): ProbeSetting[] {
  if (value === undefined || value === '') return DEFAULT_PROBES
  const list = typeof value === 'string' ? parseJson(value) : value
  if (!Array.isArray(list)) throw new Error('PROBES must be a list of { name, path } objects')
  return list
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    throw new Error('PROBES is not valid JSON')
  }
}

function toSurface(probe: ProbeSetting): Surface {
  const name = typeof probe?.name === 'string' ? probe.name.trim() : ''
  if (!name) throw new Error('Every probe needs a name')
  const key = probe.key === undefined ? slug(name) : String(probe.key)
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(key))
    throw new Error(`The probe "${name}" needs letters or digits, or give it a "key" of lower case letters, digits and hyphens`)
  if (typeof probe.path !== 'string' || !/^\/\S*$/.test(probe.path)) throw new Error(`The path of "${name}" must start with / and hold no spaces`)
  return { key, name, path: probe.path, contains: probe.contains?.toString() || null, about: probe.about?.toString().trim() || null }
}

// Lower case letters, digits and hyphens: safe as a database value and an HTML id.
export function slug(name: string) {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
}
