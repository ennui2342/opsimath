require "test_helper"

module Ui
  class FindCardComponentTest < ViewComponent::TestCase
    setup do
      @item = create_want(target_price: 900)
      printing = ProviderEdition.new(provider: "isfdb", provider_id: "2", publisher: "Orbit", publish_date: "1979", binding: "pb",
                                      cover_url: "https://covers.test/2.jpg")
      @cover = WishlistItemView::Cover.new(id: 2, printings: [ printing ], artists: [ "Peter Jones" ], favourite: true,
                                           chosen: true, listings: [])
      now = Time.current
      @listing = @item.work.ebay_listings.create!(ebay_item_id: "x", title: "Tanith Lee The Birthgrave Orbit pb", url: "https://www.ebay.co.uk/itm/x",
                                             image_url: "https://www.ebay.co.uk/itm/x.jpg", price: 450, shipping: 270, condition: "Good",
                                             found_by: "keyword", first_seen_at: now, last_seen_at: now)
    end

    def find(**attrs) = Finds::Find.new({ listing: @listing, want: @item, cover: @cover, median: 1500, count: 6, reason: :spread }.merge(attrs))

    test "shows the eBay photo beside the matched cover, the price, and why it's a find" do
      render_inline(FindCardComponent.new(find: find))

      assert_selector "img[src='https://www.ebay.co.uk/itm/x.jpg']"
      assert_selector "img[src='https://covers.test/2.jpg']"
      assert_text "★"
      assert_text "£4.50 + £2.70 postage · Good"
      assert_text "48% of the £15.00 median across 6 listings of this cover"
      assert_selector "article#ebay_listing_#{@listing.id}"
    end

    test "with one other for sale, or none, it says so rather than what's usual" do
      render_inline(FindCardComponent.new(find: find(median: 1500, count: 2)))
      assert_text "One of two for sale, the other £22.80"

      render_inline(FindCardComponent.new(find: find(median: 720, count: 1, reason: nil)))
      assert_text "The only copy of this cover for sale"
    end

    test "a target-price find says so" do
      render_inline(FindCardComponent.new(find: find(reason: :target)))

      assert_text "At or under your £9.00 target"
    end
  test "the seller, linked to their eBay profile, and how many more finds are theirs" do
      @listing.update!(seller: "bookfinder_uk", seller_feedback_percentage: "99.8", seller_feedback_score: 1234)

      render_inline(FindCardComponent.new(find: find, same_seller: 2))

      assert_selector "[data-seller] a[href='https://www.ebay.co.uk/usr/bookfinder_uk']", text: "bookfinder_uk"
      assert_text "(99.8%, 1,234) · 2 more finds from this seller"
    end
  end
end
