# frozen_string_literal: true

# A page's identity and its way back: a chevron to the parent, then the breadcrumb
# trail. The only choices a page makes are the trail and where the chevron points.
#
#   <% c.with_page_title t(".title"), back_to: organization_path(@organization) %>
#
# Pass a block for a trailing control that belongs beside the title.
#
# Omit `back_to:` only where there is nowhere to go back to, or where the page
# should hold you until you pick a button (backup codes). Everywhere else it is
# the way out, because a phone has no sidebar.
#
# Pass `top_level: true` on pages the desktop sidebar links to. The sidebar is
# already the way out there, so the chevron shows only below `lg`.
#
# A trail item is a label, or a `[label, path]` pair to link it.
class PageTitleComponent < ApplicationComponent
  def initialize(*trail, back_to: nil, top_level: false, heading: true)
    @trail = trail
    @back_to = back_to
    @top_level = top_level
    @heading = heading
  end

  def hidden_on_desktop?
    top_level && trail.empty?
  end

  private

  attr_reader :trail, :back_to, :top_level, :heading

  # The last item is the page itself: never a link, and the document's h1 unless
  # the page renders its own heading in the body.
  def trail_item(item, last:)
    label, path = item

    body = if path && !last
             link_to(label, path)
           elsif last && heading
             tag.h1(label, class: "text-base font-medium")
           else
             label
           end

    tag.li body, class: ("font-medium" if last), aria: { current: ("page" if last) }
  end
end
