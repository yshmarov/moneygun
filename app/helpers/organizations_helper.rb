# frozen_string_literal: true

module OrganizationsHelper
  def connection_status_badge(connection)
    if connection.enabled?
      tag.span t("organizations.connections.status.enabled"), class: "badge badge-soft badge-success"
    else
      tag.span t("organizations.connections.status.disabled"), class: "badge badge-ghost"
    end
  end

  def organization_avatar(organization, classes: "size-8", alt: organization.name, loading: nil)
    avatar_tag(
      src: (avatar_src(organization.logo_thumbnail) if organization.logo.attached?),
      alt: alt,
      initials: organization.name,
      classes: classes,
      variant: :organization,
      loading: loading
    )
  end

  def privacy_setting_options(key)
    case key
    when "private"
      {
        display_text: I18n.t("activerecord.attributes.organization.privacy_settings.private.display_text"),
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.private.description_text")
      }
    when "restricted"
      {
        display_text: I18n.t("activerecord.attributes.organization.privacy_settings.restricted.display_text"),
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.restricted.description_text")
      }
    when "public"
      {
        display_text: I18n.t("activerecord.attributes.organization.privacy_settings.public.display_text"),
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.public.description_text")
      }
    end
  end

  def membership_two_factor_badge(user)
    if user.two_factor_enabled?
      tag.span t("organizations.memberships.two_factor.enabled"), class: "badge badge-xs badge-soft badge-success"
    else
      tag.span t("organizations.memberships.two_factor.disabled"), class: "badge badge-xs"
    end
  end

  def membership_role_card_options
    Membership.roles.keys.map do |role|
      RadioCardsInput::RadioOption.new(
        value: role,
        label: t("organizations.memberships.roles.#{role}.label"),
        description: t("organizations.memberships.roles.#{role}.description")
      )
    end
  end

  def privacy_setting_card_options
    Organization.privacy_settings.keys.map do |key|
      setting = privacy_setting_options(key)
      RadioCardsInput::RadioOption.new(value: key, label: setting[:display_text], description: setting[:description_text])
    end
  end

  # Mobile has no sidebar, so pages carry the organization above their header.
  # The dashboard and the hub already name it on the page itself.
  def show_organization_identity?
    return false if Current.organization.blank?

    [organization_dashboard_path(Current.organization), organization_path(Current.organization)]
      .none? { |path| current_page?(path) }
  end

  # Reduce record-specific paths to the dashboard before putting them in a frame URL.
  def organization_switcher_src(organization)
    from = OrganizationSwitch.new(from: request.path).path_for(organization) if organization
    switcher_organizations_path(from: from)
  end

  def render_sidebar_tab(tab, active_tab)
    badge = tab[:badge_count] if tab[:badge_count].to_i.positive?
    nav_link tab[:label], tab[:path], icon: tab[:icon], badge: badge, active: active_tab == tab[:key]
  end

  # The pages people work in every day. Everything that manages the organization
  # (settings, members, billing, audit log, exports) is a link on its hub,
  # organizations#show, so it stays one tab here.
  def organization_tabs
    organization = Current.organization

    [
      { key: :dashboard, label: t("organizations.dashboard.index.title"), path: organization_dashboard_path(organization), icon: "svg/grip.svg", match: :exact },
      { key: :paywalled_page, label: t("organizations.dashboard.paywalled_page.title"), path: organization_paywalled_page_path(organization), icon: "svg/lock-closed.svg", match: :exact, condition: StripePrice.configured? },
      { key: :projects, label: t("organizations.project_management.projects.index.title"), path: organization_project_management_projects_path(organization), icon: "svg/briefcase.svg", condition: organization.project_management_enabled? && policy(ProjectManagement::Project).index? },
      { key: :organization, label: t("organizations.show.title"), path: organization_path(organization), icon: Organization::ICON, badge_count: pending_join_requests_count }
    ]
  end

  # The hub's own pages sit under the same path as every tab, so it is the last to match.
  def organization_active_tab
    organization_tabs.find { |tab| is_active_link?(tab[:path], tab[:match] || :inclusive) }&.fetch(:key)
  end

  def pending_join_requests_count
    return 0 unless Current.membership&.admin?

    @pending_join_requests_count ||= Current.organization.received_join_requests.pending.count
  end
end
