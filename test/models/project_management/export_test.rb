# frozen_string_literal: true

require "test_helper"

class ProjectManagement::ExportTest < ActiveSupport::TestCase
  setup do
    @organization = organizations(:one)
    @project = project_management_projects(:one)
    @project.update!(body: "Plan of record")
    @project.document.attach(io: StringIO.new("%PDF-1.4 plan"), filename: "plan.pdf", content_type: "application/pdf")
  end

  test "an organization's export holds its projects, their text and their files" do
    stub_scan("clean")

    export do |zip|
      projects = JSON.parse(zip.read("projects.json"))

      assert_equal [@project.id], projects.pluck("id")
      assert_includes projects.sole["body"], "Plan of record"
      assert_equal "%PDF-1.4 plan", zip.read("projects/#{@project.id}/files/#{@project.document.attachment.id}-plan.pdf")
    end
  end

  test "a file the virus scan has not cleared stays out" do
    stub_scan("pending")

    export { |zip| assert_empty zip.entries.map(&:name).grep(%r{\Aprojects/}) }
  end

  test "switching the module off does not take the projects out of the export" do
    Flipper.enable(:project_management_disabled)

    export { |zip| assert_equal [@project.id], JSON.parse(zip.read("projects.json")).pluck("id") }
  end

  private

  def stub_scan(status) = ActiveStorageClamav.stubs(:scan_status).returns(status)

  def export(&)
    export = DataExport.create!(organization: @organization, membership: memberships(:one))
    DataExport::GenerateJob.perform_now(export)
    Zip::File.open_buffer(export.reload.file.download, &)
  end
end
