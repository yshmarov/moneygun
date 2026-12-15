# frozen_string_literal: true

require "application_system_test_case"

class ApiTokensSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    sign_in @user
  end

  test "a person creates a personal token after step-up, sees its secret once and revokes it" do
    visit user_path
    click_on I18n.t("integrations.tokens.title")

    assert_selector "[data-blank-slate]"
    click_on I18n.t("integrations.tokens.create")

    assert_current_path new_sudo_path
    fill_in "code", with: @user.magic_links.for_sudo.order(:created_at).last.code
    click_on I18n.t("users.sudo.new.submit")

    assert_current_path new_user_access_token_path
    assert_axe_clean
    assert_no_selector "input[value='organizations:create']:checked"
    check I18n.t("integrations.scopes.organizations_create")
    fill_in I18n.t("integrations.name"), with: "Dashboard"
    click_on I18n.t("integrations.tokens.create")

    assert_text I18n.t("integrations.tokens.created")
    assert_selector "code", text: /mg_pat_/
    assert_axe_clean
    click_on I18n.t("integrations.done")

    assert_text "Dashboard"
    assert_no_selector "code", text: /mg_pat_/
    token = @user.access_tokens.sole

    assert_includes token.scopes, "organizations:create"
    assert_axe_clean
    find("button[role=switch]").click
    within("dialog[open]") { click_on I18n.t("shared.actions.confirm_action") }

    assert_text I18n.t("integrations.tokens.statuses.revoked")
    assert_predicate token.reload, :revoked_at?
    travel_to((ApiCredential::LIFETIME + 1.day).ago) { @user.access_tokens.create!(name: "Old", scopes: %w[projects:read]) }
    visit user_access_tokens_path

    assert_text I18n.t("integrations.tokens.statuses.expired")
    assert_axe_clean
  end

  test "an organization administrator sees the organization token card on the settings page" do
    visit edit_organization_path(organizations(:one))

    assert_text I18n.t("integrations.tokens.organization_title")
  end
end
