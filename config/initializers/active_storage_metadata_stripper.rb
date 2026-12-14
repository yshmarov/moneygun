# frozen_string_literal: true

ActiveStorageMetadataStripper.command_timeout = ENV.fetch("FILE_METADATA_STRIPPER_TIMEOUT", 30).to_i

Rails.application.config.to_prepare do
  ActiveStorageAuthorization.serving_controllers.each { it.include(ActiveStorageMetadataStripper::OversizedImageGuard) }
end
