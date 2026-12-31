# frozen_string_literal: true

# Drawn after the admin route gate, which answers 404 to everyone it refuses. AI clients send
# an admin to Avo's MCP consent page, so a signed-out one is asked to sign in instead.
class Admin::McpSignInsController < ApplicationController
  def show
    head :not_found
  end
end
