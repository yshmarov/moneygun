# Deploying to Laravel Cloud

[Laravel Cloud](https://cloud.laravel.com) runs Rails apps without a server, Dockerfile or Kamal. Moneygun runs there with no code changes beyond what is already in the repo. This guide sets it up the way [moneygun.superails.com](https://moneygun.superails.com) runs: one small web instance that scales to zero, serverless Postgres, a private bucket and email through Resend.

[Kamal](deployment.md) stays the baseline. Choose Cloud when you would rather not run a server, and accept the limits listed at the end.

Cloud has no "deploy" button for third-party repositories: it creates apps from its own starter kits or from a repository you connect. Fork or copy Moneygun first, then follow the steps below.

## What Moneygun reads from Cloud

Cloud injects its own variable names. On boot, `lib/laravel_cloud_environment.rb` fills Moneygun's from them, unless you set Moneygun's yourself:

| Moneygun reads | Filled from Cloud's        | What it is                |
| -------------- | -------------------------- | ------------------------- |
| `HOST`         | `APP_URL`                  | The environment's address |
| `BUCKET_NAME`  | `AWS_BUCKET`               | The attached bucket       |
| `APP_REVISION` | `LARAVEL_CLOUD_COMMIT_SHA` | The deployed commit       |

Cloud also injects `DATABASE_URL`, the bucket's `AWS_*` credentials and endpoint (including the checksum settings that R2 needs), and `WEB_CONCURRENCY=0`, which runs Puma in single mode. `config/puma.rb` registers its fork hooks only when Puma forks workers, so single mode boots without warnings.

## Steps

### 1. Create the application

1. In Cloud, choose **New application → Import a repository**.
2. If your repository is missing from the list, the Laravel Cloud GitHub App is not installed on the account that owns it. Install it there, for that repository only.
3. Choose the repository root, not `/website`: Cloud also detects the Hugo site.
4. Pick a region close to your users.

### 2. Size the app cluster

Flex 512 MiB / 1 vCPU is enough for the web process with GoodJob running inside it. Puma idles at about 330 MB there.

Scale to zero is on by default: the app sleeps after 5 minutes without HTTP requests, and the first request after that takes about a second. Read [Scheduled jobs and sleep](#scheduled-jobs-and-sleep) before you keep it.

### 3. Add the database

Add a database and choose **Postgres** (the dialog defaults to MySQL). The Dev configuration with scale to zero is enough to start. Attaching it injects `DATABASE_URL` and enables the `bin/rails db:prepare` deploy command. Cache, Cable and GoodJob share this database, so you need no other.

### 4. Add the bucket

Add a **private** bucket and attach it. The "Disk name" field is for Laravel apps; keep the default. Cloud allows the environment's domains as CORS origins, which direct uploads need.

### 5. Check the commands

Keep the defaults Cloud fills in for Rails:

| Setting | Command                                                       |
| ------- | ------------------------------------------------------------- |
| Build   | `bundle install --jobs=4 --retry=3`                           |
|         | `SECRET_KEY_BASE_DUMMY=1 bundle exec rails assets:precompile` |
| Deploy  | `bin/rails db:prepare`                                        |
| Start   | `bundle exec bin/rails server -b '::' -p $PORT`               |

The start command's `-b '::'` overrides the IPv4 bind in `config/puma.rb`, which Cloud's IPv6 health checks need.

### 6. Set the environment variables

Cloud generates `SECRET_KEY_BASE` in **Custom environment variables**. Add:

```
GOOD_JOB_EXECUTION_MODE=async
GOOD_JOB_ENABLE_CRON=true
GOOD_JOB_MAX_THREADS=2
CLAMAV_ENABLED=false
RESEND_API_KEY=re_...
```

`CLAMAV_ENABLED=false` turns off upload scanning, which Cloud cannot run below the Enterprise plan (see [Upload scanning](#upload-scanning)).

Add the application credentials your features need as listed in the [deployment guide](deployment.md#configuration). Stripe is optional: without `stripe.private_key` the billing pages and paywall links stay hidden, and everything else works. Set `HOST` only once you use a custom domain (step 8).

The editor shows every value, the secret key included, once you click **Reveal secrets**. Don't share your screen while it is open.

### 7. Set up email

Moneygun signs people in with emailed codes, so email must work before anyone can sign in. With `RESEND_API_KEY` set, production sends through Resend (`config/initializers/resend.rb`); without it, the SMTP settings apply.

1. In Resend, add your domain and add the DNS records it shows: a `resend._domainkey` TXT record and the `send` and `rsend` CNAME records. Copy the values from Resend: they depend on the region.
2. Create an API key. **Sending access** is enough.
3. Put it in `RESEND_API_KEY` (step 6).

Mail goes out from `site.email` in `config/settings.yml`, so that address must be on the verified domain. To send from another address, set `MAIL_FROM_ADDRESS`.

Cloud's own **Email** resource does the same through a "Connect Resend" dialog, which asks for full access to your Resend account and then injects `RESEND_API_KEY` and `MAIL_FROM_ADDRESS` for you.

### 8. Connect a custom domain

1. In **Settings → Network**, choose **New domain → Connect domain** and enter the app's subdomain, such as `app.example.com`.
2. Turn on "Domain is managed by Cloudflare" only if Cloudflare hosts the domain's DNS.
3. Add the record Cloud shows at your DNS provider. For a subdomain, it is one `A` record. HTTPS works a few minutes after the record goes live.
4. Set `HOST=app.example.com` and deploy again, so links in emails use the new domain.

Check the record with a public resolver, `dig @1.1.1.1 app.example.com`, before you look the name up any other way. If your router asks while the record does not exist yet, it may remember "no such domain" for up to an hour.

### 9. Deploy and check

Deploy, then run the smoke test against the new address:

```bash
bin/smoke https://app.example.com
```

Sign in with your own email to check that mail arrives.

## Watching production

What [Watching production](deployment.md#watching-production) describes works on Cloud as follows:

| Watch                        | On Cloud                                                                                     |
| ---------------------------- | -------------------------------------------------------------------------------------------- |
| Errors                       | Works unchanged: `/errors`, and an email to `site.operator_email` (or `site.email`)          |
| Uptime                       | `/health` with `UPTIME_MONITOR_TOKEN` and an outside monitor, but see the limits below       |
| Endpoints and response times | Cloud's **Monitoring → Requests** in place of `bin/log-stats`                                |
| Logs                         | Cloud's **Monitoring → Logs**; `bin/log-stats` and `journalctl` need a host you can SSH into |
| Memory, CPU, restarts        | Cloud's **Monitoring → Metrics**, and its cluster alerts by email or Slack                   |
| The host                     | Cloud's job: `bin/server-health-install` does not apply                                      |

Cloud's error tracking (**Issues**) and Laravel Nightwatch support Laravel PHP apps only, so they do not see Moneygun's errors.

## Limits

### Upload scanning

Moneygun scans every upload with ClamAV and serves no file it could not scan. Cloud's ClamAV build add-on needs the Enterprise plan and about 1 GB of memory per instance, so on other plans no scan can run, and without `CLAMAV_ENABLED=false` uploads are stored but never served.

With `CLAMAV_ENABLED=false`, uploads serve straight away, unscanned. That also releases files uploaded while scanning was on and still waiting. The scanning cron jobs and the two ClamAV checks in `/health` are switched off with it. Anyone who can upload a file can then share it through the app, malware included, so keep it for demos and for apps whose uploaders you trust.

### Scheduled jobs and sleep

The gotcha most likely to bite: GoodJob's cron runs inside the web process, so it runs only while the app is awake. With scale to zero, hourly and nightly jobs are skipped while nobody uses the app, and the "Scheduled jobs ran when they were due" check in `/health` fails.

Choose one:

- Turn on the app cluster's **Wake-up interval**, which wakes the app on a schedule so overdue jobs run.
- Turn off scale to zero once the app has real users.
- Point an uptime monitor at `/health` every few minutes. That keeps the app awake as well, so the instance runs, and bills, all month.

### One-off commands

The console runs in the same container as the app. A command that boots Rails, such as `bin/rails runner` or `bin/rails console`, starts a second Rails process, and on a 512 MiB instance that can run out of memory and restart the app. Run such commands on a larger instance, or at a quiet time.
