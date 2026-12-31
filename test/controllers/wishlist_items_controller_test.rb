require "test_helper"

class WishlistItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @item = create_want
    author_dead!(@item, "2015-05-24")
    add_printing(@item, 1, binding: "pb", publish_date: "1977-09", publisher: "Orbit",
                                     cover_artist: "Gino D'Achille", cover_url: "https://covers.test/77.jpg", cover_group: "1")
    add_printing(@item, 2, binding: "pb", publish_date: "1979", publisher: "Orbit",
                                     cover_artist: "Peter Jones", cover_url: "https://covers.test/79.jpg", cover_group: "2")
    add_printing(@item, 3, binding: "pb", publish_date: "1985", publisher: "Orbit",
                                     cover_artist: "Peter Jones", cover_url: "https://covers.test/79.jpg", cover_group: "2")
    add_printing(@item, 4, binding: "tp", publish_date: "2010", publisher: "TaLeKa", cover_group: "4")
    now = Time.current
    @item.work.ebay_listings.create!(ebay_item_id: "a", title: "The Birthgrave Orbit 1979", url: "https://www.ebay.co.uk/itm/a", price: 450, shipping: 270,
                                found_by: "keyword", matched_pub_ids: [ 2, 3 ], identified_by: "cover", first_seen_at: now, last_seen_at: now)
    @item.work.ebay_listings.create!(ebay_item_id: "b", title: "Birthgrave TaLeKa trade paperback", url: "https://www.ebay.co.uk/itm/b", price: 900,
                                found_by: "keyword", matched_pub_ids: [ 4 ], identified_by: "text", first_seen_at: now, last_seen_at: now)
    @item.work.ebay_listings.create!(ebay_item_id: "c", title: "Birthgrave tanith lee pb", url: "https://www.ebay.co.uk/itm/c", price: 300,
                                found_by: "keyword", identified_by: "unknown", first_seen_at: now, last_seen_at: now)
    sign_in_as users(:one)
  end

  test "index lists the newest want first, with the date it was added" do
    older = Want.create!(work: Work.create!(title: "Black Easter", literary_form: "novel"), created_at: 3.days.ago)
    @item.update!(created_at: 1.day.ago)
    newest = Want.create!(work: Work.create!(title: "Vor", literary_form: "novel"))

    get wishlist_items_url

    titles = css_select("li a.font-medium").map { |a| a.text.strip }
    assert_equal [ newest.work.title, "The Birthgrave", older.work.title ], titles
    assert_select "li time[datetime=?]", newest.created_at.to_date.iso8601, text: newest.created_at.strftime("%-d %b")
    assert_select "li time[datetime=?]", older.created_at.to_date.iso8601
  end

  test "a book not out yet shows when it is, on the list, its page and the book's" do
    work = Work.create!(title: "Merlin's Way", literary_form: "novel", original_publication_year: Date.current.year + 1)
    want = work.create_want!
    date = Date.new(Date.current.year + 1, 2, 16)
    work.provider_editions.create!(provider: "googlebooks", provider_id: "x", publish_date: date.iso8601)

    [ wishlist_items_url, wishlist_item_url(want), work_url(work) ].each do |url|
      get url
      assert_select "span", { text: "Out 16 Feb #{date.year}", count: 1 }, url
    end
  end

  test "index lists the wishlist with each hunted book's chosen covers" do
    get wishlist_items_url

    assert_response :success
    assert_select "a[href=?]", work_path(@item.work), text: "The Birthgrave"
    assert_select "a[href=?]", wishlist_item_path(@item) # price and covers: to bargain hunting
    assert_select "span", text: "2/2 covers"
  end

  test "show offers one card per A-format cover, listings on their cover, the rest set apart" do
    get wishlist_item_url(@item)

    assert_response :success
    assert_select "input[type=checkbox][name='covers[]']", count: 2 # the 1979/1985 Orbits share a cover; the tp isn't offered
    assert_select "input[type=checkbox][value='2'][checked]"
    assert_select "a[href='https://www.ebay.co.uk/itm/a']", text: /£4.50 \+ £2.70/
    assert_select "h2", text: /Other printings and formats \(1\)/
    assert_select "h2", text: /Printing unknown \(1\)/
  end

  test "saving a subset of covers stores those printings; target price in pence; buy-new choice" do
    patch wishlist_item_url(@item), params: { covers: [ "2" ], target_price: "£6.50", buy_new: "hunt" }

    assert_redirected_to wishlist_item_path(@item)
    @item.reload
    assert_equal [ 2, 3 ], @item.printing_override_ids.sort
    assert_equal 650, @item.target_price
    assert_equal false, @item.buy_new_override
  end

  test "choosing every cover clears the override, so the rule stays in charge" do
    @item.update!(printing_override_ids: [ 2, 3 ])

    patch wishlist_item_url(@item), params: { covers: [ "1", "2" ], target_price: "", buy_new: "rule" }

    @item.reload
    assert_nil @item.printing_override_ids
    assert_nil @item.target_price
    assert_nil @item.buy_new_override
  end

  test "a book's eBay page: every copy on the wanted covers, cheapest first, then the rest; linked from the book" do
    now = Time.current
    @item.work.ebay_listings.create!(ebay_item_id: "d", title: "The Birthgrave Orbit 1985", url: "https://www.ebay.co.uk/itm/d", price: 200, shipping: 100,
                                found_by: "keyword", matched_pub_ids: [ 2, 3 ], identified_by: "cover", first_seen_at: now, last_seen_at: now)
    @item.work.ebay_listings.create!(ebay_item_id: "e", title: "Sold", url: "https://www.ebay.co.uk/itm/e", price: 100, ended_at: now,
                                found_by: "keyword", matched_pub_ids: [ 2, 3 ], identified_by: "cover", first_seen_at: now, last_seen_at: now)
    @item.work.ebay_listings.create!(ebay_item_id: "f", title: "Dismissed", url: "https://www.ebay.co.uk/itm/f", price: 100, status: "dismissed",
                                found_by: "keyword", matched_pub_ids: [ 2, 3 ], identified_by: "cover", first_seen_at: now, last_seen_at: now)

    get work_url(@item.work)
    assert_select "a[href=?]", ebay_wishlist_item_path(@item), text: "4 on eBay"

    get ebay_wishlist_item_url(@item)
    assert_response :success
    assert_equal %w[d a], css_select("article a:contains('Open on eBay')").map { |a| a["href"].split("/").last }
    assert_select "h2", text: /Printing unknown \(1\)/
    assert_select "h2", text: /Printings you're not hunting \(1\)/
    assert_select "a[href='https://www.ebay.co.uk/itm/e'], a[href='https://www.ebay.co.uk/itm/f']", count: 0
  end

  test "a cover chosen outside the rule is on the eBay page, and can be dropped from there" do
    @item.update!(printing_override_ids: [ 4 ])

    get ebay_wishlist_item_url(@item)
    assert_select "article a[href='https://www.ebay.co.uk/itm/b']", text: "Open on eBay"

    post drop_cover_wishlist_item_url(@item, cover_id: 4)
    assert_equal [], @item.reload.printing_override_ids
  end

  test "the eBay page of a book with nothing found, and of one that's bought new" do
    @item.work.ebay_listings.destroy_all
    get work_url(@item.work)
    assert_select "a[href=?]", ebay_wishlist_item_path(@item), text: "Nothing on eBay"
    get ebay_wishlist_item_url(@item)
    assert_select "[data-on-ebay]", text: /Nothing found for sale/

    new_book = create_want(title: "Klara", author: "Kazuo Ishiguro")
    author_living!(new_book)
    get ebay_wishlist_item_url(new_book)
    assert_select "[data-on-ebay]", text: /isn't searched/
  end

  test "correcting a listing from the eBay page goes back to it, but never off the site" do
    listing = @item.work.ebay_listings.find_by!(ebay_item_id: "a")
    back = ebay_wishlist_item_url(@item)

    get edit_ebay_listing_url(listing), headers: { "Referer" => back }
    assert_select "input[name=back][value=?]", back
    patch ebay_listing_url(listing), params: { printing: "unknown", back: }
    assert_redirected_to back

    patch ebay_listing_url(listing), params: { printing: "unknown", back: "https://evil.test/" }
    assert_redirected_to finds_path
  end

  test "requires login" do
    sign_out
    get wishlist_items_url
    assert_redirected_to new_session_path
  end

  test "not this cover, from a find card: the cover leaves the chosen set and its cards go, with an undo" do
    listing = @item.work.ebay_listings.find_by!(ebay_item_id: "a")

    post drop_cover_wishlist_item_url(@item, cover_id: 2), params: { card: "ebay_listing_#{listing.id}" }, as: :turbo_stream

    assert_equal [ 1 ], @item.reload.printing_override_ids
    assert_match %(<turbo-stream action="replace" target="ebay_listing_#{listing.id}">), response.body
    assert_match %(<turbo-stream action="remove" targets=".find-cover-#{@item.id}-2">), response.body
    assert_match "Peter Jones cover", response.body

    post restore_cover_wishlist_item_url(@item, cover_id: 2)

    assert_redirected_to finds_path
    assert_nil @item.reload.printing_override_ids # both covers chosen again: back to the rule
  end

  test "not this cover only ever targets a find card" do
    post drop_cover_wishlist_item_url(@item, cover_id: 2), params: { card: "main" }, as: :turbo_stream

    assert_match %(target="none"), response.body
  end

  test "all formats shows every physical cover; a cover chosen there survives saving the rule's view" do
    add_printing(@item, 5, binding: "hc", publish_date: "1976", publisher: "DAW Books", cover_url: "https://covers.test/hc.jpg", cover_group: "5")

    get wishlist_item_url(@item)
    assert_select "img[src=?]", "https://covers.test/hc.jpg", count: 0
    get wishlist_item_url(@item, all: 1)
    assert_select "img[src=?]", "https://covers.test/hc.jpg"

    patch wishlist_item_url(@item), params: { all: "1", covers: %w[1 2 5] }
    assert_equal [ 1, 2, 3, 5 ], @item.reload.printing_override_ids.sort

    patch wishlist_item_url(@item), params: { covers: %w[1 2] } # the rule's view, which doesn't show the hardback
    assert_equal [ 1, 2, 3, 5 ], @item.reload.printing_override_ids.sort
  end

  test "the wishlist and bargain-hunting pages link the book's title to its page" do
    get wishlist_items_url
    assert_select "a[href=?]", work_path(@item.work), text: @item.work.title

    get wishlist_item_url(@item)
    assert_select "h1 a[href=?]", work_path(@item.work)
  end

  test "the cover picker has select all / clear all; saving with every cover cleared hunts none" do
    get wishlist_item_url(@item)
    assert_select "[data-controller=check-all] button", text: "Clear all"

    patch wishlist_item_url(@item), params: { target_price: "" } # no covers ticked

    assert_equal [], @item.reload.printing_override_ids
  end
end
