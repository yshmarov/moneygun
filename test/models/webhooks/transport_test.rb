# frozen_string_literal: true

require "test_helper"
require "resolv"

class Webhooks::TransportTest < ActiveSupport::TestCase
  # From the Standard Webhooks reference suite. Kept apart from the whsec_
  # prefix so secret scanners do not mistake it for a Stripe webhook secret.
  STANDARD_WEBHOOKS_TEST_KEY = "MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw" # gitleaks:allow

  setup do
    freeze_time
    @endpoint = WebhookEndpoint.new(url: "https://receiver.example/events", secret: "whsec_#{STANDARD_WEBHOOKS_TEST_KEY}")
    @dns = mock
    @dns.stubs(:timeouts=)
    Resolv::DNS.stubs(:new).returns(@dns)
    @dns.stubs(:close)
    @dns.stubs(:getaddresses).with("receiver.example").returns([IPAddr.new("8.8.8.8")])
  end

  test "signs with the Standard Webhooks test vector and does not follow redirects" do
    travel_to Time.zone.at(1_614_265_330)
    body = '{"test": 2432232314}'
    request = stub_request(:post, @endpoint.url).with(body:, headers: {
                                                        "webhook-id" => "msg_p5jXN8AQM9LWM0D4loKWxJek",
                                                        "webhook-timestamp" => "1614265330",
                                                        "webhook-signature" => "v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=",
                                                        "Content-Type" => "application/json",
                                                        "User-Agent" => "Moneygun-Webhooks/1.0"
                                                      }).to_return(status: 302, headers: { "Location" => "http://127.0.0.1/private" }, body: "Never stored")

    assert_equal 302, Webhooks::Transport.new(@endpoint).deliver(body, event_id: "msg_p5jXN8AQM9LWM0D4loKWxJek")
    assert_requested request
  end

  test "generated secrets decode to a 32-byte key" do
    secret = WebhookEndpoint.new.tap(&:valid?).secret

    assert_equal 32, Base64.strict_decode64(secret.delete_prefix("whsec_")).bytesize
  end

  test "a public IP destination does not require a DNS record" do
    @endpoint.url = "https://8.8.8.8/events"
    Resolv::DNS.expects(:new).never
    stub_request(:post, @endpoint.url).to_return(status: 204)

    assert_equal 204, Webhooks::Transport.new(@endpoint).deliver("{}", event_id: "event-id")
  end

  test "rejects internal addresses including mixed public and private DNS responses" do
    @dns.stubs(:getaddresses).returns([IPAddr.new("8.8.8.8"), IPAddr.new("127.0.0.1")])
    assert_raises Webhooks::Transport::UnsafeDestination do
      Webhooks::Transport.new(@endpoint).deliver("{}", event_id: "event-id")
    end
    assert_not_requested :post, @endpoint.url
  end

  test "rejects dangerous URL schemes credentials ports and addresses" do
    %w[http://example.com https://user:pass@example.com https://example.com:8443 https://example.com/#fragment https://127.0.0.1 https://169.254.169.254 https://[::1] https://[::ffff:127.0.0.1]].each do |url|
      assert_raises(Webhooks::Transport::UnsafeDestination, url) { Webhooks::Transport.validate_url!(url) }
    end
    %w[0.0.0.0 10.2.3.4 100.64.0.1 192.168.1.2 224.0.0.1 2001:db8::1 fc00::1 fe80::1].each do |address|
      assert_not Webhooks::Transport.public_address?(address), address
    end
    assert Webhooks::Transport.public_address?("2606:4700:4700::1111")
  end

  # First and last address of every special-use range, and the public addresses
  # either side, so a range that grows, shrinks or goes missing fails here.
  test "special-use ranges are refused exactly to their edges" do
    refused = %w[
      0.0.0.0 0.255.255.255 10.0.0.0 10.255.255.255 100.64.0.0 100.127.255.255 127.0.0.0 127.255.255.255
      169.254.0.0 169.254.255.255 172.16.0.0 172.31.255.255 192.0.0.0 192.0.0.255 192.0.2.0 192.0.2.255
      192.88.99.0 192.88.99.255 192.168.0.0 192.168.255.255 198.18.0.0 198.19.255.255 198.51.100.0 198.51.100.255
      203.0.113.0 203.0.113.255 224.0.0.0 239.255.255.255 240.0.0.0 255.255.255.255
      2001:: 2001:1ff:ffff:ffff:ffff:ffff:ffff:ffff 2001:db8:: 2001:db8:ffff:ffff:ffff:ffff:ffff:ffff
      2002:: 2002:ffff:ffff:ffff:ffff:ffff:ffff:ffff 3fff:: 3fff:fff:ffff:ffff:ffff:ffff:ffff:ffff
      :: ::1 ::ffff:8.8.8.8 64:ff9b::808:808 fc00:: fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff fe80:: ff02::1
      1fff:ffff:ffff:ffff:ffff:ffff:ffff:ffff 4000::
    ]
    public = %w[
      1.0.0.0 9.255.255.255 11.0.0.0 100.63.255.255 100.128.0.0 126.255.255.255 128.0.0.0 169.253.255.255
      169.255.0.0 172.15.255.255 172.32.0.0 191.255.255.255 192.0.1.0 192.0.3.0 192.88.98.255 192.88.100.0
      192.167.255.255 192.169.0.0 198.17.255.255 198.20.0.0 198.51.99.255 198.51.101.0 203.0.112.255 203.0.114.0
      223.255.255.255 2000:: 2001:200:: 2001:db7:ffff:ffff:ffff:ffff:ffff:ffff 2001:db9:: 2003::
      3ffe:ffff:ffff:ffff:ffff:ffff:ffff:ffff 3fff:1000::
    ]

    refused.each { |address| assert_not Webhooks::Transport.public_address?(address), address }
    public.each { |address| assert Webhooks::Transport.public_address?(address), "#{address} is public" }
  end

  test "alternative spellings of internal addresses are refused" do
    %w[https://2130706433 https://0177.0.0.1 https://127.1 https://127.0.0.1. https://[::] https://[fe80::1%25eth0]
       https://receiver.example@127.0.0.1 https:///events https://exa%20mple.com].each do |url|
      assert_raises(Webhooks::Transport::UnsafeDestination, url) { Webhooks::Transport.validate_url!(url) }
    end
    %w[https://receiver.example:443/events https://RECEIVER.example/events?a=1 https://8.8.8.8/events].each do |url|
      assert_kind_of URI::HTTPS, Webhooks::Transport.validate_url!(url), url
    end
  end

  test "a hostname with no DNS answer is refused, so hex IP spellings never reach the system resolver" do
    @endpoint.url = "https://0x7f000001/events"
    @dns.stubs(:getaddresses).with("0x7f000001").returns([])

    assert_raises(Webhooks::Transport::UnsafeDestination) { Webhooks::Transport.new(@endpoint).deliver("{}", event_id: "event-id") }
    assert_not_requested :post, @endpoint.url
  end

  test "IPv6 DNS answers that reach internal networks are refused" do
    %w[fd00::1 64:ff9b::7f00:1 ::ffff:127.0.0.1 2002:7f00:1::].each do |address|
      @dns.stubs(:getaddresses).with("receiver.example").returns([IPAddr.new("8.8.8.8"), IPAddr.new(address)])

      assert_raises(Webhooks::Transport::UnsafeDestination, address) { Webhooks::Transport.new(@endpoint).deliver("{}", event_id: "event-id") }
    end
    assert_not_requested :post, @endpoint.url
  end

  test "connects to the address it checked, so a second DNS answer cannot redirect it" do
    @dns.expects(:getaddresses).with("receiver.example").once.returns([IPAddr.new("8.8.8.8")])
    Net::HTTP.any_instance.expects(:ipaddr=).with("8.8.8.8")
    stub_request(:post, @endpoint.url).to_return(status: 204)

    assert_equal 204, Webhooks::Transport.new(@endpoint).deliver("{}", event_id: "event-id")
  end
end
