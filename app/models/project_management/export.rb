# frozen_string_literal: true

# What this module puts in an organization's data export. DataExport::GenerateJob
# writes it, and leaves out any file the virus scan has not cleared.
class ProjectManagement::Export
  def initialize(organization)
    @projects = organization.project_management_projects
  end

  def documents
    { "projects.json" => @projects.with_rich_text_body.map { it.attributes.merge("body" => it.body.to_s) } }
  end

  def each_file
    @projects.with_attached_document.with_attached_attachments.with_attached_cover_image.with_attached_gallery.find_each do |project|
      attachments = [project.document.attachment, project.cover_image.attachment].compact + project.attachments.attachments + project.gallery.attachments
      attachments.each { yield "projects/#{project.id}/files/#{it.id}-#{it.filename.sanitized}", it }
    end
  end
end
