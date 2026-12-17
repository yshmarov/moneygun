# frozen_string_literal: true

require "uri"

# Laravel Cloud injects its own names for two settings that Kamal deploys pass
# as HOST and BUCKET_NAME: the environment's address as APP_URL, and the
# attached bucket as AWS_BUCKET. Fill ours from theirs, so a Cloud environment,
# including a preview with its own address, needs neither copied by hand. A
# value that is already set always wins.
module LaravelCloudEnvironment
  def self.apply!(environment = ENV)
    environment["HOST"] = URI.parse(environment["APP_URL"]).host if environment["HOST"].blank? && environment["APP_URL"].present?

    environment["BUCKET_NAME"] = environment["AWS_BUCKET"] if environment["BUCKET_NAME"].blank? && environment["AWS_BUCKET"].present?
  end
end
