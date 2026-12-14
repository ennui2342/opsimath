require "test_helper"

module Ebay
  class UserAuthTest < ActiveSupport::TestCase
    KEYS = { client_id: "app-id", client_secret: "secret", ru_name: "Mark-opsimath-RuName" }.freeze

    def auth
      a = UserAuth.new(env: "sandbox")
      a.instance_variable_set(:@keys, KEYS)
      a
    end

    test "the sign-in link asks eBay for the seller scopes and comes back by the RuName" do
      url = URI(auth.authorize_url(state: "abc"))
      query = URI.decode_www_form(url.query).to_h

      assert_equal "auth.sandbox.ebay.com", url.host
      assert_equal %w[app-id Mark-opsimath-RuName code abc], query.values_at("client_id", "redirect_uri", "response_type", "state")
      assert_includes query["scope"], "https://api.ebay.com/oauth/api_scope/sell.inventory"
    end

    test "eBay's code becomes a connected account with its tokens encrypted, and its username" do
      stub_request(:post, "https://api.sandbox.ebay.com/identity/v1/oauth2/token")
        .with(body: hash_including("grant_type" => "authorization_code", "code" => "CODE", "redirect_uri" => "Mark-opsimath-RuName"))
        .to_return(status: 200, body: { access_token: "ACCESS", expires_in: 7200, refresh_token: "REFRESH",
                                        refresh_token_expires_in: 47_304_000 }.to_json)
      stub_request(:get, "https://apiz.sandbox.ebay.com/commerce/identity/v1/user/").to_return(status: 200, body: { username: "mark_books" }.to_json)

      account = auth.connect!("CODE")

      assert_equal [ "mark_books", "REFRESH" ], [ account.username, account.reload.refresh_token ]
      assert account.connected?
      raw = EbayAccount.connection.select_value("SELECT refresh_token FROM ebay_accounts WHERE id = #{account.id}")
      assert_not_equal "REFRESH", raw # encrypted at rest
    end
  end
end
