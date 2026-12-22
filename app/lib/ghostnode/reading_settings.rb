# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): two reading settings work only for people who pass the gate (Ghostnode::Gate.adult?, fresh, fail closed):
# "always expand posts with content warnings" and "show all media". Prepended to User (config/initializers/ghostnode_adult.rb), so
# every reader of the settings (initial state, preferences API, settings page) gets the effective value and every writer
# (settings pages, API: settings_attributes=) passes the same rule. The stored wish stays and works again with the gate.
module Ghostnode
  module ReadingSettings
    EXPAND = 'web.expand_content_warnings'
    MEDIA = 'web.display_media'

    def ghostnode_reading_open?
      Ghostnode::Gate.adult?(account)
    end

    def setting_expand_spoilers
      value = super
      value && !ghostnode_reading_open? ? false : value
    end

    def setting_display_media
      value = super
      value == 'show_all' && !ghostnode_reading_open? ? 'default' : value
    end

    def show_all_media?
      setting_display_media == 'show_all'
    end

    def settings_attributes=(attributes)
      super(ghostnode_allowed_settings(attributes))
    end

    private

    def ghostnode_allowed_settings(attributes)
      values = attributes.respond_to?(:to_h) ? attributes.to_h.stringify_keys : {}
      return attributes unless values.key?(EXPAND) || values.key?(MEDIA)
      return attributes if ghostnode_reading_open?

      values.delete(EXPAND) if values.key?(EXPAND) && ActiveModel::Type::Boolean.new.cast(values[EXPAND])
      # 'default' while "show all" is stored is what the locked page shows: the stored wish is left alone
      values.delete(MEDIA) if values[MEDIA].to_s == 'show_all' || (values[MEDIA].to_s == 'default' && settings[MEDIA] == 'show_all')
      values
    end
  end
end
