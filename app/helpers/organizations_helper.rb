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
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.private.description_text"),
        icon: "🔒"
      }
    when "restricted"
      {
        display_text: I18n.t("activerecord.attributes.organization.privacy_settings.restricted.display_text"),
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.restricted.description_text"),
        icon: "📩"
      }
    when "public"
      {
        display_text: I18n.t("activerecord.attributes.organization.privacy_settings.public.display_text"),
        description_text: I18n.t("activerecord.attributes.organization.privacy_settings.public.description_text"),
        icon: "🌍"
      }
    end
  end

  def privacy_setting_icon(key)
    tag.span privacy_setting_options(key)[:icon], class: "text-lg", alt: key, title: privacy_setting_options(key)[:display_text]
  end

  def render_sidebar_tab(tab, active_tab)
    badge = tab[:badge_count]&.positive? ? tab[:badge_count] : nil
    is_active = active_tab == tab[:key]
    nav_link tab[:label], tab[:path], icon: tab[:icon], badge: badge, active: is_active
  end

  def organization_tabs
    pending_requests_count = Current.organization.received_join_requests.pending.count

    [
      { key: :organization, label: t("organizations.show.title"), path: organization_path(Current.organization), icon: "svg/home.svg" },
      { key: :dashboard, label: t("organizations.dashboard.index.title"), path: organization_dashboard_path(Current.organization), icon: "svg/chart-bar.svg" },
      { key: :paywalled_page, label: t("organizations.dashboard.paywalled_page.title"), path: organization_paywalled_page_path(Current.organization), icon: "svg/lock-closed.svg", condition: Rails.application.credentials.dig(:stripe, :private_key).present? },
      { key: :projects, label: I18n.t("organizations.project_management.projects.index.title"), path: organization_project_management_projects_path(Current.organization), icon: "svg/question-mark-circle.svg", condition: Current.organization.project_management_enabled? && policy(ProjectManagement::Project).index? },
      { key: :members, label: t("organizations.memberships.index.title"), path: organization_memberships_path(Current.organization), icon: "svg/user-group.svg", badge_count: pending_requests_count },
      { key: :settings, label: t("organizations.edit.title"), path: edit_organization_path(Current.organization), icon: "svg/cog-6-tooth.svg", condition: Current.membership&.admin? },
      { key: :billing, label: t("organizations.subscriptions.index.title"), path: organization_subscriptions_path(Current.organization), icon: subscription_status_label(Current.organization), condition: Current.membership&.admin? && Rails.application.credentials.dig(:stripe, :private_key).present? }
    ]
  end

  def organization_active_tab
    return :organization if is_active_link?(organization_path(Current.organization), :exact)
    return :dashboard if is_active_link?(organization_dashboard_path(Current.organization), :exact)
    return :paywalled_page if is_active_link?(organization_paywalled_page_path(Current.organization), :exact)
    return :projects if is_active_link?(organization_project_management_projects_path(Current.organization), :inclusive)
    return :members if is_active_link?(organization_memberships_path(Current.organization), :inclusive) ||
                       is_active_link?(organization_invitations_path(Current.organization), :inclusive) ||
                       is_active_link?(organization_received_join_requests_path(Current.organization), :inclusive)
    return :settings if is_active_link?(edit_organization_path(Current.organization), :inclusive)
    return :billing if is_active_link?(organization_subscriptions_path(Current.organization), :inclusive)

    nil
  end
end
