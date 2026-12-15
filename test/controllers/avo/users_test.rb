# frozen_string_literal: true

require "test_helper"

class Avo::UsersTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as_admin users(:one)
  end

  test "ban action bans the user and returns to the page it was run from" do
    target = users(:two)
    user_url = "http://www.example.com/admin/avo/resources/users/#{target.to_param}"

    post "/admin/avo/resources/users/#{target.id}/actions",
         params: {
           action_id: Avo::Actions::BanUser.to_param,
           fields: { avo_resource_ids: target.id.to_s }
         },
         headers: { Accept: "text/vnd.turbo-stream.html", Referer: user_url }

    assert_response :success
    assert_predicate target.reload, :banned?
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_includes response.body, %(url="#{user_url}")
  end

  test "an administrator sees the campaign a user came from" do
    users(:two).update!(campaign_attribution: { utm_source: "newsletter", utm_campaign: "launch" })

    get "/admin/avo/resources/users/#{users(:two).to_param}"

    assert_response :success
    assert_includes response.body, "source: newsletter · campaign: launch"
  end

  test "search ignores case and surrounding spaces" do
    target = users(:two)

    get "/admin/avo/resources/users", params: { q: "  #{target.email.upcase}  " }

    assert_response :success
    assert_includes response.body, target.email
  end
end
