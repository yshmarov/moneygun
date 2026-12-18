# frozen_string_literal: true

require "zip"

class DataExport::GenerateJob < ApplicationJob
  # One per mini-app. Each answers documents (name => data) and each_file, which
  # yields a path inside the archive and the attachment to put there.
  MINI_APPS = [ProjectManagement::Export].freeze

  discard_on ActiveRecord::RecordNotFound

  def perform(data_export)
    return if data_export.completed?

    Tempfile.create(["data_export", ".zip"]) do |tempfile|
      tempfile.binmode
      build_zip(tempfile.path, data_export.organization)
      tempfile.rewind
      data_export.complete!(tempfile)
    end
  rescue StandardError
    data_export.failed! if data_export.persisted?
    raise
  end

  private

  def build_zip(path, organization)
    mini_apps = MINI_APPS.map { it.new(organization) }
    Zip::OutputStream.open(path) do |zip|
      write_json(zip, "organization.json", organization.attributes)
      write_json(zip, "memberships.json", memberships_data(organization))
      mini_apps.each { |mini_app| mini_app.documents.each { |name, data| write_json(zip, name, data) } }
      write_json(zip, "api_tokens.json", api_tokens_data(organization))
      write_json(zip, "webhooks.json", webhooks_data(organization))
      mini_apps.each { |mini_app| write_files(zip, mini_app) }
    end
  end

  def write_json(zip, name, data)
    zip.put_next_entry(name)
    zip.write(JSON.pretty_generate(data))
  end

  def memberships_data(organization)
    organization.memberships.includes(:user).map do |membership|
      membership.attributes.merge("email" => membership.user.display_email, "name" => membership.display_name)
    end
  end

  # Organization tokens are the organization's data. Never the digest, and never a
  # personal token: those belong to the person, not to any one organization.
  def api_tokens_data(organization)
    organization.access_tokens.order(:id).map do |token|
      token.as_json(only: %w[id name scopes token_last_four expires_at revoked_at last_used_at last_successful_at last_refused_at created_at]).merge("id" => token.to_param)
    end
  end

  # The configuration only. Never the signing secret, and only the destination's host:
  # a webhook URL's path often carries the receiver's own key. Events and deliveries
  # hold project snapshots already exported above, so they are not repeated.
  def webhooks_data(organization)
    organization.webhook_endpoints.order(:id).map do |endpoint|
      endpoint.as_json(only: %w[name enabled events failure_started_at created_at updated_at]).merge("id" => endpoint.to_param, "host" => URI.parse(endpoint.url.to_s).host)
    end
  end

  # Only files the application would serve leave it: with scanning on, those
  # the virus scan cleared.
  def write_files(zip, mini_app)
    mini_app.each_file do |name, attachment|
      next unless ActiveStorageClamav.servable?(attachment.blob)

      zip.put_next_entry(name)
      attachment.blob.download { |chunk| zip.write(chunk) }
    end
  end
end
