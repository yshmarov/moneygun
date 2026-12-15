# frozen_string_literal: true

require "application_system_test_case"

class MobileAccessibilitySystemTest < ApplicationSystemTestCase
  setup do
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [{ name: "prefers-reduced-motion", value: "reduce" }])
    sign_in users(:one)
  end

  teardown do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  test "pages stay axe clean and do not scroll sideways on a phone" do
    organization = organizations(:one)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)

    [organization_dashboard_path(organization), organization_memberships_path(organization), user_path].each do |path|
      visit path

      assert_selector "main#main-content"
      # The drawer's checkbox is a CSS toggle that no landmark can contain.
      assert_axe_clean(excluding: "#main-drawer")
      assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"), "#{path} scrolls sideways at 390px"
    end
  end
end
