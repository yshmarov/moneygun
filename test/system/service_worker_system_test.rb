# frozen_string_literal: true

require "application_system_test_case"

class ServiceWorkerSystemTest < ApplicationSystemTestCase
  # Once the worker controls the page, full page loads go through it. It once sent
  # itself as the Referer, so "back to where you were" led to /service-worker.
  test "a refused page load leads back to the page it came from" do
    user = users(:one)
    user.enable_two_factor!(ROTP::Base32.random)
    sign_in user
    visit organizations_path
    page.evaluate_async_script("navigator.serviceWorker.ready.then(() => arguments[0](true))")
    visit "/admin/avo/resources/webhook_endpoints"
    assert page.evaluate_script("navigator.serviceWorker.controller !== null")

    page.execute_script("location.href = '/admin/avo/resources/webhook_endpoints/new'")

    # The paid add-ons refuse first, in Avo's words.
    assert_text(Rails.application.config.x.avo_pro ? I18n.t("avo.not_authorized") : "These records are read-only here.")
    assert_current_path "/admin/avo/resources/webhook_endpoints"
  end
end
