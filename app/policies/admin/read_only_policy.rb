# frozen_string_literal: true

# Records another system owns (Stripe through Pay, a customer's identity provider), or that change
# only through their own actions (a job retried, an error resolved, a chat answered). A raw edit
# would put the app out of step with that system, or skip what the action does.
class Admin::ReadOnlyPolicy < Admin::ResourcePolicy
  %i[new? create? edit? update? destroy?].each { |rule| define_method(rule) { false } }
end
