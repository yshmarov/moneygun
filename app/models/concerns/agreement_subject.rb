# frozen_string_literal: true

# Someone who accepts agreements: a user, or an organization through its owner.
# Only the first acceptance is enforced. A newer version is offered in a banner,
# never required, so publishing one does not stop anyone working or break an
# integration. See docs/agreements.md for how to enforce the latest version.
module AgreementSubject
  def agreement_satisfied?(agreement_key)
    Agreements.pending_version(agreement_key, subject: self, version: :any).nil?
  end

  def agreement_update_pending?(agreement_key)
    Agreements.pending_version(agreement_key, subject: self).present? &&
      Agreements.accepted_any_version?(agreement_key, subject: self)
  end
end
