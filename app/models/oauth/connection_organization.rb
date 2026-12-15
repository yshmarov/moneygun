# frozen_string_literal: true

class Oauth::ConnectionOrganization < ApplicationRecord
  belongs_to :connection, class_name: "Oauth::Connection"
  belongs_to :organization
end
