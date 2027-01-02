# Files books in their story series from ISFDB (docs/CATALOG.md, "Series
# from ISFDB"): a book's ISFDB printings name its title's series and its
# number there (KnownEditionsRefresh stores them): the only source of series
# since 2026-12-29. Until 2026-11-08 they came only from the Goodreads
# import, and Add a book set none — The Snow
# Queen sat outside The Snow Queen Cycle while its sequels were in it.
#
# Adds what's missing, and takes a book out of a series ISFDB no longer files
# it in, when its printings name another (#strays). A book already in the
# series keeps its position (only an empty one is filled). The series is the one already tied to that ISFDB
# series, else one with the same name (a Goodreads-made one, which then
# gets tied to it), else one whose name is contained in ISFDB's or the
# other way round ("Confluence" / "The Book of Confluence") *and* whose
# books are all in that ISFDB series, else a new one. Never matched by the
# series a book's siblings are in alone: ISFDB files books in sub-series
# (Rincewind, within Discworld), and its numbers there aren't the parent's.
class WorkSeriesSync
  Change = Struct.new(:work, :series_name, :position, :action, keyword_init: true) # action: :add | :position | :remove

  def self.run(works = Work.all) = new.run(works)

  # Dry run: the changes `run` would make.
  def self.plan(works = Work.all) = new.plan(works)

  # -> number of books filed (or positions filled, or taken out of a series)
  def run(works)
    each_book(works).count { |work| [ sync(work), leave(work).any? ].any? }
  end

  def plan(works)
    each_book(works).flat_map do |work|
      [ change_for(work) ].compact + strays(work).map { |ws| Change.new(work:, series_name: ws.series.name, position: ws.position, action: :remove) }
    end
  end

  # The ISFDB series a book is in that none of its own printings name, when
  # they name another: ISFDB moved it, or the filing came from a title record
  # it's no longer linked to (The Caves of Steel, still in its abridgements'
  # series, 2027-01-02). Printings naming no series say nothing (Corgi's New
  # Writings in SF 7, 2026-11-16). Not an omnibus: ISFDB rarely files one in
  # its books' series (The Book of Morgaine).
  def strays(work)
    return [] if work.literary_form == "omnibus"

    named = own_printings(work).filter_map(&:series_id)
    return [] if named.empty?

    work.work_series.select { |ws| ws.series.isfdb_series_id && named.exclude?(ws.series.isfdb_series_id) }
  end

  # -> the filings removed
  def leave(work, origin: "work_series_sync", why: "ISFDB files it elsewhere")
    strays(work).each do |ws|
      CatalogueEvent.record(kind: "series", origin:, work:, summary: "#{CatalogueEvent.title(work)}: out of #{ws.series.name} (#{why})")
      ws.destroy!
    end
  end

  # The printing that gives the series and number most of the book's own do.
  def series_printing(work)
    own_printings(work).select(&:series_id).group_by { |p| [ p.series_id, p.series_num ] }.max_by { |_, ps| ps.size }&.last&.first
  end

  private

  def each_book(works) = works.books.includes(:provider_editions, :work_identifiers, work_series: :series).find_each

  def change_for(work)
    printing = series_printing(work) or return
    series = existing_series(printing)
    return if series.nil? && printing.series_name.blank?

    membership = series && work.work_series.find { |ws| ws.series_id == series.id }
    return Change.new(work:, series_name: series&.name || printing.series_name, position: printing.series_num, action: :add) unless membership
    return if membership.position || printing.series_num.nil?

    Change.new(work:, series_name: series.name, position: printing.series_num, action: :position)
  end

  def sync(work)
    change = change_for(work) or return false
    printing = series_printing(work)
    series = existing_series(printing, adopt: true) || Series.create!(name: printing.series_name, isfdb_series_id: printing.series_id)

    if change.action == :position
      work.work_series.find { |ws| ws.series_id == series.id }.update!(position: printing.series_num)
    else
      WorkSeries.create!(work:, series:, position: printing.series_num)
    end
    CatalogueEvent.record(kind: "series", origin: "work_series_sync", work:,
                          summary: "#{CatalogueEvent.title(work)}: in #{series.name}#{" ##{format('%g', printing.series_num)}" if printing.series_num} (from ISFDB)")
    true
  end

  # The book's own ISFDB printings — not an omnibus's that contains it,
  # whose title is in another series (or none).
  def own_printings(work) = work.own_isfdb_printings

  # The series tied to this ISFDB series, else one of the same name —
  # tied to it when `adopt:`.
  def existing_series(printing, adopt: false)
    Series.find_by(isfdb_series_id: printing.series_id) ||
      (named(printing.series_name) || near_named(printing))&.tap { it.update!(isfdb_series_id: printing.series_id) if adopt }
  end

  # A series whose name is within ISFDB's or holds it, word for word
  # ("Confluence" / "The Book of Confluence"), whose books ISFDB files in a
  # series are all in that one — the same series under a shorter or longer
  # name, not a parent or a sub-series. A book ISFDB files in none (the
  # Confluence omnibus) neither counts for nor against.
  def near_named(printing)
    name = fold(printing.series_name)
    return if name.blank?

    @unlinked_series ||= Series.where(isfdb_series_id: nil).includes(work_series: { work: [ :provider_editions, :work_identifiers ] }).to_a
    @unlinked_series.find do |s|
      next false if s.isfdb_series_id # tied earlier in this run
      other = fold(s.name)
      next false if other.blank? || other == name
      next false unless " #{name} ".include?(" #{other} ") || " #{other} ".include?(" #{name} ")

      ids = s.work_series.filter_map { |ws| series_printing(ws.work)&.series_id }
      ids.any? && ids.all?(printing.series_id) # books ISFDB files in no series (an omnibus) don't count
    end
  end

  def fold(text) = I18n.transliterate(text.to_s).downcase.sub(/\Athe /, "").gsub(/[^a-z0-9]+/, " ").strip

  def named(name)
    return if name.blank?

    Series.where(isfdb_series_id: nil).where("name ILIKE ?", "%#{Series.sanitize_sql_like(name.sub(/\AThe /i, ''))}%")
          .find { |s| fold(s.name) == fold(name) }
  end
end
