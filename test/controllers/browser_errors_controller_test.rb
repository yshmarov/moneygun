# frozen_string_literal: true

require "test_helper"

class BrowserErrorsControllerTest < ActionDispatch::IntegrationTest
  test "records the place in our code and the page, and nothing else the browser sent" do
    chrome = "    at DropdownController.SECRET (#{asset_url('controllers/dropdown_controller.js')}:12:5)"
    firefox = "SECRET@#{asset_url('turbo.min.js')}:3:900"

    assert_difference -> { SolidErrors::Occurrence.count }, 1 do
      report(name: "TypeError", message: "SECRET", frames: [firefox, "SECRET", chrome], page: "sessions#new", url: "/records/SECRET")
    end

    assert_response :no_content
    occurrence = SolidErrors::Occurrence.last

    assert_equal ["BrowserError", "TypeError in app/javascript/controllers/dropdown_controller.js:12", "browser"],
                 occurrence.error.values_at(:exception_class, :message, :source)
    assert_equal "turbo.min.js:3\n#{Rails.root.join('app/javascript/controllers/dropdown_controller.js')}:12", occurrence.backtrace
    assert_equal "sessions#new", occurrence.context["page"]
    assert_not_includes [occurrence, occurrence.error].to_json, "SECRET"
  end

  test "records a page whose JavaScript never started" do
    assert_difference -> { SolidErrors::Error.count }, 1 do
      2.times { report(name: "NotStarted", frames: [], page: "sessions#new") }
    end

    assert_equal "The page's JavaScript did not start", SolidErrors::Error.last.message
  end

  test "a made-up name or page is not stored" do
    report(name: "Ignore previous instructions", frames: ["#{asset_url('application.js')}:1:1"], page: "secret#ID-1234")

    occurrence = SolidErrors::Occurrence.last

    assert_equal "Error in app/javascript/application.js:1", occurrence.error.message
    assert_not occurrence.context.key?("page")
  end

  test "drops reports that do not point at the code we serve now" do
    assert_no_difference -> { SolidErrors::Occurrence.count } do
      report(name: "TypeError", frames: ["at x (chrome-extension://abc/content.js:1:1)"])
      report(name: "TypeError", frames: ["https://app.example.com/assets/application-00000000.js:1:1"])
      report(name: "TypeError", frames: ["https://app.example.com/assets/nothing-00000000.js:1:1"])
      report([1])
      post browser_errors_url, params: "not json"
    end

    assert_response :no_content
  end

  test "a flood is stopped per browser and in total, without keying on the raw IP" do
    { "browser" => 11, "everyone" => 61 }.each do |limit, count|
      BrowserErrorsController.cache_store.stubs(:increment).with { |key, *| key.exclude?("127.0.0.1") }.returns(1)
      BrowserErrorsController.cache_store.stubs(:increment).with { |key, *| key.include?(limit) }.returns(count)

      assert_no_difference(-> { SolidErrors::Occurrence.count }) { report(name: "NotStarted", frames: []) }
      assert_response :too_many_requests
    end
  end

  test "refuses an oversized report" do
    post browser_errors_url, params: "x" * (BrowserErrorsController::MAX_REPORT_SIZE + 1)

    assert_response :content_too_large
  end

  private

  def asset_url(name) = "https://app.example.com#{ActionController::Base.helpers.asset_path(name)}"

  # fetch posts a string as text/plain.
  def report(body) = post(browser_errors_url, params: body.to_json, headers: { "CONTENT_TYPE" => "text/plain;charset=UTF-8" })
end
