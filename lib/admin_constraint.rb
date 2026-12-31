# frozen_string_literal: true

# Gate for every admin tool. The verdict stays on the request: the router asks once per
# candidate route, and tools that check for themselves read it (config/initializers/rails_pulse.rb).
class AdminConstraint
  KEY = "moneygun.admin_access"

  def matches?(request)
    request.env.fetch(KEY) do
      user = Session.resume_from_cookie(request.cookie_jar[:session_token])&.user
      request.env[KEY] = user&.admin_access? == true
    end
  end
end
