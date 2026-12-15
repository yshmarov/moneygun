# frozen_string_literal: true

module LocaleHelper
  FORM_PAGES = { "POST" => :new, "PATCH" => :edit, "PUT" => :edit }.freeze

  # A failed form re-renders at a path a GET either can't reach or reaches as
  # another page, so the picker reloads the form's own page. A form that has no
  # new or edit page lives on the page its path already shows.
  def locale_picker_path
    form_page = FORM_PAGES[request.request_method]
    form_page ? url_for(action: form_page, only_path: true) : request.path
  rescue ActionController::UrlGenerationError
    request.path
  end

  # A GET form replaces its action's query string, so the picker carries the
  # page's own parameters as hidden fields.
  def locale_picker_hidden_fields
    params = Rack::Utils.parse_query(request.query_string).except("locale", "locale[]")
    safe_join(params.flat_map { |name, values| Array(values).map { |value| hidden_field_tag(name, value, id: nil) } })
  end
end
