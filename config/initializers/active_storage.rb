# frozen_string_literal: true

require_relative "../../lib/rails_ext/active_storage_direct_upload_expiry"

Rails.application.config.active_storage.variant_processor = :vips
Rails.application.config.active_storage.resolve_model_to_route = :rails_storage_redirect_without_filename
Rails.application.config.active_storage.urls_expire_in = 1.hour

Rails.application.config.active_storage.web_image_content_types = %w[
  image/png
  image/jpeg
  image/gif
  image/webp
  image/avif
]

Rails.application.config.active_storage.variable_content_types = %w[
  image/png
  image/jpeg
  image/gif
  image/webp
  image/avif
]

Rails.application.config.after_initialize do
  Rails.application.config.active_storage.analyzers.prepend(ActiveStorageMetadataStripper::ImageAnalyzer)
end

ActionDispatch::ExceptionWrapper.rescue_responses["ActiveStorage::FileNotFoundError"] = :not_found
