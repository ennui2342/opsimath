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
  end
end
