# frozen_string_literal: true

require "test_helper"

class Integrations::DeliveryJobTest < ActiveJob::TestCase
  test "receiver credentials stay out of HTTP tracing" do
    Appsignal.expects(:set_namespace).with("integration_delivery")
    Integrations::DeliveryJob.perform_now(-1)

    assert_includes Appsignal.config[:ignore_namespaces], "integration_delivery"
  end

  test "errors during delivery carry the namespace the error store skips" do
    namespace = nil
    WebhookDelivery.expects(:find_by).with { namespace = ActiveSupport::ExecutionContext.to_h[:namespace] }.returns(nil)
    Integrations::DeliveryJob.perform_now(-1)

    assert SolidErrors.ignore_if.call(context: { namespace: })
  end
end
