# frozen_string_literal: true

class SectionComponent < ApplicationComponent
  renders_one :action_list
  renders_one :page_title, PageTitleComponent

  def initialize(title: nil, subtitle: nil, full_width: false)
    @title = title
    @full_width = full_width
    @subtitle = subtitle
  end

  attr_reader :title, :subtitle

  # The layout's banners sit outside every section; they take the first one's width.
  def before_render
    helpers.content_for(:page_width, width_class) unless helpers.content_for?(:page_width)
  end

  # A title that is only the mobile back chevron leaves an empty header on
  # desktop, which would still take the section's gap above the content.
  def header_class
    "lg:hidden" if page_title&.hidden_on_desktop? && !page_title.content? && title.blank? && subtitle.blank? && action_list.blank?
  end

  def width_class
    @full_width ? "max-w-7xl w-full" : "lg:max-w-2xl w-full"
  end
end
