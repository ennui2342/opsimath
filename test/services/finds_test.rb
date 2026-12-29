require "test_helper"

class FindsTest < ActiveSupport::TestCase
  setup do
    @item = create_want
    author_dead!(@item, "2015")
    add_printing(@item, 2, binding: "pb", publish_date: "1979", publisher: "Orbit", cover_group: "2")
    add_printing(@item, 4, binding: "pb", publish_date: "1981", publisher: "DAW Books", cover_group: "4")
  end

  def listing(total, pubs = [ 2 ], **attrs)
    now = Time.current
    @item.work.ebay_listings.create!({ ebay_item_id: SecureRandom.hex(4), title: "The Birthgrave", price: total, shipping: 0,
                                  found_by: "keyword", matched_pub_ids: pubs, identified_by: "cover",
                                  first_seen_at: now, last_seen_at: now }.merge(attrs))
  end

  test "a listing well below the median of its own cover's listings is a find" do
    cheap = listing(500)
    [ 1200, 1400, 1500 ].each { |p| listing(p) }
    listing(100, [ 4 ]) # another cover — doesn't count towards cover 2's median, and is alone on its own

    finds = Finds.all

    assert_equal [ cheap ], finds.map(&:listing)
    assert_equal :spread, finds.first.reason
    assert_equal 1300, finds.first.median
    assert_equal 4, finds.first.count
  end

  test "only a cover's cheapest listing is a spread find — the rest are its going rate" do
    cheapest = listing(350)
    listing(360)
    [ 1200, 1400, 1500 ].each { |p| listing(p) }

    assert_equal [ cheapest ], Finds.all.map(&:listing)
  end

  test "with two for sale, one well under the other is a find; one alone never is, but both covers are listed as few" do
    cheap = listing(500)
    listing(1500)
    alone = listing(300, [ 4 ])

    find = Finds.all.sole
    assert_equal [ cheap, :spread, 1500 ], [ find.listing, find.reason, find.other ]
    assert_equal [ alone, cheap ], Finds.few.map(&:listing)

    listing(1400)
    assert_equal [ alone ], Finds.few.map(&:listing)
  end

  test "with two for sale at much the same price, neither is a find" do
    listing(800)
    listing(1500)

    assert_empty Finds.all
  end

  test "at or under the target price is a find; over it, a copy cheap for its cover isn't" do
    @item.update!(target_price: 450)
    under = listing(400, [ 4 ])
    listing(500) # 40% of the usual price, but over the target
    [ 1200, 1400, 1500 ].each { |p| listing(p) }

    assert_equal [ under ], Finds.all.map(&:listing)
    assert_equal :target, Finds.all.first.reason
  end

  test "a dismissed listing's price still counts: median and listing count are unchanged, and the next copy can be a find" do
    listing(300, status: "dismissed")
    next_cheapest = listing(500)
    [ 1200, 1400 ].each { |p| listing(p) }
    listing(100, status: "wrong_book") # not this book: not its market either

    find = Finds.all.sole

    assert_equal next_cheapest, find.listing
    assert_equal [ 850, 4 ], [ find.median, find.count ]
  end

  test "dismissed, ended, and unwanted-cover listings are never finds" do
    @item.update!(target_price: 2000, printing_override_ids: [ 2 ]) # cover 4 not wanted
    listing(500, [ 4 ])
    listing(500, status: "dismissed")
    listing(500, ended_at: 1.hour.ago)
    kept = listing(600)

    assert_equal [ kept ], Finds.all.map(&:listing)
  end

  test "with a target price set, the target is the only test: a copy well below the usual price but over target isn't a find" do
    @item.update!(target_price: 1000)
    [ 2000, 2000, 2000 ].each { |t| listing(t) }
    listing(900)

    finds = Finds.all

    assert_equal [ 900 ], finds.map { |f| f.listing.total }
    assert_equal [ :target ], finds.map(&:reason)

    @item.update!(target_price: 500)
    assert_empty Finds.all # £9 is 45% of usual, but over a £5 target
  end

  test "by seller: each one's cheapest copy of every cover wanted, find or not, when they have two books or more" do
    other = create_want(title: "Volkhavaar", author: "Tanith Lee")
    author_dead!(other, "2015")
    add_printing(other, 12, binding: "pb", publish_date: "1981", publisher: "Hamlyn", cover_group: "12")
    find = listing(500, seller: "shelf_life")
    listing(900, seller: "shelf_life")
    [ 1200, 1400, 1500 ].each { |p| listing(p, seller: "one_book_only") }
    listing(100, seller: "shelf_life", status: "dismissed")
    now = Time.current
    plain = other.work.ebay_listings.create!(ebay_item_id: "v", title: "Volkhavaar", price: 700, shipping: 0, found_by: "menu", seller: "shelf_life",
                                             matched_pub_ids: [ 12 ], identified_by: "cover", first_seen_at: now, last_seen_at: now)

    sellers = Finds.by_seller

    assert_equal %w[shelf_life], sellers.keys
    assert_equal [ [ find, :spread ], [ plain, nil ] ], sellers["shelf_life"].map { |f| [ f.listing, f.reason ] }
    assert_equal [ find ], Finds.all.map(&:listing)
  end
end
