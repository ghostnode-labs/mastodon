# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): the decision about a held post (Ghostnode::MinorHold), from the report page. Everybody who may not
# decide gets 404.
module Ghostnode
  class HeldPostsController < ::Admin::BaseController
    before_action :set_post

    def release
      Ghostnode::MinorHold.release!(@status, by: current_user)
      redirect_back_or_to admin_reports_path
    end

    def destroy
      Ghostnode::MinorHold.delete!(@status, by: current_user)
      redirect_back_or_to admin_reports_path
    end

    private

    def set_post
      skip_authorization
      return not_found unless Ghostnode::MinorHold.may_decide?(current_user)

      @status = Status.unscoped.where(local: true).where.not(deleted_at: nil).find(params[:id])
      # a post of one's own: the same answer as for one that does not exist
      not_found unless Ghostnode::MinorHold.reported?(@status.id) && !Ghostnode::OwnCase.about?(@status.account_id, current_user)
    end
  end
end
