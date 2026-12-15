# frozen_string_literal: true

# Something that happened in an organization, kept until it has been offered to
# every endpoint that wants it, and for Webhooks::Event::RETENTION after that.
class IntegrationEvent < ApplicationRecord
  include Webhooks::Event

  def organization = owner
end
