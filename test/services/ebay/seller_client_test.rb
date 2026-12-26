require "test_helper"

module Ebay
  class SellerClientTest < ActiveSupport::TestCase
    FAILURE = <<~XML
      <?xml version="1.0"?><ReviseFixedPriceItemResponse xmlns="urn:ebay:apis:eBLBaseComponents"><Ack>Failure</Ack>
      <Errors><ErrorCode>10007</ErrorCode><SeverityCode>Error</SeverityCode><LongMessage>System error.</LongMessage></Errors>
      </ReviseFixedPriceItemResponse>
    XML
    SUCCESS = %(<?xml version="1.0"?><ReviseFixedPriceItemResponse xmlns="urn:ebay:apis:eBLBaseComponents"><Ack>Success</Ack></ReviseFixedPriceItemResponse>)

    setup do
      @account = EbayAccount.create!(environment: "production", refresh_token: "r", access_token: "a", access_token_expires_at: 1.hour.from_now)
      @client = SellerClient.new(@account)
      def @client.sleep(*) = nil
    end

    test "eBay's passing system error (10007) is retried" do
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_return({ body: FAILURE }, { body: FAILURE }, { body: SUCCESS })

      @client.revise_legacy_price("123", 249)

      assert_requested :post, "https://api.ebay.com/ws/api.dll", times: 3
    end

    test "a connection that never opened is retried; a reply that never came isn't, as eBay may have acted" do
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_raise(Net::OpenTimeout).then.to_return(body: SUCCESS)
      @client.revise_legacy_price("123", 249)
      assert_requested :post, "https://api.ebay.com/ws/api.dll", times: 2

      WebMock.reset!
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_raise(Net::ReadTimeout)
      assert_raises(Net::ReadTimeout) { @client.revise_legacy_price("123", 249) }
      assert_requested :post, "https://api.ebay.com/ws/api.dll", times: 1
    end

    test "a listing goes up through the Trading API, the same UUID on a retry so it can't list twice" do
      added = %(<?xml version="1.0"?><AddFixedPriceItemResponse xmlns="urn:ebay:apis:eBLBaseComponents"><Ack>Warning</Ack>) +
              %(<ItemID>168999</ItemID></AddFixedPriceItemResponse>)
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_return({ body: FAILURE }, { body: added })
      listing = { sku: "opsimath-7", title: "Norstrilia by Cordwainer Smith", description: "<p>Read once & loved.</p>", category: "261186",
                  price_pence: 899, condition_id: "5000", condition_description: "spine creasing", specifics: { "Author" => [ "Cordwainer Smith" ] },
                  isbn: "9780345275585", pictures: [ "https://i.ebayimg.com/1.jpg" ], postal_code: "AB1 2CD", location: "Somewhere",
                  shipping_policy: "FL", return_policy: "R", payment_policy: "P", postage_pence: nil,
                  package: { type: "LargeEnvelope", grams: 1232, length_cm: 18, width_cm: 11, depth_cm: 2.1 }, uuid: "ABC123",
                  start_at: Time.utc(2026, 12, 25, 9) }

      assert_equal "168999", @client.add_listing(listing)

      bodies = []
      assert_requested(:post, "https://api.ebay.com/ws/api.dll", times: 2) { |r| bodies << r.body }
      assert_equal 1, bodies.uniq.size
      doc = Nokogiri::XML(bodies.first)
      item = ->(path) { doc.at_xpath("//xmlns:Item/#{path.split('/').map { |p| "xmlns:#{p}" }.join('/')}")&.text }
      assert_equal [ "opsimath-7", "8.99", "5000", "FL", "ABC123", "LargeEnvelope", "1", "232" ],
                   %w[SKU StartPrice ConditionID SellerProfiles/SellerShippingProfile/ShippingProfileID UUID
                      ShippingPackageDetails/ShippingPackage ShippingPackageDetails/WeightMajor ShippingPackageDetails/WeightMinor].map(&item)
      assert_equal "<p>Read once & loved.</p>", item.("Description")
      assert_equal "false", item.("BestOfferDetails/BestOfferEnabled")
      assert_equal "2026-12-25T09:00:00Z", item.("ScheduleTime")
      assert_nil item.("ShippingServiceCostOverrideList")
    end

    test "still failing after the retries: an error" do
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_return(body: FAILURE)

      assert_raises(Error) { @client.revise_legacy_price("123", 249) }
      assert_requested :post, "https://api.ebay.com/ws/api.dll", times: 4
    end

    test "a REST server error (5xx) is retried; a refusal isn't" do
      stub_request(:post, %r{api.ebay.com/sell/inventory/v1/offer/O1/withdraw}).to_return({ status: 500, body: "{}" }, { status: 204, body: "" })
      @client.withdraw_offer("O1")
      assert_requested :post, %r{offer/O1/withdraw}, times: 2

      stub_request(:post, "https://api.ebay.com/sell/account/v1/fulfillment_policy").to_return(status: 400, body: { errors: [ { message: "bad" } ] }.to_json)
      assert_raises(Error) { @client.create_policy("fulfillment", {}) }
      assert_requested :post, "https://api.ebay.com/sell/account/v1/fulfillment_policy", times: 1
    end
  end
end
