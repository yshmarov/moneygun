# frozen_string_literal: true

class Oauth::Application < ApplicationRecord
  include Doorkeeper::Orm::ActiveRecord::Mixins::Application

  REDIRECT_URI_LIMIT = 10
  LOOPBACK_HOSTS = %w[localhost 127.0.0.1 ::1].freeze
  HOSTNAME = /\A([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)*[a-z]([a-z0-9-]*[a-z0-9])?\z/
  UNUSED_LIFETIME = 30.days
  # The one redirect URI outside the https-or-loopback rule: the callback that
  # older versions of Cursor register, as integrators of that client document
  # it. Matched as a whole string, because a scheme or prefix rule would let a
  # registrant launch any deep link Cursor's handler understands.
  NATIVE_CALLBACKS = %w[cursor://anysphere.cursor-mcp/oauth/callback].freeze

  has_many :connections, class_name: "Oauth::Connection", dependent: :destroy

  # The name is shown to people as written, so nothing invisible or
  # direction-changing may hide in it.
  validates :name, length: { maximum: 100 }, format: { without: /[[:cntrl:]\p{Cf}]/ }
  validates :redirect_uri, length: { maximum: 4000 }
  validate :acceptable_redirect_uris

  scope :unused, -> { where.missing(:connections).where(created_at: ...UNUSED_LIFETIME.ago) }

  def self.loopback?(uri)
    uri.scheme == "http" && uri.hostname.in?(LOOPBACK_HOSTS)
  end

  # Anyone can register, and Connect and Cancel both send the browser to the
  # redirect URI. So no private-use scheme of the registrant's choosing, which
  # would launch whatever handler they name, and none of our own pages.
  def self.acceptable_redirect_uri?(value)
    return true if value.in?(NATIVE_CALLBACKS)

    uri = URI.parse(value)
    return false if uri.host.blank? || uri.userinfo || uri.fragment || !plain_host?(uri.hostname) || own_host?(uri.hostname)

    uri.scheme == "https" || loopback?(uri)
  rescue URI::InvalidURIError
    false
  end

  # A web address is known by its host; anything else by its scheme as well.
  def self.destination_of(redirect_uri)
    uri = URI.parse(redirect_uri)
    uri.scheme.in?(%w[http https]) ? uri.host : "#{uri.scheme}://#{uri.host}"
  end

  # Browsers decode, lowercase and renumber a host before they go there
  # (secure%2eexample, EXAMPLE.com., 2130706433). Only the spelling they go to
  # is accepted, so the consent screen names the real destination and our own
  # hosts cannot be spelled another way.
  def self.plain_host?(host)
    host.match?(HOSTNAME) || IPAddr.new(host).to_s == host
  rescue IPAddr::InvalidAddressError
    false
  end

  def self.own_host?(host)
    own = Array(Rails.application.config.hosts).grep(String) << Rails.application.routes.default_url_options[:host].to_s.split(":").first
    host.in?(own.flat_map { [it, "www.#{it}"] })
  end

  def redirect_uris
    redirect_uri.to_s.split
  end

  # Where the app sends people: the one thing about it that it cannot choose
  # freely, so it is shown wherever the self-chosen name is.
  def redirect_hosts
    redirect_uris.map { self.class.destination_of(it) }.uniq.join(", ")
  end

  # Which client calls, for monitoring. A metadata document's address belongs
  # to the client, and a registered name to anyone who picks it.
  def client_label
    client_id_metadata_materialized_at? ? uid.delete_prefix("https://") : redirect_hosts
  end

  private

  def acceptable_redirect_uris
    return if redirect_uris.size.between?(1, REDIRECT_URI_LIMIT) && redirect_uris.all? { self.class.acceptable_redirect_uri?(it) }

    errors.add(:redirect_uri, :invalid)
  end
end
