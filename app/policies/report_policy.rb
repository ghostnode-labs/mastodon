# frozen_string_literal: true

class ReportPolicy < ApplicationPolicy
  def update?
    role.can?(:manage_reports) && !ghostnode_own? # GHOSTNODE: see Ghostnode::OwnCase
  end

  def index?
    role.can?(:manage_reports)
  end

  def show?
    role.can?(:manage_reports) && !ghostnode_own? # GHOSTNODE
  end

  private

  def ghostnode_own?
    record.is_a?(Report) && Ghostnode::OwnCase.about?(record.target_account_id, current_user)
  end
end
