# frozen_string_literal: true

require "test_helper"

class UploadScanningTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  teardown { UploadScanning.enabled = true }

  test "scanning is on unless CLAMAV_ENABLED says false" do
    assert UploadScanning.enabled_in?({})
    assert UploadScanning.enabled_in?("CLAMAV_ENABLED" => "")
    assert UploadScanning.enabled_in?("CLAMAV_ENABLED" => "true")
    assert_not UploadScanning.enabled_in?("CLAMAV_ENABLED" => "false")
    assert_not UploadScanning.enabled_in?("CLAMAV_ENABLED" => "0")
  end

  test "with scanning off an upload is neither queued nor held back" do
    UploadScanning.enabled = false
    project = project_management_projects(:one)

    assert_no_enqueued_jobs(only: ActiveStorageClamav::ScanJob) do
      project.document.attach(io: file_fixture("avo-logo.png").open, filename: "document.png", content_type: "image/png")
    end
    blob = project.document.blob.reload

    assert_nil ActiveStorageClamav.scan_status(blob)
    assert ActiveStorageClamav.servable?(blob)
  end

  test "turning scanning off releases an upload that was still pending" do
    project = project_management_projects(:one)
    project.document.attach(io: file_fixture("avo-logo.png").open, filename: "document.png", content_type: "image/png")
    blob = project.document.blob.reload

    assert_not ActiveStorageClamav.servable?(blob)
    UploadScanning.enabled = false
    assert ActiveStorageClamav.servable?(blob)
  end
end
