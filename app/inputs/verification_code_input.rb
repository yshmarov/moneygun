# frozen_string_literal: true

class VerificationCodeInput < SimpleForm::Inputs::Base
  FORMATS = {
    numeric: { inputmode: "numeric", pattern: "[0-9]*", maxlength: 6 },
    authenticator: { inputmode: "text", maxlength: 8 }
  }.freeze

  DEFAULT_HTML_OPTIONS = {
    autocorrect: "off",
    autocapitalize: "off",
    spellcheck: "false",
    autocomplete: "one-time-code",
    placeholder: "••••••"
  }.freeze

  def input(wrapper_options = nil)
    format_options = FORMATS.fetch(options.fetch(:format).to_sym)
    caller_options = merge_wrapper_options(input_html_options, wrapper_options)
    html_options = DEFAULT_HTML_OPTIONS.merge(format_options).merge(caller_options)
    html_options[:class] = template.class_names("min-w-0 text-center text-xl sm:text-2xl tracking-widest", caller_options[:class])
    html_options[:data] = { "1p-ignore": true }.merge(caller_options[:data] || {})

    @builder.text_field(attribute_name, html_options)
  end
end
