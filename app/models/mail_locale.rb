# frozen_string_literal: true

# The language a reader most likely reads: the one they chose, the one they
# asked in, or the default. Never the sender's.
module MailLocale
  module_function

  def resolve(saved: nil, requested_in: nil)
    [saved, requested_in].filter_map { it.presence&.to_sym }.find { it.in?(I18n.available_locales) } || I18n.default_locale
  end
end
