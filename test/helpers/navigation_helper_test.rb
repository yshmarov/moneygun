# frozen_string_literal: true

require "test_helper"

class NavigationHelperTest < ActionView::TestCase
  test "back_path_with_fallback returns :back for a same-host referer" do
    request.env["HTTP_REFERER"] = "http://test.host/elsewhere"

    assert_equal :back, back_path_with_fallback("/fallback")
  end

  test "back_path_with_fallback returns the fallback for an external referer" do
    request.env["HTTP_REFERER"] = "http://evil.example/elsewhere"

    assert_equal "/fallback", back_path_with_fallback("/fallback")
  end

  test "back_path_with_fallback returns the fallback when referer is missing" do
    assert_equal "/fallback", back_path_with_fallback("/fallback")
  end

  test "back_path_with_fallback returns the fallback for a malformed referer" do
    request.env["HTTP_REFERER"] = "http://exa mple.com/"

    assert_equal "/fallback", back_path_with_fallback("/fallback")
  end
end
