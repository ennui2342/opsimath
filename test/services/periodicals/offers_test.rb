require "test_helper"

module Periodicals
  class OffersTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    setup do
      @interzone = interzone
      PeriodicalIssue.where(number: %w[94 95]).update_all(wish: "wanted")
    end

    def listing(total, *numbers, seller: "a", lot: numbers.size != 1, **more)
      @interzone.ebay_listings.create!(ebay_item_id: SecureRandom.hex(4), title: "Interzone", url: "https://www.ebay.co.uk/itm/1", price: total, shipping: 0, found_by: "keyword",
                                       identified_by: "title", periodical_issue_ids: numbers.map { |n| issue(n).id }, lot:, seller:, first_seen_at: Time.current, last_seen_at: Time.current, **more)
    end

    def offers = Offers.new(@interzone.reload)

    test "each wanted issue's cheapest; a target price says what's a bargain" do
      listing(900, 94)
      cheap = listing(500, 94)
      listing(700, 95)
      listing(100, 262) # not wanted
      listing(100, 94, status: "dismissed")
      listing(100, 94, ended_at: Time.current)
      assert_equal [ [ "94", 500 ], [ "95", 700 ] ], offers.issue_offers.map { |o| [ o.issues.sole.number, o.each ] }
      assert_empty offers.bargains # too few to say what's usual

      @interzone.update!(target_price: 600)
      assert_equal [ [ cheap, :target ] ], offers.bargains.map { |o| [ o.listing, o.reason ] }
      assert_equal [ @interzone ], Offers.with_bargains.map(&:periodical)
    end

    test "with no target, well under what issues of its age go for" do
      4.times { listing(1000, 95) }
      cheap = listing(500, 94)
      assert_equal [ [ cheap, :spread, 1000 ] ], offers.bargains.map { |o| [ o.listing, o.reason, o.usual ] }
    end

    test "a lot is judged by each issue in it he wants; one that doesn't say comes last" do
      vague = listing(100, lot: true, copies: 10)
      lot = listing(1200, 94, 95, 262)
      assert_equal [ lot, vague ], offers.lots.map(&:listing)
      assert_equal [ %w[94 95], 600 ], offers.lots.first.then { |o| [ o.issues.map(&:number), o.each ] }
      @interzone.update!(target_price: 600)
      assert_equal [ lot ], offers.bargains.map(&:listing)
    end

    test "by seller: who has the most of what he wants" do
      listing(300, 94, seller: "one")
      listing(500, 94, seller: "both")
      listing(500, 95, seller: "both")
      assert_equal [ [ "both", 2 ], [ "one", 1 ] ], offers.by_seller.map { |s, o| [ s, o.size ] }
    end

    test "an issue bought since is no longer offered" do
      listing(500, 94)
      Filing.own!([ issue(94) ])
      assert_empty offers.issue_offers
    end
  end
end
