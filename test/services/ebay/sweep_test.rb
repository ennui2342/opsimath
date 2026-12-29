require "test_helper"

module Ebay
  class SweepTest < ActiveSupport::TestCase
    class FakeClient
      attr_reader :calls, :opened

      def initialize(by_query, menus = {}) = (@by_query = by_query; @menus = menus; @calls = []; @opened = [])

      def item_group(id) = (@opened << id) && @menus.fetch(id)

      def search(**params)
        @calls << params
        @by_query.fetch(params[:gtin] || params[:q], [])
      end
    end

    setup do
      @profile = CollectingProfile.new(recent_years: 5, favourite_artist_min_owned: 5)
      @item = create_want(title: "Hello Summer, Goodbye", author: "Michael G. Coney", isbns: [ "0575019743" ])
      add_printing(@item, 1, binding: "pb", publish_date: "1978-04", publisher: "Pan Books")
    end

    def summary(id, title, price: "4.99", **extra)
      { "itemId" => id, "title" => title, "itemWebUrl" => "https://www.ebay.co.uk/itm/#{id}",
        "price" => { "value" => price, "currency" => "GBP" }, "buyingOptions" => [ "FIXED_PRICE" ],
        "condition" => "Good", "itemLocation" => { "country" => "GB" },
        "seller" => { "username" => "bookfinder_uk", "feedbackPercentage" => "99.8", "feedbackScore" => 1234 },
        "shippingOptions" => [ { "shippingCostType" => "FIXED", "shippingCost" => { "value" => "2.70" } } ] }.merge(extra)
    end

    def sweep(client, now: Time.current) = Sweep.new(client:, profile: @profile, now:).run

    test "searches by keyword (UK, cheapest first) and by the wishlisted ISBN, recording relevant listings" do
      client = FakeClient.new(
        "Hello Summer, Goodbye Michael G. Coney" => [
          summary("1", "Hello Summer, Goodbye - Michael Coney - Pan 1978"),
          summary("2", "Job lot 10 sci-fi books inc Hello Summer Goodbye Coney"),
          summary("3", "Hello Summer Goodbye by Lisa Smith (romance)"),
          summary("5", "York Notes: Hello Summer, Goodbye (Michael Coney) study guide")
        ],
        "9780575019744" => [ summary("1", "Hello Summer, Goodbye - Michael Coney - Pan 1978"), summary("4", "Coney: Hello Summer, Goodbye", price: "30.00") ]
      )

      result = sweep(client)

      assert_equal({ category_ids: "267", filter: "itemLocationCountry:GB", sort: "price" },
                   client.calls.first.slice(:category_ids, :filter, :sort))
      assert_equal %w[1 4], @item.work.ebay_listings.order(:ebay_item_id).pluck(:ebay_item_id)
      listing = @item.work.ebay_listings.find_by(ebay_item_id: "1")
      assert_equal [ 499, 270, "keyword", 769 ], [ listing.price, listing.shipping, listing.found_by, listing.total ]
      assert_equal [ "bookfinder_uk", 1234, "99.8" ], [ listing.seller, listing.seller_feedback_score, listing.seller_feedback_percentage ]
      assert_equal "gtin", @item.work.ebay_listings.find_by(ebay_item_id: "4").found_by
      assert_equal 2, result.created
    end

    test "books the profile doesn't hunt are never searched" do
      @item.work.provider_editions.delete_all
      author_living!(@item) # living author, no A-format: buy new
      client = FakeClient.new({})

      assert_equal 0, sweep(client).hunted
      assert_empty client.calls
    end

    test "a listing seen again is updated, not duplicated; one unseen for a week is ended" do
      client = FakeClient.new("Hello Summer, Goodbye Michael G. Coney" => [ summary("1", "Hello Summer, Goodbye Coney", price: "6.00") ])
      sweep(client, now: 10.days.ago)
      stale = @item.work.ebay_listings.create!(ebay_item_id: "old", title: "x", found_by: "keyword", first_seen_at: 10.days.ago, last_seen_at: 10.days.ago)

      sweep(client)

      listing = @item.work.ebay_listings.find_by(ebay_item_id: "1")
      assert_equal 600, listing.price
      assert listing.first_seen_at < 9.days.ago
      assert_nil listing.ended_at
      assert_not_nil stale.reload.ended_at
    end

    test "an auction past its end time is ended" do
      ended = @item.work.ebay_listings.create!(ebay_item_id: "a", title: "x", found_by: "keyword", buying_options: [ "AUCTION" ],
                                          auction_ends_at: 1.hour.ago, first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)

      sweep(FakeClient.new({}))

      assert_not_nil ended.reload.ended_at
    end

    def choice(id, label, stock: "IN_STOCK", photo: id)
      { "itemId" => "v1|7|#{id}", "title" => "Build your own bundle: SF", "price" => { "value" => "3.00", "currency" => "GBP" },
        "itemWebUrl" => "https://www.ebay.co.uk/itm/7?var=#{id}&amdata=enc%3Axyz", "image" => { "imageUrl" => "https://i.ebayimg.com/#{photo}.jpg" },
        "localizedAspects" => [ { "name" => "Title", "value" => label }, { "name" => "Language", "value" => "English" } ],
        "estimatedAvailabilities" => [ { "estimatedAvailabilityStatus" => stock } ] }
    end

    def menu(title = "Build your own bundle: SF")
      summary("v1|7|1", title, "itemGroupType" => "SELLER_DEFINED_VARIATIONS",
                               "thumbnailImages" => [ { "imageUrl" => "https://i.ebayimg.com/whole-menu.jpg" } ])
    end

    test "a menu two books turn up on is opened once, and each book in stock is a listing with its own photo" do
      wizard = create_want(title: "Wizard", author: "John Varley")
      author_dead!(wizard, "2015")
      add_printing(wizard, 9, binding: "pb", publish_date: "1981", publisher: "Orbit")
      menus = { "7" => [ choice(1, "Michael Coney - Hello Summer, Goodbye"), choice(2, "John Varley - Wizard"), choice(3, "John Varley - Titan"),
                         choice(4, "John Varley - Wizard (2)", stock: "OUT_OF_STOCK") ] }
      found = { "Hello Summer, Goodbye Michael G. Coney" => [ menu ], "Wizard John Varley" => [ menu ] }

      client = FakeClient.new(found, menus)
      result = sweep(client)

      assert_equal %w[7], client.opened
      assert_equal [ 1, 2, 2 ], [ result.menus, result.seen, result.created ]
      listing = wizard.work.ebay_listings.sole
      assert_equal [ "v1|7|2", "menu", "https://i.ebayimg.com/2.jpg", "https://www.ebay.co.uk/itm/7?var=2", "bookfinder_uk", 570 ],
                   [ listing.ebay_item_id, listing.found_by, listing.image_url, listing.link, listing.seller, listing.total ]
      assert_equal "John Varley - Wizard: Build your own bundle: SF", listing.title

      menus["7"] = [ choice(1, "Michael Coney - Hello Summer, Goodbye"), choice(2, "John Varley - Wizard", stock: "OUT_OF_STOCK") ]
      sweep(FakeClient.new(found, menus))
      assert_not_nil listing.reload.ended_at
      assert_nil @item.work.ebay_listings.sole.ended_at
    end

    test "one photo for a whole menu is no book's; an audiobook menu isn't opened" do
      found = ->(title) { { "Hello Summer, Goodbye Michael G. Coney" => [ menu(title) ] } }
      menus = { "7" => [ choice(1, "Hello Summer, Goodbye", photo: "all"), choice(2, "Brontomek!", photo: "all") ] }

      audio = FakeClient.new(found.("Michael Coney audiobooks CD"), menus)
      sweep(audio)
      assert_empty audio.opened

      sweep(FakeClient.new(found.("Michael Coney: select titles"), menus))
      assert_nil @item.work.ebay_listings.sole.image_url
    end

    test "a menu eBay won't open is counted, and what it had stays for sale" do
      client = FakeClient.new({ "Hello Summer, Goodbye Michael G. Coney" => [ menu ] }, { "7" => [ choice(1, "Coney - Hello Summer, Goodbye"), choice(2, "Titan") ] })
      sweep(client)
      def client.item_group(_) = raise(Error, "500 from eBay")

      assert_equal 1, sweep(client).failed
      assert_nil @item.work.ebay_listings.sole.ended_at
    end
  end
end
