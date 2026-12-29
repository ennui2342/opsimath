# Which series are part of a bigger one, from ISFDB (docs/CATALOG.md, "Series
# pages"): Vorkosigan Universe holds Cordelia Vorkosigan, Miles Vorkosigan and
# Quaddies. A bigger one not here yet is added, so it has a page and can be
# searched for; no book is filed in it, being in it through its own series.
# Nightly over every series, and for a book just added or wanted.
class SeriesParents
  # -> number of series whose place changed (0 on an adapter without this)
  def self.run(series = Series.all)
    ids = series.where.not(isfdb_series_id: nil).pluck(:isfdb_series_id)
    return 0 if ids.empty?

    found = Isfdb::Client.new.series_parents(ids) or return 0
    Series.transaction do
      found.each { |s| Series.create!(name: CGI.unescapeHTML(s["name"]), isfdb_series_id: s["id"]) unless Series.exists?(isfdb_series_id: s["id"]) }
      ours = Series.where(isfdb_series_id: found.map { |s| s["id"] }).index_by(&:isfdb_series_id)
      found.count do |s|
        row = ours.fetch(s["id"])
        row.update!(parent: ours[s["parent_id"]], parent_position: s["parent_position"])
        row.saved_changes?
      end
    end
  end
end
