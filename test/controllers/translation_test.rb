# frozen_string_literal: true

require "test_helper"

class TranslationTest < ActionDispatch::IntegrationTest
  test "the locale cookie is not readable by scripts" do
    get new_session_path(locale: "fr")

    cookie = Array(response.headers["Set-Cookie"]).join("\n").lines.find { it.start_with?("locale=") }

    assert_includes cookie.downcase, "httponly"
    assert_includes cookie.downcase, "samesite=lax"
  end

  test "an unknown language in a link falls back to the signed-in user's saved language" do
    users(:one).update!(locale: "fr")
    sign_in users(:one)

    get user_path(locale: "xx")

    assert_select "html[lang=fr]"
  end

  test "an unknown language in a link falls back to the saved cookie, then the browser" do
    cookies[:locale] = "fr"
    get new_session_path(locale: "xx")
    assert_select "html[lang=fr]"

    cookies.delete(:locale)
    get new_session_path(locale: "xx"), headers: { "Accept-Language" => "fr-CH,fr;q=0.9" }
    assert_select "html[lang=fr]"
  end

  test "a malformed locale parameter is ignored" do
    get new_session_path, params: { locale: ["fr"] }

    assert_response :success
  end
end
