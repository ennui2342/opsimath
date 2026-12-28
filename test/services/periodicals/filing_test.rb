require "test_helper"

module Periodicals
  class FilingTest < ActiveJob::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    setup do
      stub_request(:get, %r{\Ahttps://covers\.example/}).to_return(status: 200, body: file_fixture("cover.png").binread, headers: { "Content-Type" => "image/png" })
      @interzone = interzone
    end

    test "an issue owned: a work, its printing as the edition, a copy, and the cover after" do
      assert_equal [ issue(94) ], Filing.own!([ issue(94) ])
      assert_enqueued_with(job: PeriodicalCoversJob, args: [ issue(94).work.editions.ids ])
      PeriodicalCoversJob.perform_now(issue(94).work.editions.ids)

      work = issue(94).work
      edition = work.editions.sole
      assert_equal [ "Interzone #94 (April 1995)", "periodical", 1995 ], [ work.title, work.literary_form, work.original_publication_year ]
      assert_equal [ "TTA Press", "1995-04", 64, "Jim Burns", "paperback", "magazine" ],
                   edition.attributes.values_at(*%w[publisher publish_date page_count cover_artist format format_detail])
      assert_equal [ "1" ], edition.edition_identifiers.where(id_type: "isfdb").pluck(:value)
      assert_equal "owned", edition.copies.sole.disposition
      assert edition.reload.cover_image.attached?
      assert_empty work.work_identifiers + work.work_contributors
      assert_equal :owned, issue(94).status
      assert_empty Filing.own!([ issue(94) ]) # again: nothing more
      assert_equal 1, Copy.where(edition:).count
    end

    test "the nightly edition refresh keeps an issue to its own printing, and changes nothing" do
      Filing.own!([ issue(94) ])
      edition = issue(94).work.editions.sole
      plan = AnchoredRefresh.plan(Edition.where(id: edition.id)).sole
      assert_equal :anchored, plan.anchor_status
      assert_empty plan.fields.select { |f| AnchoredRefresh::WRITES.include?(f.action) }.map(&:field) - [ :cover_image ]
      assert_no_changes(-> { edition.reload.format_detail }) { AnchoredRefresh.apply(Edition.where(id: edition.id)) }
    end

    test "the printing Mark says, where there are two" do
      PeriodicalIssue.delete_all
      Periodical.delete_all
      interzone(magazine_pub(1, "May 2016", "2016-05", "#264"), magazine_pub(2, "May 2016", "2016-05", "#264", price: "$9"))
      Filing.own!([ issue(264) ], printings: { issue(264).id.to_s => "2" })
      assert_equal [ "2" ], issue(264).work.editions.sole.edition_identifiers.pluck(:value)
    end

    test "an ebook owned doesn't fill the gap; the paper copy then does" do
      Filing.own!([ issue(94) ])
      issue(94).work.editions.sole.update!(format: "ebook")
      assert_equal :ebook, issue(94).status
      assert_equal [ 0, 3, 3 ], Run.new(@interzone).then { |r| [ r.owned, r.missing, r.total ] }
    end

    test "ticked by mistake: gone again, but not one he's read" do
      Filing.own!([ issue(94), issue(95) ])
      Reading.create!(work: issue(95).work, edition: issue(95).work.editions.sole, status: "reading", source: "owned_copy", date_started: Date.current)
      assert_equal [ "94" ], Filing.disown!([ issue(94), issue(95), issue(262) ]).map(&:number)
      assert_equal [ :missing, :owned ], [ issue(94).status, issue(95).status ]
      assert_not Work.exists?(title: "Interzone #94 (April 1995)")
    end

    test "a work on file becomes the issue: its copy, reading and review stay; its links, author and title as a book go" do
      edition = Edition.create!(format: "paperback", publisher: "TTA")
      work = Work.create!(title: "Interzone #262", literary_form: "anthology", isfdb_main_title: "Interzone - 2016")
      EditionContent.create!(work:, edition:)
      copy = Copy.create!(edition:, disposition: "owned")
      reading = Reading.create!(work:, edition:, copy:, status: "completed", source: "owned_copy", date_finished: Date.new(2026, 3, 1))
      work.work_identifiers.create!(id_type: "isfdb_title", value: "77", source: "editions")
      work.work_contributors.create!(contributor: Contributor.create!(name: "Andy Cox"), role: "author")

      match = OnFile.find(@interzone).sole
      assert_equal [ issue(262), work ], [ match.issue, match.work ]
      Filing.file!(match.issue, work)

      work.reload
      assert_equal [ "Interzone #262 (January-February 2016)", "periodical" ], [ work.title, work.literary_form ]
      assert_equal [ [ copy ], [ reading ] ], [ edition.copies.to_a, work.readings.to_a ]
      assert_empty work.work_identifiers + work.work_contributors
      assert_equal "3", edition.edition_identifiers.find_by(id_type: "isfdb").value # the only paper printing it could be
      assert_equal :owned, issue(262).status
      assert_empty OnFile.find(@interzone)
    end

    test "a work on file is known by its edition's ISFDB publication, whatever its title" do
      edition = Edition.create!
      EditionContent.create!(work: (work = Work.create!(title: "Interzone - April 1995", literary_form: "novel")), edition:)
      edition.edition_identifiers.create!(id_type: "isfdb", value: "1")
      Work.create!(title: "The Interzone Anthology 2", literary_form: "anthology") # a book
      assert_equal [ [ issue(94), work ] ], OnFile.find(@interzone).map(&:to_a)
    end

    test "a number corrected renames the work, and the nightly sync keeps it" do
      Filing.own!([ issue(94) ])
      target = issue(94)
      target.update!(number: "93", field_sources: { "number" => "manual" })
      Sync.run
      assert_equal "Interzone #93 (April 1995)", target.work.reload.title
    end

    test "issues stay out of the books' figures" do
      Filing.own!([ issue(94) ])
      work = issue(94).work
      Reading.create!(work:, edition: work.editions.sole, status: "completed", source: "owned_copy", date_finished: Date.current)
      assert_no_difference(-> { ReadingStats.new.finished_in(Date.current.year) }) { PeriodicalIssue.where(work:).touch_all }
      assert_not_includes ReadingStats.new.finishes.map(&:last), 64
      assert_nil CollectingProfile.current.owned_artist_counts["Jim Burns"]
    end
  end
end
