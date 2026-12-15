# frozen_string_literal: true

class Integrations::DispatchJob < ApplicationJob
  def perform(event_id)
    IntegrationEvent.find_by(id: event_id)&.dispatch!
  end
end
