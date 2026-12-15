# frozen_string_literal: true

# The campaign tags of the link that brought someone here, from request
# parameters anyone can write. Only short plain labels pass, and only with a
# source, so no address, URL or other personal data ends up in them by accident.
class CampaignAttribution
  KEYS = %w[utm_source utm_medium utm_campaign utm_content utm_term].freeze
  LABEL = /\A[a-zA-Z0-9][a-zA-Z0-9_. -]{0,99}\z/

  def self.from(parameters)
    return {} unless parameters.respond_to?(:each_pair)

    tags = KEYS.filter_map do |key|
      value = parameters[key]
      [key, value.strip] if value.is_a?(String) && LABEL.match?(value.strip)
    end.to_h
    tags.key?("utm_source") ? tags : {}
  end
end
