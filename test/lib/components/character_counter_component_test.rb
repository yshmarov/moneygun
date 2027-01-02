# frozen_string_literal: true

require "test_helper"

class CharacterCounterComponentTest < ActionView::TestCase
  class Record
    include ActiveModel::Model
    include ActiveModel::Attributes

    attribute :title, :string

    def self.model_name = ActiveModel::Name.new(self, nil, "Record")
  end

  test "points the counter at its input by id" do
    render_input(character_counter: true, character_counter_limit: 80)

    assert_select "input#record_title"
    assert_select "[data-simple-form--character-counter-input-id-value='record_title'][data-simple-form--character-counter-limit-value='80']"
  end

  test "follows a caller's own input id" do
    render_input(character_counter: true, input_html: { id: "headline" })

    assert_select "input#headline"
    assert_select "[data-simple-form--character-counter-input-id-value='headline']"
  end

  private

  def render_input(**input_options)
    render inline: "<%= simple_form_for(record, url: '/records') { |f| f.input(:title, **input_options) } %>",
           locals: { record: Record.new, input_options: }
  end
end
