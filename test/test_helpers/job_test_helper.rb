# For tests that run a job as production does, through its real services:
# only what's outside the app is stood in for — HTTP by WebMock, and what
# the test environment lacks (credentials, Claude) by `replacing`.
module JobTestHelper
  EBAY_SEARCH = %r{\Ahttps://api\.ebay\.com/buy/browse/v1/item_summary/search}

  # `object.method` is `with` for the block, then itself again.
  def replacing(object, method, with)
    own = object.singleton_method(method) if object.singleton_methods(false).include?(method)
    object.define_singleton_method(method, &with)
    yield
  ensure
    own ? object.define_singleton_method(method, own) : object.singleton_class.remove_method(method)
  end

  # Bargain hunting's eBay search, answering with these Browse API item
  # summaries — the real Ebay::Client, its keys and token included.
  def with_ebay_search(*summaries, &)
    stub_request(:post, "https://api.ebay.com/identity/v1/oauth2/token").to_return(status: 200, body: { access_token: "t", expires_in: 7200 }.to_json)
    stub_request(:get, EBAY_SEARCH).to_return(status: 200, body: { itemSummaries: summaries }.to_json)
    keys = { client_id: "id", client_secret: "secret" }
    replacing(Rails.application.credentials, :dig, ->(*path) { path.first == :ebay ? keys[path.last] : nil }, &)
  end

  def ebay_summary(id, title, price: "4.99")
    { "itemId" => "v1|#{id}|0", "title" => title, "itemWebUrl" => "https://www.ebay.co.uk/itm/#{id}", "condition" => "Good",
      "price" => { "value" => price, "currency" => "GBP" }, "buyingOptions" => [ "FIXED_PRICE" ], "itemLocation" => { "country" => "GB" },
      "seller" => { "username" => "bookfinder_uk", "feedbackPercentage" => "99.8", "feedbackScore" => 1234 },
      "shippingOptions" => [ { "shippingCostType" => "FIXED", "shippingCost" => { "value" => "2.70" } } ] }
  end

  # isfdb-adapter answering `path` (with any query) with `body`.
  def stub_isfdb(path, body, method: :get)
    stub_request(method, /\A#{Regexp.escape(ENV.fetch("ISFDB_ADAPTER_URL"))}(:80)?#{path}(\?.*)?\z/)
      .to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  # What a job posts to Discord, for the block.
  def capturing_notifications
    events = []
    notifier = Object.new
    notifier.define_singleton_method(:notify) { |event| events << event }
    Notifications.notifiers = [ notifier ]
    yield
    events
  ensure
    Notifications.notifiers = nil
  end
end
