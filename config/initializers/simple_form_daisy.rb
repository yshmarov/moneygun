# frozen_string_literal: true

#
# Uncomment this and change the path if necessary to include your own
# components.
# See https://github.com/heartcombo/simple_form#custom-components to know
# more about custom components.
Rails.root.glob("lib/components/**/*.rb").each { |f| require f }
#
# Use this setup block to configure all options available in SimpleForm.
SimpleForm.setup do |config|
  # Not daisyUI's .label: it sets white-space: nowrap, and plenty of field
  # captions are full sentences that have to wrap. text-start because some forms
  # sit inside a text-center wrapper, which a block label would otherwise inherit.
  label_class = "block mb-1 text-sm font-medium text-start"
  # The hint sits between the label and the field, so it is read before typing and
  # no phone keyboard covers it.
  hint_above = { tag: "div", class: "text-base-content/70 text-xs mb-1.5 whitespace-normal wrap-break-word w-full" }
  hint_below = { tag: "div", class: "text-base-content/70 text-xs mt-1 whitespace-normal wrap-break-word w-full" }

  # Wrappers are used by the form builder to generate a complete input. :aria_describedby
  # must come before :input, because an attribute set after the input has rendered
  # never reaches it (lib/components/aria_describedby_component.rb).
  config.wrappers :default, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.use :placeholder
    b.optional :maxlength
    b.optional :minlength
    b.optional :pattern
    b.optional :min_max
    b.optional :readonly

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "input input-md w-full"
    b.use :accessible_error
    b.optional :character_counter
  end

  config.wrappers :textarea, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.use :placeholder
    b.optional :maxlength
    b.optional :minlength
    b.optional :pattern
    b.optional :min_max
    b.optional :readonly

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "textarea textarea-md w-full"
    b.use :accessible_error
    b.optional :character_counter
  end

  config.wrappers :select, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "select w-full"
    b.use :accessible_error
  end

  config.include_default_input_wrapper_class = false
  config.item_wrapper_tag = :div
  config.collection_wrapper_tag = :div
  config.collection_wrapper_class = "flex flex-col gap-2"
  config.item_wrapper_class = "flex items-center gap-2"

  # A group of radios or checkboxes is named by a fieldset legend. Not daisyUI's
  # .fieldset: its grid gap and legend padding stack on the error and hint margins,
  # so a group would space differently from a single field. The outer div keeps the
  # fieldset from being a flex item, which Safari lays out with a stray gap.
  config.wrappers :vertical_radio, tag: "div", class: "min-w-0", error_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly
    b.wrapper :fieldset, tag: :fieldset, class: "min-w-0" do |bf|
      bf.wrapper :legend, tag: :legend, class: label_class do |bl|
        bl.use :label_text
      end
      bf.use :hint, wrap_with: hint_above
      bf.use :input, class: "radio mr-2"
      bf.use :accessible_error
    end
  end

  config.wrappers :vertical_checkboxes, tag: "div", class: "min-w-0", error_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly
    b.wrapper :fieldset, tag: :fieldset, class: "min-w-0" do |bf|
      bf.wrapper :legend, tag: :legend, class: label_class do |bl|
        bl.use :label_text
      end
      bf.use :hint, wrap_with: hint_above
      bf.use :input, class: "checkbox mr-2"
      bf.use :accessible_error
    end
  end

  # An on/off toggle is announced as a switch, matching how it looks.
  config.wrappers :vertical_boolean, tag: "div", class: "flex flex-col gap-1", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly
    b.wrapper :boolean_wrapper, tag: :label, class: "flex items-center cursor-pointer gap-2" do |ba|
      ba.use :input, class: "toggle shrink-0", role: "switch"
      ba.wrapper :label_text_wrapper, tag: :span do |bt|
        bt.use :label_text
      end
    end
    b.use :accessible_error
    b.use :hint, wrap_with: hint_below
  end

  config.wrappers :file_input, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "file-input file-input-md w-full"
    b.use :accessible_error
  end

  %i[date_input datetime_input].each do |name|
    config.wrappers name, tag: "div", error_class: "", valid_class: "" do |b|
      b.use :html5
      b.use :aria_describedby
      b.optional :readonly

      b.use :label, class: label_class
      b.use :hint, wrap_with: hint_above
      b.use :input, class: "input input-md w-full"
      b.use :accessible_error
    end
  end

  config.wrappers :radio_cards, tag: "div", error_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly
    b.use :input
    b.use :accessible_error
    b.use :hint, wrap_with: hint_below
  end

  # Clickable avatar picker (app/inputs/avatar_input.rb). No :label: the component
  # carries its own sr-only label inside the clickable area.
  config.wrappers :avatar_input, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.use :input
    b.use :accessible_error
    b.use :hint, wrap_with: hint_below.merge(class: "#{hint_below[:class]} text-center")
  end

  config.wrappers :range_input, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly
    b.optional :min_max

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "range w-full"
    b.use :accessible_error
  end

  config.wrappers :color_input, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.optional :readonly

    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input, class: "block w-full h-10 rounded-lg cursor-pointer border-0 p-0"
    b.use :accessible_error
  end

  config.wrappers :dropzone_input, tag: "div", error_class: "", valid_class: "" do |b|
    b.use :html5
    b.use :aria_describedby
    b.use :label, class: label_class
    b.use :hint, wrap_with: hint_above
    b.use :input
    b.use :accessible_error
  end

  config.default_wrapper = :default

  # Define the way to render check boxes / radio buttons with labels.
  # Defaults to :nested for bootstrap config.
  #   inline: input + label
  #   nested: label > input
  # Using :inline for boolean inputs since we handle the label wrapper ourselves
  config.boolean_style = :inline

  # Default class for buttons
  config.button_class = "btn"

  # Method used to tidy up errors. Specify any Rails Array method.
  # :first lists the first message for each field.
  # Use :to_sentence to list all errors for each field.
  # config.error_method = :first

  # Default tag used for error notification helper.
  config.error_notification_tag = :div
  # CSS class to add for error notification helper.
  config.error_notification_class = "alert alert-error"
  config.label_text = ->(label, _required, _explicit_label) { label.to_s }

  config.default_form_class = nil

  # You can define which elements should obtain additional classes
  config.generate_additional_classes_for = []

  config.browser_validations = true

  config.wrapper_mappings = {
    string: :default,
    text: :textarea,
    boolean: :vertical_boolean,
    check_boxes: :vertical_checkboxes,
    radio_buttons: :vertical_radio,
    file: :file_input,
    date: :date_input,
    datetime: :datetime_input,
    time: :date_input,
    range: :range_input,
    color: :color_input,
    select: :select,
    dropzone: :dropzone_input,
    radio_cards: :radio_cards,
    avatar: :avatar_input
    # prepend_string: :prepend_string,
    # append_string: :append_string,
  }
end
