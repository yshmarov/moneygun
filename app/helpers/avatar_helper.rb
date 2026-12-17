# frozen_string_literal: true

module AvatarHelper
  VARIANTS = {
    user: { shape: "rounded-full", image_classes: "object-cover", fallback_classes: "bg-primary text-primary-content" },
    organization: { shape: "rounded", image_classes: "object-contain bg-base-300", fallback_classes: "bg-base-300 text-base-content" }
  }.freeze

  def avatar_tag(src: nil, alt: "", initials: "?", classes: "size-8", variant: :user, loading: nil)
    config = VARIANTS.fetch(variant)

    if src.present?
      image_tag src, alt: alt, class: class_names(classes, config[:shape], config[:image_classes]), loading: loading
    else
      label = alt.present? ? { role: "img", aria: { label: alt } } : { aria: { hidden: true } }

      # SVG text scales with the viewBox, so initials stay proportional and
      # geometrically centered at every avatar size, with no per-size text classes.
      tag.svg class: class_names("font-semibold", config[:shape], config[:fallback_classes], classes), viewBox: "0 0 40 40", **label do
        tag.text avatar_initials(initials, variant), x: 20, y: 20, "text-anchor": "middle", "dominant-baseline": "central", "font-size": 16, fill: "currentColor"
      end
    end
  end

  def avatar_src(thumbnail)
    rails_storage_proxy_path(thumbnail)
  end

  private

  # A person's last word is their surname; an organization's is often a legal
  # form (Ltd, GmbH, SA), so organizations take their first two words instead.
  # Bracketed tags such as [DEMO] and symbols are skipped.
  def avatar_initials(name, variant)
    words = name.to_s.gsub(/\[[^\]]*\]/, " ").scan(/[\p{L}\p{N}]+/)
    return "?" if words.empty?
    return words.first[0, 2].upcase if words.one?

    pair = variant == :organization ? words.first(2) : [words.first, words.last]
    pair.pluck(0).join.upcase
  end
end
