# Moneygun website

This is the main-domain marketing-site skeleton. The Rails application runs on an application subdomain.

The one-pager deliberately uses one plain CSS file and no npm build. It ships two small plain JavaScript files: `assets/js/campaign.js`, which carries campaign tags into links to the application, and `assets/js/tracker.js`, which sends nothing unless you turn on analytics. Replace the site when a product needs a larger website instead of growing a second application framework inside the template.

## Local development

`bin/dev` starts both surfaces:

- Website: http://localhost:4000
- Rails application: http://localhost:3000

To run only the website:

```bash
cd website
hugo server --config hugo.yaml,hugo.dev.yaml --port 4000
```

## Customize

1. Replace the product copy in `content/_index.md`.
2. Set the production main domain in `hugo.yaml` under `baseURL`.
3. Set the Rails application origin in `hugo.yaml` under `params.app_url`.
4. Replace the logo, favicon, and social image in `static/`.
5. Add legal or content pages only when the product needs them; the starting website intentionally remains a one-pager. `layouts/_default/single.html` renders any such page, and `layouts/404.html` is the not-found page.
6. List the organization's other profiles (LinkedIn, GitHub, review sites) in `params.same_as`. They are added to the Organization structured data in the page head next to the name, URL and logo, which come from `title`, `baseURL`, `params.logo` and `params.description`.
7. Optionally turn on [website analytics](../docs/analytics.md) with `params.analytics.enabled`. It is off by default. When enabled, a Cloudflare Pages Function in `functions/p/e.ts` stores visits in a D1 database, and the website needs Cloudflare Pages.

Keep the two origins separate: `https://example.com` is the public website and `https://app.example.com` is the authenticated Rails application.

## Verify

```bash
cd website
bin/check
```

The check performs a production Hugo build and verifies the expected page, SEO, and application handoff artifacts. It also checks that the default build contains no tracking script, then builds a variant beside `public/` with analytics enabled and checks the script, the 404 marker, the opt-out control and the profile links.

The analytics collector, tracker and report script have Node tests that need no install:

```bash
node --test 'website/test/*.test.mjs'   # from the repository root, Node 24
```
