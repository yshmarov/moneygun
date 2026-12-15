# frozen_string_literal: true

module ConnectedAppsHelper
  def connection_organizations(connection)
    connection.organizations.map(&:name).to_sentence
  end

  # The name this organisation knows the person by, as its audit trail shows.
  def connection_person(connection, memberships)
    memberships[connection.user_id]&.display_name || connection.user.name
  end

  def connection_person_with_email(connection, memberships)
    [connection_person(connection, memberships), connection.user.display_email].compact.uniq.join(" · ")
  end
end
