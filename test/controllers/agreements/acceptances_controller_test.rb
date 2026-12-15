# frozen_string_literal: true

require "test_helper"

class Agreements::AcceptancesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @organization = organizations(:one)
    @user_terms = agreements_versions(:user_terms)
    @organization_dpa = agreements_versions(:organization_dpa)
    sign_in @user
  end

  test "personal acceptance stores server-derived evidence" do
    remove_acceptance(@user_terms, @user)

    assert_difference -> { Agreements::Acceptance.count }, 1 do
      post accept_user_terms_agreement_url, params: {
        acceptance: {
          agreement_version_id: @user_terms.id,
          confirmed: "1",
          actor_key: users(:two).to_global_id.to_s,
          acceptance_statement: "Forged"
        }
      }
    end

    acceptance = @user_terms.acceptances.find_by!(subject_key: @user.to_global_id.to_s)
    assert_equal @user.to_global_id.to_s, acceptance.actor_key
    assert_equal "self", acceptance.authority
    assert_equal @user_terms.acceptance_statement, acceptance.acceptance_statement
  end

  test "updated terms keep the marketing choice made earlier" do
    @user.update!(marketing_consent: true)
    consented_at = @user.reload.marketing_consent_at
    newer = Agreements::Version.create!(agreement_key: "user_terms", version: "newer", acceptance_statement: "Newer",
                                        documents: @user_terms.documents, created_at: 1.minute.from_now)

    travel_to 2.minutes.from_now do
      get user_terms_agreement_url
      assert_response :success
      assert_select "input[type=checkbox][name='acceptance[marketing_consent]']", count: 0
    end

    travel_to 2.minutes.from_now do
      post accept_user_terms_agreement_url, params: acceptance_params(newer)
    end

    assert_predicate @user.reload, :marketing_consent?
    assert_equal consented_at, @user.marketing_consent_at
  end

  test "the first acceptance offers the marketing checkbox and records its answer" do
    remove_acceptance(@user_terms, @user)

    get user_terms_agreement_url
    assert_response :success
    assert_select "input[type=checkbox][name='acceptance[marketing_consent]']"

    post accept_user_terms_agreement_url, params: { acceptance: { agreement_version_id: @user_terms.id, confirmed: "1", marketing_consent: "1" } }

    assert_predicate @user.reload, :marketing_consent?
  end

  test "a stale version records nothing" do
    remove_acceptance(@user_terms, @user)
    stale = Agreements::Version.create!(agreement_key: "user_terms", version: "old", acceptance_statement: "Old", documents: @user_terms.documents, created_at: 1.year.ago)

    assert_no_difference -> { Agreements::Acceptance.count } do
      post accept_user_terms_agreement_url, params: acceptance_params(stale)
    end
    assert_response :unprocessable_content
  end

  test "only the owner can accept the organization agreement" do
    remove_acceptance(@organization_dpa, @organization)
    non_owner = users(:two)
    @organization.memberships.create!(user: non_owner, role: "admin")
    sign_in non_owner

    assert_no_difference -> { Agreements::Acceptance.count } do
      post accept_organization_dpa_agreement_url(@organization), params: acceptance_params(@organization_dpa)
    end
    assert_response :forbidden
  end

  test "someone who never accepted the terms is sent to accept them" do
    remove_acceptance(@user_terms, @user)

    get organization_path(@organization)

    assert_redirected_to user_terms_agreement_path
  end

  test "organization access requires its first DPA acceptance" do
    remove_acceptance(@organization_dpa, @organization)

    get organization_path(@organization)

    assert_redirected_to organization_dpa_agreement_path(@organization)
  end

  test "nothing is shown while the accepted version is the current one" do
    get organization_path(@organization)

    assert_response :success
    assert_select "[role=note]", text: /#{Regexp.escape(I18n.t('shared.terms_update_banner.cta'))}/, count: 0
  end

  test "a newer version of the terms is offered without blocking, until it is accepted" do
    newer = publish_newer(@user_terms)

    get organization_path(@organization)

    assert_response :success
    assert_select "[role=note] a[href=?]", user_terms_agreement_path, text: I18n.t("shared.terms_update_banner.cta")

    post accept_user_terms_agreement_url, params: acceptance_params(newer)
    get organization_path(@organization)

    assert_select "[role=note] a[href=?]", user_terms_agreement_path, count: 0
    assert_equal 2, Agreements::Acceptance.where(subject_key: @user.to_global_id.to_s).count
  end

  test "the owner is offered a newer organization agreement without being blocked" do
    publish_newer(@organization_dpa)

    get organization_path(@organization)

    assert_response :success
    assert_select "[role=note] a[href=?]", organization_dpa_agreement_path(@organization), text: I18n.t("shared.terms_update_banner.cta")
  end

  test "members keep working and are told the owner has to accept" do
    publish_newer(@organization_dpa)
    member = users(:two)
    @organization.memberships.create!(user: member, role: "admin")
    sign_in member

    get organization_path(@organization)

    assert_response :success
    assert_select "[role=note]", text: /#{Regexp.escape(I18n.t('shared.terms_update_banner.organization_member'))}/
    assert_select "[role=note] a", count: 0
  end

  test "personal and organization tokens keep working under the version accepted before" do
    publish_newer(@user_terms)
    publish_newer(@organization_dpa)
    personal = @user.access_tokens.create!(name: "Personal", scopes: %w[projects:read])
    shared = @organization.access_tokens.create!(name: "Shared", scopes: %w[projects:read])
    sign_out @user

    [personal, shared].each do |token|
      get organization_memberships_path(@organization, format: :json), headers: { "Authorization" => "Bearer #{token.token}" }

      assert_response :success
    end
    assert Integrations.ready?(@organization)
  end

  private

  def publish_newer(version)
    Agreements::Version.create!(version.attributes.slice("agreement_key", "acceptance_statement", "documents").merge(version: "newer"))
  end

  def acceptance_params(version)
    { acceptance: { agreement_version_id: version.id, confirmed: "1" } }
  end

  def remove_acceptance(version, subject)
    Agreements::Acceptance.where(agreement_version: version, subject_key: subject.to_global_id.to_s).delete_all
  end
end
