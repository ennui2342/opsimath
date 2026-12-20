require "test_helper"

module Selling
  class PricingTest < ActiveSupport::TestCase
    setup do
      @settings = SellingSettings.current
      @settings.update!(large_letter_pence: 200, minimum_pence: 500, floor_percent: 50)
      @item = SaleItem.create!(status: "identified", title: "Norstrilia", author: "Cordwainer Smith", condition: "good",
                               postage_class: "large_letter", provider: "isfdb", provider_id: "1")
    end

    def comp(id, total, condition: "Good", same: true, ended: nil, first_seen: 30.days.ago)
      @item.ebay_listings.create!(ebay_item_id: "v1|#{id}|0", title: "Norstrilia Cordwainer Smith", price: total, shipping: 0,
                                  condition:, buying_options: [ "FIXED_PRICE" ], found_by: "keyword",
                                  identified_by: same ? "cover" : "unknown", first_seen_at: first_seen, last_seen_at: Time.current,
                                  ended_at: ended)
    end

    test "starts at the lower quartile of same-printing copies, delivered, less the postage, to 49p or 99p" do
      [ 900, 1000, 1200, 1500, 2000 ].each_with_index { |p, i| comp(i, p) }
      comp(9, 400, same: false) # another printing: ignored, there are enough of the same

      result = Pricer.price(@item, settings: @settings)

      assert_equal 799, result.start # £10 lower quartile, less £2 postage, to £7.99
      assert_equal 500, result.floor # half is under the £5 minimum
      assert_equal "same printing", result.evidence["basis"]
    end

    def sold(paid, provider_id: "1", condition: nil, listed: nil, at: 2.months.ago, title: "Norstrilia by Cordwainer Smith (Del Rey 1978)")
      SaleItem.create!(status: "posted", title: "Norstrilia", provider: "isfdb", provider_id:, sold_price: paid, sold_at: at,
                       condition:, listed_at: listed, reading: { "listing_title" => title })
    end

    test "his own sale of the printing lifts the start towards it, no further than the listings' median" do
      [ 900, 1000, 1200, 1500, 2000 ].each_with_index { |p, i| comp(i, p) } # quartile £10, median £12
      sold(1499, condition: "good")
      sold(5000, provider_id: "2") # another printing: not this one's evidence
      sold(1499, condition: "good", at: 3.years.ago) # too long ago

      result = Pricer.price(@item, settings: @settings)

      assert_equal 999, result.start # lifted from £7.99 to the median £12 less £2 postage, not to £14.99
      assert_equal [ 1499 ], result.evidence["own"].map { |s| s["paid"] }
    end

    test "a sale that went quickly, the start never goes under; a vgc one is brought to this copy's condition" do
      comp(1, 800)
      comp(2, 900)
      sold(1199, title: "Norstrilia by Cordwainer Smith (Del Rey 1978) vgc", listed: 2.months.ago - 5.days)

      result = Pricer.price(@item, settings: @settings)

      assert_equal "very_good", result.evidence["own"].first["condition"]
      assert_equal 999, result.start # £11.99 as Good is £10.19, which it went for within days
    end

    test "with no listings at all, his own sales price it" do
      sold(799, condition: "good")

      assert_equal 799, Pricer.price(@item, settings: @settings).start
    end

    test "condition counts: a Very Good copy's price is brought down to a Good one's" do
      comp(1, 1000, condition: "Very Good")
      comp(2, 1000, condition: "Very Good")

      result = Pricer.price(@item, settings: @settings)

      assert_equal [ 850, 850 ], result.evidence["asking"]
    end

    test "within the grade: a Good− copy is priced 10% under a typical Good one, a Good+ 5% over, the reason kept" do
      comp(1, 1000)
      comp(2, 1000)
      @item.update!(condition_step: "minus", condition_reason: "faded spine")

      result = Pricer.price(@item, settings: @settings)
      assert_equal [ 900, 900 ], result.evidence["asking"]
      assert_equal [ "Good−", "minus", "faded spine" ], result.evidence.values_at("grade", "step", "step_reason")

      @item.update!(condition_step: "plus")
      assert_equal [ 1050, 1050 ], Pricer.price(@item, settings: @settings).evidence["asking"]
    end

    test "copies that went within three weeks cap the price at their median" do
      [ 2000, 2200, 2400 ].each_with_index { |p, i| comp(i, p) }
      comp(7, 1200, ended: 3.days.ago, first_seen: 10.days.ago)
      comp(8, 1400, ended: 2.days.ago, first_seen: 9.days.ago)

      assert_equal 1099, Pricer.price(@item, settings: @settings).start # quick median £13, less £2
    end

    test "nothing to go on: no price" do
      assert_nil Pricer.price(@item, settings: @settings)
    end

    test "postage: any paperback up to 22 mm thick from its pages is a Large Letter; thicker a small parcel; hardbacks by hand" do
      assert_equal "large_letter", Postage.classify(binding: "tp", page_count: 344, spine_width_mm: 30) # The Burning Dark: ~20 mm, not Claude's 30
      assert_equal 19.9, Postage.thickness_mm(page_count: 344, spine_width_mm: 30)
      assert_equal "large_letter", Postage.classify(binding: "pb", page_count: 380, spine_width_mm: nil)
      assert_equal "small_parcel", Postage.classify(binding: "pb", page_count: 420, spine_width_mm: nil)
      assert_equal "small_parcel", Postage.classify(binding: "pb", page_count: nil, spine_width_mm: 28)
      assert_equal "bespoke", Postage.classify(binding: "hc", page_count: 200, spine_width_mm: 20)
      assert_equal "small_parcel", Postage.classify(binding: "tp", page_count: 344, spine_width_mm: 24, measured: true) # measured beats pages
      assert Postage.borderline?(21.0)
      assert_not Postage.borderline?(15.0)
    end

    test "the eBay title: what buyers search for first, the least important dropped to fit 80 characters" do
      item = SaleItem.new(title: "The Burning Dark", author: "Adam Christopher", publisher: "Titan Books", publish_date: "2014-03-28", binding: "tp",
                          value_notes: [ "Signed by the author on the title page" ], reading: { "first_printing" => true })
      assert_equal "The Burning Dark by Adam Christopher SIGNED First Edition Titan 2014 Paperback", Lister.new(account: nil).listing_title(item)

      long = SaleItem.new(title: "Best Science Fiction Stories of Clifford D. Simak", author: "Clifford D. Simak", publisher: "Paperback Library",
                          publish_date: "1972-06", binding: "pb", value_notes: [], reading: {})
      assert_equal "Best Science Fiction Stories of Clifford D. Simak by Clifford D. Simak 1972", Lister.new(account: nil).listing_title(long)

      subtitled = SaleItem.new(title: "Space Relations: A Slightly Gothic Interplanetary Tale", author: "Donald Barr", publisher: "Millington",
                               publish_date: "1974", binding: "hc", value_notes: [], reading: { "edition_label" => "First UK Edition" })
      assert_equal "Space Relations by Donald Barr First UK Edition Millington 1974 Hardcover",
                   Lister.new(account: nil).listing_title(subtitled) # the subtitle goes before anything else
    end

    test "a sale item's price changes are recorded, and reaching the floor starts its clock" do
      @item.update!(floor_price: 500)
      @item.reprice!(900, reason: "starting price")
      @item.reprice!(500, reason: "cut")

      assert_equal [ 900, 500 ], @item.price_changes.map(&:price)
      assert @item.at_floor_since
    end
  end
end
