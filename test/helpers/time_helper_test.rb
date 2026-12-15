# frozen_string_literal: true

require "test_helper"

class TimeHelperTest < ActionView::TestCase
  test "the server-rendered time follows the page language" do
    time = Time.utc(2026, 11, 11, 22, 48)

    assert_includes local_time_tag(time, format: :short_time), "Nov 11, 10:48 PM"
    I18n.with_locale(:fr) { assert_includes local_time_tag(time, format: :short_time), "11 nov., 22:48" }
  end
end
