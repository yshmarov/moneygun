# frozen_string_literal: true

require "application_system_test_case"

class BrowserErrorsSystemTest < ApplicationSystemTestCase
  test "an error in a controller is recorded without its message" do
    visit new_session_path
    wait_for_turbo
    fail_in_page(<<~JS)
      const controller = window.Stimulus.router.modules[0].definition.controllerConstructor
      class Broken extends controller { connect() { error.message = 'SECRET'; throw error } }
      window.Stimulus.register('broken', Broken)
      document.body.insertAdjacentHTML('beforeend', '<div data-controller="broken"></div>')
    JS

    assert_recorded "TypeError in app/javascript/application.js:7", page: "sessions#new"
  end

  test "a rejected promise is recorded" do
    visit new_session_path
    wait_for_turbo
    fail_in_page(<<~JS)
      error.message = 'SECRET'
      window.dispatchEvent(new PromiseRejectionEvent('unhandledrejection', { promise: new Promise(() => {}), reason: error }))
    JS

    assert_recorded "TypeError in app/javascript/application.js:7", page: "sessions#new"
  end

  test "a missing Turbo frame is recorded once, by name" do
    # The sign-in layout makes a frame request reload the whole page instead.
    sign_in users(:one)
    visit organizations_path
    wait_for_turbo
    page.execute_script(<<~JS)
      document.body.insertAdjacentHTML('beforeend', '<turbo-frame id="absent" src="#{organizations_path}"></turbo-frame>')
    JS

    assert_recorded "A response did not contain the Turbo frame that asked for it", page: "organizations#index"
    assert_equal 1, SolidErrors::Error.count
  end

  test "a page whose JavaScript cannot load is recorded" do
    # A missing import map entry, which fails before any of our modules run.
    Importmap::Map.any_instance.stubs(:to_json).returns({ imports: {} }.to_json)
    visit new_session_path

    assert_recorded "The page's JavaScript did not start", page: "sessions#new"
  end

  private

  # The code under test only reports errors from our files, and none of them fails on purpose.
  def fail_in_page(script)
    # Stimulus registers the controllers once their modules have loaded.
    Timeout.timeout(5) { sleep 0.1 until page.evaluate_script("window.Stimulus.router.modules.length > 0") }
    page.execute_script(<<~JS)
      const asset = JSON.parse(document.querySelector('script[type=importmap]').text).imports.application
      const error = new TypeError()
      error.stack = `TypeError: SECRET\\n    at thing (${location.origin}${asset}:7:3)`
      #{script}
    JS
  end

  def assert_recorded(message, page:)
    Timeout.timeout(5) { sleep 0.1 until SolidErrors::Error.exists?(message:) }
    occurrence = SolidErrors::Error.find_by!(message:).occurrences.last

    assert_equal page, occurrence.context["page"]
    assert_not_includes occurrence.to_json, "SECRET"
  end
end
