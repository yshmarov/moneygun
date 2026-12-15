# frozen_string_literal: true

require "test_helper"

class AriaDescribedbyComponentTest < ActionView::TestCase
  class Record
    include ActiveModel::Model
    include ActiveModel::Attributes

    attribute :title, :string
    attribute :kind, :string
    attribute :active, :boolean

    validates :title, presence: true
    validates :kind, presence: true

    def self.model_name = ActiveModel::Name.new(self, nil, "Record")
  end

  test "links an invalid input to its error message" do
    render_input(:title, invalid: true)

    assert_select "input#record_title[aria-describedby='record_title_error'][aria-invalid]"
    assert_select "p#record_title_error[role='alert']"
  end

  test "links an input to its hint" do
    render_input(:title, hint: "Shown on the project")

    assert_select "input#record_title[aria-describedby='record_title_hint']"
    assert_select "div#record_title_hint", text: "Shown on the project"
  end

  test "puts the hint above the field" do
    render_input(:title, hint: "Shown on the project")

    assert_select "label + div#record_title_hint + input#record_title"
  end

  test "links an invalid input to both its error and its hint" do
    render_input(:title, invalid: true, hint: "Shown on the project")

    assert_select "input#record_title[aria-describedby='record_title_error record_title_hint']"
  end

  test "keeps a caller's own aria-describedby" do
    render_input(:title, hint: "Shown on the project", input_html: { "aria-describedby": "page_note" })

    assert_select "input#record_title[aria-describedby='page_note record_title_hint']"
  end

  test "names a radio group with its legend" do
    render_input(:kind, invalid: true, as: :radio_buttons, collection: %w[a b])

    assert_select "fieldset > legend", text: "Kind"
    assert_select "fieldset input#record_kind_a[aria-describedby='record_kind_error']"
  end

  test "names a checkbox group with its legend" do
    render_input(:kind, as: :check_boxes, collection: %w[a b])

    assert_select "fieldset > legend", text: "Kind"
  end

  test "announces an on/off toggle as a switch" do
    render_input(:active, as: :boolean)

    assert_select "input#record_active[type='checkbox'][role='switch']"
  end

  private

  def render_input(attribute, invalid: false, **input_options)
    record = Record.new
    record.validate if invalid

    render inline: "<%= simple_form_for(record, url: '/records') { |f| f.input(attribute, **input_options) } %>",
           locals: { record:, attribute:, input_options: }
  end
end
