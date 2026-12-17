# frozen_string_literal: true

require "uri"

# Laravel Cloud injects its own names for settings that Kamal deploys pass as
# HOST, BUCKET_NAME and APP_REVISION: the environment's address as APP_URL, the
# attached bucket as AWS_BUCKET, and the deployed commit as
# LARAVEL_CLOUD_COMMIT_SHA. Fill ours from theirs, so a Cloud environment,
# including a preview with its own address, needs none copied by hand. A value
# that is already set always wins.
module LaravelCloudEnvironment
  def self.apply!(environment = ENV)
    environment["HOST"] = URI.parse(environment["APP_URL"]).host if environment["HOST"].blank? && environment["APP_URL"].present?

    environment["BUCKET_NAME"] = environment["AWS_BUCKET"] if environment["BUCKET_NAME"].blank? && environment["AWS_BUCKET"].present?

    environment["APP_REVISION"] = environment["LARAVEL_CLOUD_COMMIT_SHA"] if environment["APP_REVISION"].blank? && environment["LARAVEL_CLOUD_COMMIT_SHA"].present?
  end
end
