# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R5e): THE one central list of the hard limit (nothing that sexualises minors - not with the gate, not for the
# owner or an administrator). Own code. Terms and normalisation were compared with the block lists of the GhostNode website
# (ghostenode: inc/modules/nsfw.php NSFW_FORCED_BLACKLIST / NSFW_HARD_BLACKLIST / NSFW_MINOR_WORDS, nsfwpixiv.php
# NSFW_PIXIV_BLOCK_JA, ghost18kink.php g18k_norm), so that this list is not weaker where a word is unambiguous. Differences on
# purpose (posts here are free text of the general area): word parts never count, everyday words count only as a label of a post
# that is 18+ anyway, "underage" only as a hashtag or compound, and protective wording ("no minors", "minors DNI") never counts.
#
# Where a word counts (hit? true):
#   always            unambiguous compounds: hashtags, content warning, text, picture descriptions
#   sensitive / 18+   "loli" and "shota": hashtags and content warning
#   18+ only          the wider lists: hashtags (widest), content warning (narrower), text (narrowest)
module Ghostnode
  module MinorLimit
    ALWAYS = %w(
      lolicon lolicons shotacon shotacons toddlercon loliporn lolisex lolihentai shotaporn shotasex shotahentai lolisho cubporn
      pedoporn childporn jailbait jailbaits teenloli underageporn underagesex
    ).freeze
    ALWAYS_JA = %w(ロリコン ショタコン 児童ポルノ).freeze
    # hashtags that block on their own (in running text these are words of news and prevention work)
    ALWAYS_TAG = %w(childpornography kinderporno kinderpornos kinderpornografie kinderpornographie pedopornografia pédopornographie).freeze

    SENSITIVE = %w(loli lolis shota shotas).freeze

    TEXT = %w(loli lolis shota shotas preteen preteens prepubescent).freeze
    WARNING = (TEXT + %w(
      cub cubs teen teens teenager teenagers schoolgirl schoolgirls schoolboy schoolboys toddler toddlers infant infants childlike
      ageplay ageregression
    ) + ['age play', 'little girl', 'little girls', 'little boy', 'little boys', 'grade school', 'elementary school', 'middle school']).freeze
    TAG = (WARNING + %w(
      young younger youth youngster child children kid kids kiddie kiddo baby babies minor minors underage under_age agedown
      pedo pedos paedo pedophile pedophilia paedophile paedophilia juvenile adolescent tween kindergarten randoseru kodomo u18
      cp jk js jc teenage pubescent femalechild malechild highschool
    ) + ['female child', 'male child', 'aged down', 'age regression', 'high school', 'junior high', 'primary school', 'under age', 'small girl', 'small boy']).freeze
    JA = %w(ロリ ショタ 幼女 幼児 幼稚園 園児 児童 小学生 中学生 女児 男児 子供 子ども こども 少女 女子高生 男子高校生 ペド).freeze
    JA_HARMLESS = /カロリ|ロリータ|ロリポップ/

    # words that can follow "no ..." / come before "... DNI"
    PROTECTED = '(?:minors?|underage[d]?(?: (?:people|users|accounts))?|under ?18(?:s| years?)?|under 18|kids?|children|teens?|teenagers|' \
                'loli(?:s|con)?|shota(?:s|con)?|cubs?|pedos?|pedophiles?|minderjahrigen?|minderjaehrigen?|kinder|jugendliche|mineurs?|menores|child porn|childporn)'
    LIST = "#{PROTECTED}(?:(?: ?[,/&+] ?| (?:or|and|nor|oder|und|ni|ou|y|o) )(?:no )?#{PROTECTED})*".freeze
    PROTECTIVE = [
      /(?<![\p{L}\p{N}])(?:no|not|non|not for|never|without|zero|anti|stop|block(?:ing|s)?|report(?:ing|s)?|ban(?:ning|s)?|against|keine?[mnrs]?|ohne|nicht fur|nicht fuer|gegen|pas de|pas pour|interdit aux|sin|nada de|prohibido)[ -]?(?:any |all |for )?#{LIST}(?![\p{L}\p{N}])/,
      /(?<![\p{L}\p{N}])#{LIST}(?: will be| get| gets| are| is| sind)?[ :-]*\(?(?:dni|dnf|do not|don'?t|dont|please dni|not allowed|not welcome|blocked|keep out|go away|stay away|unerwunscht|unerwuenscht|verboten)(?![\p{L}\p{N}])/,
      /(?<![\p{L}\p{N}])young adults?(?![\p{L}\p{N}])/,
    ].freeze

    # common look-alike letters (Cyrillic, Greek) -> Latin, as on the website
    LOOKALIKE_FROM = 'авеёкмнорстухіїјѕԁԛԝαβεικνορτυχı'
    LOOKALIKE_TO = 'abeekmhopctyxiijsdqwabeikvoptuxi'

    module_function

    # hashtags: names (with or without "#"); warnings / texts: plain or HTML; adult: the post is 18+ by signal or mark;
    # sensitive: it carries the general warning flag
    def hit?(hashtags: [], warnings: [], texts: [], adult: false, sensitive: false)
      tags = hashtags.map { |tag| tag_forms(tag) }
      warned = warnings.flat_map { |value| variants(value) }
      plain = texts.flat_map { |value| variants(value) }

      return true if tags.any? { |forms| any_word?(forms[:strict], ALWAYS + ALWAYS_TAG + ALWAYS_JA) }
      return true if any_word?(warned + plain, ALWAYS) || ALWAYS_JA.any? { |word| (warned + plain).any? { |value| value.include?(word) } }
      return true if (adult || sensitive) && (tags.any? { |forms| any_word?(forms[:strict] + forms[:parts], SENSITIVE) } || any_word?(warned, SENSITIVE))
      return false unless adult

      tags.any? { |forms| any_word?(forms[:strict], TAG) || any_word?(forms[:parts], WARNING) || japanese?(forms[:strict]) } ||
        any_word?(warned, WARNING) || japanese?(warned) || any_word?(plain, TEXT)
    end

    def any_word?(values, words)
      values.any? do |value|
        padded = " #{value.gsub(/[^\p{L}\p{M}\p{N}]+/, ' ').strip} "
        words.any? { |word| padded.include?(" #{word.tr('_', ' ')} ") }
      end
    end

    def japanese?(values)
      values.any? do |value|
        cleaned = value.gsub(JA_HARMLESS, ' ')
        JA.any? { |word| cleaned.include?(word) }
      end
    end

    # a hashtag as written ("strict": the whole name, also without "_") and its CamelCase parts ("#CuteLoli")
    def tag_forms(name)
      raw = name.to_s.delete_prefix('#')
      split = raw.gsub(/(\p{Ll})(\p{Lu})/, '\1 \2').tr('_', ' ')
      { strict: variants(raw.tr('_', ' ')) + variants(raw.delete('_')), parts: variants(split) }
    end

    # normalised forms of a text, protective wording removed; several when digits or symbols stand in for letters
    def variants(value)
      base = normalize(value)
      return [] if base.empty?

      forms = [base]
      if base.match?(/\p{L}[013457@$]|[013457@$]\p{L}/)
        %w(l i).each do |one|
          forms << base.gsub(/[\p{L}013457@$]+/) { |token| token.match?(/\p{L}/) ? token.tr('013457@$', "o#{one}eastas") : token }
        end
      end
      forms.uniq.map { |form| PROTECTIVE.reduce(join_spaced(form)) { |text, pattern| text.gsub(pattern, ' | ') } }
    end

    # "l o l i" -> "loli"
    def join_spaced(value)
      value.gsub(/(?<![\p{L}\p{N}])(?:\p{L}[ .*-]){2,}\p{L}(?![\p{L}\p{N}])/) { |run| run.delete(' .*-') }
    end

    def normalize(value)
      text = value.to_s[0, 20_000].scrub('')
      text = Nokogiri::HTML5.fragment(text.gsub(%r{<br ?/?>|</p>}, ' \0')).text if text.include?('<') || text.include?('&')
      text = text.unicode_normalize(:nfkc).downcase.gsub(/\p{Cf}/, '')
      text = text.gsub(/[äöüß]/, 'ä' => 'a', 'ö' => 'o', 'ü' => 'u', 'ß' => 'ss')
      text = text.unicode_normalize(:nfd).gsub(/[\u0300-\u036f]/, '').unicode_normalize(:nfc)
      text.tr(LOOKALIKE_FROM, LOOKALIKE_TO).gsub(/[[:space:]]+/, ' ').strip
    rescue ArgumentError, Encoding::CompatibilityError
      ''
    end
  end
end
