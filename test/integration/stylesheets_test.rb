# frozen_string_literal: true

require "test_helper"

class StylesheetsTest < ActionDispatch::IntegrationTest
  # Avo builds its stylesheet into app/assets, so a layout that loads everything
  # there would style the whole application as the admin panel. The build never
  # runs for the test suite, hence the stand-in for what the folder would hold.
  test "a page loads the application's stylesheets and not the admin panel's" do
    with_stylesheets_in_app_assets("actiontext.css", "application.css", "avo/application.css", "tailwind.css") { get terms_path }

    assert_response :success
    loaded = css_select("link[rel=stylesheet]").map { it["href"].delete_prefix("/assets/").sub(/-\h+\.css\z/, "") }

    assert_equal %w[actiontext application tailwind lexxy-variables lexxy-editor lexxy-content], loaded
  end

  private

  def with_stylesheets_in_app_assets(*paths)
    load_path = Rails.application.assets.load_path
    load_path.define_singleton_method(:asset_paths_by_glob) { |_glob| paths }
    yield
  ensure
    load_path.singleton_class.remove_method(:asset_paths_by_glob)
  end
end
