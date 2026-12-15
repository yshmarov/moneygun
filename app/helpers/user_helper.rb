# frozen_string_literal: true

module UserHelper
  def user_avatar(user, classes: "w-8 h-8")
    avatar_tag(
      src: (avatar_src(user.avatar_thumbnail) if user.avatar.attached?),
      alt: user.name.presence || user.email,
      initials: user.name.presence || user.email.split("@").first,
      classes: classes,
      variant: :user
    )
  end
end
