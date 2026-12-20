# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5a): the separate server list in the admin area. Rules:
#   * the gate (Ghostnode::Gate, area "federation" for this controller) already needs federation.moderate from the website;
#   * the list page and removing are rendered ONLY for viewers that also pass Ghostnode::Gate.adult? - for everybody else GET
#     answers 404 like an unknown address and nothing of it is in any HTML (no link, no hint);
#   * adding by host (POST) works for every federation moderator without seeing the list; the answer is always the same neutral
#     notice (no "exists", no list), so the form cannot be used to read the list.
module Ghostnode
  class ServerStagesController < ::Admin::BaseController
    before_action :require_adult_viewer!, only: [:index, :destroy]

    def index
      authorize :domain_block, :index?

      @domains = Ghostnode::AdultDomain.by_domain.page(params[:page])
    end

    def create
      authorize :domain_block, :create?

      result = Ghostnode::AdultDomains.add(params[:domain], by: current_account)
      if result.ok
        flash[:notice] = I18n.t('ghostnode.server_stages.saved')
      else
        flash[:alert] = I18n.t('ghostnode.server_stages.invalid')
      end
      redirect_to(ghostnode_adult_viewer? ? ghostnode_server_stages_path : admin_instances_path)
    end

    def destroy
      authorize :domain_block, :destroy?

      record = Ghostnode::AdultDomain.find(params[:id])
      Ghostnode::AdultDomains.remove(record, by: current_account)
      redirect_to ghostnode_server_stages_path, notice: I18n.t('ghostnode.server_stages.removed')
    end

    private

    def require_adult_viewer!
      not_found unless ghostnode_adult_viewer?
    end
  end
end
