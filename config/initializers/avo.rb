# frozen_string_literal: true

# Avo settings are documented at https://docs.avohq.io; everything not set here keeps its default.
Avo.configure do |config|
  config.root_path = "/admin/avo"
  config.home_path = "/admin/avo/resources/users"
  # config.license_key = ENV["AVO_LICENSE_KEY"] # only needed for paid Avo plans

  config.current_user_method = :current_user
  config.sign_out_path_name = :session_path

  # Access is gated by AdminConstraint in config/routes/admin.rb. Avo's Pundit client is part of the
  # paid avo-authorization plugin, so policies are not used here.
  config.authorization_client = nil
  config.explicit_authorization = true

  config.click_row_to_view_record = true

  config.appearance = {
    logo: "logo-long.png",
    logomark: "logo.png"
  }
end
