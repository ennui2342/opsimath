module Selling
  # The listings Mark made in the eBay app before opsimath, brought under
  # its price cuts (docs/SELLING.md): each active fixed-price listing
  # becomes a listed SaleItem — its title, price, condition and item
  # specifics from eBay, its printing found as for a photographed book
  # (from the listing's ISBN, else title and author). Its floor is the
  # settings' share of its price, never under the minimum. Already-known
  # listings are left alone.
  class Import
    CONDITIONS = { "2750" => "like_new", "4000" => "very_good", "5000" => "good", "6000" => "acceptable", "3000" => "good" }.freeze

    def self.run(**) = new(**).run

    def initialize(client: Ebay::SellerClient.new(EbayAccount.current), identify: Identify.new, settings: SellingSettings.current,
                   now: Time.current)
      @client = client
      @identify = identify
      @settings = settings
      @now = now
    end

    # -> number of listings imported
    def run
      known = SaleItem.where.not(ebay_listing_id: nil).pluck(:ebay_listing_id).to_set
      @client.active_listings.count do |listing|
        next false if known.include?(listing["item_id"]) || listing["sku"].to_s.start_with?("opsimath-")

        import(listing)
        true
      end
    end

    private

    def import(listing)
      detail = @client.legacy_item(listing["item_id"])
      specifics = detail["specifics"]
      reading = { "title" => specifics["Book Title"].presence || listing["title"], "author" => specifics["Author"],
                  "publisher" => specifics["Publisher"], "isbn" => specifics["ISBN"] || specifics["ISBN-13"],
                  "year" => specifics["Publication Year"].to_s[/\d{4}/]&.to_i, "listing_title" => listing["title"],
                  "ebay_images" => detail["images"] }.compact
      price = listing["price"].to_i
      # Already at or under the minimum: at its floor from today, so it goes
      # to donate after floor_days rather than sitting there for ever.
      floor = [ [ price * @settings.floor_percent / 100, @settings.minimum_pence ].max, price ].min
      item = SaleItem.create!(status: "listed", reading:, title: reading["title"], author: reading["author"], description: detail["description"],
                              condition: CONDITIONS[detail["condition_id"].to_s], ebay_listing_id: listing["item_id"],
                              price:, start_price: price, floor_price: floor, at_floor_since: (@now if price <= floor),
                              listed_at: @now, price_changed_at: @now, note: "Listed in the eBay app; imported")
      item.price_changes.create!(price:, reason: "imported from eBay")
      @identify.run(item)
      item
    rescue StandardError => e
      Rails.logger.warn("selling import: eBay item #{listing['item_id']} — #{e.class}: #{e.message}")
      item&.update!(note: "Imported; printing not found (#{e.class.name.demodulize})")
    end
  end
end
