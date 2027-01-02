# frozen_string_literal: true

require "test_helper"
require "axe-capybara"
require "axe/dsl"

# Chrome 158 rejects the "*" origin Capybara 3.40 clears on reset!, so every
# test errors in teardown and cookies leak into the next one. Remove once a
# release ships teamcapybara/capybara#2867 or #2868.
module ClearStorageWithoutWildcardOrigin
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    return unless params[:storageTypes].to_s.include?("local_storage") && Capybara.current_session.server

    super("Storage.clearDataForOrigin", origin: Capybara.current_session.server.base_url, storageTypes: "local_storage")
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend ClearStorageWithoutWildcardOrigin if Gem.loaded_specs["capybara"].version == Gem::Version.new("3.40.0")

# Every click and fill_in waits for Turbo to settle, so tests never act on the
# page a navigation is about to replace. app/javascript/application.js sets the
# data attributes.
module WaitForTurboBeforeInteracting
  TURBO_BUSY = "[aria-busy], html[data-turbo-not-loaded], html[data-turbo-loading], html[data-turbo-preview]"

  def click(...)
    wait_for_turbo_ancestors
    super
  end

  def set(...)
    wait_for_turbo_ancestors
    super
  end

  private

  def wait_for_turbo_ancestors
    assert_no_ancestor(TURBO_BUSY, visible: :all) unless session.driver.is_a?(Capybara::RackTest::Driver)
  end
end
Capybara::Node::Element.prepend WaitForTurboBeforeInteracting

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  parallelize(workers: 1)

  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400]

  Capybara.default_max_wait_time = 5

  def sign_in(user)
    session_record = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1")
    visit root_path
    page.driver.browser.manage.add_cookie(name: "session_token", value: session_record.token, path: "/")
  end

  def wait_for_turbo
    assert_no_selector WaitForTurboBeforeInteracting::TURBO_BUSY, visible: :all
  end

  # Checks both themes: the page starts with the computer's colour scheme, so a check
  # of one would depend on where the test runs.
  def assert_axe_clean(...)
    %w[light dark].each do |scheme|
      emulate_color_scheme(scheme)
      assert_axe_clean_in_current_theme(...)
    end
  ensure
    emulate_color_scheme("")
  end

  def emulate_color_scheme(scheme)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [{ name: "prefers-color-scheme", value: scheme }])
    # Pages pick their theme once, before the first paint.
    page.execute_script("document.documentElement.dataset.theme = arguments[0]", scheme == "dark" ? "linear-dark" : "linear-light")
    # Colours fade between themes; axe would measure them halfway.
    page.execute_script("document.body.offsetHeight; document.getAnimations().forEach((animation) => animation.effect.getComputedTiming().endTime === Infinity || animation.finish())")
  end

  def assert_axe_clean_in_current_theme(excluding: nil, **options)
    wait_for_turbo

    matcher = Axe::Matchers.send(:be_axe_clean)
    matcher = matcher.excluding(*excluding) if excluding
    matcher = matcher.with_options(options) if options.present?
    Axe::DSL.send(:expect, page).to(matcher)
  rescue RuntimeError => e
    flunk e.message
  end
end
