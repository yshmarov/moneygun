# frozen_string_literal: true

# One policy for every Avo resource. The app's own policies take a membership,
# not a user, so Avo must not infer them from the model.
class Admin::ResourcePolicy < ApplicationPolicy
  ASSOCIATIONS = %i[memberships organizations owned_organizations referrals users].freeze
  ASSOCIATION_RULES = %i[view show attach detach create edit destroy act_on reorder].freeze
  READ_ONLY_ASSOCIATIONS = %i[charges occurrences pay_charges pay_customers pay_subscriptions].freeze

  %i[index? show? new? create? edit? update? destroy? act_on? search?].each do |rule|
    define_method(rule) { admin? }
  end

  ASSOCIATIONS.product(ASSOCIATION_RULES).each do |association, rule|
    define_method(:"#{rule}_#{association}?") { admin? }
  end

  READ_ONLY_ASSOCIATIONS.product(%i[view show]).each do |association, rule|
    define_method(:"#{rule}_#{association}?") { admin? }
  end

  %i[upload download delete].each do |rule|
    define_method(:"#{rule}_logo?") { admin? }
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      user&.admin_access? ? scope.all : scope.none
    end
  end

  private

  def admin?
    user&.admin_access? == true
  end
end
