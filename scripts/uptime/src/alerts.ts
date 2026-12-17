// Alerts go where bin/server-health-alert sends them, with the same setting
// names: a webhook that accepts {"text": "..."} (Slack, Mattermost, Discord's
// /slack endpoint), and by email when the webhook is unset or fails. An alert
// counts as delivered when either works, so an undelivered one is tried again.

export interface Mailer {
  to: string
  from: string
  send(message: { to: string; from: string; subject: string; text: string }): Promise<unknown>
}

export interface Alerts {
  appName: string
  webhookUrl?: string
  mailer?: Mailer
}

const TIMEOUT_MS = 10_000

export async function deliver(fetcher: typeof fetch, alerts: Alerts, text: string): Promise<boolean> {
  return (await webhook(fetcher, alerts, text)) || (await email(alerts, text))
}

async function webhook(fetcher: typeof fetch, { webhookUrl }: Alerts, text: string) {
  if (!webhookUrl) return false
  try {
    const response = await fetcher(webhookUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text }),
      signal: AbortSignal.timeout(TIMEOUT_MS)
    })
    return response.ok
  } catch {
    return false
  }
}

async function email({ appName, mailer }: Alerts, text: string) {
  if (!mailer) return false
  try {
    await mailer.send({ to: mailer.to, from: mailer.from, subject: `${appName} status alert`, text })
    return true
  } catch {
    return false
  }
}
