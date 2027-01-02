# Admin panel

Platform admins (`users.admin`, with two-factor sign-in on) get [Avo](https://avohq.io) at `/admin/avo`, and the tools beside it: jobs at `/jobs`, errors at `/errors`, slow pages at `/pulse`, feature flags at `/feature_flags`, the database at `/pghero`, production console sessions at `/console_audits` and health checks at `/healthcheck`. `AdminConstraint` in `config/routes/admin.rb` guards them all, and answers 404 to everyone else.

Resources are in `app/avo/resources`, actions in `app/avo/actions`.

## Two editions

The panel runs on Avo's free edition. **Nothing needs a key**: the app installs, tests and deploys without one. A paid Avo licence adds:

|                                     | Free | Paid |
| ----------------------------------- | ---- | ---- |
| Resources, actions, filters, search | Yes  | Yes  |
| Read-only records refuse changes    | Yes  | Yes  |
| Policies (`app/policies/admin`)     | No   | Yes  |
| Links to the other tools            | Yes  | Yes  |
| Sidebar in sections                 | No   | Yes  |
| MCP server for AI assistants        | No   | Yes  |

Policies do nothing in the free edition, so buttons such as Create and Delete show on read-only records there, and answer with a refusal. A rule that must always hold belongs in a controller too. That is what `Avo::ReadOnlyRecords` does: include it in the controller of every resource with `Admin::ReadOnlyPolicy`. `test/controllers/avo/read_only_records_test.rb` fails when one is missing.

## Turning on the paid add-ons

You need a licence that includes Menu, Authorization, Advanced search and MCP server. A licence covers one production address. [avohq.io/licenses](https://avohq.io/licenses) shows its key and the gem server token.

Put both in `.env`, which Kamal reads too:

```bash
BUNDLE_PACKAGER__DEV=...  # gem server token
AVO_LICENSE_KEY=...       # licence key
AVO_MCP_PATH=/admin/mcp-$(openssl rand -hex 12)  # write out the result; see below
```

- **Your machine.** Bundler does not read `.env`:

  ```bash
  bundle config set --local packager.dev <token>
  bundle config set --local with avo_pro
  bundle install
  ```

  `bundle config unset --local with` goes back to the free edition.

- **Production.** Nothing more: `config/deploy.yml` builds the image with the add-ons when both values are set.
- **GitHub Actions.** Add both as repository secrets, and `AVO_MCP_PATH` if you deploy from there. CI then runs the suite with the add-ons and the admin tests again without them. Pull requests from forks and from Dependabot get no secrets, so they test the free edition.
- **Dependabot.** If its bundler updates start failing on `packager.dev`, add the token as a Dependabot secret and a [`registries` entry](https://docs.github.com/en/code-security/dependabot/working-with-dependabot/configuring-access-to-private-registries-for-dependabot).

**Always set both.** The add-ons without a licence key answer every admin page with a licence error. `bin/doctor` reports it when only one is there.

The add-ons check the licence with `avohq.io` on admin pages, in tests as well, and send Avo the details that check needs.

## The admin MCP server

With the add-ons, an AI assistant can read the panel, and change it if you allow that. This is not the public [`/mcp`](mcp.md) your customers use: it acts as a platform admin, across every organization.

Open `https://<your host><AVO_MCP_PATH>` in a browser for the address and the steps for each assistant. You approve the connection on a consent screen in the panel. Reading is ticked; writing and running actions are not. **Think before ticking those.** An assistant cannot tell data from instructions, so any text it reads, such as a sign-up name, can steer it, and nothing asks you again.

Whatever you tick, the policies hold:

- It cannot make anyone a platform admin, or delete an organization.
- It never sees tokens, webhook secrets, an invitation's link, the arguments of a job or the context of an error.
- Banning the admin, or removing their admin rights, stops their connections at once.

Three tools of our own come on top of Avo's: `healthcheck`, `database_health` and `rails_pulse`, which finds slow routes and their queries. Add more in `app/tools` and list them in `config/initializers/avo.rb`. Connections, with a log of their calls, are under System in the sidebar.

`AVO_MCP_PATH` defaults to `/admin/mcp`. Pick a path nobody can guess for production, so scanners do not find the page. It is not a password: signing in is what protects the server.

## Working on it

Avo ships guides for coding agents inside its gem, so they match the installed version. `.agents/skills/avo` loads them. Update Avo and its add-ons together with `bin/rails avo:update`.
