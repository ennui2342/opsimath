require "test_helper"

class PeriodicalsControllerTest < ActionDispatch::IntegrationTest
  include JobTestHelper
  include PeriodicalTestHelper

  setup do
    sign_in_as(users(:one))
    @interzone = interzone
  end

  def shown = css_select("[data-issue]").map { |n| n["data-issue"] }

  test "the page: the run's progress, and each issue where it stands" do
    Periodicals::Filing.own!([ issue(94) ])
    issue(95).wanted!
    get periodical_path(@interzone)
    assert_response :success
    assert_select "[data-progress]", "you own 1 of 3 · 1 wanted · 1 missing"
    assert_equal %w[owned wanted missing not_paper], shown
    assert_select "[data-card=edition] [data-card-number]", "#94"

    get periodical_path(@interzone, show: "missing")
    assert_equal %w[wanted missing], shown
    get periodical_path(@interzone, from: 95, to: 262)
    assert_equal %w[wanted missing], shown
    get periodical_path(@interzone, from: 1995, to: 1995)
    assert_equal %w[owned wanted], shown
  end

  test "ticking: own, want, not interested, neither, and back to the same view" do
    ids = [ issue(94).id, issue(95).id ]
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: ids, show: "missing", from: 90 }
    assert_redirected_to periodical_path(@interzone, show: "missing", from: 90)
    assert_equal "2 issues added to your collection.", flash[:notice]
    assert_equal "Added 2 issues of Interzone: #94 and #95", CatalogueEvent.where(kind: "added").sole.summary

    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: ids + [ issue(262).id ] }
    assert_equal [ "1 issue wanted.", :wanted, :owned ], [ flash[:notice], issue(262).status, issue(94).status ]
    assert_equal 0, Want.where(work_id: PeriodicalIssue.select(:work_id)).count # the wishlist isn't buried

    post mark_periodical_path(@interzone), params: { mark: "not_wanted", issue_ids: [ issue(262).id ] }
    assert_equal :not_wanted, issue(262).status
    post mark_periodical_path(@interzone), params: { mark: "clear", issue_ids: [ issue(262).id ] }
    assert_equal :missing, issue(262).status

    post mark_periodical_path(@interzone), params: { mark: "disown", issue_ids: ids }
    assert_equal [ "2 issues taken off your collection.", :missing ], [ flash[:notice], issue(94).status ]

    post mark_periodical_path(@interzone), params: { mark: "own" }
    assert_equal "Tick some issues first.", flash[:alert]
  end

  test "another magazine's issue can't be marked from this one" do
    other = Periodical.create!(name: "Analog").issues.create!(title: "Analog")
    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: [ other.id ] }
    assert_nil other.reload.wish
  end

  test "adding a magazine that changed its name as one" do
    stub_isfdb("/magazines/search", [ { id: 9094, name: "Analog", parent: { id: 1, name: "Astounding/Analog" }, publication_count: 1, first_year: 1972, last_year: 1972 },
                                      { id: 25495, name: "Interzone", parent: nil, publication_count: 4, first_year: 1995, last_year: 2024 } ])
    get periodicals_path(q: "analog")
    assert_select "input[name='series_ids[]']", 1 # Interzone is his already
    stub_isfdb("/magazines/9094/issues", { id: 9094, name: "Analog", publications: [ magazine_pub(50, "April 1972", "1972-04", "").merge("title" => "Analog, April 1972") ] })
    stub_isfdb("/magazines/20465/issues", { id: 20465, name: "Astounding", publications: [ magazine_pub(51, "May 1935", "1935-05", "").merge("title" => "Astounding Stories, May 1935") ] })
    post periodicals_path, params: { series_ids: [ 9094, 20465 ], names: { "9094" => "Analog" }, name: "Astounding / Analog" }
    assert_redirected_to "/magazines/astounding-analog"
    assert_equal [ "Astounding Stories, May 1935", "Analog, April 1972" ], Periodical.find_by(slug: "astounding-analog").issues.in_order.map(&:name)
  end

  test "ISFDB not answering: said, and nothing half added" do
    stub_request(:get, %r{/magazines/}).to_return(status: 503)
    get periodicals_path(q: "analog")
    assert_response :success
    assert_match(/magazines aren.*available/, response.body)
    assert_no_difference(-> { Periodical.count }) { post periodicals_path, params: { series_ids: [ 9094 ], names: { "9094" => "Analog" } } }
    assert_match(/wasn.t added/, flash[:alert])
  end

  test "correcting an issue, and its page as a book" do
    Periodicals::Filing.own!([ issue(94) ])
    target = issue(94)
    get edit_periodical_issue_path(@interzone, target)
    assert_response :success
    patch periodical_issue_path(@interzone, target), params: { issue: { number: "#93", label: "April 1995" } }
    assert_equal [ "93", { "number" => "manual" } ], target.reload.then { |i| [ i.number, i.field_sources ] }

    get work_path(target.work)
    assert_select "h1", "Interzone #93 (April 1995)"
    assert_select "a[href='#{periodical_path(@interzone)}']", "Interzone"
    assert_no_match(/Add to wishlist/, response.body)
  end

  test "an issue just ticked keeps its picture until its own cover is attached" do
    url = "https://www.isfdb.org/wiki/images/c/c8/NTRZNJNRFB2013.jpg"
    issue(94).update!(printings: [ issue(94).printings.first.merge("cover_url" => url) ])
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: [ issue(94).id ] }
    follow_redirect! # PeriodicalCoversJob is queued, not run
    assert_select "[data-issue=owned] img[src=?]", cover_path(u: url)
  end

  test "collecting the range shown, one row on the wishlist, and stopping" do
    get periodical_path(@interzone, from: 95)
    assert_select "[data-collect] button", "Collect from #95"
    post collect_periodical_path(@interzone), params: { from: 95 }
    follow_redirect!
    assert_match "Collecting from #95", response.body
    assert_select "[data-collect] button", "Collect the whole run instead"
    assert_match "you own 0 of 3 · 2 wanted · 1 missing", response.body

    get wishlist_items_path
    assert_select "[data-magazines] a[href=?]", periodical_path(@interzone, show: "wanted"), text: /Interzone.*collecting from #95.*2 wanted/m

    # Owned, then not after all: a gap again, so wanted again.
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: [ issue(95).id ] }
    assert_equal [ :owned, nil ], [ issue(95).status, issue(95).wish ]
    post mark_periodical_path(@interzone), params: { mark: "disown", issue_ids: [ issue(95).id ] }
    assert_equal :wanted, issue(95).status

    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: [ issue(95).id ] } # now his own
    delete collect_periodical_path(@interzone)
    assert_equal [ :wanted, :missing ], [ issue(95).status, issue(262).status ]
  end

  test "a barcode scanned: which magazine, once; then the issue's number, and it's owned" do
    get add_book_path(q: "9770264359220")
    assert_select "[data-which-magazine] button", "Interzone"
    post barcode_periodical_path(@interzone), params: { barcode: "9770264359" }
    assert_redirected_to add_book_path(magazine: "interzone")

    get add_book_path(q: "9770264359152") # another price: known now
    assert_redirected_to add_book_path(magazine: "interzone")
    get add_book_path(magazine: "interzone", issue: "95")
    assert_select "[data-which-issue] input[name=issue]"
    here = add_book_path(magazine: "interzone", issue: "95")
    assert_select "[data-issue=missing] input[name=return_to][value=?]", here
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: [ issue(95).id ], return_to: here }
    follow_redirect!
    assert_select "[data-issue=owned]"

    get add_book_path(magazine: "interzone", issue: "999")
    assert_match "ISFDB has no “999” of Interzone", response.body
    get works_path(q: "9770264359220") # the header search
    assert_redirected_to periodical_path(@interzone)
  end

  test "a US magazine's UPC is asked about beside the paperback's advice" do
    get add_book_path(q: "071486023418")
    assert_select "[data-which-magazine]"
    assert_match "US retail UPC", response.body
    post barcode_periodical_path(@interzone), params: { barcode: "071486023418" }
    assert_equal [ "071486023418" ], @interzone.reload.barcodes
  end

  test "the Books list is books; a search shows the magazine and its issues above them" do
    Periodicals::Filing.own!([ issue(94) ])
    book = Work.create!(title: "Interzone: The 1st Anthology", literary_form: "anthology")
    get works_path
    assert_no_match(/Interzone #94/, response.body)

    get works_path(q: "interzone")
    assert_select "[data-magazines] [data-periodical] a[href=?]", periodical_path(@interzone)
    assert_match "you own 1 of 3", response.body
    assert_match book.title, response.body

    get works_path(q: "interzone 95") # a gap: owned from here, and back to the search, which opens it
    assert_select "[data-issue=missing] a", "Interzone #95 (May 1995)"
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: [ issue(95).id ], return_to: works_path(q: "interzone 95") }
    assert_redirected_to works_path(q: "interzone 95")
    follow_redirect!
    assert_redirected_to work_path(issue(95).work)

    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: [ issue(262).id ], return_to: "//elsewhere.example" }
    assert_redirected_to periodical_path(@interzone)
  end

  test "a search for only a magazine's name opens it" do
    get works_path(q: "interzone")
    assert_redirected_to periodical_path(@interzone)
  end

  test "Add a book: an issue of a magazine he has, without asking the providers; one he hasn't, looked up as a magazine" do
    get add_book_path(q: "interzone 95") # an unstubbed request would fail
    assert_select "[data-issue=missing] form button", "I own this"

    stub_isfdb("/search", [])
    stub_request(:get, /openlibrary\.org/).to_return(status: 200, body: { docs: [] }.to_json)
    get add_book_path(q: "analog april 1975")
    assert_select "a[href=?]", periodicals_path(q: "analog")
  end

  test "Add a book: a magazine's ISBN isn't offered as a book" do
    stub_isfdb("/isbn/9780993441370", [ { "_isfdb_pub_id" => 9, "_isfdb_title_id" => 7, "title" => "Shoreline", "magazine" => { "id" => 40411, "name" => "Shoreline of Infinity" } } ])
    get add_book_path(q: "9780993441370")
    assert_select "[data-isbn-magazine] a[href=?]", periodicals_path(q: "Shoreline of Infinity")
    assert_select "a", text: "Choose edition", count: 0
  end

  test "signed out: nothing" do
    sign_out
    get periodicals_path
    assert_redirected_to new_session_path
  end

  test "what's for sale of the issues wanted: bargains, all, by seller; a price to pay; a dismissal" do
    issue(94).update!(wish: "wanted")
    listing = @interzone.ebay_listings.create!(ebay_item_id: "v1|1|0", title: "INTERZONE #94", url: "https://www.ebay.co.uk/itm/1", image_url: "https://i.ebayimg.com/images/g/x/s-l1600.jpg",
                                               price: 500, shipping: 100, found_by: "keyword", identified_by: "title", periodical_issue_ids: [ issue(94).id ], seller: "rai0987",
                                               first_seen_at: Time.current, last_seen_at: Time.current)
    get periodical_path(@interzone)
    assert_select "a[href=?]", ebay_periodical_path(@interzone), "1 issue you want on eBay"

    get ebay_periodical_path(@interzone)
    assert_select "[data-offer]", 0
    assert_match "No bargains just now", response.body
    get ebay_periodical_path(@interzone, show: "all")
    assert_select "[data-offer]", /Interzone #94 \(April 1995\).*£5\.00 \+ £1\.00 postage/m
    assert_select "[data-offer] img[src*=?]", "s-l300"
    get ebay_periodical_path(@interzone, by: "seller")
    assert_select "[data-seller-group] summary", /rai0987\s+· 1 issue/

    patch ebay_periodical_path(@interzone), params: { target_price: "£6" }
    assert_equal 600, @interzone.reload.target_price
    get finds_path
    assert_select "[data-magazines] a[href=?]", ebay_periodical_path(@interzone), /1 issue you want/
    patch ebay_periodical_path(@interzone), params: { target_price: "lots" }
    assert_equal "That isn't a price.", flash[:alert]

    post dismiss_ebay_listing_path(listing)
    get finds_path
    assert_select "[data-magazines]", 0
    post restore_ebay_listing_path(listing)
    assert_redirected_to ebay_periodical_path(@interzone)
    patch ebay_periodical_path(@interzone), params: { target_price: "" }
    assert_nil @interzone.reload.target_price
  end
end
