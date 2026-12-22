# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs

# GhostNode (stage R5e): neutral mails to the author of a post that is hidden for everybody while it is checked, visible again, or
# hidden together with a quoted post. Never any content, never a reason that says more.
module Ghostnode
  class PostNoticeMailer < ApplicationMailer
    %i(held released quote_hidden).each do |kind|
      define_method(kind) do
        user = params[:user]
        I18n.with_locale(user.locale.presence || I18n.default_locale) do
          date = I18n.l(params[:written_at].in_time_zone(user.time_zone.presence || Time.zone), format: :long)
          text = "#{I18n.t("ghostnode.post_notice.#{kind}_body", date: date)}\n"
          mail(to: user.email, subject: I18n.t("ghostnode.post_notice.#{kind}_subject")) do |format|
            format.text { render plain: text }
            format.html { render html: ActionController::Base.helpers.simple_format(ERB::Util.html_escape(text)), layout: false }
          end
        end
      end
    end
  end
end
