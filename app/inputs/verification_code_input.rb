# frozen_string_literal: true

# daisyUI draws one box per character over a single input; the label lets a click on a box reach it.
class VerificationCodeInput < SimpleForm::Inputs::Base
  # The box size follows the font size, so cap it by the width or enlarged text pushes boxes out of view.
  FORMATS = {
    numeric: { length: MagicLink::CODE_LENGTH, inputmode: "numeric", pattern: "[0-9]", size: "text-[min(1.75rem,10cqi)]" },
    backup_code: { length: User::TwoFactor::BACKUP_CODE_LENGTH, inputmode: "text", pattern: "[0-9a-fA-F]", size: "text-[min(1.75rem,7.5cqi)]" }
  }.freeze

  DEFAULT_HTML_OPTIONS = {
    autocorrect: "off",
    autocapitalize: "off",
    spellcheck: "false",
    autocomplete: "one-time-code"
  }.freeze

  def initialize(...)
    super
    options[:wrapper_html] = { class: "text-center" }.merge(options[:wrapper_html] || {})
  end

  def input(wrapper_options = nil)
    length = format[:length]
    caller_options = merge_wrapper_options(input_html_options, wrapper_options)
    html_options = DEFAULT_HTML_OPTIONS.merge(inputmode: format[:inputmode], pattern: "#{format[:pattern]}{#{length}}", maxlength: length).merge(caller_options)
    html_options[:class] = input_html_options[:class]
    html_options[:data] = { "1p-ignore": true }.merge(caller_options[:data] || {})

    template.tag.div(class: "@container") do
      template.tag.label(class: ["otp flex mx-auto", format[:size]]) do
        template.safe_join(Array.new(length) { template.tag.span } << @builder.text_field(attribute_name, html_options))
      end
    end
  end

  def label_html_options
    super.merge(class: [*super[:class], "w-fit mx-auto"])
  end

  private

  def format = FORMATS.fetch(options.fetch(:format).to_sym)
end
