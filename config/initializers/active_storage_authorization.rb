# frozen_string_literal: true

ActiveStorageAuthorization.configure do |config|
  config.current_user = lambda do
    Current.session = Session.resume_from_cookie(cookies[:session_token], cookies: cookies) if Current.user.blank?
    Current.user
  end
end
