# frozen_string_literal: true

class Avo::Filters::UserFlags < Avo::Filters::BooleanFilter
  self.name = "Flags"

  def apply(_request, query, values)
    query = query.where.not(banned_at: nil) if values["banned"]
    query = query.where(admin: true) if values["admin"]
    query
  end

  def options = { banned: "Banned", admin: "Admin" }
end
