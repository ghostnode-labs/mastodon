# frozen_string_literal: true

class Admin::StatusPolicy < ApplicationPolicy
  def index?
    role.can?(:manage_reports, :manage_users)
  end

  def show?
    role.can?(:manage_reports, :manage_users) && eligible_to_show?
  end

  def destroy?
    role.can?(:manage_reports) && !ghostnode_own? # GHOSTNODE: see Ghostnode::OwnCase
  end

  def update?
    role.can?(:manage_reports) && !ghostnode_own? # GHOSTNODE
  end

  def review?
    role.can?(:manage_taxonomies)
  end

  private

  def ghostnode_own?
    record.respond_to?(:account_id) && Ghostnode::OwnCase.about?(record.account_id, current_user)
  end

  def eligible_to_show?
    record.distributable? || record.reported? || viewable_through_normal_policy?
  end

  def viewable_through_normal_policy?
    StatusPolicy.new(current_account, record).show?
  end
end
