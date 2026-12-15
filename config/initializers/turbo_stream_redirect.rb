# frozen_string_literal: true

# Not named redirect_to: Avo renders turbo_power's redirect_to on this same builder, and its JS
# reads a url attribute, so an override there sends every Avo action to the app's home page.
# JS counterpart in app/javascript/application.js.
ActiveSupport.on_load :turbo_streams_tag_builder do
  # Generates: <turbo-stream action="visit" target="url"></turbo-stream>
  def visit(url)
    turbo_stream_action_tag(:visit, target: url)
  end
end
