module Ui
  # An eBay listing of magazine issues Mark wants (docs/MAGAZINES.md,
  # "Bargain hunting"), one or a lot: the seller's photo beside ISFDB's
  # cover, so a misread title shows at a glance, the price and why it's a
  # bargain. Ui::FindCardComponent's sibling. Takes a Periodicals::Offers::Offer.
  class IssueOfferCardComponent < ApplicationComponent
    include ListingLines

    def initialize(offer:, same_seller: 0)
      @offer = offer
      @same_seller = same_seller
    end

    attr_reader :offer

    delegate :listing, :issues, to: :offer

    def name
      return issues.first.name unless offer.lot?

      size = listing.copies ? "Lot of #{listing.copies}" : "Lot"
      issues.any? ? "#{size}: #{issues.size} you want" : "#{size}: doesn't say which issues"
    end

    # eBay's image addresses name their size; its largest is a megabyte.
    def photo = listing.image_url&.sub(/s-l\d+(?=\.)/, "s-l300")

    def held = issues.map { |i| i.number ? "##{i.number}" : i.label }.join(", ")

    def reason_line
      each = offer.lot? ? "#{price(offer.each)} an issue you want" : nil
      why = case offer.reason
      when :target then "at or under your #{price(listing.periodical.target_price)}"
      when :spread then "#{(offer.ratio * 100).round}% of the usual #{price(offer.usual.round)} for issues of that age"
      else offer.usual && "issues of that age usually go for #{price(offer.usual.round)}"
      end
      [ each, why ].compact.join(", ").upcase_first.presence
    end
  end
end
