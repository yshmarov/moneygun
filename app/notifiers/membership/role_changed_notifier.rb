# frozen_string_literal: true

# notifies a user when their role in an organization has changed
class Membership::RoleChangedNotifier < ApplicationNotifier
  deliver_by :turbo_stream, class: "DeliveryMethods::TurboStream"

  required_params :organization

  notification_methods do
    def message
      t("notifiers.membership.role_changed_notifier.notification.message",
        organization_name: params[:organization].name,
        role: t("organizations.memberships.roles.#{params[:role]}.label", default: params[:role].to_s.humanize))
    end

    def url
      organization_path(params[:organization])
    end

    def icon
      "svg/arrow-path.svg"
    end
  end
end
