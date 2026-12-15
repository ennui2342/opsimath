require "test_helper"

module Selling
  class EbaySideTest < ActiveSupport::TestCase
    # Stands in for Ebay::SellerClient: records each call, answers as eBay would.
    class FakeSeller
      attr_reader :calls, :orders
      attr_accessor :legacy

      def initialize(orders: [], legacy: [])
        @calls = []
        @orders = orders
        @legacy = legacy
      end

      def method_missing(name, *args, **kw)
        @calls << [ name, *args, kw.presence ].compact
        { upload_image: "https://i.ebayimg.com/#{@calls.size}.jpg", create_offer: "OFFER1", publish_offer: "LISTING1",
          opted_in_programs: [], policies: [], create_policy: "POLICY#{@calls.size}", location: nil,
          open_orders: @orders, active_listings: @legacy,
          legacy_item: { "condition_id" => "5000", "specifics" => { "Book Title" => "Marrow", "Author" => "Robert Reed" }, "images" => [],
                         "description" => "Orbit 2001 paperback. Light wear." } }[name]
      end

      def respond_to_missing?(*) = true

      def called(name) = @calls.select { |c| c.first == name }
    end

    setup do
      @settings = SellingSettings.current
      @settings.update!(large_letter_pence: 200, small_parcel_pence: 350, minimum_pence: 500, cut_percent: 10, cut_every_days: 14,
                        floor_days: 30, postcode: "AB1 2CD", town: "Somewhere")
      @account = EbayAccount.create!(environment: Ebay::Environment.name, username: "mark", refresh_token: "r", access_token: "a",
                                     access_token_expires_at: 1.hour.from_now, merchant_location_key: "opsimath-home",
                                     fulfillment_policy_ids: { "large_letter" => "FL", "small_parcel" => "FS" },
                                     return_policy_id: "R", payment_policy_id: "P")
      @item = SaleItem.create!(status: "identified", title: "Norstrilia", author: "Cordwainer Smith", publisher: "Del Rey / Ballantine",
                               publish_date: "1978-11", binding: "pb", page_count: 277, isbn13: "9780345275585",
                               provider: "isfdb", provider_id: "564", condition: "good", faults: [ "spine creasing" ],
                               description: "Del Rey 1978 paperback, read once.", postage_class: "large_letter",
                               price: 899, start_price: 899, floor_price: 500)
      @item.photos.attach(io: File.open(Rails.root.join("test/fixtures/files/cover.png")), filename: "p.png")
    end

    test "listing: photos up, the book as an item, an offer with Best Offer and the Large Letter policy, published" do
      ebay = FakeSeller.new

      Lister.new(client: ebay, account: @account, settings: @settings).list(@item)

      sku, inventory = ebay.called(:put_inventory_item).sole.drop(1)
      assert_equal "opsimath-#{@item.id}", sku
      assert_equal "USED_GOOD", inventory[:condition]
      assert_equal "Norstrilia by Cordwainer Smith Del Rey 1978 Paperback Science Fiction", inventory[:product][:title]
      assert_equal [ "Cordwainer Smith" ], inventory[:product][:aspects]["Author"]
      assert_equal [ [ "No" ], [ "Science Fiction" ], nil ], inventory[:product][:aspects].values_at("Signed", "Genre", "Edition")
      offer = ebay.called(:create_offer).sole.last
      assert_equal "FL", offer[:listingPolicies][:fulfillmentPolicyId]
      assert_equal({ value: "8.99", currency: "GBP" }, offer[:pricingSummary][:price])
      assert_equal({ bestOfferEnabled: false }, offer[:listingPolicies][:bestOfferTerms]) # no offers to manage
      assert_equal %w[listed LISTING1], [ @item.reload.status, @item.ebay_listing_id ]
    end

    test "the parcel, for Simple Delivery: a Large Letter with its estimated weight" do
      ebay = FakeSeller.new

      Lister.new(client: ebay, account: @account, settings: @settings).list(@item)

      package = ebay.called(:put_inventory_item).sole.last[:packageWeightAndSize]
      assert_equal "LARGE_ENVELOPE", package[:packageType]
      assert_equal({ value: 232, unit: "GRAM" }, package[:weight]) # 50 + 0.55 × 277 + 30 for the wrap
    end

    test "setup with Mark's own policies chosen: used, nothing created; no set postage on Simple Delivery" do
      ebay = FakeSeller.new

      Setup.new(account: @account, client: ebay, settings: @settings).run("large_letter" => "SIMPLE", "small_parcel" => "SIMPLE",
                                                                         "return" => "R9", "payment" => "P9")

      assert_empty ebay.called(:create_policy)
      @account.reload
      assert_equal [ "SIMPLE", "SIMPLE", "R9", "P9" ], [ *@account.fulfillment_policy_ids.values_at("large_letter", "small_parcel"),
                                                        @account.return_policy_id, @account.payment_policy_id ]
      @item.update!(postage_class: "bespoke", postage_pence: 450)
      Lister.new(client: ebay, account: @account, settings: @settings).list(@item)
      assert_nil ebay.called(:create_offer).last.last[:listingPolicies][:shippingCostOverrides]
    end

    test "a listing that fails at publishing carries on from there next time: the same offer, not a second" do
      ebay = FakeSeller.new
      def ebay.publish_offer(id)
        @publishes = (@publishes || 0) + 1
        raise Ebay::Error, "eBay publish refused" if @publishes == 1

        "LISTING1"
      end
      lister = Lister.new(client: ebay, account: @account, settings: @settings)

      assert_raises(Ebay::Error) { lister.list(@item) }
      assert_equal [ "opsimath-#{@item.id}", "OFFER1", "identified" ], @item.reload.values_at(:ebay_sku, :ebay_offer_id, :status)

      lister.list(@item)

      assert_equal 1, ebay.called(:create_offer).size
      assert_equal 1, ebay.called(:update_offer).size
      assert_equal "listed", @item.reload.status
    end

    test "a price cut eBay refuses leaves opsimath's price as eBay's, to be cut next night" do
      @item.update!(status: "listed", ebay_offer_id: "OFFER1", ebay_sku: "opsimath-#{@item.id}", listed_at: 20.days.ago, price_changed_at: 20.days.ago)
      ebay = FakeSeller.new
      def ebay.update_offer(*) = raise(Ebay::Error, "eBay said no")

      result = Repricer.new(lister: Lister.new(client: ebay, account: @account, settings: @settings), settings: @settings).run

      assert_equal [ 0, 1 ], [ result.cut, result.failed ]
      assert_equal 899, @item.reload.price
      assert_empty @item.price_changes
    end

    test "each night's cuts go into the morning digest" do
      @item.update!(status: "listed", ebay_offer_id: "OFFER1", ebay_sku: "opsimath-#{@item.id}", listed_at: 20.days.ago, price_changed_at: 20.days.ago,
                    floor_price: 500)

      Repricer.new(lister: Lister.new(client: FakeSeller.new, account: @account, settings: @settings), settings: @settings).run

      event = CatalogueEvent.find_by!(kind: "price_cut")
      assert_equal [ "selling", "Norstrilia: £8.99 → £7.99" ], [ event.origin, event.summary ]
    end

    test "a hardback's postage is the figure set for it" do
      @item.update!(postage_class: "bespoke", postage_pence: 450)
      ebay = FakeSeller.new

      Lister.new(client: ebay, account: @account, settings: @settings).list(@item)

      assert_equal [ { priority: 1, shippingServiceType: "DOMESTIC", shippingCost: { value: "4.50", currency: "GBP" } } ],
                   ebay.called(:create_offer).sole.last[:listingPolicies][:shippingCostOverrides]
    end

    test "price cuts: unsold for the interval comes down by the step, to its floor; at the floor too long, ended to donate" do
      @item.update!(status: "listed", ebay_offer_id: "OFFER1", ebay_sku: "opsimath-#{@item.id}", listed_at: 20.days.ago, price_changed_at: 20.days.ago)
      stale = SaleItem.create!(status: "listed", title: "Marrow", price: 500, floor_price: 500, at_floor_since: 31.days.ago,
                               ebay_listing_id: "1234", listed_at: 60.days.ago)
      ebay = FakeSeller.new

      result = Repricer.new(lister: Lister.new(client: ebay, account: @account, settings: @settings), settings: @settings).run

      assert_equal [ 1, 1 ], [ result.cut, result.ended ]
      assert_equal 799, @item.reload.price # £8.99 less 10% is £8.09: to £7.99
      assert_equal "OFFER1", ebay.called(:update_offer).sole[1]
      assert_equal "donate", stale.reload.status
      assert_equal [ :end_legacy, "1234" ], ebay.called(:end_legacy).sole
    end

    test "a sale: marked sold with the address, on the to-post list, posted to Discord; posting tells eBay" do
      @item.update!(status: "listed", ebay_sku: "opsimath-#{@item.id}")
      order = { "orderId" => "ORDER1", "creationDate" => "2026-12-14T10:00:00.000Z",
                "lineItems" => [ { "lineItemId" => "LINE1", "sku" => "opsimath-#{@item.id}", "lineItemCost" => { "value" => "8.99" } } ],
                "fulfillmentStartInstructions" => [ { "shippingStep" => { "shipTo" => { "fullName" => "A Buyer",
                  "contactAddress" => { "addressLine1" => "1 High St", "city" => "Leeds", "postalCode" => "LS1 1AA", "countryCode" => "GB" } } } } ] }
      ebay = FakeSeller.new(orders: [ order ])
      capture = Class.new { attr_reader :posts; def initialize = @posts = []; def notify(e) = @posts << e }.new
      Notifications.notifiers = [ capture ]
      assert_equal 1, Orders.new(client: ebay).run
      assert_equal 0, Orders.new(client: ebay).run # already sold
      posts = capture.posts
      Notifications.notifiers = nil

      @item.reload
      assert_equal [ "sold", 899, "ORDER1" ], [ @item.status, @item.sold_price, @item.ebay_order_id ]
      assert_equal [ "1 High St", "Leeds", "LS1 1AA" ], @item.ship_to["lines"]
      assert_match "print the label on eBay, wrap it, Large Letter, to Leeds", posts.sole.description

      Orders.posted!(@item, client: ebay)
      assert_equal [ :mark_shipped, "ORDER1", [ "LINE1" ] ], ebay.called(:mark_shipped).sole.first(3)
      assert_equal "posted", @item.reload.status
    end

    test "a label bought on eBay marks the order dispatched: the book moves to posted by itself" do
      @item.update!(status: "sold", ebay_order_id: "ORDER2", ship_to: { "line_item_id" => "L2" })
      ebay = FakeSeller.new
      def ebay.order_status(_id) = "FULFILLED"

      Orders.new(client: ebay).run

      assert_equal "posted", @item.reload.status
      assert_empty ebay.called(:mark_shipped)
    end

    test "setup: into the policies programme, two postage policies at Mark's rates, no returns, pay at once, his location" do
      ebay = FakeSeller.new

      Setup.new(account: @account, client: ebay, settings: @settings).run

      assert_equal [ :opt_in, "SELLING_POLICY_MANAGEMENT" ], ebay.called(:opt_in).sole
      fulfillment = ebay.called(:create_policy).select { |c| c[1] == :fulfillment }.map(&:last)
      assert_equal %w[2.00 3.50], fulfillment.map { |p| p[:shippingOptions][0][:shippingServices][0][:shippingCost][:value] }
      assert_equal [ "UK_RoyalMailTracked" ], fulfillment.map { |p| p[:shippingOptions][0][:shippingServices][0][:shippingServiceCode] }.uniq
      assert_equal false, ebay.called(:create_policy).find { |c| c[1] == :return }.last[:returnsAccepted]
      assert_equal "AB1 2CD", ebay.called(:create_location).sole.last[:location][:address][:postalCode]
      assert @account.reload.policies_ready?
    end

    test "setting up again brings opsimath's own postage policies to the current rates" do
      ebay = FakeSeller.new
      def ebay.policies(kind) = kind == :fulfillment ? [ { "name" => "opsimath Large Letter", "fulfillmentPolicyId" => "FL" } ] : []
      @settings.update!(large_letter_pence: 290)

      Setup.new(account: @account, client: ebay, settings: @settings).run("large_letter" => "FL")

      id, policy = ebay.called(:update_policy).sole.values_at(2, 3)
      assert_equal [ "FL", "2.90", false ], [ id, policy[:shippingOptions][0][:shippingServices][0][:shippingCost][:value], policy[:globalShipping] ]
      assert_equal "FL", @account.reload.fulfillment_policy_ids["large_letter"]
    end

    test "a listing made in the eBay app is brought in line: title, description, condition note, every item specific" do
      item = SaleItem.create!(status: "listed", title: "Beloved Son", author: "George Turner", publisher: "Pocket Books", publish_date: "1979-04",
                              binding: "pb", condition: "good", faults: [ "creased spine" ], description: "Pocket Books 1979.",
                              ebay_listing_id: "555", price: 249, floor_price: 199, reading: {})
      ebay = FakeSeller.new

      Lister.new(client: ebay, account: @account, settings: @settings).refresh(item)

      _, id, kw = ebay.called(:revise_legacy_listing).sole
      assert_equal "555", id
      assert_equal "Beloved Son by George Turner Pocket 1979 Paperback Science Fiction", kw[:title]
      assert_equal "creased spine", kw[:condition_description]
      assert_equal [ "No" ], kw[:specifics]["Signed"]
    end

    test "import: Mark's app listings become listed sale items, floor at least the minimum, and are left alone after" do
      ebay = FakeSeller.new(legacy: [ { "item_id" => "555", "title" => "Marrow Robert Reed Orbit paperback", "price" => 700, "sku" => nil } ])
      identify = Object.new
      def identify.run(_item) = nil

      assert_equal 1, Import.new(client: ebay, identify:, settings: @settings).run
      assert_equal 0, Import.new(client: ebay, identify:, settings: @settings).run

      item = SaleItem.find_by!(ebay_listing_id: "555")
      assert_equal [ "listed", "Marrow", "good", 700, 500 ], [ item.status, item.title, item.condition, item.price, item.floor_price ]
      assert_equal "Orbit 2001 paperback. Light wear.", item.description
    end
  end
end
