module Ui
  # One eBay find on the Finds queue (docs/BARGAIN_HUNTING.md, "/finds"):
  # the listing's own photo beside the ISFDB cover it was identified as —
  # so a wrong match shows at a glance — then the book, the cover's
  # artist (★ when a favourite), price with postage, why it's a find, and
  # the actions: Dismiss (this copy; Turbo Stream, swaps the card for an
  # undo), Not this cover (the cover leaves the book's chosen covers, and
  # every find on it goes) and Wrong printing.
  #
  # Takes a Finds::Find.
  class FindCardComponent < ApplicationComponent
    include ListingLines

    # `same_seller`: how many other finds on the page are from this seller.
    def initialize(find:, same_seller: 0)
      @find = find
      @same_seller = same_seller
    end

    attr_reader :find

    def listing = find.listing

    def reason_line
      if find.reason == :target
        "At or under your #{price(find.want.target_price)} target"
      else
        "#{(find.ratio * 100).round}% of the #{price(find.median.round)} median across #{find.count} listings of this cover"
      end
    end

    def artist_line = find.cover.artists.any? ? find.cover.artists.join(", ") : "Artist unknown"
  end
end
