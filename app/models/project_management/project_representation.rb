# frozen_string_literal: true

# Scalar project fields only. Files, attachments and rich text stay out, and so
# does anything that is a secret (secret_token) or personal contact data.
module ProjectManagement::ProjectRepresentation
  # urls: the controller in a request (so links carry the caller's host and protocol), the
  # route helpers anywhere else. nil leaves the links out, as in an event snapshot, so a
  # background job, seed or console session never needs a host.
  def self.call(project, urls: Rails.application.routes.url_helpers)
    fields(project).merge(urls ? { url: urls.organization_project_management_project_url(project.organization, project, format: :json), web_url: urls.organization_project_management_project_url(project.organization, project) } : {})
  end

  # What a webhook event carries about a project: the API fields without links.
  def self.snapshot(project) = call(project, urls: nil)

  def self.fields(project)
    {
      id: project.to_param,
      organization_id: project.organization.to_param,
      name: project.name,
      description: project.description,
      status: project.status,
      priority: project.priority,
      category: project.category,
      is_active: project.is_active,
      start_date: project.start_date&.iso8601,
      due_date: project.due_date&.iso8601,
      completion_percentage: project.completion_percentage,
      tags: project.tags,
      created_at: project.created_at.utc.iso8601,
      updated_at: project.updated_at.utc.iso8601
    }
  end
end
