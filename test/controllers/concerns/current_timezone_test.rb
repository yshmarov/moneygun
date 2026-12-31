# frozen_string_literal: true

require "test_helper"

class TimezoneProbeController < ApplicationController
  allow_unauthenticated_access

  def show
    render plain: Time.zone.tzinfo.name
  end
end

class CurrentTimezoneTest < ActionDispatch::IntegrationTest
  test "uses timezone from cookie" do
    with_routing do |routes|
      routes.draw { get "timezone_probe", to: "timezone_probe#show" }
      cookies[:timezone] = "America/New_York"

      get "/timezone_probe"

      assert_response :success
      assert_equal "America/New_York", response.body
    end
  end

  test "ignores invalid timezone cookie" do
    with_routing do |routes|
      routes.draw { get "timezone_probe", to: "timezone_probe#show" }
      cookies[:timezone] = "Not/AZone"

      get "/timezone_probe"

      assert_response :success
      assert_equal Time.zone.tzinfo.name, response.body
    end
  end
end
