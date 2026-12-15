# frozen_string_literal: true

require "test_helper"

class DropForwardedHeaderTest < ActiveSupport::TestCase
  test "a client's Forwarded header neither fails the request nor sets its address" do
    assert_equal "203.0.113.7", remote_ip_for("HTTP_FORWARDED" => "for=6.6.6.6", "HTTP_X_FORWARDED_FOR" => "203.0.113.7")
    assert_equal "203.0.113.7", remote_ip_for("HTTP_FORWARDED" => "for=6.6.6.6", "REMOTE_ADDR" => "203.0.113.7")
  end

  test "a client's Client-Ip header neither fails the request nor sets its address" do
    assert_equal "203.0.113.7", remote_ip_for("HTTP_CLIENT_IP" => "6.6.6.6", "HTTP_X_FORWARDED_FOR" => "203.0.113.7")
    assert_equal "203.0.113.7", remote_ip_for("HTTP_CLIENT_IP" => "6.6.6.6", "REMOTE_ADDR" => "203.0.113.7")
  end

  private

  def remote_ip_for(headers)
    env = Rack::MockRequest.env_for("http://www.example.com/up", { "REMOTE_ADDR" => "172.18.0.2" }.merge(headers))
    Rails.application.call(env)
    ActionDispatch::Request.new(env).remote_ip
  end
end
