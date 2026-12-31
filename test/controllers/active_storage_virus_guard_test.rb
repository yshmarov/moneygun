# frozen_string_literal: true

require "test_helper"

class ActiveStorageVirusGuardTest < ActionDispatch::IntegrationTest
  setup do
    users(:one).avatar.attach(io: file_fixture("avo-logo.png").open, filename: "test.png", content_type: "image/png")
    @blob = users(:one).avatar.blob
  end

  test "blocks pending files and serves clean files" do
    @blob.update!(metadata: @blob.metadata.merge("virus_scan_status" => "pending"))
    get rails_blob_path(@blob, disposition: "attachment")
    assert_response :forbidden

    @blob.update!(metadata: @blob.metadata.merge("virus_scan_status" => "clean"))
    get rails_blob_path(@blob, disposition: "attachment")
    assert_response :redirect
  end

  test "blocks images flagged as unsafe" do
    @blob.update!(metadata: @blob.metadata.merge("virus_scan_status" => "clean", "safe" => false))
    get rails_blob_path(@blob, disposition: "attachment")
    assert_response :forbidden
  end

  test "generates no thumbnail of a pending or unsafe file" do
    [{ "virus_scan_status" => "pending" }, { "virus_scan_status" => "clean", "safe" => false }].each do |state|
      @blob.update!(metadata: @blob.metadata.merge(state))

      assert_no_difference -> { ActiveStorage::VariantRecord.count } do
        get variant_path(@blob)
      end
      assert_response :forbidden
    end
  end

  test "generates no thumbnail for a viewer without access" do
    orphan = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avo-logo.png").open, filename: "test.png", content_type: "image/png")

    assert_no_difference -> { ActiveStorage::VariantRecord.count } do
      get variant_path(orphan)
    end
    assert_response :forbidden
  end

  test "generates a thumbnail of a file it serves" do
    @blob.update!(metadata: @blob.metadata.merge("virus_scan_status" => "clean"))

    assert_difference -> { ActiveStorage::VariantRecord.count }, 1 do
      get variant_path(@blob)
    end
    assert_response :redirect
  end

  private

  def variant_path(blob)
    rails_blob_representation_path(blob.signed_id, blob.variant(resize_to_limit: [37, 37]).variation.key, blob.filename)
  end
end
