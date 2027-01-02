# frozen_string_literal: true

require "test_helper"

class Admin::ConsoleAuditsTest < ActionDispatch::IntegrationTest
  setup do
    console_user = Console1984::User.create!(username: "operator")
    @session = Console1984::Session.create!(user: console_user, reason: "Check a stuck export")
  end

  test "admin reviews a console session and the audit is signed by them" do
    sign_in_as_admin

    get "/console_audits/sessions/#{@session.id}"

    assert_response :success
    assert_match "Check a stuck export", response.body

    post "/console_audits/sessions/#{@session.id}/audits", params: { audit: { status: "approved" } }

    audit = @session.audits.sole

    assert_equal users(:one), audit.auditor
    assert_predicate audit, :approved?
  end

  test "operator input is displayed literally during review" do
    sign_in_as_admin
    @session.update!(reason: "Review <b>export</b>")
    access = @session.sensitive_accesses.create!(justification: "Ticket <i>123</i>")
    @session.commands.create!(statements: "1 + 1", sensitive_access: access)

    get "/console_audits/sessions/#{@session.id}"

    assert_response :success
    assert_includes response.body, "Review &lt;b&gt;export&lt;/b&gt;"
    assert_includes response.body, "Ticket &lt;i&gt;123&lt;/i&gt;"
  end

  test "runner commands are reviewable without claiming console protection" do
    sign_in_as_admin
    RunnerAudit.record!(operator: "Codex", reason: "Check queue", arguments: ["puts 42"])
    session = Console1984::User.find_by!(username: "Codex").sessions.sole

    get "/console_audits"

    assert_select "a[href=?]", "/console_audits/sessions/#{session.id}", text: /Check queue/

    get "/console_audits/sessions/#{session.id}"

    assert_response :success
    assert_select "pre", text: /puts 42/
    assert_includes response.body, I18n.t("audits1984.sessions.executed_code.runner")
    assert_not_includes response.body, I18n.t("audits1984.sessions.executed_code.protected")
  end

  test "admin without two-factor authentication cannot reach the audits" do
    sign_in users(:one)

    get "/console_audits"

    assert_response :not_found
  end

  test "non-admin user cannot reach the audits" do
    sign_in users(:two)

    get "/console_audits"

    assert_response :not_found
  end
end
