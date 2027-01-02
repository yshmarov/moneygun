# frozen_string_literal: true

class RunnerAudit
  def self.record!(operator:, reason:, arguments:)
    raise ArgumentError, "Runner operator and reason required" if operator.blank? || reason.blank?

    Console1984::Base.logger.silence do
      Console1984::Session.transaction do
        user = Console1984::User.find_or_create_by!(username: operator)
        session = user.sessions.create!(reason: reason.squish.truncate(255), runner: true)
        session.commands.create!(statements: arguments.one? ? arguments.first : arguments.inspect)
      end
    end
  end
end
