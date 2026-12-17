# frozen_string_literal: true

# The lists are community-edited and fetched unreviewed; one briefly carried real
# company domains. The gem logs a failed update and carries on, so raise instead:
# an error is what the error store records and emails the operator about.
class DisposableEmailDomainListUpdateJob < ApplicationJob
  class ListError < StandardError; end

  queue_as :default

  def perform(*_args)
    blocked_before = blocked_member_domains
    raise ListError, "The disposable email domain update failed; see the log" unless Nondisposable::DomainListUpdater.update

    newly_blocked = blocked_member_domains - blocked_before
    return if newly_blocked.empty?

    raise ListError, "The disposable email domain list now blocks domains our members use: #{newly_blocked.sort.join(', ')}. " \
                     "Add them to excluded_domains, or roll back the source that listed them."
  end

  private

  def blocked_member_domains
    User.joins(:memberships).merge(Membership.active).distinct
        .pluck(Arel.sql("split_part(users.email, '@', 2)"))
        .select { Nondisposable::DisposableDomain.disposable?(it) }
  end
end
