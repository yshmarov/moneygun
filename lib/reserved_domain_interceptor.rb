# frozen_string_literal: true

# Seeded and demo users carry RFC 2606 / 6761 addresses, which no server
# accepts. Mail to them would bounce and cost the sending domain its reputation.
class ReservedDomainInterceptor
  RESERVED = /(\A|\.)(example\.(com|net|org)|example|test|invalid|localhost)\z/i

  def self.delivering_email(message)
    %i[to cc bcc].each do |field|
      addresses = Array(message.public_send(field))
      kept = addresses.reject { reserved?(it) }
      message.public_send(:"#{field}=", kept.presence) if kept.size < addresses.size
    end
    message.perform_deliveries = false if message.destinations.empty?
  end

  def self.reserved?(address)
    address.to_s.split("@").last.to_s.match?(RESERVED)
  end
end
