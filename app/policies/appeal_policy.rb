# frozen_string_literal: true

class AppealPolicy < ApplicationPolicy
  def index?
    role.can?(:manage_appeals)
  end

  def show?
    role.can?(:manage_appeals)
  end

  def approve?
    record.pending? && role.can?(:manage_appeals) && !ghostnode_own? # GHOSTNODE: see Ghostnode::OwnCase
  end

  def reject?
    record.pending? && role.can?(:manage_appeals) && !ghostnode_own? # GHOSTNODE
  end

  private

  def ghostnode_own?
    Ghostnode::OwnCase.about?(record.account_id, current_user)
  end
end
