# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5c): hashtags and marked posts. A tag that occurs ONLY in marked posts does not exist for a viewer without the
# gate (Ghostnode::AdultView, the one reading check point): the tag page answers like an unknown tag, and the tag is missing from
# the tag search, the suggestions, the trends and the featured tags. "Open" = at least one post with this tag that is not marked
# and not deleted. One EXISTS per tag over the primary key (tag_id, status_id) of statuses_tags: cheap, nothing to keep in sync
# (no counter that could drift when a post is marked or unmarked later).
# Workers and console code are not restricted (AdultView.hidden? is false there): they need the real rows.
module Ghostnode
  module AdultTags
    OPEN_SQL = <<~SQL.squish
      EXISTS (SELECT 1 FROM statuses_tags gn_st JOIN statuses gn_s ON gn_s.id = gn_st.status_id
              WHERE gn_st.tag_id = %<column>s AND gn_s.adult_mark = FALSE AND gn_s.deleted_at IS NULL)
    SQL

    module_function

    # relation of Tag (or Tag itself): only tags the viewer may know
    def tags(relation = Tag)
      Ghostnode::AdultView.hidden? ? relation.where(format(OPEN_SQL, column: 'tags.id')) : relation
    rescue
      relation.where(format(OPEN_SQL, column: 'tags.id'))
    end

    # relation of FeaturedTag
    def featured(relation)
      Ghostnode::AdultView.hidden? ? relation.where(format(OPEN_SQL, column: 'featured_tags.tag_id')) : relation
    rescue
      relation.where(format(OPEN_SQL, column: 'featured_tags.tag_id'))
    end

    # persisted tag or Tag: true = the viewer may know it (a tag that does not exist yet is "open": it behaves like an unknown name)
    def open?(tag)
      return true if tag.nil? || tag.new_record? || !Ghostnode::AdultView.hidden?

      Tag.where(id: tag.id).where(format(OPEN_SQL, column: 'tags.id')).exists?
    rescue
      false
    end

    # list of tags (search results, trends): the ones the viewer may know
    def filter(records)
      list = records.to_a
      return list unless Ghostnode::AdultView.hidden?

      ids = tags(Tag).where(id: list.map(&:id)).pluck(:id)
      list.select { |tag| ids.include?(tag.id) }
    rescue
      []
    end
  end
end
