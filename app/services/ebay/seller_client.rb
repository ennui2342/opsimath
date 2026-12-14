require "net/http"
require "json"

module Ebay
  # eBay's seller APIs, acting as Mark through his EbayAccount
  # (docs/SELLING.md):
  # - Media — photos up to eBay's picture service;
  # - Inventory — a book as an inventory item, its offer (price, policies),
  #   publishing it and ending it;
  # - Account — the business-policies programme, the postage, returns and
  #   payment policies, and the stock location;
  # - Fulfillment — orders, and marking one posted;
  # - Trading (XML) — the listings Mark made in the eBay app before
  #   opsimath: listing them, changing a price, ending one.
  # A failed call raises Ebay::Error with eBay's message.
  class SellerClient
    class TransientError < Error; end

    MARKETPLACE = "EBAY_GB".freeze
    TRADING_COMPATIBILITY = "1355".freeze
    UK_SITE = "3".freeze

    def initialize(account, auth: UserAuth.new(env: account.environment))
      @account = account
      @auth = auth
      @env = account.environment
    end

    def username = request(:get, Environment.host(:identity, @env), "/commerce/identity/v1/user/")["username"]

    # --- Media ------------------------------------------------------------

    # A JPEG up to eBay's picture service -> its eBay-hosted URL.
    def upload_image(bytes, filename: "photo.jpg")
      uri = URI("#{Environment.host(:media, @env)}/commerce/media/v1_beta/image/create_image_from_file")
      boundary = "opsimath#{SecureRandom.hex(8)}"
      body = "--#{boundary}\r\nContent-Disposition: form-data; name=\"image\"; filename=\"#{filename}\"\r\n" \
             "Content-Type: image/jpeg\r\n\r\n".b + bytes.b + "\r\n--#{boundary}--\r\n".b
      response = send_request(Net::HTTP::Post, uri, body, "multipart/form-data; boundary=#{boundary}")
      location = response["Location"] or raise Error, "eBay picture upload gave no location"
      image_id = location.split("/").last
      request(:get, Environment.host(:media, @env), "/commerce/media/v1_beta/image/#{image_id}")["imageUrl"]
    end

    # --- Inventory --------------------------------------------------------

    def put_inventory_item(sku, item) = request(:put, api, "/sell/inventory/v1/inventory_item/#{enc(sku)}", item)

    def create_offer(offer) = request(:post, api, "/sell/inventory/v1/offer", offer)["offerId"]

    def update_offer(offer_id, offer) = request(:put, api, "/sell/inventory/v1/offer/#{enc(offer_id)}", offer)

    def inventory_item(sku) = request(:get, api, "/sell/inventory/v1/inventory_item/#{enc(sku)}")

    def publish_offer(offer_id) = request(:post, api, "/sell/inventory/v1/offer/#{enc(offer_id)}/publish", {})["listingId"]

    def withdraw_offer(offer_id) = request(:post, api, "/sell/inventory/v1/offer/#{enc(offer_id)}/withdraw", {})

    def create_location(key, location) = request(:post, api, "/sell/inventory/v1/location/#{enc(key)}", location)

    def location(key)
      request(:get, api, "/sell/inventory/v1/location/#{enc(key)}")
    rescue Error => e
      raise unless e.message.start_with?("404")

      nil
    end

    # --- Account ----------------------------------------------------------

    def opted_in_programs = Array(request(:get, api, "/sell/account/v1/program/get_opted_in_programs")["programs"]).map { |p| p["programType"] }

    def opt_in(program) = request(:post, api, "/sell/account/v1/program/opt_in", { programType: program })

    # kind: :fulfillment, :return, :payment -> that kind's policies on EBAY_GB
    def policies(kind)
      Array(request(:get, api, "/sell/account/v1/#{kind}_policy?marketplace_id=#{MARKETPLACE}")["#{kind}Policies"])
    end

    def create_policy(kind, policy) = request(:post, api, "/sell/account/v1/#{kind}_policy", policy)["#{kind}PolicyId"]

    def update_policy(kind, id, policy) = request(:put, api, "/sell/account/v1/#{kind}_policy/#{enc(id)}", policy)

    # --- Fulfillment ------------------------------------------------------

    # Orders not yet posted.
    def open_orders
      Array(request(:get, api, "/sell/fulfillment/v1/order?filter=#{enc('orderfulfillmentstatus:{NOT_STARTED|IN_PROGRESS}')}&limit=50")["orders"])
    end

    # One order's fulfilment status: NOT_STARTED, IN_PROGRESS or FULFILLED.
    def order_status(order_id) = request(:get, api, "/sell/fulfillment/v1/order/#{enc(order_id)}")["orderFulfillmentStatus"]

    def mark_shipped(order_id, line_item_ids, shipped_at: Time.current)
      request(:post, api, "/sell/fulfillment/v1/order/#{enc(order_id)}/shipping_fulfillment",
              { lineItems: line_item_ids.map { |id| { lineItemId: id, quantity: 1 } }, shippedDate: shipped_at.utc.iso8601(3) })
    end

    # --- Trading (listings made in the eBay app) --------------------------

    # Mark's active fixed-price listings: [{ "item_id", "title", "price" (pence), "sku", "condition_id", "images" }].
    def active_listings
      (1..20).each_with_object([]) do |page, out|
        doc = trading("GetMyeBaySelling", <<~XML)
          <ActiveList><Include>true</Include><Pagination><EntriesPerPage>200</EntriesPerPage><PageNumber>#{page}</PageNumber></Pagination></ActiveList>
        XML
        doc.xpath("//xmlns:ActiveList/xmlns:ItemArray/xmlns:Item").each do |item|
          next unless item.at_xpath("xmlns:ListingType")&.text == "FixedPriceItem"

          out << { "item_id" => item.at_xpath("xmlns:ItemID")&.text, "title" => item.at_xpath("xmlns:Title")&.text,
                   "price" => pence(item.at_xpath("xmlns:SellingStatus/xmlns:CurrentPrice")&.text || item.at_xpath("xmlns:BuyItNowPrice")&.text),
                   "sku" => item.at_xpath("xmlns:SKU")&.text,
                   "images" => item.xpath("xmlns:PictureDetails/xmlns:GalleryURL").map(&:text) }
        end
        pages = doc.at_xpath("//xmlns:ActiveList/xmlns:PaginationResult/xmlns:TotalNumberOfPages")&.text.to_i
        break out if page >= pages
      end
    end

    # A legacy listing's details: condition, its description (as plain
    # text) and the book's item specifics.
    def legacy_item(item_id)
      doc = trading("GetItem", "<ItemID>#{item_id.to_s.to_i}</ItemID><DetailLevel>ReturnAll</DetailLevel>" \
                               "<IncludeItemSpecifics>true</IncludeItemSpecifics>") # the description comes only with ReturnAll
      specifics = doc.xpath("//xmlns:ItemSpecifics/xmlns:NameValueList").to_h do |nv|
        [ nv.at_xpath("xmlns:Name")&.text, nv.xpath("xmlns:Value").map(&:text).join(", ") ]
      end
      html = doc.at_xpath("//xmlns:Item/xmlns:Description")&.text.to_s
      text = Nokogiri::HTML.fragment(html.gsub(%r{<br\s*/?>|</p>|</div>}i, "\n")).text.gsub(/[ \t]+/, " ").gsub(/\s*\n\s*/, "\n").strip
      { "condition_id" => doc.at_xpath("//xmlns:Item/xmlns:ConditionID")&.text, "specifics" => specifics, "description" => text.presence,
        "images" => doc.xpath("//xmlns:PictureDetails/xmlns:PictureURL").map(&:text) }
    end

    # A new price only: the listing's other settings, Best Offer's
    # included, are left as Mark set them.
    def revise_legacy_price(item_id, pence)
      trading("ReviseFixedPriceItem", "<Item><ItemID>#{item_id.to_s.to_i}</ItemID><StartPrice>#{money(pence)}</StartPrice></Item>")
    end

    # A listing made in the eBay app brought in line with opsimath's: its
    # title, description, condition note and item specifics (all of them —
    # eBay replaces the set). Postage is left alone: on Simple Delivery
    # listings eBay keeps it as it was (checked 2026-12-14).
    def revise_legacy_listing(item_id, title:, description:, condition_description:, specifics:)
      xml = specifics.map do |name, values|
        "<NameValueList><Name>#{ERB::Util.h(name)}</Name>#{values.map { |v| "<Value>#{ERB::Util.h(v)}</Value>" }.join}</NameValueList>"
      end.join
      trading("ReviseFixedPriceItem", "<Item><ItemID>#{item_id.to_s.to_i}</ItemID><Title>#{ERB::Util.h(title)}</Title>" \
                                      "<Description><![CDATA[#{description.to_s.gsub(']]>', ']] >')}]]></Description>" \
                                      "<ConditionDescription>#{ERB::Util.h(condition_description.to_s)}</ConditionDescription>" \
                                      "<ItemSpecifics>#{xml}</ItemSpecifics></Item>")
    end

    def end_legacy(item_id)
      trading("EndFixedPriceItem", "<ItemID>#{item_id.to_s.to_i}</ItemID><EndingReason>NotAvailable</EndingReason>")
    end

    private

    def api = Environment.host(:api, @env)

    def enc(value) = ERB::Util.url_encode(value.to_s)

    def money(pence) = format("%.2f", pence / 100.0)

    def pence(text) = text.present? ? (BigDecimal(text) * 100).round : nil

    def request(method, host, path, body = nil)
      uri = URI("#{host}#{path}")
      klass = { get: Net::HTTP::Get, post: Net::HTTP::Post, put: Net::HTTP::Put }.fetch(method)
      response = send_request(klass, uri, body && body.to_json, "application/json")
      response.body.present? ? JSON.parse(response.body) : {}
    end

    # eBay's REST APIs answer a 5xx now and then that a later try clears
    # (the Inventory API's "Core Inventory Service internal error" in the
    # first live test, 2026-12-14): those, and timeouts, are retried.
    def send_request(klass, uri, body, content_type, attempt: 1)
      send_once(klass, uri, body, content_type)
    rescue TransientError, Net::OpenTimeout, Net::ReadTimeout => e
      raise Error, "#{e.message} (#{RETRIES + 1} tries)" if attempt > RETRIES

      sleep(5 * attempt)
      send_request(klass, uri, body, content_type, attempt: attempt + 1)
    end

    def send_once(klass, uri, body, content_type)
      request = klass.new(uri)
      request["Authorization"] = "Bearer #{@auth.access_token(@account)}"
      request["X-EBAY-C-MARKETPLACE-ID"] = MARKETPLACE
      request["Content-Language"] = "en-GB"
      request["Accept-Language"] = "en-GB"
      if body
        request["Content-Type"] = content_type
        request.body = body
      end
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 60) { |h| h.request(request) }
      return response if response.is_a?(Net::HTTPSuccess)

      message = "#{response.code} from eBay #{uri.path}: #{error_text(response.body)}"
      raise TransientError, message if response.is_a?(Net::HTTPServerError)

      raise Error, message
    end

    def error_text(body)
      errors = JSON.parse(body.to_s)["errors"]
      errors ? errors.map { |e| e["longMessage"] || e["message"] }.join("; ") : body.to_s[0, 300]
    rescue JSON::ParserError
      body.to_s[0, 300]
    end

    TRANSIENT = "10007" # eBay's "System error … try again later"
    RETRIES = 3

    # eBay answers 10007 to a revision now and then — three of the first
    # eight listings brought in line got it, passing on the second to
    # fourth try (2026-12-14) — so those are retried, waiting a little
    # longer each time.
    def trading(call, inner, attempt: 1)
      trading_once(call, inner)
    rescue TransientError
      raise Error, "eBay #{call} failed: system error, #{RETRIES + 1} tries" if attempt > RETRIES

      sleep(5 * attempt)
      trading(call, inner, attempt: attempt + 1)
    end


    def trading_once(call, inner)
      uri = URI("#{api}/ws/api.dll")
      request = Net::HTTP::Post.new(uri)
      { "X-EBAY-API-CALL-NAME" => call, "X-EBAY-API-SITEID" => UK_SITE, "X-EBAY-API-COMPATIBILITY-LEVEL" => TRADING_COMPATIBILITY,
        "X-EBAY-API-IAF-TOKEN" => @auth.access_token(@account), "Content-Type" => "text/xml" }.each { |k, v| request[k] = v }
      request.body = %(<?xml version="1.0" encoding="utf-8"?><#{call}Request xmlns="urn:ebay:apis:eBLBaseComponents">#{inner}</#{call}Request>)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 60) { |h| h.request(request) }
      doc = Nokogiri::XML(response.body)
      if doc.at_xpath("//xmlns:Ack")&.text == "Failure" || !response.is_a?(Net::HTTPSuccess)
        codes = doc.xpath("//xmlns:Errors[xmlns:SeverityCode='Error']/xmlns:ErrorCode").map(&:text)
        raise TransientError, "eBay #{call}: system error" if codes == [ TRANSIENT ]

        messages = doc.xpath("//xmlns:Errors[xmlns:SeverityCode='Error']/xmlns:LongMessage").map(&:text)
        raise Error, "eBay #{call} failed: #{messages.join('; ').presence || response.code}"
      end
      doc
    end
  end
end
