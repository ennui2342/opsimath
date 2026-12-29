module Ui
  # What an eBay find's card says of its listing, a book's or a magazine's:
  # photo, price, condition, auction, seller. Needs `listing` and @same_seller.
  module ListingLines
    def price(pence) = pence ? format("£%.2f", pence / 100.0) : "?"

    # eBay's image addresses name their size; its largest is a megabyte.
    def photo = listing.image_url&.sub(/s-l\d+(?=\.)/, "s-l300")

    def price_line
      cost = listing.auction? && listing.current_bid ? listing.current_bid : listing.price
      parts = [ listing.shipping ? "#{price(cost)} + #{price(listing.shipping)} postage" : "#{price(cost)} (postage unknown)" ]
      parts << listing.condition if listing.condition
      parts << "auction, #{listing.bid_count.to_i} bids, ends #{listing.auction_ends_at.strftime('%-d %b %H:%M')}" if listing.auction? && listing.auction_ends_at
      parts.join(" · ")
    end

    # "Seller: bookfinder_uk (99.8%, 1,234)" and how many more finds are
    # theirs — Mark combines purchases from one seller for postage.
    def seller_line
      return unless listing.seller

      feedback = [ ("#{listing.seller_feedback_percentage}%" if listing.seller_feedback_percentage),
                   (helpers.number_with_delimiter(listing.seller_feedback_score) if listing.seller_feedback_score) ].compact.join(", ")
      safe_join([ "Seller: ", link_to(listing.seller, "https://www.ebay.co.uk/usr/#{ERB::Util.url_encode(listing.seller)}", target: "_blank", rel: "noopener", class: "hover:underline"),
                  (" (#{feedback})" if feedback.present?),
                  (" · #{@same_seller} more #{'find'.pluralize(@same_seller)} from this seller" if @same_seller.positive?) ].compact)
    end
  end
end
