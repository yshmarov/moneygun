# frozen_string_literal: true

# An outside monitor calls /health every few minutes and raises the alarm when
# the application is down. If the monitor itself stops, nothing looks wrong, so
# the application watches it in turn. Quiet until the monitor has called once.
class UptimeMonitorWatchJob < ApplicationJob
  SEEN_KEY = "uptime-monitor:seen-at"
  ALERTED_KEY = "uptime-monitor:alerted-for"
  SILENCE = 15.minutes

  def self.seen!
    Rails.cache.write(SEEN_KEY, Time.current)
  end

  def perform
    seen_at = Rails.cache.read(SEEN_KEY) or return
    alerted_for = Rails.cache.read(ALERTED_KEY)

    if seen_at < SILENCE.ago
      return if alerted_for == seen_at

      OperatorAlert.monitor_silent(since: seen_at)
      Rails.cache.write(ALERTED_KEY, seen_at)
    elsif alerted_for
      OperatorAlert.monitor_resumed(silent_since: alerted_for, resumed_at: seen_at)
      Rails.cache.delete(ALERTED_KEY)
    end
  end
end
