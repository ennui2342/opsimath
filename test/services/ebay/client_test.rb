require "test_helper"

module Ebay
  class ClientTest < ActiveSupport::TestCase
    TOKEN = "https://api.ebay.com/identity/v1/oauth2/token".freeze
    SEARCH = %r{\Ahttps://api\.ebay\.com/buy/browse/v1/item_summary/search}

    setup do
      @client = Client.new(client_id: "id", client_secret: "secret")
      @waits = waits = []
      @client.define_singleton_method(:sleep) { |seconds| waits << seconds }
      @token = { status: 200, body: { access_token: "t", expires_in: 7200 }.to_json }
    end

    test "a connection timeout is tried again, for the token and for a search" do
      stub_request(:post, TOKEN).to_timeout.then.to_return(@token)
      stub_request(:get, SEARCH).to_raise(Net::ReadTimeout).then.to_return(status: 200, body: { itemSummaries: [ { itemId: "1" } ] }.to_json)

      assert_equal [ { "itemId" => "1" } ], @client.search(q: "Norstrilia")
      assert_equal [ 5, 5 ], @waits
    end

    test "still timing out: the timeout itself, which the sweep doesn't take for one book's failure" do
      stub_request(:post, TOKEN).to_return(@token)
      stub_request(:get, SEARCH).to_timeout

      assert_raises(Net::OpenTimeout) { @client.search(q: "Norstrilia") }
      assert_requested :get, SEARCH, times: 4
      assert_equal [ 5, 10, 15 ], @waits
    end
  end
end
