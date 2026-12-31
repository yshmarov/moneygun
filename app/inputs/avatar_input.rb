# frozen_string_literal: true

# Clickable avatar picker with live preview, skeleton shimmer while the
# image decodes, and an optional remove control. The picked file uploads with
# the parent form submit; removal goes through a dedicated DELETE route.
#
# The model must define `<attribute>_thumbnail` (e.g. User#avatar_thumbnail,
# Organization#avatar_thumbnail) returning the variant to display.
#
#   f.input :avatar, as: :avatar,
#           variant: :organization,
#           initials: organization.name.presence,
#           alt: organization.name.to_s,
#           change_label: t("organizations.edit.change_avatar"),
#           remove_url: (organization_avatar_path(organization) if organization.persisted?),
#           remove_label: t("organizations.edit.remove_avatar"),
#           remove_confirm: t("organizations.edit.remove_avatar_confirm")
class AvatarInput < SimpleForm::Inputs::Base
  def input(wrapper_options = nil)
    merged_input_options = merge_wrapper_options(input_html_options, wrapper_options)
    merged_input_options[:accept] ||= ApplicationRecord::IMAGE_CONTENT_TYPES.join(",")
    merged_input_options[:class] = "sr-only"
    merged_input_options[:data] = { avatar_preview_target: "input", action: "change->avatar-preview#preview" }.merge(merged_input_options[:data] || {})

    template.render "shared/avatar_input",
                    file_field: @builder.file_field(attribute_name, merged_input_options),
                    variant: options.fetch(:variant, :user),
                    thumbnail: (template.avatar_src(object.public_send(:"#{attribute_name}_thumbnail")) if attached?),
                    initials: options[:initials],
                    alt: options[:alt].to_s,
                    change_label: options.fetch(:change_label),
                    remove_url: (options[:remove_url] if attached?),
                    remove_label: options[:remove_label],
                    remove_confirm: options[:remove_confirm]
  end

  private

  # Blob-dependent rendering (thumbnail variants call signed_id) needs a
  # persisted record and blob, so a failed create falls back to the
  # initials/placeholder branch instead of 500ing.
  def attached?
    object.persisted? && object.public_send(attribute_name).attached?
  end
end
