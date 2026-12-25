require "test_helper"

# The book page's catalogue actions (docs/CATALOG.md, build step 5):
# the reading log, what each edition is to Mark, and wishlist membership.
class CatalogueActionsTest < ActionDispatch::IntegrationTest
  setup do
    @work = Work.create!(title: "Neuromancer", literary_form: "novel")
    @edition = Edition.create!(format: "paperback", publisher: "Ace Books", publish_date: "1984")
    EditionContent.create!(work: @work, edition: @edition)
    @copy = Copy.create!(edition: @edition, disposition: "owned")
    sign_in_as users(:one)
  end

  test "start reading, then finish with a rating and notes: the first rated read rates the book" do
    post work_readings_url(@work), params: { reading: { edition_id: @edition.id, date_started: "2026-11-01", source: "owned_copy" } }
    reading = @work.readings.sole
    assert_equal [ "reading", Date.new(2026, 11, 1) ], [ reading.status, reading.date_started ]

    get work_url(@work)
    assert_select "p", text: /As your first rating, it becomes the book's too/
    patch work_reading_url(@work, reading), params: { reading: { status: "completed", date_finished: "2026-11-03", rating: "4", private_notes: "Still sharp." } }

    assert_redirected_to work_path(@work)
    assert_equal "Finished.", flash[:notice]
    reading.reload
    assert_equal [ "completed", Date.new(2026, 11, 3), 4, "Still sharp." ], [ reading.status, reading.date_finished, reading.rating.to_i, reading.private_notes ]
    review = @work.reload.review
    assert_equal [ 4, nil ], [ review.rating.to_i, review.text ]
  end

  test "a reread's rating is that read's: the book keeps its rating until the review is changed (Jade City, 2026-12-20)" do
    first = @work.readings.create!(edition: @edition, status: "completed", date_finished: Date.new(2025, 5, 27), rating: 3)
    assert_equal 3, @work.reload.review.rating.to_i
    reread = @work.readings.create!(edition: @edition, status: "reading", date_started: Date.new(2026, 9, 30))

    get work_url(@work)
    assert_select "p", text: /The book stays 3★/
    patch work_reading_url(@work, reread), params: { reading: { status: "completed", date_finished: "2026-11-13", rating: "2", private_notes: "The narrator." } }
    assert_equal [ 3, 2 ], [ first.reload.rating.to_i, reread.reload.rating.to_i ]
    assert_equal 3, @work.reload.review.rating.to_i

    patch work_review_url(@work), params: { review: { rating: "2", text: "  Less than I remembered.  " } }
    assert_redirected_to work_path(@work)
    review = @work.reload.review
    assert_equal [ 2, "Less than I remembered." ], [ review.rating.to_i, review.text ]
    assert_equal 1, Review.where(work: @work).count
    follow_redirect!
    assert_select "h2", text: "Your review"
    assert_select "p", text: "Less than I remembered."

    patch work_review_url(@work), params: { review: { rating: "2", text: "" } }
    assert_nil @work.reload.review.text # back to a rating alone
  end

  test "a review can be written for a book with no rated read" do
    get work_url(@work)
    assert_select "p", text: /Not rated/
    patch work_review_url(@work), params: { review: { rating: "", text: "Cyberspace." } }
    assert_equal [ nil, "Cyberspace." ], [ @work.reload.review.rating, @work.review.text ]
  end

  test "remove takes a book off currently reading, back to read if it had been read before" do
    @work.readings.create!(edition: @edition, status: "completed", date_started: Date.new(2020, 1, 1), date_finished: Date.new(2020, 2, 1))
    reading = @work.readings.create!(edition: @edition, status: "reading", date_started: Date.new(2026, 10, 1))

    delete work_reading_url(@work, reading)

    assert_not Reading.exists?(reading.id)
    assert_equal "Removed from currently reading.", flash[:notice]
    assert_equal [ :read ], @work.reload.statuses & %i[reading read]
  end

  test "did not finish, with a reason" do
    reading = @work.readings.create!(edition: @edition, status: "reading", date_started: Date.new(2026, 10, 1))

    patch work_reading_url(@work, reading), params: { reading: { status: "dnf", dnf_reason: "Not now" } }
    reading.reload
    assert_equal [ "dnf", "Not now", Date.current ], [ reading.status, reading.dnf_reason, reading.date_finished ]
  end

  test "a finish date before the start is refused, with the reason" do
    reading = @work.readings.create!(edition: @edition, status: "reading", date_started: Date.new(2026, 10, 1))

    patch work_reading_url(@work, reading), params: { reading: { status: "completed", date_finished: "2026-09-01" } }

    assert_equal "reading", reading.reload.status
    assert_match(/before the start date/, flash[:alert])
  end

  test "a past reading can be corrected, or deleted — the book's review stays" do
    reading = @work.readings.create!(edition: @edition, status: "completed", date_finished: Date.new(2020, 1, 1), rating: 3)
    review = @work.reload.review

    patch work_reading_url(@work, reading), params: { reading: { rating: "5", date_finished: "2021-02-02" } }
    assert_equal [ 5, Date.new(2021, 2, 2) ], [ reading.reload.rating.to_i, reading.date_finished ]
    assert_equal 2, reading.versions.count # created + corrected: full history now

    delete work_reading_url(@work, reading)
    assert_not Reading.exists?(reading.id)
    assert_equal 3, review.reload.rating.to_i # correcting the read didn't change the book's rating
  end

  test "an edition's status and purchase details: sold, then not mine (read elsewhere), then owned again" do
    patch holding_work_edition_url(@work, @edition), params: { status: "sold", details: { acquired_date: "2026-11-02", acquired_price: "4.50", acquired_source: "eBay" } }
    assert_redirected_to work_path(@work)
    assert_equal [ "sold", BigDecimal("4.50"), "eBay" ], [ @copy.reload.disposition, @copy.acquired_price, @copy.acquired_source ]

    reading = Reading.create!(work: @work, edition: @edition, copy: @copy, status: "completed", source: "owned_copy", date_finished: Date.new(2025, 1, 1))
    patch holding_work_edition_url(@work, @edition), params: { status: "not_mine" }
    assert_empty @edition.copies.reload
    assert_nil reading.reload.copy
    assert_equal "not_mine", EditionHolding.status(@edition)

    patch holding_work_edition_url(@work, @edition), params: { status: "owned" }
    assert_equal "owned", @edition.copies.reload.sole.disposition
  end

  test "an unknown status is ignored, not an error" do
    patch holding_work_edition_url(@work, @edition), params: { status: "stolen" }

    assert_redirected_to work_path(@work)
    assert_equal "owned", @copy.reload.disposition
  end

  test "add a book you own to the wishlist, and remove it — the book stays" do
    post work_want_url(@work)
    assert @work.reload.want

    delete work_want_url(@work)
    assert_nil @work.reload.want
    assert Work.exists?(@work.id)
  end

  test "removing a wanted-only book takes its empty placeholder work with it" do
    want = create_want(title: "Vagabonds", author: "Hao Jingfang")
    work = want.work

    delete work_want_url(work)

    assert_redirected_to works_path
    assert_not Work.exists?(work.id)
  end

  test "the Books list shows where each book stands, and filters by it" do
    create_want(title: "Vagabonds", author: "Hao Jingfang")
    @work.readings.create!(edition: @edition, status: "completed")

    get works_url
    assert_response :success
    assert_select "a[href=?]", works_path(filter: "wanted"), text: "Wanted (1)"
    assert_select "span", text: "Read"

    get works_url(filter: "wanted")
    assert_select "a", text: /Vagabonds/
    assert_select "a", text: /Neuromancer/, count: 0
  end

  test "the book page offers starting a read, each edition's status, and the wishlist" do
    get work_url(@work)

    assert_response :success
    assert_select "summary", text: "Start reading"
    assert_select "summary", text: /Owned\s+— change/
    assert_select "select[name=status] option[selected][value=owned]"
    assert_select "button", text: "Add to wishlist"
    assert_select "button", text: /Delete this edition/, count: 0 # its only edition
    assert_no_match(/\bcop(y|ies)\b/i, css_select("main").text)
  end

  test "deleting a duplicate edition: its readings move to the one kept, and its status goes with it" do
    dupe = Edition.create!(publisher: "Ace")
    EditionContent.create!(work: @work, edition: dupe)
    dupe_copy = Copy.create!(edition: dupe, disposition: "owned")
    reading = Reading.create!(work: @work, edition: dupe, copy: dupe_copy, status: "completed", source: "owned_copy", date_finished: Date.new(2025, 1, 1))
    decision = PendingDecision.create!(kind: "enrichment_conflict", payload: { entity_type: "Edition", entity_id: dupe.id, source: "isfdb", fields: [ "publisher" ] })

    get work_url(@work)
    assert_select "form[action=?] select[name=move_to] option[value=?]", work_edition_path(@work, dupe), @edition.id.to_s

    delete work_edition_url(@work, dupe), params: { move_to: @edition.id }

    assert_redirected_to work_path(@work)
    assert_not Edition.exists?(dupe.id)
    assert_not Copy.exists?(dupe_copy.id)
    assert_equal [ @edition, @copy ], [ reading.reload.edition, reading.copy ]
    assert decision.reload.rejected?
  end

  test "a book's only edition can't be deleted" do
    delete work_edition_url(@work, @edition)

    assert_equal "This is the book's only edition.", flash[:alert]
    assert Edition.exists?(@edition.id)
  end

  test "deleting a mistaken edition with its readings too; reviews stay with the book" do
    dupe = Edition.create!(publisher: "Ace")
    EditionContent.create!(work: @work, edition: dupe)
    reading = Reading.create!(work: @work, edition: dupe, status: "completed", source: "library", date_finished: Date.new(2025, 1, 1))
    review = Review.create!(work: @work, text: "Fine.", status: "draft")

    delete work_edition_url(@work, dupe), params: { move_to: "delete" }

    assert_not Reading.exists?(reading.id)
    assert_equal @work, review.reload.work
  end

  test "editions list owned first, then newest to the catalogue first" do
    sold = Edition.create!(publisher: "Sold Ed", created_at: 1.day.from_now)
    newer = Edition.create!(publisher: "Newer Ed", created_at: 2.days.from_now)
    [ sold, newer ].each { |e| EditionContent.create!(work: @work, edition: e) }
    Copy.create!(edition: sold, disposition: "sold")
    Copy.create!(edition: newer, disposition: "owned")

    assert_equal [ newer, @edition, sold ], @work.reload.editions_in_order
  end

  test "the book page lists the other titles search finds it by, all but a few folded" do
    get work_url(@work)
    assert_select "[data-other-titles]", 0

    @work.work_alternate_titles.create!(title: "Neuromancer (Sprawl)")
    get work_url(@work)
    assert_select "[data-other-titles]", text: "Also titled “Neuromancer (Sprawl)”"
    assert_select "[data-other-titles] details", 0

    @work.update!(isfdb_variant_titles: %w[One Two Three Four])
    get work_url(@work)
    assert_select "[data-other-titles] summary", text: "and 2 more"
  end

  test "wanting a book looks up its printings straight away" do
    assert_enqueued_with(job: WantPrintingsJob) { post work_want_url(@work) }
  end

  test "catalogue changes are recorded for #catalogue as Mark makes them" do
    patch holding_work_edition_url(@work, @edition), params: { status: "sold" }
    post work_readings_url(@work), params: { reading: { edition_id: @edition.id, date_started: "2026-11-01", source: "owned_copy" } }
    post work_want_url(@work)

    assert_equal [ "Neuromancer (Ace Books 1984): owned → sold", "Neuromancer: started reading",
                   "Wanted Neuromancer (you have an edition — an upgrade hunt)" ],
                 CatalogueEvent.order(:id).pluck(:summary)
    assert CatalogueEvent.all.all? { |e| e.origin == "web" }
  end
end
