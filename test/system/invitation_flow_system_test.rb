# frozen_string_literal: true

require "application_system_test_case"

class InvitationFlowSystemTest < ApplicationSystemTestCase
  test "an admin invites a teammate from the roster" do
    organization = organizations(:one)
    sign_in users(:one)
    visit organization_memberships_path(organization)

    click_on I18n.t("organizations.invitations.new.title")
    fill_in Invitation.human_attribute_name(:email), with: "newteammate@example.com"
    click_on I18n.t("organizations.invitations.new.submit")

    assert_current_path(/tab=pending/)
    assert_text "newteammate@example.com"
    assert organization.invitations.exists?(email: "newteammate@example.com")
  end

  test "closing a validation error returns keyboard focus to the invitation trigger" do
    user = users(:one)
    organization = organizations(:one)
    sign_in user
    visit organization_memberships_path(organization)
    trigger = "a[href='#{new_organization_invitation_path(organization)}']"

    %w[linear-light linear-dark].each do |theme|
      page.execute_script("document.documentElement.dataset.theme = arguments[0]", theme)
      find(trigger).send_keys(:enter)

      assert_selector "dialog[open]"
      fill_in Invitation.human_attribute_name(:email), with: user.email
      within("dialog") { click_on I18n.t("organizations.invitations.new.submit") }

      assert_selector "dialog[open] [aria-invalid=true]"
      page.driver.browser.execute_async_script("Promise.all(document.querySelector('dialog').getAnimations({subtree: true}).map(a => a.finished.catch(() => {}))).then(arguments[0])")

      assert_axe_clean
      dismiss_confirm(I18n.t("shared.forms.unsaved_changes")) { send_keys :escape }

      assert_selector "dialog[open] [aria-invalid=true]"
      accept_confirm(I18n.t("shared.forms.unsaved_changes")) { send_keys :escape }

      # The frame is cleared on the dialog's close event, a task after focus
      # returns; pressing Enter before then loses the next dialog to it.
      assert_no_selector "#modal dialog", visible: :all
      assert_selector "#{trigger}:focus"
    end
  end

  test "an invited user accepts and joins the organization" do
    invitation = invitations(:pending)
    user = users(:unassociated)
    sign_in user
    visit user_invitation_path(invitation)

    click_on I18n.t("users.invitations.show.accept")

    assert_current_path organization_dashboard_path(invitation.organization)
    assert user.reload.memberships.active.exists?(organization: invitation.organization)
  end
end
