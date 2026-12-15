# frozen_string_literal: true

class ProjectManagement::Project < ApplicationRecord
  # Older than the module. Renaming a table breaks the release that is still
  # serving while a deploy migrates, so it keeps its name; new tables get the prefix.
  self.table_name = "projects"

  include ProjectManagement::Project::Events

  STATUSES = %w[planning in_progress on_hold completed].freeze
  PRIORITIES = %w[low medium high urgent].freeze

  belongs_to :organization
  # Who created it. Nil when an organization token did: the audit log names the token.
  belongs_to :membership, optional: true

  validates :membership, same_organization: true
  validates :name, presence: true, uniqueness: { scope: :organization_id }
  validates :status, inclusion: { in: STATUSES }, allow_nil: true
  validates :priority, inclusion: { in: PRIORITIES }, allow_nil: true
  validates :completion_percentage, numericality: { only_integer: true, in: 0..100 }, allow_nil: true

  def self.ransackable_attributes(_auth_object = nil)
    %w[id name status category priority is_active]
  end

  def self.ransackable_associations(_auth_object = nil)
    %w[organization]
  end

  has_rich_text :body

  has_one_attached :document
  has_many_attached :attachments
  has_one_attached :cover_image
  has_many_attached :gallery

  strips_file_metadata :document, :attachments, :cover_image, :gallery
  scans_for_viruses :document, :attachments, :cover_image, :gallery

  validates :cover_image, content_type: IMAGE_CONTENT_TYPES, size: { less_than: 5.megabytes }
  validates :gallery, content_type: IMAGE_CONTENT_TYPES, size: { less_than: 5.megabytes }
  validates :document, size: { less_than: 10.megabytes }
  validates :attachments, size: { less_than: 10.megabytes }

  def active_storage_accessible_to?(user, **)
    # A deleted organization keeps its memberships active until the purge.
    return false if organization.deleted?

    organization.memberships.active.exists?(user: user)
  end
end
