require "test_helper"

module Periodicals
  class SyncTest < ActiveJob::TestCase
    include JobTestHelper

    setup { @interzone = Periodical.create!(name: "Interzone", isfdb_series_ids: [ 25495 ]) }

    def pub(id, label, date, note, binding: "A4") = { "id" => id, "title" => "Interzone, #{label}", "date" => date, "binding" => binding, "cover_url" => "c#{id}.jpg", "note" => note }

    def serve(*pubs, id: 25495) = stub_isfdb("/magazines/#{id}/issues", { id:, name: "Interzone", publications: pubs })

    test "the nightly job: every issue, then only what's new or corrected" do
      serve(pub(1, "April 1995", "1995-04", "#94"), pub(2, "May 1995", "1995-05", "#95"), pub(3, "May 2024", "2024-05", "#298", binding: "ebook"))
      assert_equal 3, PeriodicalSyncJob.perform_now

      first, second, ebook = @interzone.issues.in_order.to_a
      assert_equal [ "Interzone #94 (April 1995)", true ], [ first.name, first.paper ]
      assert_not ebook.paper # never on paper: no gap
      assert_equal [ { "id" => 1, "title" => "Interzone, April 1995", "date" => "1995-04", "binding" => "A4", "cover_url" => "c1.jpg" } ], first.printings
      assert_equal second, PeriodicalIssue.with_publication(2).sole
      assert_in_delta Time.current, @interzone.reload.synced_at, 5

      serve(pub(1, "April 1995", "1995-04", "#94"), pub(2, "June 1995", "1995-06", "#96"), pub(3, "May 2024", "2024-05", "#298", binding: "ebook"), pub(4, "July 1995", "1995-07", "#97"))
      assert_equal 1, PeriodicalSyncJob.perform_now
      assert_equal "Interzone #96 (June 1995)", second.reload.name
      assert_equal %w[94 96 97 298], @interzone.issues.in_order.map(&:number)
    end

    test "what Mark set stays, and an issue on file outlives its ISFDB record" do
      serve(pub(1, "April 1995", "1995-04", "#94"), pub(2, "May 1995", "1995-05", ""), pub(3, "June 1995", "1995-06", "#96"), pub(4, "July 1995", "1995-07", "#97"))
      PeriodicalSyncJob.perform_now
      owned, corrected, = @interzone.issues.in_order.to_a
      owned.update!(work: Work.create!(title: "Interzone #94 (April 1995)", literary_form: "periodical"))
      corrected.update!(number: "95", field_sources: { "number" => "manual" })

      serve(pub(2, "May 1995", "1995-05", "#59"), pub(3, "June 1995", "1995-06", "#96"))
      PeriodicalSyncJob.perform_now
      assert_equal [ owned, corrected ], @interzone.issues.in_order.first(2)
      assert_equal %w[94 95 96], @interzone.issues.in_order.map(&:number)
    end

    test "two issues found to be one keep the one on file" do
      serve(pub(1, "April 1995", "1995-04", ""), pub(2, "Spring 1995", "1995-04", "", binding: "ebook"))
      PeriodicalSyncJob.perform_now
      owned = PeriodicalIssue.with_publication(2).sole
      owned.update!(work: Work.create!(title: "Interzone", literary_form: "periodical"))

      serve(pub(1, "April 1995", "1995-04", "#94"), pub(2, "Spring 1995", "1995-04", "#94", binding: "ebook"))
      PeriodicalSyncJob.perform_now
      assert_equal [ owned.id, [ 1, 2 ] ], [ @interzone.issues.sole.id, @interzone.issues.sole.publication_ids ]
    end

    test "one magazine failing fails the job, after the others are done; a run cut short changes nothing" do
      serve(*(1..4).map { |n| pub(n, "#{Date::MONTHNAMES[n]} 1995", "1995-0#{n}", "##{90 + n}") })
      PeriodicalSyncJob.perform_now
      serve(pub(1, "January 1995", "1995-01", "#91"))
      analog = Periodical.create!(name: "Analog", isfdb_series_ids: [ 9094 ])
      serve(pub(9, "April 1975", "1975-04", ""), id: 9094)

      error = assert_raises(Sync::Failed) { PeriodicalSyncJob.perform_now }
      assert_equal "Interzone: only 1 publications, 4 last time", error.message
      assert_equal [ 4, 1 ], [ @interzone.issues.count, analog.issues.count ]
    end

    test "a magazine ISFDB doesn't have is said, not taken as empty" do
      stub_request(:get, %r{/magazines/25495/issues}).to_return(status: 404)
      assert_match(/no magazine 25495/, assert_raises(Sync::Failed) { PeriodicalSyncJob.perform_now }.message)
    end

    test "the digest says when a magazine hasn't been brought up to date, and not otherwise" do
      assert_empty capturing_notifications { Sync.warn_if_overdue }
      @interzone.update!(created_at: 4.days.ago) # never synced: the job isn't running
      assert_match(/Interzone/, capturing_notifications { Sync.warn_if_overdue }.sole.description)
      @interzone.update!(synced_at: 1.day.ago)
      assert_empty capturing_notifications { Sync.warn_if_overdue }
    end

    test "an ISFDB series belongs to one magazine" do
      assert_not Periodical.new(name: "Interzone again", isfdb_series_ids: [ 25495 ]).valid?
    end

    test "the report: unnumbered, twice-numbered and absent" do
      serve(pub(1, "April 1995", "1995-04", "#94"), pub(2, "May 1995", "1995-05", ""), pub(3, "June 1996", "1996-06", "#94"), pub(4, "July 1996", "1996-07", "#97-98"))
      PeriodicalSyncJob.perform_now
      report = Report.new(@interzone)
      assert_equal [ "Interzone, May 1995" ], report.unnumbered.map(&:name)
      assert_equal [ "94" ], report.repeated.map(&:first)
      assert_equal [ 95, 96 ], report.absent
    end
  end
end
