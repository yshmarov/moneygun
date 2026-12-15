# frozen_string_literal: true

require "application_system_test_case"

class WebhooksSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    sign_in @user
  end

  test "an administrator registers a webhook after step-up, sees its secret once, sends a test event and deletes it" do
    visit edit_organization_path(@organization)
    within(find("section section", text: I18n.t("integrations.webhooks.hint"))) { click_on I18n.t("integrations.tokens.manage") }

    assert_selector "[data-blank-slate]"
    assert_axe_clean
    click_on I18n.t("integrations.webhooks.create")

    assert_current_path new_sudo_path
    fill_in "code", with: @user.magic_links.for_sudo.order(:created_at).last.code
    click_on I18n.t("users.sudo.new.submit")

    assert_current_path new_organization_webhook_path(@organization)
    assert_axe_clean
    fill_in I18n.t("integrations.name"), with: "Dashboard"
    fill_in I18n.t("integrations.webhooks.url"), with: "https://receiver.example/events"
    click_on I18n.t("integrations.save")

    assert_text I18n.t("integrations.secret_once")
    assert_selector "code", text: /whsec_/
    assert_axe_clean
    click_on I18n.t("integrations.webhooks.test")

    assert_text "webhook.test"
    assert_no_selector "code", text: /whsec_/
    assert_axe_clean
    click_on I18n.t("integrations.webhooks.remove")
    within("dialog[open]") { click_on I18n.t("shared.actions.confirm_action") }

    assert_selector "[data-blank-slate]"
    assert_empty @organization.webhook_endpoints
  end
end
