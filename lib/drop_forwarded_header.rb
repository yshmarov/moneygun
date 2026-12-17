# frozen_string_literal: true

# kamal-proxy sets X-Forwarded-For from the TCP peer (or, behind a trusted
# proxy such as Cloudflare, from the proxy) and strips Forwarded, but passes
# Client-Ip through untouched, so that one always comes from the client.
# RemoteIp would trust it, or raise IpSpoofAttackError when it disagrees with
# X-Forwarded-For. Forwarded is dropped too, so this doesn't rest on the proxy.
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
