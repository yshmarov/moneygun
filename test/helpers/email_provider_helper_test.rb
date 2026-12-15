# frozen_string_literal: true

require "test_helper"

class EmailProviderHelperTest < ActionView::TestCase
  test "recognizes common inbox providers regardless of case and spacing" do
    assert_equal "Gmail", email_provider(" Person@GMAIL.com ")[:name]
    assert_equal "Proton Mail", email_provider("a@pm.me")[:name]
  end

  test "offers nothing for a company domain or a blank address" do
    assert_nil email_provider("person@company.example")
    assert_nil email_provider("")
    assert_nil email_provider(nil)
  end

  test "only links to https inbox pages" do
    assert_match(%r{\Ahttps://}, email_provider("a@gmail.com")[:url])
  end
end
