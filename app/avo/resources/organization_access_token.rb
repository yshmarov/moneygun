# frozen_string_literal: true

# Read-only: a token is created and revoked by its owner, and its secret exists
# nowhere but in the digest, which is never shown.
class Avo::Resources::OrganizationAccessToken < Avo::BaseResource
  self.model_class = ::Organization::AccessToken
  self.includes = [:organization]
  self.title = :name

  def fields
    panel do
      field :id, as: :id
      field :organization, as: :belongs_to, disabled: true
      field :name, as: :text, disabled: true
      field :token_last_four, as: :text, disabled: true
      field :scopes, as: :text, disabled: true, format_using: -> { Array(value).join(", ") }
      field :expires_at, as: :date_time, disabled: true, format: "DDDD, T"
      field :revoked_at, as: :date_time, disabled: true, format: "DDDD, T"
      field :last_used_at, as: :date_time, disabled: true, format: "DDDD, T"
      field :last_refusal_code, as: :text, disabled: true

      sidebar do
        field :created_at, as: :date_time, disabled: true, format: "DDDD, T"
      end
    end
  end
end
