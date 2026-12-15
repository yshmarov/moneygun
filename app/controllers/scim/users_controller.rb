# frozen_string_literal: true

# SCIM 2.0 /Users endpoint, scoped to the organization resolved from the bearer
# token (see config/initializers/scimitar.rb). A SCIM User maps to a Membership,
# so deprovisioning runs the same guards, notifications and audit trail as
# removing a member in the app.
module Scim
  class UsersController < Scimitar::ActiveRecordBackedResourcesController
    # Bound provisioning throughput per SCIM connection so a leaked or misbehaving
    # IdP token can't hammer the endpoint. The ceiling is generous enough for a
    # legitimate initial-sync burst; keyed by the bearer token (not IP) because a
    # single IdP fans out across many egress addresses. Digested to keep the raw
    # secret out of cache keys.
    rate_limit to: 300, within: 1.minute,
               by: -> { Digest::SHA256.hexdigest(request.authorization.to_s) },
               with: lambda {
                 render json: { schemas: ["urn:ietf:params:scim:api:messages:2.0:Error"], status: "429", detail: "Rate limit exceeded." },
                        status: :too_many_requests, content_type: "application/scim+json"
               }

    around_action :report_refused_deactivation

    def create
      with_scim_resource do |resource|
        email = scim_username(resource)
        require_domain_authority!(email)
        require_consent_for_existing_account!(email)
        membership = storage_class.transaction { upsert_from_scim(resource) }
        render json: record_to_scim(membership), status: :created
      end
    end

    def destroy
      super do |membership|
        deactivate!(membership)
      end
    end

    protected

    def storage_class = Membership

    def storage_scope
      Current.organization.memberships.joins(:user).preload(:user)
    end

    def handle_on_save_exception(record, exception = RuntimeError.new("Unknown"))
      if record.errors.where(:base).any?
        @refused_deactivation = record if record.is_a?(Membership) && record.deactivated_at_changed? && record.deactivated_at?
        raise Scimitar::ErrorResponse.new(status: 409, detail: record.errors.full_messages.to_sentence)
      end

      super
    end

    private

    # The IdP shows a 409 only in its own task log, so the organization would
    # believe the person was removed. The gem raises it inside its transaction;
    # recording it there would roll back with the change it refused.
    def report_refused_deactivation
      yield
    ensure
      @refused_deactivation&.reload&.deactivation_refused!
    end

    def upsert_from_scim(resource)
      email = scim_username(resource)
      existing = Current.organization.memberships.joins(:user).find_by(users: { email: email })

      if existing.nil?
        provision(resource)
      elsif existing.deactivated?
        reactivate(existing, resource)
      else
        raise Scimitar::ErrorResponse.new(status: 409, scimType: "uniqueness", detail: "User #{email} is already provisioned in this organization.")
      end
    end

    def provision(resource)
      membership = storage_class.new(
        organization: Current.organization,
        role: Current.scim_connection&.default_membership_role || "member",
        provisioned_via: "scim"
      )
      membership.from_scim!(scim_hash: resource.as_json)
      save!(membership)
      membership
    end

    def require_consent_for_existing_account!(email)
      return if email.blank?
      return unless User.exists?(email: email)
      return if Current.organization.memberships.joins(:user).exists?(users: { email: email })

      unless Current.organization.invitations.pending.for_email(email).exists?
        invitation = Current.organization.invitations.create!(email: email, role: Current.scim_connection&.default_membership_role || "member")
        invitation.log_created!(actor: nil)
        invitation.deliver
      end
      raise Scimitar::ErrorResponse.new(status: 409, scimType: "uniqueness",
                                        detail: "This account must accept its organization invitation before provisioning.")
    end

    # A domain another organization has proven is theirs to provision. An
    # account created from here would be one their own SSO and SCIM then refuse
    # to adopt, locking the person out of their own organization. Someone who
    # already holds an account goes through the consent invitation instead.
    def require_domain_authority!(email)
      return if email.blank? || User.exists?(email: email)

      owner_id = SsoConnection.domain_owner_id(email)
      return if owner_id.nil? || owner_id == Current.organization.id

      raise Scimitar::ErrorResponse.new(status: 409, scimType: "uniqueness",
                                        detail: "#{email} is in a domain another organization has verified for single sign-on. Invite the person instead.")
    end

    def scim_username(resource)
      resource.userName.to_s.strip.downcase
    end

    def reactivate(membership, resource)
      membership.provisioned_via = "scim"
      membership.scim_external_id = resource.externalId if resource.externalId.present?
      membership.scim_reactivate
      save!(membership)
      membership
    end

    def deactivate!(membership)
      return if membership.deactivated?

      membership.update(deactivated_at: Time.current) || handle_on_save_exception(membership)
    end
  end
end
