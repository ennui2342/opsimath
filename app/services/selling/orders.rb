module Selling
  # Every 15 minutes: eBay orders for Mark's books not yet posted
  # (docs/SELLING.md, step 8). A sale marks the book sold with the price
  # and the address, puts it on the "To post" list, marks the copy it was
  # sold (when it was one of his catalogued copies), and posts to
  # #opsimath. Matched by SKU, or by listing id for a listing made in the
  # eBay app. A sold book whose order eBay has since marked dispatched —
  # Mark bought its Royal Mail label on eBay, which does that — is posted.
  class Orders
    def self.run(**) = new(**).run

    def initialize(client: nil, account: EbayAccount.current, now: Time.current)
      @client = client || (account&.connected? && Ebay::SellerClient.new(account))
      @now = now
    end

    # -> number of books newly sold
    def run
      return 0 unless @client

      sold = @client.open_orders.sum do |order|
        Array(order["lineItems"]).count { |line| sold!(order, line) }
      end
      SaleItem.to_post.where.not(ebay_order_id: nil).find_each do |item|
        item.update!(status: "posted", posted_at: @now) if @client.order_status(item.ebay_order_id) == "FULFILLED"
      rescue Ebay::Error => e
        Rails.logger.warn("selling orders: order #{item.ebay_order_id} — #{e.message}")
      end
      sold
    end

    # Mark posted it: eBay told — unless a label bought on eBay already
    # did — and the book done.
    def self.posted!(item, client: Ebay::SellerClient.new(EbayAccount.current), now: Time.current)
      unless client.order_status(item.ebay_order_id) == "FULFILLED"
        client.mark_shipped(item.ebay_order_id, [ item.ship_to["line_item_id"] ].compact, shipped_at: now)
      end
      item.update!(status: "posted", posted_at: now)
    end

    private

    def sold!(order, line)
      item = SaleItem.find_by(ebay_sku: line["sku"]) if line["sku"].present?
      item ||= SaleItem.find_by(ebay_listing_id: line["legacyItemId"].to_s) if line["legacyItemId"].present?
      return false if item.nil? || %w[sold posted].include?(item.status)

      ship = order.dig("fulfillmentStartInstructions", 0, "shippingStep", "shipTo") || {}
      price = pence(line.dig("lineItemCost", "value"))
      item.update!(status: "sold", sold_at: Time.zone.parse(order["creationDate"].to_s) || @now, sold_price: price,
                   ebay_order_id: order["orderId"], ship_to: address(ship).merge("line_item_id" => line["lineItemId"]))
      CatalogueLink.link(item) # a sold book's copy: his own becomes sold, a replaced one stays replaced
      item.copy.update!(disposition: "sold") if item.copy&.owned?
      notify(item, ship)
      true
    end

    def address(ship)
      a = ship["contactAddress"] || {}
      { "name" => ship["fullName"], "lines" => [ a["addressLine1"], a["addressLine2"], a["city"], a["stateOrProvince"], a["postalCode"] ].compact_blank,
        "country" => a["countryCode"] }
    end

    def notify(item, ship)
      how = SaleItem::POSTAGE_CLASSES[item.postage_class] || "post it"
      town = ship.dig("contactAddress", "city")
      Notifications.notify(Notifications::Event.new(
        kind: :sale, level: :info, title: "Sold: #{item.display_title}",
        description: "#{format('£%.2f', item.sold_price.to_i / 100.0)} — print the label on eBay, wrap it, #{how}#{", to #{town}" if town}.",
        url: "#{Rails.application.config.x.public_url}/sales?tab=to_post", fields: {}
      ))
    end

    def pence(value) = value.present? ? (BigDecimal(value.to_s) * 100).round : nil
  end
end
