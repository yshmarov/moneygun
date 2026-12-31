# frozen_string_literal: true

# The admin panel. It runs on Avo's free edition; the paid add-ons switch themselves on where they
# are installed: docs/admin-panel.md. Settings: https://docs.avohq.io/4.0/customization.html

# Where AI clients reach the panel. Set your own in production: a path nobody can guess
# keeps scanners off its public connect page.
Rails.application.config.x.avo_mcp_path = ENV["AVO_MCP_PATH"].presence || "/admin/mcp"

Avo.configure do |config|
  config.root_path = "/admin/avo"
  config.home_path = "/admin/avo/resources/users"
  config.license_key = ENV.fetch("AVO_LICENSE_KEY", nil)

  config.current_user_method = :current_user
  config.sign_out_path_name = :session_path

  config.date_time_format = "DDDD, T"
  config.click_row_to_view_record = true

  config.appearance = {
    logo: "logo-long.png",
    logomark: "logo.png"
  }

  # AdminConstraint in config/routes/admin.rb lets only platform admins in, whichever edition runs.
  # Avo checks policies (app/policies/admin) only with the paid avo-authorization.
  config.authorization_client = Rails.application.config.x.avo_pro ? :pundit : nil
  config.explicit_authorization = true

  next unless Rails.application.config.x.avo_pro

  config.raise_error_on_missing_policy = true

  # A resource missing here is missing from the sidebar: test/controllers/avo/sidebar_test.rb catches it.
  config.main_menu = lambda {
    section "Customers", icon: "tabler/outline/building-community" do
      resource :organizations
      resource :users
      resource :invitations
    end

    section "Integrations", icon: "tabler/outline/plug-connected" do
      resource :sso_connections
      resource :scim_connections
      resource :connected_apps
      resource :organization_access_tokens
      resource :user_access_tokens
      resource :webhook_endpoints
    end

    section "Billing", icon: "tabler/outline/receipt" do
      resource :pay_subscriptions
      resource :pay_customers
      resource :pay_charges
    end

    section "System", icon: "tabler/outline/server-cog" do
      Admin::Tools::LINKS.each { |label, path| link_to label, path: }
      resource :mcp_connections
    end
  }

  config.mcp_server.enabled = true
  # The app can answer on more than one host, so the address tokens are issued for is pinned.
  host = ENV.fetch("HOST", nil).presence if Rails.env.production?
  config.mcp_server.resource_identifier = "https://#{host}#{Rails.application.config.x.avo_mcp_path}" if host
  # Doorkeeper already serves /.well-known/oauth-authorization-server for the public /mcp.
  config.mcp_server.issuer_path = true
  config.mcp_server.extra_tools = %w[DatabaseHealthTool HealthcheckTool RailsPulseTool]
end
