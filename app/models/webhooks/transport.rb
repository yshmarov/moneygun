# frozen_string_literal: true

require "net/http"
require "resolv"
require "ipaddr"

class Webhooks::Transport
  class UnsafeDestination < StandardError; end
  class DeliveryError < StandardError; end

  BLOCKED = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4 2001::/23 2001:db8::/32 2002::/16 3fff::/20].map { IPAddr.new(it) }.freeze
  GLOBAL_V6 = IPAddr.new("2000::/3")

  def self.public_address?(address)
    ip = IPAddr.new(address)
    (ip.ipv4? || GLOBAL_V6.include?(ip)) && BLOCKED.none? { it.include?(ip) }
  rescue IPAddr::InvalidAddressError
    false
  end

  def self.validate_url!(url)
    uri = URI.parse(url.to_s)
    raise UnsafeDestination unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.port == 443 && uri.userinfo.nil? && uri.fragment.nil?
    raise UnsafeDestination if uri.hostname.match?(/\A[\d.]+\z|:/) && !public_address?(uri.hostname)
    raise UnsafeDestination unless uri.hostname.match?(/\A[a-zA-Z0-9.:-]+\z/)

    uri
  rescue URI::InvalidURIError
    raise UnsafeDestination
  end

  def initialize(endpoint)
    @endpoint = endpoint
  end

  def deliver(body, event_id:)
    uri = self.class.validate_url!(@endpoint.url)
    addresses = if uri.hostname.match?(/\A[\d.]+\z|:/)
                  [uri.hostname]
                else
                  Resolv::DNS.open do |dns|
                    dns.timeouts = 2
                    dns.getaddresses(uri.hostname).map(&:to_s)
                  end
                end
    raise UnsafeDestination if addresses.empty? || addresses.any? { !self.class.public_address?(it) }

    # Pin the checked address while preserving the hostname for TLS and Host.
    http = Net::HTTP.new(uri.hostname, 443, nil)
    http.ipaddr = addresses.first
    http.use_ssl = true
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER
    http.open_timeout = 5
    http.read_timeout = 5
    http.write_timeout = 5
    http.max_retries = 0
    timestamp = Time.current.to_i
    key = Base64.strict_decode64(@endpoint.secret.delete_prefix("whsec_"))
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{event_id}.#{timestamp}.#{body}"))
    request = Net::HTTP::Post.new(uri.request_uri)
    request["Content-Type"] = "application/json"
    request["User-Agent"] = @endpoint.class.user_agent
    request["webhook-id"] = event_id
    request["webhook-timestamp"] = timestamp.to_s
    request["webhook-signature"] = "v1,#{signature}"
    request.body = body
    Timeout.timeout(15) do
      catch(:response_status) do
        http.start do
          http.request(request) { |response| throw :response_status, response.code.to_i }
        end
      end
    end
  rescue Resolv::ResolvError, Resolv::ResolvTimeout, Net::HTTPBadResponse, Net::ProtocolError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError
    raise DeliveryError
  end
end
