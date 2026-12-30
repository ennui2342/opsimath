require "test_helper"

module Ebay
  class PeriodicalSweepTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    class FakeClient
      attr_reader :searches, :read
      attr_accessor :found, :menu, :descriptions

      def initialize = (@searches, @read, @found, @menu, @descriptions = [], [], [], [], {})
      def search(**params) = (@searches << params) && found
      def item_group(_id) = menu
      def item(id) = (@read << id) && { "description" => descriptions[id] }
    end

    setup do
      @interzone = interzone
      issue(94).update!(wish: "wanted")
      @client = FakeClient.new
    end

    def sweep(now: Time.current) = PeriodicalSweep.run(client: @client, now:)
    def held = @interzone.ebay_listings.live.order(:ebay_item_id).map { |l| [ l.ebay_item_id, l.periodical_issue_ids.map { |id| PeriodicalIssue.find(id).number }.sort, l.lot ] }

    test "one search a magazine; every issue named is kept, wanted or not" do
      @client.found = [ ebay_summary("1", "INTERZONE #94 April 1995"), ebay_summary("2", "Interzone No. 95"), ebay_summary("3", "Interzone by William S. Burroughs") ]
      result = sweep
      assert_equal [ "interzone" ], @client.searches.map { |s| s[:q] }
      assert_equal [ 1, 2, 2 ], [ result.magazines, result.kept, result.created ]
      assert_equal [ [ "v1|1|0", %w[94], false ], [ "v1|2|0", %w[95], false ] ], held
      assert_equal 0, sweep.created
      assert_equal 0, Ebay::PrintingIdentifier.run.identified
    end

    test "a magazine with nothing wanted isn't searched for" do
      issue(94).update!(wish: nil)
      assert_equal 0, sweep.magazines
      assert_empty @client.searches
    end

    test "a menu is opened: each issue in stock is a listing, gone when it's sold" do
      title = "INTERZONE Science Fiction Magazine - Pick An Issue"
      choice = lambda do |id, text, stock = "IN_STOCK"|
        { "itemId" => "v1|7|#{id}", "title" => title, "price" => { "value" => "5.00", "currency" => "GBP" }, "itemWebUrl" => "https://www.ebay.co.uk/itm/7?var=#{id}&amdata=enc%3Axyz",
          "image" => { "imageUrl" => "https://i.ebayimg.com/#{id}.jpg" },
          "localizedAspects" => [ { "name" => "Issue", "value" => text }, { "name" => "Language", "value" => "English" } ],
          "estimatedAvailabilities" => [ { "estimatedAvailabilityStatus" => stock } ] }
      end
      @client.found = [ ebay_summary("7", title).merge("itemId" => "v1|7|71", "itemGroupType" => "SELLER_DEFINED_VARIATIONS",
                                                        "thumbnailImages" => [ { "imageUrl" => "https://i.ebayimg.com/whole-menu.jpg" } ]) ]
      @client.menu = [ choice.(71, "94 - April 1995"), choice.(72, "95 - May 1995"), choice.(73, "262 - Jan 2016", "OUT_OF_STOCK") ]
      sweep
      assert_equal [ [ "v1|7|71", %w[94], false ], [ "v1|7|72", %w[95], false ] ], held
      listing = @interzone.ebay_listings.find_by!(ebay_item_id: "v1|7|71")
      assert_equal [ "https://www.ebay.co.uk/itm/7?var=71", "bookfinder_uk", 500, "https://i.ebayimg.com/71.jpg" ],
                   [ listing.link, listing.seller, listing.price, listing.image_url ]

      @client.menu = [ choice.(71, "94 - April 1995", "OUT_OF_STOCK"), choice.(72, "95 - May 1995") ]
      sweep
      assert_equal [ "v1|7|72" ], held.map(&:first)
    end

    test "a lot that doesn't say which has its description read, once" do
      @client.found = [ ebay_summary("5", "INTERZONE SCIENCE FICTION MAGAZINE [2 ISSUES]") ]
      @client.descriptions = { "v1|5|0" => "<style>p { margin: 12px }</style><p>INTERZONE.</p><p>Nos. 94 APRIL + 95 MAY 1995. [2 ISSUES].</p>" }
      2.times { sweep }
      assert_equal [ [ "v1|5|0", %w[94 95], true ] ], held
      assert_equal [ "v1|5|0" ], @client.read
    end

    test "eBay's error on one magazine is told, not lost" do
      def @client.search(**) = raise(Ebay::Error, "500 from eBay")
      assert_equal [ "Interzone" ], sweep.failed
    end
  end
end
