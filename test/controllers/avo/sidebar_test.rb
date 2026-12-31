# frozen_string_literal: true

require "test_helper"

class Avo::SidebarTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin
  end

  test "links the other tools once in each sidebar" do
    get "/admin/avo/resources/users"

    assert_response :success
    Admin::Tools::LINKS.each_value { |path| assert_select ".avo-sidebar a[href='#{path}']", count: css_select(".avo-sidebar").size }
  end

  test "groups the resources into sections" do
    requires_avo_pro

    get "/admin/avo/resources/users"

    %w[Customers Integrations Billing System].each { assert_includes response.body, it }
  end

  test "lists every resource that belongs in the sidebar" do
    get "/admin/avo/resources/users"

    Avo::Resources::ResourceManager.fetch_resources.select(&:visible_on_sidebar).each do |resource|
      assert_select "a[href='/admin/avo/resources/#{resource.route_key}']", { minimum: 1 }, "#{resource} is missing from config.main_menu"
    end
  end
end
