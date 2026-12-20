# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) GhostNode Labs
#
# Links that replace the joinmastodon.org links of upstream (stage R3, docs/branding.md).
# Same values as app/javascript/ghostnode/links.ts; overridable through the environment (server settings).
module Ghostnode
  module Links
    DEFAULT_HOME = 'https://ghostnode-labs.dev/'

    module_function

    def home
      ENV.fetch('GHOSTNODE_HOME_URL', DEFAULT_HOME)
    end

    # Help and apps overview (Mastodon-compatible apps are listed there as plain text links).
    def help
      ENV.fetch('GHOSTNODE_HELP_URL', home)
    end

    def apps
      ENV.fetch('GHOSTNODE_APPS_URL', help)
    end
  end
end
