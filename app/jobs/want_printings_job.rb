# A book just wanted: its printings fetched (KnownEditionsRefresh), its
# series filed from them (WorkSeriesSync, as BookAddedJob does for a book
# got) and its covers grouped (WishlistCoverGrouping) now, so its page and
# its bargain-hunting page fill in within a minute rather than after the
# nightly runs. Until 2026-12-25 the series wasn't filed here, and the
# grouping call raised every time: Titanium Noir had no series on its page.
class WantPrintingsJob < ApplicationJob
  queue_as :default

  def perform(want_id)
    want = Want.find_by(id: want_id) or return
    KnownEditionsRefresh.refresh_work(want.work)
    WorkSeriesSync.run(Work.where(id: want.work_id))
    WishlistCoverGrouping.new.run(Want.where(id: want.id).includes(work: [ :provider_editions, { work_contributors: :contributor } ]))
    SeriesParents.run(want.work.series)
  end
end
