# frozen_string_literal: true

require "test_helper"

class AvatarHelperTest < ActionView::TestCase
  test "avatar_src proxies rather than redirecting to the object store" do
    assert_match %r{\A/rails/active_storage/representations/proxy/},
                 avatar_src(organizations(:one).logo_thumbnail)
  end

  test "avatars reuse the same signed path within five minutes and expire within the configured lifetime" do
    thumbnail = organizations(:one).logo_thumbnail
    travel_to Time.utc(2026, 12, 18, 12, 1)
    path = avatar_src(thumbnail)
    signed_id = Rails.application.routes.recognize_path(path).fetch(:signed_blob_id)

    travel 3.minutes

    assert_equal path, avatar_src(thumbnail)
    assert_equal thumbnail.blob, ActiveStorage::Blob.find_signed(signed_id)

    travel 1.minute

    assert_not_equal path, avatar_src(thumbnail)
    travel ActiveStorage.urls_expire_in - 4.minutes + 1.second

    assert_nil ActiveStorage::Blob.find_signed(signed_id)
  end

  test "renders an image when a source is present" do
    render html: avatar_tag(src: "https://example.com/photo.jpg", alt: "Jane")

    assert_dom "img[src='https://example.com/photo.jpg'][alt='Jane']"
    assert_dom "svg", count: 0
  end

  test "an image loads lazily only when asked to" do
    render html: avatar_tag(src: "https://example.com/photo.jpg", alt: "Jane", loading: "lazy")

    assert_dom "img[loading=lazy]"

    render html: avatar_tag(src: "https://example.com/photo.jpg", alt: "Jane")

    assert_dom "img:not([loading])"
  end

  test "renders an initials fallback without a source" do
    render html: avatar_tag(initials: "JD")

    assert_dom "svg text", text: "JD"
    assert_dom "img", count: 0
  end

  test "the fallback is named or hidden from assistive technology" do
    render html: avatar_tag(alt: "Acme", initials: "AC", variant: :organization)

    assert_dom "svg[role=img][aria-label=Acme]"

    render html: avatar_tag(alt: "", initials: "AC", variant: :organization)

    assert_dom "svg[aria-hidden=true]:not([role])"
  end

  test "organization initials skip tags and legal forms" do
    render html: avatar_tag(initials: "[demo] FitzGerald & partners Ltd", variant: :organization)

    assert_dom "svg text", text: "FP"
  end

  test "person initials use the first and last word" do
    render html: avatar_tag(initials: "Morgan Taylor")

    assert_dom "svg text", text: "MT"

    render html: avatar_tag(initials: "Jean-Luc de la Cruz")

    assert_dom "svg text", text: "JC"
  end

  test "a single word keeps two letters, and symbols are skipped" do
    render html: avatar_tag(initials: "yaro")

    assert_dom "svg text", text: "YA"

    render html: avatar_tag(initials: "[) ?!", variant: :organization)

    assert_dom "svg text", text: "?"
  end
end
