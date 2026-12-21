# frozen_string_literal: true

require "test_helper"

class LaravelCloudEnvironmentTest < ActiveSupport::TestCase
  test "takes the host, bucket and revision from Laravel Cloud's variables" do
    environment = { "APP_URL" => "https://moneygun-production-abc123.laravel.cloud", "AWS_BUCKET" => "fls-123", "LARAVEL_CLOUD_COMMIT_SHA" => "7b2e41a8" }

    LaravelCloudEnvironment.apply!(environment)

    assert_equal "moneygun-production-abc123.laravel.cloud", environment["HOST"]
    assert_equal "fls-123", environment["BUCKET_NAME"]
    assert_equal "7b2e41a8", environment["APP_REVISION"]
  end

  test "keeps values that are already set" do
    environment = { "HOST" => "app.example.com", "APP_URL" => "https://other.laravel.cloud", "BUCKET_NAME" => "ours", "AWS_BUCKET" => "theirs", "APP_REVISION" => "abc", "LARAVEL_CLOUD_COMMIT_SHA" => "def" }

    LaravelCloudEnvironment.apply!(environment)

    assert_equal "app.example.com", environment["HOST"]
    assert_equal "ours", environment["BUCKET_NAME"]
    assert_equal "abc", environment["APP_REVISION"]
  end

  test "sets nothing outside Laravel Cloud" do
    environment = {}

    LaravelCloudEnvironment.apply!(environment)

    assert_empty environment
  end
end
