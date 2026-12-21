---
name: laravel-cloud
description: Work on Moneygun's Laravel Cloud deployment, the live demo at moneygun.superails.com. Use when asked to deploy, check, debug or change the Cloud environment, its variables, domain, email, spending or upload scanning; to update the laravel-cloud branch or PR #404; or to add findings to the dogfooding report for the Laravel team (issue #411).
---

# Laravel Cloud

Moneygun's demo runs on Laravel Cloud. Read `docs/laravel-cloud.md` first: it holds the setup steps, which Cloud variables the app reads, and the limits. This skill holds what the guide doesn't: where things are, the rules for this deployment, and the traps already hit.

## Where things are

| What                 | Where                                                                                                                                                                                               |
| -------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Demo                 | https://moneygun.superails.com, the repository's website link                                                                                                                                       |
| Cloud dashboard      | https://cloud.laravel.com/yaro-shm/moneygun/production: app `moneygun`, environment `production`, region EU Central (Frankfurt). Fallback address: https://moneygun-production-6maozy.laravel.cloud |
| Usage and spend      | https://cloud.laravel.com/org/yaro-shm/usage, and the limit under Settings → Billing                                                                                                                |
| Branch Cloud deploys | `laravel-cloud`, pushed to GitHub; every push deploys                                                                                                                                               |
| Pull request         | yshmarov/moneygun#404, "Run on Laravel Cloud"                                                                                                                                                       |
| Report to Laravel    | yshmarov/moneygun#411, the dogfooding write-up the Laravel team reads                                                                                                                               |

The Cloud dashboard has no CLI or API wired up here. Use the browser, where the user is signed in.

## Rules for this deployment

- **Don't merge PR #404, and don't point Cloud at `main`.** The user decided to keep Cloud on `laravel-cloud` for now. When `main` moves on, merge `main` into `laravel-cloud`, never the other way round.
- **Commit Cloud work to `laravel-cloud`** and push. Keep the PR description up to date with what each change does.
- **The user adds secrets to Cloud.** The custom variables editor shows every value, the secret key included, once **Reveal secrets** is clicked. Don't screenshot or read that editor. Ask the user to add or change a variable, then confirm through a new deployment that lists "1 configuration change".
- **Spending is capped:** a $5 usage limit set to "Stop compute at the limit". The $5 monthly usage credit covers it, so the bill is the $5 plan fee. Don't raise it without asking. If the demo stops before the 21st of the month, the limit was reached.
- **Upload scanning is off** with `CLAMAV_ENABLED=false`, because Cloud runs ClamAV only on its Enterprise plan. The demo serves uploads unscanned. Don't remove the variable unless the plan changes.

## Traps already hit

- **Don't boot Rails in the Cloud console.** The console runs inside the app's 512 MiB container, so `bin/rails runner` or `bin/rails console` starts a second Rails process and gets the app restarted for running out of memory. Use shell commands, `psql "$DATABASE_URL"`, or read a running process's variables with `tr '\0' '\n' < /proc/<pid>/environ`, printing names or prefixes only, never values.
- **The app sleeps** after 5 minutes without requests (scale to zero). The first request after that takes about a second. GoodJob's cron doesn't run while it sleeps, and the "Scheduled jobs ran when they were due" check fails because of it.
- **Saving settings right after a Cloud release can fail with a 409** and look like nothing happened. Reload the page and check whether the change was saved before trying again.
- **The domain is superails.com, one r.** Its DNS is at Namecheap: an A record for `moneygun`, plus Resend's records (`resend._domainkey`, `send`, `rsend`, `_dmarc`). superrails.com is a typo domain on Cloudflare that redirects to superails.com: put no records there.
- **A DNS lookup made before a record exists gets cached** as "no such name" for about an hour (Namecheap's negative cache). To test a new name before caches clear: `curl --resolve moneygun.superails.com:443:<ip> https://moneygun.superails.com/up`, with the IP from the domain's settings in Cloud.
- **Allgood ignores `if: false`.** It skips a check only when `if:` is a lambda that returns false: `if: -> { ... }`.
- **Email goes through Resend** with the user's send-only `RESEND_API_KEY`, from the verified domain superails.com. Cloud's own **Connect Resend** dialog wasn't used.

## Checking a deploy

1. Push to `laravel-cloud`, then watch the newest deployment on the environment's Deployments page until it says Deployed.
2. `curl -s -o /dev/null -w "%{http_code}\n" https://moneygun.superails.com/up` returns 200.
3. For anything that touches sign-in or email, ask the user to sign in on the demo: the code arrives by email.

## Updating the report (issue #411)

Write as the user, peer to peer, with no thanks for being allowed and no permission-seeking lines. Each finding says what happened, what it cost, and what would fix it. Pull the body, edit it, and push it back:

```sh
gh issue view 411 --repo yshmarov/moneygun --json body -q .body > /tmp/issue411.md
# edit /tmp/issue411.md
gh issue edit 411 --repo yshmarov/moneygun --body-file /tmp/issue411.md
```

Use the session's scratchpad in place of `/tmp` when there is one. Ask the user before publishing anything about secrets in Cloud's dashboard beyond what the issue already says.
