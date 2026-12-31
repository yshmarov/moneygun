# Mini-app pattern

A mini-app is one product feature that lives in its own namespace: it can be added, switched off and removed without changing the rest of the application. Moneygun ships one as a working example, `ProjectManagement`, which manages projects. Read it next to this page, copy its shape for your first real module, then [remove it](#removing-the-example).

## Where the code goes

Everything that belongs to the module carries its name:

| Part                     | ProjectManagement                                                                                |
| ------------------------ | ------------------------------------------------------------------------------------------------ |
| Namespace                | `app/models/project_management.rb`                                                               |
| Models                   | `app/models/project_management/`                                                                 |
| Policies                 | `app/policies/project_management/`                                                               |
| Controllers              | `app/controllers/organizations/project_management/`, all under its own `BaseController`          |
| Views                    | `app/views/organizations/project_management/`                                                    |
| Routes                   | `config/routes/project_management.rb`                                                            |
| Texts                    | `config/locales/project_management.en.yml`, `config/locales/project_management.fr.yml`           |
| API representation       | `app/models/project_management/project_representation.rb`                                        |
| Webhook events           | `app/models/project_management/project/events.rb`                                                |
| Data export              | `app/models/project_management/export.rb`                                                        |
| Associations to the core | `app/models/concerns/organization/project_management.rb`, `.../membership/project_management.rb` |
| Tests and fixtures       | the same paths under `test/`, and `test/fixtures/project_management/`                            |

The namespace file sets two things. `table_name_prefix` gives the module's tables a prefix, so two modules can both have `items`. `use_relative_model_naming?` keeps forms and JSON at `project` instead of `project_management_project`. (`ProjectManagement::Project` itself uses the older table name `projects`. New tables should use the prefix.)

## Where it meets the rest of the application

A module is removable only while the core does not call into it, so the places outside the module that mention it are few and listed. `test/conventions_test.rb` fails when another file does:

- `config/routes/organizations.rb` draws the module's route file;
- `Organization` and `Membership` each include one concern with its associations;
- `User#retained_footprint?` keeps the account of someone who created records;
- `organization_tabs` links to it, which the sidebar, the top bar and the mobile dashboard all read;
- `DataExport::GenerateJob::MINI_APPS` lists its export;
- `ApiAccess#api_organization_links` tells API clients where it is;
- `Integrations::AuditLogRepresentation` names its records in the API's audit trail;
- `AuditLog::RENAMED_SUBJECTS` is there only because `Project` was renamed. A new module does not need it.

Three lists name what the module offers without naming the module: its scopes in `User::AccessToken` and `Organization::AccessToken`, its event types in `WebhookEndpoint::EVENTS`, and its endpoints in `config/openapi.json`.

The other direction is open: a module may use `Current`, `AuditLog`, `Integrations`, the shared components and anything else in the core. Two modules should not call each other. If they have to, move the shared part into the core.

## Data ownership

Every tenant record belongs to the organization and to the membership that created it:

```ruby
class Invoicing::Invoice < ApplicationRecord
  belongs_to :organization
  belongs_to :membership

  validates :membership, same_organization: true
end
```

Use foreign keys in the database, and build through the current organization:

```ruby
@invoice = @organization.invoicing_invoices.new(invoice_params.merge(membership: Current.membership))
```

Never accept `organization_id` or `membership_id` from form parameters. If an organization token may create the record, no member stands behind it: make `membership` optional, as `ProjectManagement::Project` does.

Include the organization concern before `Organization::Multitenancy`. Deleting an organization removes associations in that order, and a membership refuses to go while it still has records.

## URLs, controllers and authorization

Pages live at `/organizations/:organization_id/<module>/<resource>`. Controllers inherit from the module's `BaseController`, which inherits from `Organizations::BaseController`, so the tenant, the agreements, two-factor and the audit context are already checked. Load records through `@organization` and authorize every action with Pundit. Test another organization's IDs as well as what is allowed.

In views, build links with `[@organization, :project_management, project]`, and render partials by name (`render "project", project:`).

## The switch

`organization.project_management_enabled?` is true unless the Flipper flag `project_management_disabled` is on, for everyone or for one organization (add the actor `Organization;<id>` at `/feature_flags`). When it is off:

- pages and API endpoints answer not found, and assistant tools answer `not_found`;
- the navigation no longer shows the module;
- the data stays, and stays in the organization's data export.

The flag switches the module off, not on, like the other [stop flags](api.md#stop-flags): a missing flag can never take a released feature away. To launch a module to some organizations first, or to sell it with a plan, change the body of `project_management_enabled?`. Nothing else asks.

## Audit events

Prefix actions with the module and pass its name: `project_management.project.created` with `mini_app: "project_management"`. `AuditLog.for_mini_app("project_management")` then returns the module's events together with the organization's own, for a history page inside the module. Keep the identifiers you will want after a deletion in the metadata, because the subject will be gone.

## API, webhooks and assistants

1. Declare each action a token may call: `allow_api_access :index, scope: "projects:read"`.
2. Write one representation of the record and use it everywhere. Leave out files, secrets, money and contact data unless you decide to publish them.
3. Describe the endpoints in `config/openapi.json`. Assistant tools are generated from it, so there is nothing to add for them. A contract test compares the document with the real responses.
4. Record webhook events from the model, inside the transaction that made the change.

[API](api.md#adding-an-endpoint) has the steps in full. Scopes, event types and tool names are promises to other people's code, so they do not carry the module's name: `projects:read`, `project.created` and `list_projects` stay as they are if the code moves.

## UI and files

Use the shared section, page-title, tabs, avatar, icon, modal and empty-state components. A model with attachments must implement `active_storage_accessible_to?`. `ProjectManagement::Project` shows the minimum: an active membership in an organization that is not deleted.

## Checklist for a new module

- [ ] namespace, models, migration with prefixed tables and foreign keys
- [ ] policy, and a controller base class with the switch
- [ ] route file, drawn from `config/routes/organizations.rb`
- [ ] associations in `Organization::<Module>` and `Membership::<Module>`
- [ ] navigation, behind the switch and the policy
- [ ] texts in every locale
- [ ] audit events
- [ ] data export
- [ ] API, OpenAPI and webhook events, if other systems need it
- [ ] tests: another organization's IDs, each role, the switch, the export
- [ ] its own touchpoint list in `test/conventions_test.rb`

## Removing the example

1. Delete every path in the first table, and the tests beside them.
2. Undo each place listed under [Where it meets the rest of the application](#where-it-meets-the-rest-of-the-application), including the scopes, event types and OpenAPI entries, and delete `PROJECT_MANAGEMENT_TOUCHPOINTS` from `test/conventions_test.rb`.
3. Drop the `projects` table in a migration, and delete the attachments and rich text whose `record_type` is `ProjectManagement::Project`.

Many API, webhook and assistant tests use projects as their example resource. Replace the example in those with your module's rather than deleting the tests.
