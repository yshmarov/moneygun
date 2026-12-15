# frozen_string_literal: true

require "test_helper"

class UploadSafetyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "a project upload is held pending and scanned once" do
    project = project_management_projects(:one)

    assert_enqueued_with(job: ActiveStorageClamav::ScanJob) do
      project.document.attach(io: file_fixture("avo-logo.png").open, filename: "document.png", content_type: "image/png")
    end
    assert_equal "pending", ActiveStorageClamav.scan_status(project.document.blob.reload)

    assert_no_enqueued_jobs(only: ActiveStorageClamav::ScanJob) { project.update!(name: "Renamed project") }
  end

  test "an uploaded avatar is stored without its EXIF metadata" do
    user = users(:one)
    upload = uploaded_jpeg_with_exif

    user.update!(avatar: upload)
    stored = Vips::Image.new_from_buffer(user.avatar.download, "")

    assert_empty stored.get_fields.grep(/\A(?:exif|iptc|xmp)(?:-|$)/i)
  ensure
    upload&.tempfile&.close!
  end

  test "an upload that cannot be stripped is not saved" do
    user = users(:one)
    upload = uploaded_jpeg_with_exif
    ActiveStorageMetadataStripper.stubs(:strip!).raises(ActiveStorageMetadataStripper::Error, "processor failed")

    assert_not user.update(avatar: upload)
    assert_includes user.errors[:base], I18n.t("errors.messages.metadata_stripping_failed")
    assert_not user.reload.avatar.attached?
  ensure
    upload&.tempfile&.close!
  end

  private

  def uploaded_jpeg_with_exif
    image = Vips::Image.black(20, 20).copy
    image.set_type(GObject::GSTR_TYPE, "exif-ifd0-Artist", "Synthetic QA")
    tempfile = Tempfile.new(["avatar", ".jpg"])
    tempfile.binmode
    tempfile.write(image.jpegsave_buffer)
    tempfile.rewind
    ActionDispatch::Http::UploadedFile.new(tempfile: tempfile, filename: "avatar.jpg", type: "image/jpeg")
  end
end
