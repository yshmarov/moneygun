# Authentication

Moneygun uses passwordless email codes backed by first-party `Session` and `MagicLink` models. It does not depend on Devise, passwords, or consumer OAuth providers.

## Sign-in flow

1. A visitor submits an email address.
2. Moneygun creates a six-digit, 15-minute `MagicLink` code and emails it. The code is stored with deterministic Active Record Encryption, so a database copy holds no usable code.
3. Consuming the latest valid code verifies the address and creates a database-backed session.
4. If TOTP is enabled, a five-minute pending token moves the visitor through the second-factor screen before a session is created.

Responses do not reveal whether an address already exists. Session cookies are HTTP-only and SameSite=Lax, and sessions expire after 14 days of inactivity and at the latest 90 days after sign-in.

## New accounts

**Welcome email.** Someone who signs up on their own gets one welcome email after their first confirmed sign-in, never before the address is confirmed. People who were invited, or added through SSO or SCIM, do not get it: their organization's email already told them why they have an account. Write your product's first step into `user_mailer.welcome` in `config/locales`.

**Campaign source.** When a link carries `utm_source`, the campaign tags (`utm_source`, `utm_medium`, `utm_campaign`, `utm_content`, `utm_term`) are saved with the account it creates, in `users.campaign_attribution`. Administrators see them on the user's page in Avo. Only the first visit that creates the account counts: signing in again through another campaign changes nothing. Tags travel in the URL and the form, with no cookie, so a visitor who comes back later by typing the address has none. Labels longer than 100 characters, or holding an address or a URL, are dropped. Closing an account clears them.

The website passes its own tags on to its links into the application (`website/assets/js/campaign.js`). Accounts created through SSO have no campaign. If your privacy notice lists what you keep about a person, add this.

## Sensitive actions

`require_sudo(:reason)` requires authentication within the last 30 minutes. Users with TOTP confirm using their authenticator; other users receive a purpose-scoped email code. Organization deletion, ownership transfer, email changes, MFA setup, and enterprise identity settings use this boundary.

A dangerous action that is a button on a page must ask for the code before the page opens, not after the click: a code asked after the click sends the person back where they started with nothing done. Deleting an account or an organization therefore goes through a confirmation page (`Users::DeletionsController`, `Organizations::DeletionsController`, and the same shape for requiring two-factor) that calls `require_sudo` on `show`, and its button then submits with sudo already active.

## Two-factor authentication

`User::TwoFactor` supports standard six-digit TOTP plus ten one-time backup codes. Secrets and backup codes use Active Record Encryption with purpose-separated keys derived from the application's secret key base. A backup code is atomically removed when used. Turning two-factor authentication off emails the account's address.

### Requiring two-factor for an organization

An organization admin who has two-factor on their own account can require it of every member from the organization's edit page (`organizations.require_two_factor`, audited). The switch opens a confirmation page that asks for sudo and lists the members who have not set it up yet. Once required, a member without two-factor is sent to set it up when they open the organization, then lands on the page they asked for; bearer-token requests from such a member get `403`. Two-factor cannot be turned off while an organization the person belongs to requires it. A member whose session came from the organization's own enabled SSO connection is not asked again, on the assumption that the identity provider enforces its own MFA; other organizations' providers never count.

## Email changes and sessions

Changing an email address requires sudo authentication and a code delivered to the new address. Successful verification revokes every other active session.

## Disposable email addresses

New and changed addresses are checked against the `nondisposable` list, which a monthly job refreshes. Saved accounts are never re-checked, so an address whose domain joins the list later can still sign in and still be banned, and a domain an organization has verified for SSO is never treated as disposable. The refresh raises, and so reaches the error list and the operator's inbox, when it fails or when the new list blocks a domain that active members use; add such a domain to `excluded_domains` in `config/initializers/nondisposable.rb`.

## Language of emails

Every email is written in its reader's language, never the language of the request or job that sent it. `MailLocale.resolve` takes the first of these that Moneygun is translated into: the language the reader chose (`users.locale`), the language they asked in (sign-in, confirmation and email-change codes, which they requested themselves), then English. A signed-in user's detected browser language is saved on their first request for exactly this reason. Mailers name their reader with `Mailer.with(recipient: user_or_invitation)`, and `ApplicationMailer` asks that recipient for `mail_locale`; an invitee without an account is represented by the invitation.

## SSO enforcement

When an enabled SAML connection enforces a verified email domain, email-code sign-in for that domain is refused, every existing emailed-code session for it ends on its next request, and the visitor is sent through SSO discovery. See [Enterprise identity](enterprise-identity.md).
