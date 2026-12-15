# frozen_string_literal: true

class Oauth::Application::PurgeJob < ApplicationJob
  queue_as :default

  def perform
    Oauth::Application.unused.delete_all
  end
end
