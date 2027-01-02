# frozen_string_literal: true

module UserHelper
  # `name` lets an organization-scoped caller pass what that organization calls
  # the person (see Membership#display_name) rather than their global name.
  def user_avatar(user, classes: "size-8", name: nil, alt: nil)
    label = name.presence || user.name.presence

    avatar_tag(
      src: (avatar_src(user.avatar_thumbnail) if user.avatar.attached?),
      alt: alt || label || user.email,
      initials: label || user.email.split("@").first,
      classes: classes,
      variant: :user
    )
  end
end
