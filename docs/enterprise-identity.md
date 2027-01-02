# Enterprise identity

Moneygun includes per-organization SAML 2.0 SSO and SCIM 2.0 provisioning. Both are tenant-bound and protected by recent-authentication checks in the settings UI.

Organization owners configure connections in the tenant UI. Avo exposes read-only SSO and SCIM resources for support diagnosis, including connection state and recent activity, without turning the global admin into a second configuration surface.

## SAML SSO

Configure an IdP entity ID, SSO URL, and signing certificate under the organization's Single sign-on page. Claim an email domain, publish the shown DNS TXT record, verify it, then enable the connection.

Security properties:

- only verified domains participate in discovery or enforcement;
- assertions must be signed and match the service-provider audience, and the service-provider metadata says so (`WantAssertionsSigned="true"`, requesting only the `email` and `name` attributes Moneygun reads);
- the signed assertion itself must name the AuthnRequest we sent. ruby-saml checks `InResponseTo` on the unsigned response envelope and only checks the assertion when it carries the attribute, so Moneygun insists on it: an IdP-initiated assertion rewrapped in a forged envelope is refused;
- each SP-initiated AuthnRequest is stored server-side and consumed once;
- the connection, and the page the person was heading to (for example an invitation), are carried in a short-lived encrypted cross-site flow cookie, because the IdP's cross-site POST arrives without the SameSite=Lax session cookie;
- JIT can create a brand-new identity or reactivate a former member, but cannot adopt a pre-existing global account that has no prior relationship with the tenant;
- application TOTP still runs after the SAML assertion.

The ACS URL is `/auth/saml/callback`; metadata is available at `/auth/saml/metadata`.

### Enforcement

"Require single sign-on" is keyed on the email domain. It refuses new emailed codes for addresses in the connection's verified domains, and every session resume (`Session#bypasses_enforced_sso?`) ends any session for such an address that was not minted by the IdP, so access cannot outlive the domain owner's control. Because that includes the enabling admin's own session, an admin whose address is in the domain must sign in through the IdP once before switching enforcement on, or before verifying their own domain while it is on; otherwise nobody could switch it back off. Nobody can change their email address out of an enforced domain, or into another organization's enforced domain unless they belong to that organization.

A domain can be verified by only one organization. Verifying one that another organization already holds says so, rather than reporting that the DNS record was not found yet.

### Developing against a mock IdP

The [`mock_saml_idp`](https://github.com/yshmarov/mock_saml_idp) gem mints genuinely signed assertions from a throwaway keypair for tests and manual QA. It is a development and test dependency and refuses to run anywhere else. `Dev::SamlIdpController` serves it. Its sign-in form opts out of Turbo so the signed assertion is posted to the ACS.

## SCIM provisioning

Generate a bearer token under the organization's SCIM provisioning page and configure the IdP with `/scim/v2` as its base URL. The plaintext token is shown once; only its SHA-256 digest and last four characters are stored.

SCIM maps users to organization memberships. It can create, reactivate, rename within that organization's directory, and deactivate members. It cannot deactivate the owner or the only administrator; the IdP only sees a 409 for such a refusal, so Moneygun also records it in the audit log and emails the organization owner (at most once a day per reason). Members provisioned through SCIM receive an email telling them they have access. Reactivation through SCIM or JIT never restores a role above the one the person had before, nor above the connection's default role. Entra ID's capitalised `"active": "False"` and Okta's full-replace `PUT` both deactivate. The service provider configuration advertises bearer-token authentication only, and requests are limited to 300 per minute per token. A pre-existing global account must accept an invitation before the tenant may provision it, preventing one tenant's IdP from adopting another tenant's identity. A token also cannot create a new account in a domain another organization has verified for SSO; invite the person instead.

Rotate a token from the SCIM page of the organization whenever its custody changes. Disabling a connection immediately rejects its token.
