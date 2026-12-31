require "test_helper"

# The nightly and quarter-hourly jobs, each run whole as Solid Queue runs
# it. What their services do in detail is tested with the services; here,
# that the job reaches its result.
class NightlyJobsTest < ActiveJob::TestCase
  include JobTestHelper
  include PeriodicalTestHelper

  setup { Rails.cache.clear }

  def book(title, isfdb_title: nil, owned: false)
    work = Work.create!(title:, literary_form: "novel")
    work.work_identifiers.create!(id_type: "isfdb_title", value: isfdb_title) if isfdb_title
    edition = Edition.create!
    EditionContent.create!(work:, edition:)
    Copy.create!(edition:, disposition: "owned") if owned
    work
  end

  test "anchored refresh: an edition takes its ISFDB printing's details" do
    work = book("The Stochastic Man")
    edition = work.editions.sole
    edition.edition_identifiers.create!(id_type: "isfdb", value: "42")
    work.provider_editions.create!(provider: "isfdb", provider_id: "42", title: "The Stochastic Man", publisher: "Coronet Books", binding: "pb")

    assert_equal 1, AnchoredRefreshJob.perform_now
    assert_equal "Coronet Books", edition.reload.publisher
  end

  test "known editions: printings fetched, then the book's series, title and authors from them" do
    work = book("The Snow Queen", isfdb_title: "1448")
    printing = { _isfdb_pub_id: 9, _isfdb_title_id: 1448, title: "The Snow Queen", authors: [ "Joan D. Vinge" ], _isfdb_author_ids: [ 31 ],
                 publisher: "Dell", binding: "pb", publish_date: "1981", language: "eng", isbn_13: "", isbn_10: "",
                 _isfdb_series_id: 448, _isfdb_series_num: 1, series: "The Snow Queen Cycle" }
    main = { id: 1448, title: "The Snow Queen", language: "eng", type: "NOVEL", year: 1980 }
    stub_isfdb("/titles/1448/editions", [ printing ])
    stub_isfdb("/titles/1448", { id: 1448, title: "The Snow Queen", type: "NOVEL", main:, variants: [] })
    stub_request(:get, /openlibrary\.org/).to_return(status: 200, body: { docs: [], entries: [] }.to_json)

    stub_isfdb("/series/parents", { series: [ { id: 448, name: "The Snow Queen Cycle", parent_id: 9, parent_position: nil }, { id: 9, name: "Vinge's Worlds", parent_id: nil, parent_position: nil } ] }, method: :post)

    summary = WorkKnownEditionsRefreshJob.perform_now

    assert_match(/isfdb: works=1 due=1 refreshed=1/, summary)
    assert_equal [ [ "The Snow Queen Cycle", 1 ] ], work.work_series.reload.map { |ws| [ ws.series.name, ws.position.to_i ] }
    assert_equal "Vinge's Worlds", work.series.sole.parent.name
    assert_equal 1980, work.reload.original_publication_year
  end

  test "known editions: one provider failing doesn't stop what follows, but still fails the job" do
    work = book("Shadrach In The Furnace", isfdb_title: "7")
    work.update_columns(isfdb_main_title: "Shadrach in the Furnace", isfdb_titles_checked_at: Time.current)
    broken = [ KnownEditionsRefresh::Result.new(provider: "openlibrary", error: IOError.new("down")) ]
    run_all = KnownEditionsRefresh.method(:run_all)
    KnownEditionsRefresh.define_singleton_method(:run_all) { broken }

    assert_raises(IOError) { WorkKnownEditionsRefreshJob.new.perform }
    assert_equal "Shadrach in the Furnace", work.reload.title
  ensure
    KnownEditionsRefresh.define_singleton_method(:run_all, run_all)
  end

  test "wishlist refresh: a wanted book's author looked up and its covers grouped" do
    want = create_want(title: "The Birthgrave", author: "Tanith Lee")
    add_printing(want, 7, title: "The Birthgrave", publish_date: "1975")
    stub_isfdb("/authors/search", [ { external_id: "57", name: "Tanith Lee" } ])
    stub_isfdb("/authors/57", { external_id: "57", died_date: "2015-05-24" })

    assert_match(/authors: .*checked=1.*covers: hunted=1 stale=1 grouped=1/, WishlistRefreshJob.perform_now)
    assert_equal "7", want.work.provider_editions.sole.cover_group
  end

  test "eBay sweep: a wanted book's listing found, its printing worked out, and announced" do
    want = create_want(title: "Hello Summer, Goodbye", author: "Michael G. Coney")
    author_dead!(want)
    add_printing(want, 1, title: "Hello Summer, Goodbye", publish_date: "1978-04", publisher: "Pan Books")

    summary = with_ebay_search(ebay_summary("1", "Hello Summer, Goodbye - Michael Coney - Pan 1978")) { EbaySweepJob.perform_now }

    assert_match(/sweep: hunted=1 .*new=1 .*failed=0; identify: identified=1/, summary)
    assert_equal "text", want.work.ebay_listings.sole.identified_by
  end

  test "ebay sweep: a magazine's wanted issues are searched for and announced; one that can't be fails the job" do
    magazine = interzone
    issue(94).update!(wish: "wanted")
    magazine.update!(target_price: 800)
    events = capturing_notifications do
      summary = with_ebay_search(ebay_summary("9", "INTERZONE #94 April 1995")) { EbaySweepJob.perform_now }
      assert_match(/magazines: searched=1 .*new=1 failed=0/, summary)
    end
    assert_includes events.sole.description, "**Interzone** — 1 issue you want: #94 £7.69"

    assert_raises(Ebay::Error) do
      with_ebay_search do
        stub_request(:get, JobTestHelper::EBAY_SEARCH).to_return(status: 500, body: "")
        EbaySweepJob.new.perform
      end
    end
  end

  test "line wants: a collected line's missing books wanted" do
    line_want = LineWant.create!(pub_series_id: 77)
    stub_isfdb("/pubseries/77", { id: 77, name: "The Women's Press Science Fiction", publications: [
      { _isfdb_pub_id: 499, _isfdb_title_id: 1001, pub_series_num: "1", title: "Walk to the End of the World", authors: [ "Suzy McKee Charnas" ],
        publisher: "The Women's Press", publish_date: "1985" }
    ] })

    assert_equal 1, LineWantsJob.perform_now # nightly: every line
    assert_equal line_want.id, Work.find_by!(title: "Walk to the End of the World").want.line_want_id
    assert_equal 0, LineWantsJob.perform_now(line_want.id) # one line, as when it's collected
  end

  test "new releases: a new book by a catalogue author recorded" do
    work = book("Record of a Spaceborn Few")
    WorkContributor.create!(work:, contributor: Contributor.create!(name: "Becky Chambers", external_ids: { "isfdb" => "55" }), role: "author")
    stub_isfdb("/releases", [ { _isfdb_title_id: 3692001, title: "As You Wake, Break the Shell", type: "NOVEL", date: Date.current.iso8601,
                                language: "eng", variant_of: nil, matched_author_ids: [ 55 ],
                                authors: [ { id: 55, name: "Becky Chambers", died_date: nil } ] } ], method: :post)

    assert_equal "1 from ISFDB, 0 not out yet", NewReleasesJob.perform_now
    assert_match(/As You Wake/, CatalogueEvent.find_by!(kind: "new_release").summary)
  end

  test "new releases: one not out yet, from Google Books" do
    ENV["GOOGLE_BOOKS_API_KEY"] = "k"
    today = Date.current
    id = Contributor.maximum(:id).to_i + 1
    id += 1 until id % 7 == today.jd % 7 # the author's night
    Contributor.create!(id:, name: "Ann Leckie").work_contributors.create!(work: Work.create!(title: "Provenance", literary_form: "novel"), role: "author")
    stub_request(:post, "#{ENV['ISFDB_ADAPTER_URL']}/releases").to_return(body: "[]")
    stub_request(:get, %r{\A#{ENV['ISFDB_ADAPTER_URL']}/search}).to_return(body: "[]")
    stub_request(:get, %r{openlibrary\.org/search}).to_return(body: { docs: [] }.to_json)
    volume = { id: "a", volumeInfo: { title: "Little Truths", authors: [ "Ann Leckie" ], publishedDate: (today + 200).iso8601, language: "en" } }
    stub_request(:get, /googleapis/).to_return(body: { items: [ volume ] }.to_json)

    assert_equal "0 from ISFDB, 1 not out yet", NewReleasesJob.perform_now
    assert_match(/Little Truths.*by Ann Leckie/, CatalogueEvent.find_by!(kind: "new_release").summary)
  ensure
    ENV.delete("GOOGLE_BOOKS_API_KEY")
  end

  test "pending decisions: one with nothing left to decide is closed, and said so" do
    edition = Edition.create!(publisher: "Bantam Spectra")
    EnrichmentRecord.create!(entity: edition, provider: "isfdb", external_id: "1", fetched_at: Time.current, raw_payload: {},
                             fields: { "publisher" => "Bantam Spectra" })
    decision = PendingDecision.create!(kind: "enrichment_conflict", payload: { entity_type: "Edition", entity_id: edition.id, source: "isfdb", fields: %w[publisher] })

    PendingDecisionSweepJob.perform_now

    assert decision.reload.accepted?
    assert_equal "Closed 1 review decision with nothing left to decide", CatalogueEvent.find_by!(kind: "decisions_closed").summary
  end

  test "the phone app's data is rebuilt, with a file to download" do
    book("Sphere", owned: true)

    snapshot = MobileSnapshotJob.perform_now

    assert_equal 1, snapshot.entry_count
    assert snapshot.file.attached?
    assert_match(/version 1, 1 books/, CatalogueEvent.find_by!(kind: "snapshot").summary)
  end

  test "Mark's edits, every 15 minutes, and the morning digest" do
    CatalogueEvent.create!(origin: "web", kind: "added", summary: "Added Sphere", created_at: 5.minutes.ago)
    CatalogueEvent.create!(origin: "known_editions", kind: "linked", summary: "Brasyl found in ISFDB", details: { provider: "isfdb" }, created_at: 5.minutes.ago)

    edits = capturing_notifications { CatalogueEditsReportJob.perform_now }
    digest = capturing_notifications { CatalogueDigestJob.perform_now }

    assert_match(/Added Sphere/, edits.sole.embeds.to_s)
    assert_match(/Brasyl/, digest.sole.embeds.to_s)
  end
end
