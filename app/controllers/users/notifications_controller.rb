# frozen_string_literal: true

class Users::NotificationsController < ApplicationController
  after_action :mark_as_seen, only: [:index]

  def index
    @pagy, @notifications = pagy(:countless, current_user.notifications.newest_first, limit: 10)
  end

  private

  def mark_as_seen
    unseen_ids = @notifications.reject(&:seen?).map(&:id)
    return if unseen_ids.empty?

    current_user.notifications.where(id: unseen_ids).mark_as_seen

    Turbo::StreamsChannel.broadcast_update_to(
      "notifications_#{current_user.id}",
      targets: ".notification-badge",
      partial: "shared/notification_badge",
      locals: { count: current_user.notifications.unseen.count }
    )
  end
end
