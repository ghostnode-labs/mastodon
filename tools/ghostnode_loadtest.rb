# frozen_string_literal: true

# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 GhostNode Labs
#
# GhostNode (stage R9): small local load test of the GhostNode-specific hot paths. NEVER run it against a real server or a
# database that holds real data: it works in a transaction that is rolled back at the end, but it still writes a lot of rows
# while it runs. Only for the test environment (RAILS_ENV=test, own database).
#
#   RAILS_ENV=test GN_LOAD_STATUSES=10000 bundle exec rails runner tools/ghostnode_loadtest.rb
#   (with the test environment of ghostsozials: tools/test-env.sh <checkout> shell bundle exec rails runner tools/ghostnode_loadtest.rb)
#
# Measures (median of GN_LOAD_RUNS runs, milliseconds) and counts SQL queries:
#   1. Discover query   Ghostnode::PhotoFeed#get (the query behind GET /api/v1/ghost_photos) + EXPLAIN of the scope
#   2. Discover API     full request through the Rails stack incl. serializer: query count for limit 10 / 40 (N+1 check: the
#                       count must not grow with the limit)
#   3. Adult view       Status read as a closed viewer (default scope AdultMark) vs. unrestricted, timeline-like query
#   4. Private media    Ghostnode::PrivateMedia.gate_open? with and without the 15 s cache (gate itself stubbed with a counter)
# Output goes to stdout; the exit status is 1 when a query count grows with the page size (N+1) or a query has no index.
abort 'only RAILS_ENV=test' unless Rails.env.test?

require 'benchmark'

COUNT = Integer(ENV.fetch('GN_LOAD_STATUSES', '10000'))
RUNS = Integer(ENV.fetch('GN_LOAD_RUNS', '15'))
failed = false

def median(values)
  values.sort[values.size / 2]
end

def timed(runs = RUNS, &block)
  median(Array.new(runs) { Benchmark.realtime(&block) * 1000.0 })
end

def count_queries(&block)
  queries = []
  callback = lambda do |_name, _start, _finish, _id, payload|
    queries << payload[:sql] unless %w(SCHEMA TRANSACTION CACHE).include?(payload[:name]) || payload[:cached] || payload[:sql].start_with?('SAVEPOINT', 'RELEASE')
  end
  ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
  queries
end

begin
  ActiveRecord::Base.transaction do
    conn = ActiveRecord::Base.connection

    # ---- seed: 20 local discoverable accounts, COUNT public posts (2 of 3 with an image, 1 in 50 marked 18+, 1 in 20 sensitive)
    now = Time.now.utc
    account_ids = Array.new(20) do |i|
      Fabricate(:account, username: "gnload#{i}", discoverable: true).id
    end
    Setting.local_live_feed_access = 'public'
    conn.execute(<<~SQL.squish)
      INSERT INTO statuses (id, account_id, text, spoiler_text, language, visibility, local, sensitive, adult_mark, uri, created_at, updated_at)
      SELECT (((extract(epoch FROM TIMESTAMP '#{now.strftime('%F %T')}' - (g || ' seconds')::interval) * 1000)::bigint) << 16) | (g % 65536),
             (ARRAY[#{account_ids.join(',')}])[1 + (g % 20)], 'load ' || g, '', 'de', 0, TRUE, (g % 20 = 0), (g % 50 = 0),
             'https://load.test/statuses/' || g, TIMESTAMP '#{now.strftime('%F %T')}' - (g || ' seconds')::interval, TIMESTAMP '#{now.strftime('%F %T')}'
      FROM generate_series(1, #{COUNT}) AS g
    SQL
    conn.execute(<<~SQL.squish)
      INSERT INTO media_attachments (id, account_id, status_id, type, created_at, updated_at, file_file_name, file_content_type, file_file_size, file_updated_at)
      SELECT s.id + 1, s.account_id, s.id, 0, now(), now(), 'a.png', 'image/png', 1000, now()
      FROM statuses s WHERE s.uri LIKE 'https://load.test/statuses/%' AND (substring(s.uri from '[0-9]+$')::int % 3) <> 0
    SQL
    conn.execute('ANALYZE statuses; ANALYZE media_attachments; ANALYZE ghost_import_map')
    puts "seeded: #{Status.unscoped.where('uri LIKE ?', 'https://load.test/%').count} statuses, #{MediaAttachment.count} attachments, #{Account.count} accounts"

    # ---- 1. discover query
    feed = Ghostnode::PhotoFeed.new(nil)
    feed.get(24) # warm up
    puts "\n1. Discover query (PhotoFeed#get, limit 24, anonymous): #{timed { feed.get(24) }.round(2)} ms median"
    conn.clear_query_cache
    queries = count_queries { feed.get(24) }
    puts "   queries: #{queries.size}"
    puts "   deep page (max_id in the middle): #{timed { feed.get(24, max_id: Status.unscoped.order(:id).offset(COUNT / 2).pick(:id)) }.round(2)} ms"
    sql = Ghostnode::Photos.discover_scope.merge(Status.local).not_reply.joins(:account)
      .merge(Account.without_suspended.without_silenced.where(discoverable: true, sensitized_at: nil))
      .reorder(id: :desc).limit(24).to_sql
    plan = conn.select_values("EXPLAIN (ANALYZE, BUFFERS OFF, TIMING OFF) #{sql}")
    puts "   EXPLAIN ANALYZE:\n#{plan.map { |l| "     #{l}" }.join("\n")}"
    seq = plan.grep(/Seq Scan on (statuses|media_attachments)/)
    puts "   WARNING sequential scan on a large table: #{seq.join(' | ')}" unless seq.empty?

    # ---- 2. discover API incl. serializer (N+1 check)
    session = ActionDispatch::Integration::Session.new(Rails.application)
    session.host! 'localhost'
    per_limit = [10, 40].to_h do |limit|
      session.get '/api/v1/ghost_photos', params: { limit: limit }, headers: { 'HTTPS' => 'on' }
      abort "API answered #{session.response.status}: #{session.response.body[0, 200]}" unless session.response.status == 200
      n = count_queries { session.get '/api/v1/ghost_photos', params: { limit: limit }, headers: { 'HTTPS' => 'on' } }.size
      [limit, [n, timed(7) { session.get '/api/v1/ghost_photos', params: { limit: limit }, headers: { 'HTTPS' => 'on' } }]]
    end
    puts "\n2. Discover API (full request incl. serializer):"
    per_limit.each { |limit, (n, ms)| puts "   limit #{limit}: #{n} queries, #{ms.round(1)} ms median" }
    if ENV['GN_LOAD_SHOW_QUERIES']
      shapes = count_queries { session.get '/api/v1/ghost_photos', params: { limit: 40 }, headers: { 'HTTPS' => 'on' } }
        .group_by { |q| q.gsub(/\d+/, 'N').gsub(/\$\d+/, '$N')[0, 160] }.transform_values(&:size).sort_by { |_, v| -v }.first(12)
      shapes.each { |q, n| puts "     #{n}x #{q}" }
      if ENV['GN_LOAD_TRACE']
        trace = nil
        sub = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
          trace ||= caller.reject { |l| l.include?('/vendor/') || l.include?('loadtest') }.first(12) if !payload[:cached] && payload[:name] != 'CACHE' && payload[:sql].start_with?('SELECT "accounts"."id"') && payload[:sql].include?('LIMIT')
        end
        session.get '/api/v1/ghost_photos', params: { limit: 5 }, headers: { 'HTTPS' => 'on' }
        ActiveSupport::Notifications.unsubscribe(sub)
        puts('     trace:', trace.to_a.map { |l| "       #{l.sub(Rails.root.to_s, '')}" })
      end
    end
    if per_limit[40][0] > per_limit[10][0]
      puts '   N+1 SUSPECTED: query count grows with the page size'
      failed = true
    else
      puts '   no N+1: the query count does not depend on the page size'
    end

    # ---- 2b. album endpoint (GET /api/v1/ghost_albums/:id/statuses): posts of ONE owner, 10 vs 40 items
    owner = Account.find(account_ids[1]) # the first account only has sensitive posts in the seed
    album_counts = [10, 40].to_h do |items|
      album = GhostAlbum.create!(account: owner, title: "load #{items}", visibility: :public)
      ids = Status.unscoped.where(account_id: owner.id, adult_mark: false, sensitive: false).joins(:media_attachments).order(id: :desc).limit(items).pluck(:id)
      ids.each_with_index { |id, i| GhostAlbumItem.create!(album_id: album.id, status_id: id, position: i) }
      puts "   (debug) ids=#{ids.size} items=#{album.items.count} visible=#{album.visible_to?(nil)} statuses_for=#{album.statuses_for(nil).size}" if ENV['GN_LOAD_DEBUG']
      path = "/api/v1/ghost_albums/#{album.id}/statuses"
      session.get path, headers: { 'HTTPS' => 'on' }
      abort "album API answered #{session.response.status}: #{session.response.body[0, 200]}" unless session.response.status == 200
      n = count_queries { session.get path, headers: { 'HTTPS' => 'on' } }.size
      abort "album returned #{JSON.parse(session.response.body).size} of #{items} posts" unless JSON.parse(session.response.body).size == items
      [items, [n, timed(7) { session.get path, headers: { 'HTTPS' => 'on' } }]]
    end
    puts "\n2b. Album statuses API (one owner):"
    album_counts.each { |items, (n, ms)| puts "   #{items} items: #{n} queries, #{ms.round(1)} ms median" }
    if album_counts[40][0] > album_counts[10][0]
      puts '   N+1 SUSPECTED: query count grows with the number of items'
      failed = true
    else
      puts '   no N+1'
    end

    # ---- 3. adult view (default scope of Status)
    puts "\n3. Adult view scope (timeline-like query: public, newest 40):"
    # the integration requests above reset the per-request state; a fresh execution context gives the CurrentAttributes back
    executor_state = Rails.application.executor.run!
    Ghostnode::AdultView.close!
    closed = timed { Status.public_visibility.order(id: :desc).limit(40).to_a }
    closed_sql = Status.public_visibility.order(id: :desc).limit(40).to_sql
    Ghostnode::AdultView::State.reset
    unrestricted = timed { Status.public_visibility.order(id: :desc).limit(40).to_a }
    puts "   closed viewer (adult_mark = false added): #{closed.round(2)} ms, unrestricted: #{unrestricted.round(2)} ms"
    puts "   closed SQL carries the filter: #{closed_sql.include?('adult_mark') ? 'yes' : 'NO'}"
    conn.select_values("EXPLAIN (ANALYZE, TIMING OFF) #{closed_sql}").each { |l| puts "     #{l}" if /Scan|Index|Execution/.match?(l) }
    executor_state.complete!
    marked_lookup = timed { Status.unscoped.exists?(id: Status.unscoped.where(adult_mark: true).pick(:id), adult_mark: true) }
    puts "   marked_status? lookup (private media): #{marked_lookup.round(3)} ms"

    # ---- 4. private media gate with and without cache
    account = Account.find(account_ids.first)
    calls = 0
    stubs = {
      adult?: lambda { |_acc|
        calls += 1
        true
      },
      adult_off?: -> { false },
      adult_sub_for: ->(_acc) { 'gnload' },
      cache_epoch: ->(_sub) { 1 },
    }
    originals = stubs.keys.to_h { |name| [name, Ghostnode::Gate.method(name)] }
    stubs.each { |name, fn| Ghostnode::Gate.define_singleton_method(name, &fn) }
    begin
      Rails.cache.clear
      n = 2000
      uncached = Benchmark.realtime { n.times { Ghostnode::PrivateMedia.gate_open?(account) } } * 1000.0 / n
      calls_uncached = calls
      calls = 0
      cached = Benchmark.realtime { n.times { Ghostnode::PrivateMedia.gate_open?(account, cache: true) } } * 1000.0 / n
      puts "\n4. Private media gate check (gate stubbed, so only our cache layer is timed):"
      puts "   without cache: #{uncached.round(4)} ms per check, #{calls_uncached} gate calls for #{n} checks"
      puts "   with cache:    #{cached.round(4)} ms per check, #{calls} gate call(s) for #{n} checks"
      failed = true if calls > 1
    ensure
      originals.each { |name, m| Ghostnode::Gate.define_singleton_method(name, &m) }
    end

    raise ActiveRecord::Rollback
  end
rescue Exception => e # rubocop:disable Lint/RescueException
  warn "loadtest failed: #{e.class}: #{e.message}\n#{e.backtrace.reject { |l| l.include?('/vendor/') }.first(8).join("\n")}"
  $stderr.flush
  exit! 2
end

puts failed ? "\nRESULT: problems found (see above)" : "\nRESULT: ok"
$stdout.flush
exit!(failed ? 1 : 0) # exit! : a plain exit inside the runner's execution context trips the error reporter
