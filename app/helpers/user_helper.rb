# frozen_string_literal: true

module UserHelper
  def user_avatar(user, classes: "size-8", alt: user.name.presence || user.email)
    avatar_tag(
      src: (avatar_src(user.avatar_thumbnail) if user.avatar.attached?),
      alt: alt,
      initials: user.name.presence || user.email.split("@").first,
      classes: classes,
      variant: :user
    )
  end
end
