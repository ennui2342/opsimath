# Fills ProviderEdition with the editions one provider knows for each
# catalogued work, and records the provider's id for the work as a
# WorkIdentifier (docs/CATALOG.md, "Architecture review", "Providers").
# Run once per provider with the :known_editions capability.
#
# A thread pool for the provider calls, persisted afterwards, bounded by a
# wall-clock deadline; whatever a truncated run didn't reach is still due
# next time. A work is re-queried when the provider has never been asked,
# after max_age, or when the work's own ISBNs change; a provider failure
# leaves it due. Rows are upserted by (work, provider, provider_id), so an
# edition keeps its row id across refreshes; other providers' rows are
# never touched.
class KnownEditionsRefresh
  # Per-provider pacing. Open Library's client spaces every request a
  # second apart, so one thread; a first pass over the catalogue takes a
  # few nights, after which only due works are fetched.
  SETTINGS = {
    # refetch_before: printings fetched before then are fetched again —
    # every work due once more, over as many nights as it takes (ISFDB:
    # isfdb-adapter began naming each printing's series and line, and
    # counting anthologies as books, 2026-11-08). Self-expiring.
    # 2026-11-12: again, for printings by each linked ISFDB title, not just ISBN.
    # 2026-11-14: again, keeping each printing's own title (provider_work_id)
    # now that isfdb-adapter gives an omnibus printing the omnibus's, not a
    # novel's in it.
    "isfdb" => { pool_size: 6, deadline: 15.minutes, max_age: 7.days, refetch_before: Time.utc(2026, 11, 14, 0) },
    "openlibrary" => { pool_size: 1, deadline: 20.minutes, max_age: 30.days, refetch_before: nil },
    # A daily allowance, about 1,000 requests, at nearly four a book. 125 is
    # half of it: 200 would have been 750, and left the 04:20 job nothing
    # after a busy day (2027-01-01).
    "googlebooks" => { pool_size: 2, deadline: 10.minutes, max_age: 30.days, refetch_before: nil, per_run: 125 }
  }.freeze
  # A book a provider hasn't found is asked again weekly whatever its
  # max_age — so one a provider adds later is picked up then.
  UNLINKED_RETRY = 7.days
  # A book not out yet is asked about weekly too: its date moves.
  UNRELEASED_RETRY = 7.days
  # With more books than this never asked about, a provider is new, or was
  # away: what it finds is stored but not announced, or the digest would list
  # the whole catalogue. Nor for a book asked about on its own, as it's wanted:
  # six old ones were "found in Google Books" that way (2026-12-31).
  FIRST_PASS = 100
  # Every one of this many failing is the provider's fault, and an alert.
  ALL_FAILED = 10
  CROSS_ISBNS = 5
  # Works a provider found nothing for before the lookup last improved are
  # asked again on the next run rather than waiting out their retry —
  # bump it when lookups get better. Self-expiring: every refresh after it
  # is newer. 2026-11-03 title + author matching; 2026-11-08 ISFDB's single
  # publication for anthologies, nonfiction and magazines.
  TITLE_FALLBACK_SINCE = Time.utc(2026, 11, 8, 12).freeze
  # Printings fetched before isfdb-adapter named each printing's series
  # (and its line, and counted anthologies as books) are fetched again:
  # every ISFDB work is due once more, over as many nights as it takes.
  UPDATED_COLUMNS = %i[isbn13 isbn10 title publisher binding publish_date language page_count cover_url cover_artist
                       pub_series_id pub_series_name pub_series_num series_id series_name series_num
                       author_names author_ids provider_work_id updated_at].freeze

  Result = Struct.new(:provider, :works, :due, :refreshed, :truncated, :error, keyword_init: true) do
    def to_s = error ? "#{provider}: FAILED #{error.class}: #{error.message}" : "#{provider}: works=#{works} due=#{due} refreshed=#{refreshed}#{' TRUNCATED' if truncated}"
  end

  def self.run(provider:, **) = new(provider:, **).run

  # Each provider on its own: one failing doesn't stop the others, or what
  # the caller does next. Its result carries the error, for the caller to raise.
  def self.run_all
    Providers.with(:known_editions).map do |provider|
      run(provider:)
    rescue StandardError => e
      Result.new(provider: provider.name, error: e)
    end
  end

  # One work, now, from every provider, due or not — a book just wanted, so
  # its bargain-hunting page isn't empty until the night.
  def self.refresh_work(work)
    work = Work.includes(:want, :provider_editions, { work_contributors: :contributor }, editions: :edition_identifiers).find(work.id)
    Providers.with(:known_editions).each { |provider| new(provider:).refresh_one(work) }
  end

  def refresh_one(work)
    return if work.periodical_issue # its printings come from its magazine (Periodicals::Sync)

    isbns = source_isbns(work)
    ids = WorkIdentifier.where(work:, id_type: @id_type).pluck(:value)
    known = fetch(work, isbns, ids) or return
    @first_pass = first_pass?
    persist(work, known, isbns)
  end

  def initialize(provider:, **overrides)
    @provider = provider
    settings = SETTINGS.fetch(provider.name).merge(overrides)
    @pool_size, @deadline, @max_age, @refetch_before = settings.values_at(:pool_size, :deadline, :max_age, :refetch_before)
    @per_run = settings[:per_run]
    @id_type = provider.class::WORK_ID_TYPE
  end

  def run
    works = Work.books.includes(:want, :provider_editions, { work_contributors: :contributor }, editions: :edition_identifiers).to_a
    unreleased = UnreleasedCovers.unreleased.distinct.pluck(:work_id).to_set
    isbns_by_id = works.to_h { |w| [ w.id, source_isbns(w) ] }
    refreshes = ProviderEditionRefresh.where(provider: @provider.name).index_by(&:work_id)
    ids_by_work = WorkIdentifier.where(id_type: @id_type).pluck(:work_id, :value).group_by(&:first).transform_values { |v| v.map(&:last) }
    found = ProviderEdition.where(provider: @provider.name).distinct.pluck(:work_id).to_set
    due = works.select do |w|
      r = refreshes[w.id]
      r.nil? || r.refreshed_at < @max_age.ago || (isbns_by_id[w.id] - r.queried_isbns).any? ||
        (unreleased.include?(w.id) && r.refreshed_at < UNRELEASED_RETRY.ago) ||
        (!found.include?(w.id) && (r.refreshed_at < UNLINKED_RETRY.ago || r.refreshed_at < TITLE_FALLBACK_SINCE)) ||
        (@refetch_before && r.refreshed_at < @refetch_before)
    end

    @first_pass = first_pass?
    if @per_run && due.size > @per_run
      Rails.logger.info("known editions refresh (#{@provider.name}): #{due.size} due, #{@per_run} tonight")
      due = due.first(@per_run)
    end

    fetched = Concurrent::Hash.new
    started = Time.current
    pool = Concurrent::FixedThreadPool.new(@pool_size)
    due.each do |work|
      pool.post do
        next if @spent || Time.current - started > @deadline # past the deadline: leave the rest due

        known = fetch(work, isbns_by_id[work.id], ids_by_work[work.id] || [])
        fetched[work.id] = known if known
      end
    end
    pool.shutdown
    truncated = !pool.wait_for_termination(@deadline + 2.minutes) || fetched.size < due.size
    pool.kill unless pool.shutdown?

    raise @last_error if fetched.empty? && due.size >= ALL_FAILED && @last_error

    works_by_id = due.index_by(&:id)
    fetched.each { |id, known| persist(works_by_id.fetch(id), known, isbns_by_id.fetch(id)) }
    Rails.logger.warn("known editions refresh (#{@provider.name}): #{due.size - fetched.size} works left for next run") if truncated
    Result.new(provider: @provider.name, works: works.size, due: due.size, refreshed: fetched.size, truncated:)
  end

  private

  def first_pass? = Work.books.where.not(id: ProviderEditionRefresh.where(provider: @provider.name).select(:work_id)).count > FIRST_PASS

  # The work's own ISBNs, ISBN-13 first, then those it was wanted under —
  # a wanted book has no edition of its own until one is owned — then a few
  # that *other* providers have given for it: a book Open Library found is
  # one ISFDB can now find by ISBN, and the other way round. Only English
  # printings of the book itself (not an omnibus containing it, not a
  # translation, which would identify a different record), and few
  # (CROSS_ISBNS): a provider tries them one at a time. And only for a book
  # this one hasn't found: one it has is asked for by its own id, and another
  # provider's wrong ISBN can't then add a different book to it.
  def source_isbns(work)
    own = work.editions.flat_map(&:edition_identifiers)
              .select { |i| i.id_type == "isbn13" || i.id_type == "isbn10" }
              .sort_by { |i| i.id_type == "isbn13" ? 0 : 1 }
              .map(&:value)
    mine = (own + Array(work.want&.seed_isbns)).uniq
    return mine if work.provider_editions.any? { |e| e.provider == @provider.name }

    cross = work.provider_editions
                .select { |e| e.provider != @provider.name && WorkMatcher.english_language?(e.language) }
                .select { |e| WorkMatcher.same_volume?(e.title, work.title) }
                .filter_map(&:isbn).uniq.first(CROSS_ISBNS)
    (mine + cross).uniq
  end

  # Providers::KnownEditions, or nil on a provider failure (left due). By
  # stored id or ISBN first; when that finds nothing, by title and author
  # — the provider's own search, WorkMatcher deciding what matches. Also when
  # an ISBN found printings but not surely which book they are (:loose_isbns).
  def fetch(work, isbns, work_ids)
    known = @provider.known_editions(isbns:, work_ids:)
    known.editions = known.editions.select { |e| alike?(e, work) }
    return known if known.work_ids.any? || (known.editions.any? && !loose_isbns?) || work.title.blank?

    named = by_title(work) or return known
    Providers::KnownEditions.new(work_ids: named.work_ids, editions: (known.editions + named.editions).uniq(&:id))
  rescue Providers::AllowanceSpent => e
    Rails.logger.warn("known editions refresh (#{@provider.name}): #{e.message}; stopping") unless @spent
    @last_error = e
    @spent = true
    nil
  rescue StandardError => e
    @last_error = e
    Rails.logger.warn("known editions refresh (#{@provider.name}): work ##{work.id} — #{e.class}: #{e.message}")
    nil
  end

  def loose_isbns? = @provider.capabilities.include?(:loose_isbns)

  # A printing with one of the book's ISBNs, but neither its title nor an
  # author of it, is somebody's mistake: Google files Brenda Jackson's
  # "Philip K. Dick" under The Book of Philip K. Dick's. Only for a
  # provider that says its ISBNs are like that (:loose_isbns).
  def alike?(edition, work)
    return true if !loose_isbns? || Array(edition.author_names).empty?

    surnames = work.authors.map { |a| WorkMatcher.surname(a.name) }
    WorkMatcher.key(WorkMatcher.short(edition.title)) == WorkMatcher.key(WorkMatcher.short(work.title)) ||
      edition.author_names.any? { |n| surnames.include?(WorkMatcher.surname(n)) }
  end

  def by_title(work)
    return unless @provider.capabilities.include?(:search_works)

    author = work.authors.first&.name
    matches = WorkMatcher.match(@provider.search_works(title: WorkMatcher.plain(work.title), author:, complete: true), title: work.title, author:)
    return if matches.empty?

    # ISFDB's search carries each title's printings; Open Library's lists
    # works, whose editions are a further call.
    editions = matches.flat_map { |m| Array(m.editions) }
    editions = matches.flat_map { |m| @provider.known_editions(isbns: [], work_ids: [ m.id ]).editions } if editions.empty?
    Providers::KnownEditions.new(work_ids: matches.map(&:id), editions: editions.uniq(&:id))
  end

  def collecting = @collecting ||= CollectingProfile.current

  def newsworthy?(printing, wanted)
    return false unless printing.physical?
    return false if printing.book_club? && collecting.exclude_book_clubs

    wanted || (printing.year.present? && printing.year >= Date.current.year - 1)
  end

  def persist(work, known, isbns)
    now = Time.current
    rows = known.editions.map { |e| row(work, e, now) }.uniq { |r| r[:provider_id] }
    had_ids = work.provider_editions.where(provider: @provider.name).pluck(:provider_id)
    had_links = work.work_identifiers.where(id_type: @id_type).pluck(:value)
    rejected = work.work_identifiers.where(id_type: "#{@id_type}_rejected").pluck(:value)
    return if suddenly_empty?(work, rows, had_ids, had_links - rejected)

    # Everything it has ever listed for the book: one that goes and comes
    # back isn't new (Google's answers vary from one minute to the next).
    seen = ProviderEditionRefresh.find_by(work:, provider: @provider.name)&.seen_ids.to_a | had_ids

    ProviderEdition.transaction do
      if rows.any?
        ProviderEdition.upsert_all(rows, unique_by: [ :work_id, :provider, :provider_id ],
                                         update_only: UPDATED_COLUMNS, record_timestamps: false)
      end
      work.provider_editions.where(provider: @provider.name).where.not(provider_id: rows.map { |r| r[:provider_id] }).delete_all
      ProviderEditionRefresh.upsert({ work_id: work.id, provider: @provider.name, refreshed_at: now, queried_isbns: isbns,
                                      seen_ids: seen | rows.map { |r| r[:provider_id] } },
                                    unique_by: [ :work_id, :provider ])
    end
    links = link(work.reload, known, rejected)
    # "Found": the work's first link to the provider — not another title
    # added to one it had (Mark, 2026-11-15: 17 of 18 "found in ISFDB" were).
    record_events(work, had_links.empty? ? links - rejected : [], seen.empty? ? [] : rows.reject { |r| seen.include?(r[:provider_id]) })
  end

  # Nothing, for a book linked to the provider whose editions it gave before:
  # its fault, not news. Google Books answered every search with nothing, as
  # a success, in October 2026, which would have deleted them all. They stay,
  # and the book stays due.
  def suddenly_empty?(work, rows, had_ids, links)
    return false if rows.any? || had_ids.empty? || links.empty?

    Rails.logger.warn("known editions refresh (#{@provider.name}): nothing for work ##{work.id}, which had #{had_ids.size}; kept")
    true
  end

  # The work's links to the provider, now its printings are stored. ISFDB:
  # its title records are its editions' printings' (Isfdb::WorkLinks) —
  # the lookup's own answer only when the editions can't say (a wanted
  # book, or one found by title search with no ISBN). Other providers: the
  # lookup's, added to what's there.
  def link(work, known, rejected)
    if @id_type == Isfdb::WorkLinks::ID_TYPE && Isfdb::WorkLinks.new(client: nil).title_records(work).present?
      Isfdb::WorkLinks.sync(work)
    else
      (known.work_ids - rejected).each { |value| work.work_identifiers.find_or_create_by!(id_type: @id_type, value:) { |i| i.source = "isbn_lookup" } }
    end
    work.work_identifiers.where(id_type: @id_type).pluck(:value)
  end

  # For the catalogue morning digest: a book newly linked to this provider,
  # and new printings of a book it already knew — not a first fill, which
  # the link already says. Only printings worth hearing about: for a wanted
  # book, any physical, non-book-club printing (a new cover to hunt); for
  # the rest, one from this year or last (a new edition out). A provider's
  # list growing with older printings — ISFDB cataloguing a 1972 Ace, or a
  # fuller lookup — is stored silently (2026-11-08: the first digest
  # announced "411 new printings across 96 books", nearly all old).
  def record_events(work, new_links, new_rows)
    return if @first_pass

    label = Providers.label(@provider.name)
    wanted = work.want.present?
    if new_links.any?
      CatalogueEvent.record(kind: "linked", origin: "known_editions", work:, details: { provider: @provider.name, wanted: },
                            summary: "#{work.title} found in #{label}")
    end
    new_rows = new_rows.select { |r| newsworthy?(ProviderEdition.new(r.except(:created_at, :updated_at)), wanted) }
    return if new_rows.empty?

    printings = new_rows.map { |r| [ r[:publisher], r[:publish_date].to_s[0, 4].presence ].compact.join(" ") }.uniq
    CatalogueEvent.record(kind: "new_printings", origin: "known_editions", work:,
                          details: { provider: @provider.name, wanted:, count: new_rows.size, printings:,
                                     provider_ids: new_rows.map { |r| r[:provider_id] } },
                          summary: "#{work.title}: #{new_rows.size} new #{'edition'.pluralize(new_rows.size)} known in #{label} (#{printings.join(', ')})")
  end

  def row(work, edition, now)
    {
      work_id: work.id, provider: @provider.name, provider_id: edition.id,
      isbn13: edition.isbn13, isbn10: edition.isbn10, title: edition.title, publisher: edition.publisher,
      binding: edition.binding, publish_date: edition.publish_date, language: edition.language,
      page_count: edition.page_count, cover_url: edition.cover_url, cover_artist: edition.cover_artist,
      pub_series_id: edition.pub_series_id, pub_series_name: edition.pub_series_name, pub_series_num: edition.pub_series_num,
      series_id: edition.series_id, series_name: edition.series_name, series_num: edition.series_num,
      author_names: Array(edition.author_names), author_ids: Array(edition.author_ids),
      provider_work_id: edition.work_id,
      created_at: now, updated_at: now
    }
  end
end
