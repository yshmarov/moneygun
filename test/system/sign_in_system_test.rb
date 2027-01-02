# frozen_string_literal: true

require "application_system_test_case"

class SignInSystemTest < ApplicationSystemTestCase
  test "the page's script adds the browser check on a full load and after a Turbo visit" do
    visit new_session_path

    assert_selector "form input[name=browser_check][value='1']", visible: :all, count: 1

    click_on I18n.t("sessions.sso.new.title")

    assert_current_path new_sso_path
    page.go_back

    assert_selector "form input[name=browser_check][value='1']", visible: :all, count: 1
    fill_in "email_address", with: "browser-check@example.com"

    assert_difference "MagicLink.count", 1 do
      click_on I18n.t("sessions.new.submit")

      assert_current_path session_magic_link_path
    end
  end
end
