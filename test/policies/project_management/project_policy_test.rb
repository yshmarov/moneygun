# frozen_string_literal: true

require "test_helper"

class ProjectManagement::ProjectPolicyTest < ActiveSupport::TestCase
  def setup
    @user = users(:one)
    @organization = organizations(:one)
    @membership = @organization.memberships.find_by(user: @user)
    @project1 = project_management_projects(:one)
    @project2 = project_management_projects(:two)
  end

  def test_index
    assert ProjectManagement::ProjectPolicy.new(@membership, @project1).index?
    # assert_not ProjectManagement::ProjectPolicy.new(@membership, @project2).index?

    user2 = users(:two)
    membership2 = @organization.memberships.create(user: user2, role: Membership.roles[:member])
    assert_not ProjectManagement::ProjectPolicy.new(membership2, @project1).index?

    membership2.update(role: Membership.roles[:admin])
    assert ProjectManagement::ProjectPolicy.new(membership2, @project1).index?
  end

  def test_show
    assert ProjectManagement::ProjectPolicy.new(@membership, @project1).show?
    # assert_not ProjectManagement::ProjectPolicy.new(@membership, @project2).show?
  end

  def test_create
    assert ProjectManagement::ProjectPolicy.new(@membership, @project1).create?
    # assert_not ProjectManagement::ProjectPolicy.new(@membership, @project2).create?
  end

  def test_update
    assert ProjectManagement::ProjectPolicy.new(@membership, @project1).update?
    # assert_not ProjectManagement::ProjectPolicy.new(@membership, @project2).update?
  end

  def test_destroy
    assert ProjectManagement::ProjectPolicy.new(@membership, @project1).destroy?
    # assert_not ProjectManagement::ProjectPolicy.new(@membership, @project2).destroy?
  end

  def test_scope_is_limited_to_the_membership_organization
    scope = ProjectManagement::ProjectPolicy::Scope.new(@membership, ProjectManagement::Project.all).resolve

    assert_includes scope, @project1
    assert_not_includes scope, @project2
  end
end
