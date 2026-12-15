# frozen_string_literal: true

# Refuses an oversized body on the assistant endpoints, which anyone can reach
# without a token. Rails parses a JSON body for its request log before any
# controller filter runs, so a cap inside the controller comes too late.
class RequestBodyLimit
  def initialize(app)
    @app = app
  end

  def call(env)
    limit = limit_for(env)
    return @app.call(env) unless limit
    # Puma decodes a chunked body and reports its size as CONTENT_LENGTH. A
    # server that passed the encoding through would give no size to check.
    return refuse(411) if env["HTTP_TRANSFER_ENCODING"]
    return refuse(413) if env["CONTENT_LENGTH"].to_i > limit

    @app.call(env)
  end

  private

  # A page on another site reads every other answer of these endpoints, so it reads this one too.
  def refuse(status)
    [status, { "access-control-allow-origin" => "*" }, []]
  end

  # The router matches /mcp/ and //mcp too, so the path is normalised its way.
  def limit_for(env)
    return unless env["REQUEST_METHOD"] == "POST"

    path = ActionDispatch::Journey::Router::Utils.normalize_path(env["PATH_INFO"])
    if path == "/mcp" then Mcp::Server::MAX_REQUEST_BYTES
    elsif path.start_with?("/oauth/") then Oauth::RegistrationsController::MAX_BODY_SIZE
    end
  end
end
