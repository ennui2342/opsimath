# The series that came from Goodreads go, their books filed in ISFDB's
# (docs/CATALOG.md, "Series from ISFDB"; agreed with Mark 2026-12-29). They
# were never linked to ISFDB's, so a book was listed in both, Shards of Honor
# in "Vorkosigan Saga #1" and "Cordelia Vorkosigan #1".
#
# `plan` changes nothing and is what Mark checks first. A series with a book
# ISFDB files in none is listed apart, and only goes when named in `drop`:
# kept, it's his own. A Goodreads number left on a book in an ISFDB series
# takes ISFDB's.
class GoodreadsSeriesRetirement
  Row = Struct.new(:work, :position, :series_name, :series_num, keyword_init: true) do
    def homeless? = series_name.nil?
  end
  Entry = Struct.new(:series, :rows, keyword_init: true) do
    def clean? = rows.none?(&:homeless?)
  end
  Renumbering = Struct.new(:membership, :to, keyword_init: true)

  def initialize
    @sync = WorkSeriesSync.new
  end

  def plan
    @plan ||= Series.where(isfdb_series_id: nil).order(:name).includes(work_series: { work: [ :provider_editions, :work_identifiers, { work_series: :series } ] }).map do |series|
      Entry.new(series:, rows: series.work_series.sort_by { |ws| ws.position || Float::INFINITY }.map { |ws| row(ws) })
    end
  end

  # Numbers in ISFDB's series that aren't ISFDB's.
  def renumberings
    @renumberings ||= WorkSeries.joins(:series).where.not(series: { isfdb_series_id: nil }).includes(:series, work: [ :provider_editions, :work_identifiers ]).filter_map do |ws|
      printing = @sync.series_printing(ws.work)
      next unless printing && printing.series_id == ws.series.isfdb_series_id && printing.series_num != ws.position

      Renumbering.new(membership: ws, to: printing.series_num)
    end
  end

  # -> [series gone, books filed, numbers corrected]
  def run(drop: [])
    going = plan.select { |e| e.clean? || drop.include?(e.series.id) }
    raise ArgumentError, "being collected: #{going.select { |e| e.series.series_want }.map { |e| e.series.name }.to_sentence}" if going.any? { |e| e.series.series_want }

    works = going.flat_map { |e| e.rows.map { |r| r.work.id } }.uniq
    fixes = renumberings
    Series.transaction do
      fixes.each { |r| r.membership.update!(position: r.to) }
      # legacy table, no model: it still named one (Foreigner, for Defender)
      Series.connection.exec_update(Series.sanitize_sql([ "UPDATE wishlist_items SET series_id = NULL WHERE series_id IN (?)", going.map { |e| e.series.id } ]))
      going.each { |e| e.series.reload.destroy! }
      filed = WorkSeriesSync.run(Work.where(id: works))
      CatalogueEvent.record(kind: "series", origin: "goodreads_series_retirement",
                            summary: "#{going.size} series from Goodreads replaced by ISFDB's: #{filed} books filed, #{fixes.size} numbers corrected")
      [ going.size, filed, fixes.size ]
    end
  end

  private

  def row(membership)
    work = membership.work
    printing = @sync.series_printing(work)
    printing = nil if printing&.series_name.blank?
    already = work.work_series.find { |ws| ws.series.isfdb_series_id }
    Row.new(work:, position: membership.position, series_name: printing&.series_name || already&.series&.name,
            series_num: printing ? printing.series_num : already&.position)
  end
end
