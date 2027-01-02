# frozen_string_literal: true

# Authenticator codes and backup codes differ in length, so each gets its own boxes
# and the page switches between them with a link.
module TwoFactorCodeHelper
  def backup_code_entry? = params[:backup_code].present?

  def two_factor_code_input(form, label:, hint: nil, **)
    if backup_code_entry?
      hidden_field_tag(:backup_code, 1) +
        form.input(:code, as: :verification_code, format: :backup_code, required: true, label: t("shared.two_factor_code.backup_code_label"), **)
    else
      form.input(:code, as: :verification_code, format: :numeric, required: true, label:, hint:, **)
    end
  end

  def two_factor_code_switch_link(path, **)
    if backup_code_entry?
      link_to t("shared.two_factor_code.use_authenticator"), path, **
    else
      link_to t("shared.two_factor_code.use_backup_code"), "#{path}?backup_code=1", **
    end
  end
end
