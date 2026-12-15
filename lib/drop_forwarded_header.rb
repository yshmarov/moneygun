# frozen_string_literal: true

# kamal-proxy sets X-Forwarded-For from the TCP peer (or, behind a trusted
# proxy such as Cloudflare, from the proxy) and passes Forwarded and Client-Ip
# through untouched, so those two always come from the client. RemoteIp would
# trust them, or raise IpSpoofAttackError when they disagree with
# X-Forwarded-For.
class DropForwardedHeader
  def initialize(app)
    @app = app
  end

  def call(env)
    env.delete("HTTP_FORWARDED")
    env.delete("HTTP_CLIENT_IP")
    @app.call(env)
  end
end
