# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5b): the wording of the compose switch, the compose question and the report reason for marked posts. It is NOT
# part of the public JavaScript bundle (locale files are downloaded by everybody): the server sends it in the initial state of the
# web app and in the admin report page, and only to people behind the gate (Ghostnode::Gate.adult?). Everybody else gets nothing,
# so the bundle carries no word about it. Texts in config/locales/ghostnode.*.yml (server side).
module Ghostnode
  module AdultTexts
    module_function

    # the texts in the current locale (I18n.locale, set from the person's settings)
    def call
      {
        switch: I18n.t('ghostnode.adult_ui.switch'),
        hint: I18n.t('ghostnode.adult_ui.hint'),
        report_reason: I18n.t('ghostnode.adult_ui.report_reason'),
        report_reason_description: I18n.t('ghostnode.adult_ui.report_reason_description'),
      }
    end

    # only for a viewer behind the gate (fresh answer), otherwise nil (fail closed)
    def for(account)
      return nil unless account.present? && Ghostnode::Gate.adult?(account)

      call
    rescue
      nil
    end
  end
end
