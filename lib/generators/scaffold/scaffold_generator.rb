# frozen_string_literal: true

class ScaffoldGenerator < Rails::Generators::NamedBase
  source_root File.expand_path("templates", __dir__)

  hook_for :scaffold, in: :rails, default: true, type: :boolean

  # The sidebar, the mobile dashboard and the top bar all read this list.
  def add_to_navigation
    inject_into_file "app/helpers/organizations_helper.rb", before: /^      \{ key: :organization,/ do
      %(      { key: :#{plural_table_name}, label: "#{plural_table_name.titleize}", path: #{index_helper(type: :path)}, icon: "svg/list-bullet.svg" },\n)
    end
  end
end
