# frozen_string_literal: true

require "test_helper"

class Users::ReferralsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    sign_in @user
  end

  test "get #index" do
    assert_difference "Refer::ReferralCode.count" do
      get user_referrals_url
      assert_response :success
    end

    assert_no_difference "Refer::ReferralCode.count" do
      get user_referrals_url
      assert_response :success
    end
  end

  test "the QR code shows the same referral link as the page" do
    get qr_code_user_referrals_url

    assert_response :success
    assert_select "svg"
    assert_match "#{Refer.param_name}=#{@user.referral_codes.sole.code}", response.body
  end
end
