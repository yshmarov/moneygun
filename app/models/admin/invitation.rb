# frozen_string_literal: true

# Avo names records by to_param in panel URLs and in what the admin MCP returns. Invitation's is
# the acceptance token, so the admin panel reads invitations through this class instead.
class Admin::Invitation < Invitation
  def to_param = id&.to_s
end
