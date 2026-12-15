# frozen_string_literal: true

# Connects form inputs to their error and hint via aria-describedby.
#
# Usage in SimpleForm wrappers:
#   b.use :aria_describedby   # before :input
#   b.use :input
#   b.use :accessible_error
#   b.use :hint, wrap_with: { tag: "div", ... }
#
# SimpleForm renders components in wrapper order, so :aria_describedby must
# come before :input: an attribute set after the input has rendered never
# reaches it.
module Components
  module AriaDescribedbyComponent
    def aria_describedby(_wrapper_options = nil)
      ids = []
      ids << accessible_error_id if has_errors?

      if has_hint?
        options[:hint_html] = { id: accessible_hint_id }.merge(options[:hint_html] || {})
        ids << options[:hint_html][:id]
      end

      input_html_options[:"aria-describedby"] = [input_html_options[:"aria-describedby"], *ids].compact.join(" ") if ids.any?

      nil
    end

    def accessible_error(_wrapper_options = nil)
      return nil unless has_errors?

      error_text = errors.send(SimpleForm.error_method)

      template.content_tag(
        :p,
        error_text,
        class: "mt-2 text-sm text-error",
        role: "alert",
        id: accessible_error_id
      )
    end

    private

    def accessible_error_id
      accessible_id(:error)
    end

    def accessible_hint_id
      accessible_id(:hint)
    end

    def accessible_id(suffix)
      "#{object_name}_#{attribute_name}_#{suffix}".gsub(/[\[\]]/, "_").squeeze("_")
    end
  end
end

SimpleForm.include_component(Components::AriaDescribedbyComponent)
