# frozen_string_literal: true

require "test_helper"

class LocaleHelperTest < ActionView::TestCase
  test "every offered language is written in its own name" do
    assert_equal "Français", locale_to_name(:fr)
  end

  test "locale_options lists every locale alphabetically by native name" do
    names = locale_options.map(&:first)

    assert_equal I18n.available_locales.size, names.size
    assert_equal names.sort, names
  end
end
