# frozen_string_literal: true

module Translation
  extend ActiveSupport::Concern

  included do
    around_action :set_locale
  end

  private

  def set_locale(&)
    locale = determine_locale
    persist_locale(locale)
    I18n.with_locale(locale, &)
  end

  def determine_locale
    # An unknown ?locale= must not skip the language the person chose before.
    explicit_locale = [params.fetch(:locale, nil), current_user&.locale, cookies[:locale]].find { valid_locale?(it) }

    explicit_locale&.to_sym || locale_from_accept_language || I18n.default_locale
  end

  def locale_from_accept_language
    header = request.env["HTTP_ACCEPT_LANGUAGE"]
    return nil if header.blank?

    # Parse Accept-Language header (e.g., "uk,pl;q=0.9,en;q=0.8")
    # and return the best matching available locale
    locales_with_quality = header.split(",").map do |entry|
      entry = entry.strip
      locale, quality = entry.split(";")
      locale = locale.strip.downcase.tr("-", "_")
      q = quality ? quality.strip.delete_prefix("q=").to_f : 1.0
      [locale, q]
    end

    locales_with_quality.sort_by { |_, q| -q }.each do |locale, _|
      # Try exact match first (e.g., "uk"), then language prefix (e.g., "en_us" -> "en")
      [locale, locale.split("_").first].each do |candidate|
        return candidate.to_sym if valid_locale?(candidate)
      end
    end

    nil
  end

  def valid_locale?(locale)
    locale.is_a?(String) && locale.present? && I18n.available_locales.include?(locale.to_sym)
  end

  # A visitor's browser language is re-read on each request rather than cookied,
  # so it stays in sync with the browser. A signed-in user's is saved once, because
  # mail sent to them outside their own requests has nothing else to go by.
  def persist_locale(locale)
    return if Current.access_token

    explicit_choice = params[:locale].present? || current_user&.locale.present? || cookies[:locale].present?
    cookies[:locale] = { value: locale.to_s, expires: 1.year.from_now, httponly: true, same_site: :lax } if explicit_choice

    return unless user_signed_in? && current_user.locale.to_s != locale.to_s

    current_user.update(locale: locale) if explicit_choice || locale_from_accept_language
  end
end
