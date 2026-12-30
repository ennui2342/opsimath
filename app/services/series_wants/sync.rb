module SeriesWants
  # Turns a SeriesWant into wants (docs/CATALOG.md, "Series pages"): every
  # English book of the series itself (SeriesVolumes#missing: its numbered
  # books), or of one inside it, that Mark doesn't own, isn't
  # already wanted and isn't excluded becomes a want for the book — added
  # to the catalogue first if it isn't there, filed in the series. Only from
  # ISFDB's full list, never a partial one.
  class Sync
    def self.run(series_want) = new(series_want).run

    def self.run_all = SeriesWant.includes(:series).find_each.sum { |sw| run(sw) }

    def initialize(series_want)
      @series_want = series_want
    end

    # -> number of new wants
    def run
      volumes = SeriesVolumes.for(@series_want.series)
      return 0 unless volumes.complete

      drop_extras(volumes)
      added = volumes.missing.reject { |e| e.title_id && @series_want.excluded?(e.title_id) }.count { |e| want(e) }
      @series_want.update!(synced_at: Time.current)
      added
    end

    # One book from the series page: into the catalogue and wanted.
    def self.want_volume(series, entry, series_want: nil)
      work = entry.work || AddBook::Create.create_work("title" => entry.title, "authors" => entry.authors,
                                                       "provider_works" => [ { "provider" => "isfdb", "id" => entry.title_id.to_s } ])
      WorkSeries.find_or_create_by!(work:, series: own_series(series, entry)) { |ws| ws.position = entry.position }
      return false if work.want || (series_want && work.statuses.include?(:owned)) # owned, and only now known to be this one

      want = work.create_want!(series_want:)
      WantPrintingsJob.perform_later(want.id)
      CatalogueEvent.record(kind: "wanted", origin: (series_want ? "series_wants" : nil), work:,
                            summary: "#{"Collecting #{series.name}: " if series_want}wanted #{"##{format('%g', entry.position)} " if entry.position}#{work.title}")
      true
    end

    # The series a book on this page is filed in itself: one inside it, maybe
    # (Barrayar, wanted from Vorkosigan Universe's page, is Cordelia's).
    def self.own_series(series, entry)
      return series unless entry.series_name

      Series.find_by(isfdb_series_id: entry.series_id) || Series.create!(name: entry.series_name, isfdb_series_id: entry.series_id, parent: series)
    end
    private_class_method :own_series

    private

    # Wants it made itself for books that aren't the series proper: until
    # 2026-12-30 it took omnibuses and tie-ins too (The Complete Morgaine).
    # One Mark asked for himself isn't its own, and stays.
    def drop_extras(volumes)
      volumes.entries.select(&:extra).filter_map { |e| e.work&.want }.select { |w| w.series_want_id == @series_want.id }.each do |want|
        CatalogueEvent.record(kind: "wanted", origin: "series_wants", summary: "Collecting #{@series_want.series.name}: no longer wants #{want.title}, not one of the series itself")
        want.retire!
      end
    end

    def want(entry) = entry.title_id ? self.class.want_volume(@series_want.series, entry, series_want: @series_want) : false
  end
end
