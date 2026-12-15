# frozen_string_literal: true

require "test_helper"

class Avo::AccessTokensTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin users(:one)
    @personal = users(:one).access_tokens.create!(name: "Personal key", scopes: %w[projects:read])
    @organization_token = organizations(:one).access_tokens.create!(name: "Organization key", scopes: %w[projects:read])
  end

  test "index" do
    get "/admin/avo/resources/user_access_tokens"

    assert_response :success
    get "/admin/avo/resources/organization_access_tokens"

    assert_response :success
  end

  test "show never exposes the secret or its digest" do
    [["user_access_tokens", @personal], ["organization_access_tokens", @organization_token]].each do |resource, token|
      get "/admin/avo/resources/#{resource}/#{token.id}"

      assert_response :success
      assert_no_match token.token_digest, response.body
      assert_no_match token.token, response.body
    end
  end

  test "tokens are read-only" do
    assert_no_changes -> { @personal.reload.name } do
      patch "/admin/avo/resources/user_access_tokens/#{@personal.id}", params: { user_access_token: { name: "Changed" } }
    end
  end
end
