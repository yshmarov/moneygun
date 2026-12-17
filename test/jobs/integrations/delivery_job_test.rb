# frozen_string_literal: true

require "test_helper"

class Integrations::DeliveryJobTest < ActiveJob::TestCase
  test "errors during delivery carry the namespace the error store skips" do
    namespace = nil
    WebhookDelivery.expects(:find_by).with { namespace = ActiveSupport::ExecutionContext.to_h[:namespace] }.returns(nil)
    Integrations::DeliveryJob.perform_now(-1)

    assert SolidErrors.ignore_if.call(context: { namespace: })
  end
end
