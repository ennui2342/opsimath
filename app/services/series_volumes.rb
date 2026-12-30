# A story series as Mark sees it on its page: every book in it, in order
# (SeriesOrder) — those in the catalogue (WorkSeries) and, when the series is
# tied to ISFDB, every book-length title ISFDB files there or in a series
# inside it (Vorkosigan Universe has all of Cordelia's and Miles's) — each
# with where it stands for him. ISFDB's list from isfdb-adapter (cached a
# day); an omnibus in another language filed in the series (Le cycle de
# Tiamat) is left out.
class SeriesVolumes
  # `series_id`, `series_name`: the ISFDB series it's filed in itself, when
  # that's one inside this. `extra`: filed there, but not one of the series
  # itself (series_itself).
  Entry = Struct.new(:title_id, :position, :title, :authors, :year, :cover_url, :work, :status,
                     :released, :series_id, :series_name, :extra, :main_id, keyword_init: true)
  # status: :owned | :wanted | :catalogued (in the catalogue, neither) | :missing (not in the catalogue)

  # Which of the books sharing a number is that book of the series: the novel
  # rather than a tie-in novella (Old Man's War, not Questions for a Soldier)
  # or an omnibus. Unlisted (an anthology, a collection): between.
  RANK = Hash.new(1).merge("NOVEL" => 0, nil => 0, "OMNIBUS" => 2, "CHAPBOOK" => 3).freeze

  # `order`: :isfdb or :publication.
  attr_reader :series, :entries, :isfdb_id, :complete, :order

  def self.for(series) = new(series).tap(&:load)

  def initialize(series)
    @series = series
  end

  def load
    @isfdb_id = @series.isfdb_series_id || inferred_isfdb_id
    volumes, tree = @isfdb_id ? fetch : nil
    @complete = !volumes.nil?
    @tree = tree || {}
    members = WorkSeries.where(series: [ @series, *Series.where(isfdb_series_id: inside) ])
                        .includes(:series, work: WorksController::CARD_INCLUDES).to_a
                        .sort_by { |ws| ws.series_id == @series.id ? 1 : 0 }.uniq(&:work_id) # in both: the one inside has its number
    # A member not yet linked to its ISFDB title is matched by title.
    @members_by_title = members.map(&:work).group_by { |w| WorkMatcher.key(WorkMatcher.short(w.title.to_s.sub(/\s*\([^()]*\)\s*\z/, ""))) }
    @volume_title_ids = Array(volumes).map { |v| v["external_id"].to_s }
    # One entry per book: ISFDB can file two titles of the same book in a
    # series (Succession's two "The Risen Empire", 23644 and 1337737), and
    # the second would claim Mark's book again by title.
    volumes = Array(volumes).select { |v| english?(v) }
    @itself = series_itself(volumes)
    from_isfdb = volumes.map { |v| from_volume(v) }
    # The same book filed twice, once with its number: it's in the series.
    itself = from_isfdb.reject(&:extra).flat_map { |e| [ e.work, e.main_id ] }.compact.to_set
    from_isfdb.each { |e| e.extra = false if itself.include?(e.work) || itself.include?(e.main_id) }
    from_isfdb = from_isfdb.sort_by.with_index { |e, i| [ works_by_title_id.key?(e.title_id.to_s) ? 0 : 1, i ] }
                           .uniq { |e| e.work ? "work:#{e.work.id}" : "title:#{e.title_id}" }
    # Two translations of one are one book (The Tower of Swallows, The Tower
    # of the Swallow): Mark's, else the first.
    mine = from_isfdb.select(&:work).filter_map(&:main_id).to_set
    from_isfdb = from_isfdb.reject { |e| e.work.nil? && mine.include?(e.main_id) }.uniq { |e| e.work || e.main_id.nil? ? e : e.main_id }
    known = from_isfdb.filter_map(&:work).to_set
    from_catalogue = members.reject { |ws| known.include?(ws.work) }.map do |ws|
      Entry.new(position: ws.position, title: ws.work.title, authors: ws.work.authors.map(&:name), work: ws.work,
                released: ws.work.original_publication_year.to_s, series_id: ws.series.isfdb_series_id,
                title_id: ws.work.work_identifiers.find { |i| i.id_type == "isfdb_title" }&.value&.to_i)
    end
    positions = members.to_h { |ws| [ ws.work_id, ws.position ] }
    all = (from_isfdb + from_catalogue).each do |e|
      e.position = positions[e.work.id] if e.work && positions[e.work.id]
      e.status = status_of(e)
      e.series_name = @tree.dig(e.series_id, "name") if e.series_id != @isfdb_id
    end
    ordering = SeriesOrder.new(all, root: @isfdb_id, tree: @tree)
    @entries = ordering.entries
    @order = ordering.basis
    self
  end

  # What collecting the series wants: the gaps in the series itself.
  def missing = entries.select { |e| !e.extra && %i[missing catalogued].include?(e.status) }

  # The books of this series itself, not of one inside it.
  def own = entries.select { |e| e.series_name.nil? && !e.extra }

  private

  # -> [ISFDB's titles, the series they're in: id => { "name", "parent_id", "parent_position" }]
  def fetch
    Rails.cache.fetch("isfdb/series/#{@isfdb_id}/typed", expires_in: 1.day, skip_nil: true) do
      client = ::Isfdb::Client.new
      volumes = client.series_volumes(@isfdb_id)
      ids = Array(volumes).filter_map { |v| v["series_id"] }.uniq - [ @isfdb_id ]
      rows = ids.any? ? client.series_parents(ids) : nil
      volumes && [ volumes, Array(rows).index_by { |r| r["id"] } ]
    end
  rescue ::Isfdb::ServiceError, Net::OpenTimeout, Net::ReadTimeout => e
    Rails.logger.warn("series volumes #{@isfdb_id}: #{e.class}: #{e.message}")
    nil
  end

  # The ISFDB series inside this one: the tree also has those above it.
  def inside
    @tree.keys.select do |id|
      up = @tree.dig(id, "parent_id")
      seen = [ id ]
      while up && up != @isfdb_id && seen.exclude?(up)
        seen << up
        up = @tree.dig(up, "parent_id")
      end
      id != @isfdb_id && up == @isfdb_id
    end
  end

  # One not tied to ISFDB: the one ISFDB series its books' own printings all
  # name. Not any printing holding the book: a Hugo Voter Packet has whole
  # novels in it, and is in a series of its own.
  def inferred_isfdb_id
    ids = @series.works.includes(:provider_editions, :work_identifiers).flat_map(&:own_isfdb_printings).filter_map(&:series_id).uniq
    ids.first if ids.one?
  end

  def english?(v) = v["language"].blank? || AddBook::EditionCards::ENGLISH.include?(v["language"].downcase)

  def from_volume(v)
    title_id = v["external_id"].to_i
    position = v["position"].to_d.nonzero?
    by_title = ->(t) { @members_by_title[WorkMatcher.key(WorkMatcher.short(t.to_s.sub(/\s*\([^()]*\)\s*\z/, "")))]&.then { it.one? ? it.first : nil } }
    Entry.new(title_id:, position:, title: v["title"], authors: Array(v["authors"]), released: v["release_date"].to_s,
              year: v["release_date"].to_s[/\A\d{4}/]&.to_i, cover_url: v["cover_url"].to_s.split("|").first.presence,
              series_id: v["series_id"] || @isfdb_id, main_id: v["main_title_id"], extra: @itself.exclude?(title_id),
              work: works_by_title_id[title_id.to_s] || by_title.(v["title"]))
  end

  # The titles (ids) that are the series itself, which collecting it fills in;
  # the rest of what ISFDB files there is `extra`: omnibuses, companions,
  # tie-ins. ISFDB's numbers say which: Morgaine is #1 to #4, and its two
  # omnibuses and a gamebook (Witchfires of Leth) have none. They can be of any
  # sort, as a series can be novellas (Murderbot) or anthologies. A series
  # without numbers is its novels; a page with neither, its collections.
  # Checked against all 431 of Mark's series, 2026-12-30.
  def series_itself(volumes)
    books = volumes.group_by { |v| v["series_id"] }.values.flat_map do |filed|
      numbered = filed.select { |v| v["position"].to_d.nonzero? }
      next filed.select { |v| RANK[v["type"]].zero? } if numbered.empty?

      numbered.group_by { |v| v["position"].to_d }.values.flat_map do |same|
        best = same.map { |v| RANK[v["type"]] }.min
        same.select { |v| RANK[v["type"]] == best }
      end
    end
    (books.presence || volumes.select { |v| RANK[v["type"]] == 1 && v["type"] != "NONFICTION" }).map { |v| v["external_id"].to_i }.to_set
  end

  def works_by_title_id
    @works_by_title_id ||= WorkIdentifier.where(id_type: "isfdb_title", value: @volume_title_ids).includes(work: WorksController::CARD_INCLUDES)
                                         .to_h { |i| [ i.value, i.work ] }
  end

  def status_of(entry)
    return :missing unless entry.work

    statuses = entry.work.statuses
    return :owned if statuses.include?(:owned)
    return :wanted if statuses.include?(:wanted)

    :catalogued
  end
end
