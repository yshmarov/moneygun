# frozen_string_literal: true

class RadioCardsInput < SimpleForm::Inputs::CollectionRadioButtonsInput
  RadioOption = Data.define(:value, :label, :description)

  def input(_wrapper_options = nil)
    template.content_tag(:fieldset, "aria-describedby": input_html_options[:"aria-describedby"]) do
      legend = template.content_tag(:legend, label_text, class: "sr-only")
      cards = template.content_tag(:div, class: "flex flex-col gap-3") do
        collection.map do |item|
          build_card(item.value, item.label, item.description)
        end.join.html_safe
      end
      legend + cards
    end
  end

  private

  def build_card(value, label, description)
    template.content_tag(:label, class: "flex items-start gap-3 p-3 rounded-box cursor-pointer bg-base-200 has-checked:ring-2 has-checked:ring-primary") do
      radio = @builder.radio_button(attribute_name, value, class: "radio radio-primary mt-0.5")
      text = template.content_tag(:div) do
        title = template.content_tag(:span, label, class: "font-semibold text-sm")
        desc = description ? template.content_tag(:p, description, class: "text-xs text-base-content/70 mt-0.5") : "".html_safe
        title + desc
      end
      radio + text
    end
  end
end
