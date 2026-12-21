# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): mails and web push about marked posts leave the system WITHOUT content, even for people behind the gate:
# a neutral line ("there is a new notification") and a link to the notifications page - no post text, no media, no name of a
# hashtag, no name of a person. (The notification itself exists only for people behind the gate, see Ghostnode::AdultNotifications.)
# Digests: this fork has no notification digest; the post-by-mail subscription (EmailDistributionWorker) leaves marked posts out.
module Ghostnode
  module NeutralNotice
    module_function

    def marked?(notification)
      notification.target_status&.adult_mark? || false
    rescue
      true # fail closed: if the post cannot be read, nothing about it leaves the system
    end

    def subject
      I18n.t('ghostnode.neutral_notice.subject')
    end

    def link
      URI.join(Rails.application.routes.url_helpers.root_url(**ActionMailer::Base.default_url_options), 'notifications').to_s
    end

    # prepended to NotificationMailer from config/initializers/ghostnode_adult.rb
    module Mailer
      %i(mention quote favourite reblog).each do |kind|
        define_method(kind) do
          return super() unless Ghostnode::NeutralNotice.marked?(@notification)

          ghostnode_neutral_mail
        end
      end

      private

      # no In-Reply-To / References for a neutral mail: the mail client would sort it into the thread of the conversation and so
      # tell which conversation the marked post belongs to
      def thread_by_conversation!
        return if Ghostnode::NeutralNotice.marked?(@notification)

        super
      end

      def ghostnode_neutral_mail
        text = "#{Ghostnode::NeutralNotice.subject}\n\n#{Ghostnode::NeutralNotice.link}\n"
        mail(subject: Ghostnode::NeutralNotice.subject) do |format|
          format.text { render plain: text }
          format.html { render html: ActionController::Base.helpers.simple_format(ERB::Util.html_escape(text)), layout: false }
        end
      end
    end

    # prepended to Web::NotificationSerializer: title and body are neutral, the icon is the generic one (no avatar, no name)
    module Push
      def title
        Ghostnode::NeutralNotice.marked?(object) ? Ghostnode::NeutralNotice.subject : super
      end

      def body
        Ghostnode::NeutralNotice.marked?(object) ? Ghostnode::NeutralNotice.link : super
      end

      def icon
        Ghostnode::NeutralNotice.marked?(object) ? full_asset_url('/badge.png') : super
      end
    end
  end
end
