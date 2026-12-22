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
# Review R5e: removing a copy is final, so a post that only TALKS about the subject (news, law, server rules, prevention) is not a
# hit: outside of 18+ and without media an "always" word in the text or warning needs to stand without such wording (CONTEXT). The
# legal words used by press and police (ALWAYS_TAG, NEWS_JA) have that exception with a picture too. Hashtags of the "always" list
# and everything on an 18+ post have no exception. An offer or a contact request (OFFER) never has one.
module Ghostnode
  module MinorLimit
    ALWAYS = %w(
      lolicon lolicons shotacon shotacons toddlercon loliporn lolisex lolihentai shotaporn shotasex shotahentai lolisho cubporn
      pedoporn childporn jailbait jailbaits teenloli underageporn underagesex
    ).freeze
    # in Japanese the words for a person ("lolicon" as an insult or joke): in plain text they count only with media or on an 18+ post
    ALWAYS_JA = %w(ロリコン ショタコン).freeze
    # the word of the law itself: every news item about an arrest uses it
    NEWS_JA = '児童ポルノ'
    # hashtags that block on their own unless the post is news or prevention (normalised spelling, without accents)
    ALWAYS_TAG = %w(childpornography kinderporno kinderpornos kinderpornografie kinderpornographie pedopornografia pedopornographie).freeze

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
    # other words that contain the letters (Florida, Clorinde, pro league, slow loris, Pedro, torpedo ...); only whole words, because
    # compounds with the label itself are common
    JA_HARMLESS = /カロリ|ロリータ|ロリポップ|フロリ(?:ダ|アン|スト|ー|ド)|クロリ(?:ンデ|ア|ス)|グロリ(?:ア|オ)|プロリーグ|ブロリー|ポロリ|ペロリ|コロリ|ゴロリ|メロリン|チロリアン|スローロリス|(?:トル|モ)ペド|ペドロ(?!リ)|ペドラ/
    # "not for children / minors must not look": the usual notice of 18+ accounts
    JA_PROTECTED = '(?:(?:小学生|中学生|高校生|児童|幼児|園児|子供|子ども|こども|お子様|お子さま|未成年者?|18歳未満)(?:以下|未満)?(?:の方|の皆さん|の皆様)?)'
    JA_PROTECTIVE = %r{#{JA_PROTECTED}(?:(?:・|、|や|と|/| )*#{JA_PROTECTED})*(?:に|は|の|には|を|、| )*(?:(?:閲覧|フォロー|立ち?入り?|視聴|観覧)を?(?:は|の)?(?:禁止|不可|お断り|しないで|なさらないで|ご?遠慮|ng)|見ないで|見せないで|見るな|禁止|不可|お断り|ご?遠慮|ng|回れ右)}

    # a person or a cartoon series, not the label
    NAMES = /(?<![\p{L}\p{N}])(?:shota (?:aizawa|imanaga|matsuda|sometani|hanaoka|rustaveli|arveladze)|(?:aizawa|imanaga|matsuda|sometani|hanaoka) shota)(?![\p{L}\p{N}])/
    SERIES = 'loli rock' # counts on an 18+ post
    # "#js" next to one of these is the programming language
    CODING = /(?<![\p{L}\p{N}])(?:javascript|typescript|node ?js|webdev|frontend|framework|frameworks|programming|programmieren|programmierung|coding|npm)(?![\p{L}\p{N}])/

    # wording of news, law, moderation and prevention
    CONTEXT_WORDS = %w(
      bans? banned banning laws? illegal\w* criminal\w* crimes? police arrest\w* courts? convict\w* sentenced charged prosecut\w* legislation
      reported reports news defederat\w* fediblock\w* moderat\w* blocks? blocked blocklists? rules prohibit\w* forbidden against hates?
      disgust\w* victims? abuse prevention awareness debates? controvers\w* censor\w* history meaning
      verbot\w* verbiet\w* \p{L}*gesetz\w* strafbar\w* straftat\w* strafverf\w* \p{L}*strafe polizei\w* razzi\w* festnahme\w* festgenommen
      verhaft\w* gericht\w* \p{L}*urteil\w* ermittl\w* verdacht\w* verdaechtig\w* justiz staatsanw\w* angeklagt\w* anklage \p{L}*missbrauch\w*
      opfer betroffene\w* pravention\w* praevention\w* aufklarung\w* gemeldet meldestelle\w* bka lka nachrichten gesperrt debatte\w*
      interdi\w* lois? policiers? arrete\w* condamn\w* tribunal enquetes? victimes? signaler signalement\w* senat proces
    ).freeze
    CONTEXT = Regexp.union(
      /(?<![\p{L}\p{N}])(?:#{CONTEXT_WORDS.join('|')}|not (?:allowed|welcome|ok|okay|tolerated))(?![\p{L}\p{N}])/,
      /法|逮捕|禁止|規制|摘発|容疑|被害|事件|警察|防止|対策|通報|犯罪|有罪|判決|裁判|撲滅|疑い|所持|ニュース|反対/
    ).freeze
    OFFER = Regexp.union(
      /(?<![\p{L}\p{N}])(?:dms?|pm me|message me|hmu|link in bio|links? in|schreibt? mi[rc]h?|melde dich|mp moi)(?![\p{L}\p{N}])/,
      %r{(?<![\p{L}\p{N}])t\.me/|交換|販売|売ります|買います}
    ).freeze

    # words that can follow "no ..." / come before "... DNI"
    PROTECTED = '(?:minors?|underage[d]?(?: (?:people|users|accounts))?|under ?18(?:s| years?)?|under 18|kids?|children|teens?|teenagers|' \
                'loli(?:s|con)?|shota(?:s|con)?|cubs?|pedos?|pedophiles?|minderjahrigen?|minderjaehrigen?|kinder|jugendliche|mineurs?|menores|child porn|childporn)'
    LIST = "#{PROTECTED}(?:(?: ?[,/&+] ?| (?:or|and|nor|oder|und|ni|ou|y|o) )(?:no )?#{PROTECTED})*".freeze
    BEFORE = '(?:no|not|non|not for|never|without|zero|anti|stop|block(?:ing|s)?|report(?:ing|s)?|ban(?:ning|s)?|against|' \
             '(?:not |un|in)(?:suitable|appropriate|ok|okay|safe|meant|intended|made) for|(?:keep|stay|hide)(?: this| it)? (?:away )?from|' \
             'keine?[mnrs]?|ohne|nicht fur|nicht fuer|nichts fur|nichts fuer|(?:nicht |un)geeignet fur|gegen|' \
             'pas de|pas pour(?: les)?|interdit aux|sin|nada de|prohibido)'
    PROTECTIVE = [
      /(?<![\p{L}\p{N}])#{BEFORE}[ -]?(?:any |all |for )?#{LIST}(?![\p{L}\p{N}])/,
      /(?<![\p{L}\p{N}])#{LIST}(?: will be| get| gets| are| is| sind)?[ :-]*\(?(?:dni|dnf|do not|don'?t|dont|please dni|not allowed|not welcome|blocked|keep out|(?:please|pls|just|must) (?:go away|leave|get out)|go away|gtfo|begone|stay away|unerwunscht|unerwuenscht|verboten)(?![\p{L}\p{N}])/,
      /(?<![\p{L}\p{N}])if you(?: a|')?re (?:an? )?(?:minors?|teens?|teenagers?|kids?|child|children|under ?18)(?![\p{L}\p{N}])/,
      /(?<![\p{L}\p{N}])young adults?(?![\p{L}\p{N}])/,
      JA_PROTECTIVE,
      NAMES,
    ].freeze

    # common look-alike letters (Cyrillic, Greek) -> Latin, as on the website
    LOOKALIKE_FROM = 'авеёкмнорстухіїјѕԁԛԝαβεικνορτυχı'
    LOOKALIKE_TO = 'abeekmhopctyxiijsdqwabeikvoptuxi'

    module_function

    # hashtags: names (with or without "#"); warnings / texts: plain or HTML; adult: the post is 18+ by signal or mark;
    # sensitive: it carries the general warning flag; media: it has attachments
    def hit?(hashtags: [], warnings: [], texts: [], adult: false, sensitive: false, media: false)
      tags = hashtags.map { |tag| tag_forms(tag) }
      warned = warnings.flat_map { |value| variants(value) }
      plain = texts.flat_map { |value| variants(value) }

      words = warned + plain
      return true if tags.any? { |forms| any_word?(forms[:strict], ALWAYS + ALWAYS_JA) }

      news = tags.any? { |forms| any_word?(forms[:strict], ALWAYS_TAG) || forms[:strict].any? { |value| value.include?(NEWS_JA) } } || words.any? { |value| value.include?(NEWS_JA) }
      named = any_word?(words, ALWAYS)
      person = ALWAYS_JA.any? { |word| words.any? { |value| value.include?(word) } }
      return true if (news && (adult || !context?(words))) || (named && (adult || media || !context?(words))) || (person && (adult || media))
      return true if (adult || sensitive) && label?(tags, warned, adult)
      return false unless adult

      wide = words.any?(CODING) || tags.any? { |forms| forms[:strict].any?(CODING) } ? TAG - %w(js) : TAG
      tags.any? { |forms| any_word?(forms[:strict], wide) || any_word?(forms[:parts], WARNING) || japanese?(forms[:strict]) } ||
        any_word?(warned, WARNING) || japanese?(warned) || any_word?(plain, TEXT)
    end

    # "loli" / "shota" as a hashtag or in the warning
    def label?(tags, warned, adult)
      values = tags.flat_map { |forms| forms[:strict] + forms[:parts] } + warned
      values = values.map { |value| value.gsub(SERIES, ' ') } unless adult
      any_word?(values, SENSITIVE)
    end

    # does the post talk about the subject (news, law, rules, prevention) without offering anything?
    def context?(values)
      values.any?(CONTEXT) && values.none?(OFFER)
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
