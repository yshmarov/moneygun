# frozen_string_literal: true

require "test_helper"

class CampaignAttributionTest < ActiveSupport::TestCase
  test "accepts only bounded campaign labels with a source" do
    assert_equal({ "utm_source" => "newsletter", "utm_campaign" => "Spring launch" },
                 CampaignAttribution.from("utm_source" => " newsletter ", "utm_campaign" => "Spring launch", "email" => "person@example.com"))
    assert_empty CampaignAttribution.from("utm_campaign" => "launch")
    assert_empty CampaignAttribution.from("utm_source" => ["newsletter"])
    assert_empty CampaignAttribution.from([])
    assert_empty CampaignAttribution.from(nil)
    assert_empty CampaignAttribution.from("utm_source" => "x" * 101)
  end

  test "drops URLs, email addresses and control characters" do
    assert_equal({ "utm_source" => "newsletter" },
                 CampaignAttribution.from("utm_source" => "newsletter", "utm_content" => "person@example.com",
                                          "utm_term" => "https://example.com/private", "utm_campaign" => "hello\nworld"))
  end
end
