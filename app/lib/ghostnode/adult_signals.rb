# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): the ONE central list of signals that make a post of another server a marked post (statuses.adult_mark).
# Own code and own word lists. Signals: a clear content warning (whole words, several languages; how Bluesky bridges put the
# self-labels into the warning was taken into account), one of the hashtags below, or a server of the separate list
# (Ghostnode::AdultDomain). "sensitive" alone is NOT a signal. It only decides about the mark - who may see marked posts is decided
# by Ghostnode::AdultView / Ghostnode::Gate alone (no second gate).
# .blocked? asks the hard limit (Ghostnode::MinorLimit): such posts of other servers are not stored at all.
#
# Content warnings of the Bluesky bridge: Bridgy Fed converts with granary (https://github.com/snarfed/granary,
# granary/bluesky.py SENSITIVE_LABELS and to_as1, branch main read 2026-12-22; only the names were compared, no code taken).
# The Bluesky self-labels become the summary, joined by "; ", with "sensitive":
#   porn -> "Adult content" (counts), sexual -> "Sexually suggestive", nudity -> "Non-sexual nudity",
#   graphic-media -> "Explicit or potentially disturbing media" (the last three do not count on their own).
module Ghostnode
  module AdultSignals
    B = '(?<![\p{L}\p{N}])' # start of a word
    E = '(?![\p{L}\p{N}])' # end of a word

    WARNING_PATTERNS = [
      "#{B}nsfw#{E}",
      "#{B}not[ -]safe[ -]for[ -]work#{E}",
      "#{B}(?:porn|pornos?|pornography|pornographic|pornografie|pornographie|pornografia|pornografía|pornografisch(?:e[mnrs]?)?)#{E}",
      "#{B}(?<!young )(?<!young-)adults?[ -]?(?:content|material|only)#{E}",
      "#{B}(?:content|material) for adults#{E}",
      "#{B}(?:contenu (?:pour )?adultes?|contenido (?:para )?adultos?|conte[uú]do adulto|contenuti per adulti)#{E}",
      "#{B}(?:sexually explicit|explicit sexual|sexual content|contenu sexuel|contenido sexual|sexuelle inhalte|sexueller inhalt)#{E}",
      "#{B}(?:erwachseneninhalte?|nur für erwachsene|ab 18 jahren)#{E}",
      '(?<![\p{L}\p{N}.,+])18 ?\+(?! ?[\p{N}°=])',
      '(?<![\p{L}\p{N}.,])\+ ?18(?![\p{L}\p{N}]| ?°)',
      "#{B}(?:18[ -]?plus|over ?18s?|[üÜ]18|fsk[ -]?18|r[ -]?18g?)#{E}",
      "#{B}(?:hentai|lewds?|smut)#{E}",
      '(?:成人向け|18禁|アダルト(?!チルド))',
    ].map { |pattern| Regexp.new(pattern) }.freeze

    # a match right after one of these does not count ("no NSFW", "non-porn") ...
    NEGATION = /(?<![\p{L}\p{N}])(?:no|not|non|kein|keine|keinen|ohne|nicht|pas de|sans|sin)[ -]?\z/
    # ... and these are harmless compounds of the word "porn"
    HARMLESS_PORN = /(?<![\p{L}\p{N}])(?:food|earth|nature|sky|space|cabin|map|data|book|shelf|ruin|car|word|room|design|plant|train|travel)[ -]?\z/

    # exact hashtag names (lower case, without "_")
    HASHTAGS = %w(
      nsfw nsfwart nsfwartist nsfwtwt porn porno pornart pornography pornstar hentai r18 r18g rule34 xxx lewd lewds adultcontent
      adultsonly 18plus gonewild
    ).to_set.freeze

    module_function

    # object: the ActivityPub object of a post of another server; account: its author
    def incoming?(object, account)
      return false unless object.is_a?(Hash)

      match?(warnings: warnings(object), hashtags: hashtags(object), domain: account&.domain)
    end

    def match?(warnings:, hashtags:, domain: nil)
      hashtags.any? { |tag| HASHTAGS.include?(hashtag(tag)) } ||
        warnings.any? { |text| warning?(text) } ||
        (domain.present? && Ghostnode::AdultDomain.listed?(domain))
    end

    def warning?(text)
      value = normalize(text)
      return false if value.empty?

      WARNING_PATTERNS.any? do |pattern|
        value.to_enum(:scan, pattern).any? do
          before = Regexp.last_match.pre_match
          word = Regexp.last_match[0]
          !NEGATION.match?(before) && !(word.start_with?('porn') && HARMLESS_PORN.match?(before))
        end
      end
    end

    # hard limit (Ghostnode::MinorLimit); unlike incoming? every summary, the text and the picture descriptions count
    def blocked?(object, account)
      return false unless object.is_a?(Hash)

      Ghostnode::MinorLimit.hit?(
        hashtags: hashtags(object), warnings: summaries(object), texts: texts(object),
        adult: incoming?(object, account), sensitive: object['sensitive'] == true, media: [object['attachment']].flatten.grep(Hash).any?
      )
    end

    def texts(object)
      map = object['contentMap']
      attachments = [object['attachment']].flatten.grep(Hash).flat_map { |a| [a['name'], a['summary']] }
      options = [object['oneOf'], object['anyOf']].flatten.grep(Hash).pluck('name')
      [object['content'], object['name'], *(map.is_a?(Hash) ? map.values : []), *attachments, *options].grep(String)
    end

    # the content warning. Of converted object types (Article ...) the summary is an excerpt and counts only with "sensitive".
    def warnings(object)
      converted = Array(object['type']).intersect?(ActivityPub::Activity::CONVERTED_TYPES)
      converted && object['sensitive'] != true ? [] : summaries(object)
    end

    def summaries(object)
      map = object['summaryMap']
      [object['summary'], *(map.is_a?(Hash) ? map.values : [])].grep(String)
    end

    def hashtags(object)
      [object['tag']].flatten.grep(Hash).filter_map do |tag|
        tag['name'] if Array(tag['type']).include?('Hashtag') && tag['name'].is_a?(String)
      end
    end

    def hashtag(name)
      normalize(name).delete('#_ ')
    end

    # plain lower case text: no markup, no invisible characters, one kind of space
    def normalize(text)
      value = text.to_s[0, 5_000].scrub('')
      value = Nokogiri::HTML5.fragment(value).text if value.include?('<') || value.include?('&')
      value.unicode_normalize(:nfkc).downcase.gsub(/\p{Cf}/, '').gsub(/[[:space:]_]+/, ' ').strip
    rescue ArgumentError, Encoding::CompatibilityError
      ''
    end
  end
end
