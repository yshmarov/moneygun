# frozen_string_literal: true

module AgreementsHelper
  DOCUMENT_KEYS = {
    "Terms of Service" => :terms_of_service,
    "Privacy Notice" => :privacy_notice,
    "Data Processing Agreement" => :data_processing_agreement
  }.freeze

  def linked_agreement_statement(version)
    links = version.documents.to_h do |document|
      key = DOCUMENT_KEYS.fetch(document.fetch("title"))
      title = t("agreements.documents.#{key}")
      [:"#{key}_link", link_to(title, document.fetch("url"), target: "_blank", rel: "noopener noreferrer", class: "link")]
    end

    t("agreements.acceptances.#{version.agreement_key}.statement_html", **links)
  end

  def plain_agreement_statement(version)
    strip_tags(linked_agreement_statement(version)).squish
  end

  # Who the banner speaks to, or nil when nothing newer is waiting.
  def terms_update_banner
    return :user if current_user&.agreement_update_pending?("user_terms")
    return unless Current.organization&.agreement_update_pending?("organization_dpa")

    Current.organization.owner?(current_user) ? :organization_owner : :organization_member
  end

  def terms_update_banner_title(kind)
    kind == :user ? t("shared.terms_update_banner.title") : t("shared.terms_update_banner.organization_title")
  end

  def terms_update_path(kind)
    case kind
    when :user then user_terms_agreement_path
    when :organization_owner then organization_dpa_agreement_path(Current.organization)
    end
  end
end
