# frozen_string_literal: true

module NavigationHelper
  # Feature flag for the alternative shell: a top bar instead of the full sidebar.
  # See config/initializers/flipper.rb.
  def top_navbar?
    actors = [current_user, Current.organization].compact
    actors.any? && Flipper.enabled?(:top_navbar, *actors)
  end

  def app_sidebar?
    !top_navbar? || Current.organization.present?
  end

  # The 30vw cap keeps the sidebar from taking the page when text alone is enlarged.
  def app_grid_class
    "lg:grid-cols-[min(18rem,30vw)_minmax(0,1fr)]" if app_sidebar?
  end

  def user_profile_path_pattern
    Regexp.new("^#{Regexp.escape(user_path)}(?!/notifications(/|$))")
  end

  def nav_link(label, path, icon: nil, badge: nil, todo_dot: false, chevron: false, external: false, wrap: false, **options)
    resolved_icon = resolve_icon(icon)

    badge_span = content_tag(:span, badge, class: "badge badge-xs badge-warning") if badge.present?
    todo_dot_span = content_tag(:span, "", class: "bg-warning rounded-full size-2 ml-auto", "aria-hidden": "true") if todo_dot
    chevron_span = if external
                     icon_tag("arrow-top-right-on-square", class: "size-5 ml-auto text-base-content/70 shrink-0")
                   elsif chevron
                     icon_tag("chevron-right", class: "size-5 ml-auto text-base-content/70 shrink-0")
                   end
    options = { target: "_blank", rel: "noopener", active: false }.merge(options) if external

    link_class = class_names("flex items-center justify-start min-w-0", wrap ? "w-full min-h-11 whitespace-normal" : "whitespace-nowrap")
    label_class = class_names("min-w-0", wrap ? "wrap-anywhere" : "truncate")

    link_content = active_link_to(path, class_active: "menu-active", class: link_class, title: label, "aria-current": ("page" if current_page?(path)), **options) do
      safe_join([
        resolved_icon,
        content_tag(:span, label, class: label_class),
        badge_span,
        todo_dot_span,
        chevron_span
      ].compact)
    end

    tag.li(class: ("w-full min-w-0 flex-nowrap" if wrap)) { link_content }
  end

  def back_path_with_fallback(fallback_path = root_path)
    return fallback_path if request.referer.blank? || request.referer == request.original_url

    referer_host = URI(request.referer).host
    referer_host == request.host ? :back : fallback_path
  rescue URI::InvalidURIError
    fallback_path
  end
end
