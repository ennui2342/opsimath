require "test_helper"

module GoogleBooks
  class ClientTest < ActiveSupport::TestCase
    setup { ENV["GOOGLE_BOOKS_API_KEY"] = "SECRETKEY" }
    teardown { ENV.delete("GOOGLE_BOOKS_API_KEY") }

    test "twenty at a time, with the key; none found is an empty list" do
      asked = stub_request(:get, Client::BASE).with(query: { q: "isbn:1", maxResults: "20", printType: "books", startIndex: "0", key: "SECRETKEY" })
                                              .to_return(body: { totalItems: 0 }.to_json)
      assert_equal [], Client.new(min_interval: 0).search("isbn:1")
      assert_requested asked
    end

    test "out of allowance is told apart from failing, and neither gives the key away" do
      client = Client.new(min_interval: 0)
      { 429 => Providers::AllowanceSpent, 403 => Providers::AllowanceSpent, 500 => GoogleBooks::ServiceError }.each do |status, error|
        stub_request(:get, /googleapis/).to_return(status:, body: "SECRETKEY")
        assert_no_match "SECRETKEY", assert_raises(error) { client.search("x") }.message
      end
    end

    test "too many in a minute isn't the day's allowance spent" do
      stub_request(:get, /googleapis/).to_return(status: 429, body: "limit 'Queries per minute per user'")
      client = Client.new(min_interval: 0) # first: loading it is what defines ServiceError
      assert_raises(ServiceError) { client.search("x") }
    end
  end
end
