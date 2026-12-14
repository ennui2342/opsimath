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

    test "still failing after the retries: an error" do
      stub_request(:post, "https://api.ebay.com/ws/api.dll").to_return(body: FAILURE)

      assert_raises(Error) { @client.revise_legacy_price("123", 249) }
      assert_requested :post, "https://api.ebay.com/ws/api.dll", times: 4
    end

    test "a REST server error (5xx) is retried; a refusal isn't" do
      stub_request(:put, %r{api.ebay.com/sell/inventory/v1/inventory_item/}).to_return({ status: 500, body: "{}" }, { status: 204, body: "" })
      @client.put_inventory_item("opsimath-1", {})
      assert_requested :put, %r{inventory_item/opsimath-1}, times: 2

      stub_request(:post, "https://api.ebay.com/sell/inventory/v1/offer").to_return(status: 400, body: { errors: [ { message: "bad" } ] }.to_json)
      assert_raises(Error) { @client.create_offer({}) }
      assert_requested :post, "https://api.ebay.com/sell/inventory/v1/offer", times: 1
    end
  end
end
