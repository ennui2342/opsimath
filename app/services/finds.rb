# The eBay listings worth acting on (docs/BARGAIN_HUNTING.md, "Judging a
# bargain"): live, not dismissed, on a cover Mark wants, and
#
# - for a book with a target price: at or under it — the target is what
#   he'll pay, so it's the only test (a £35 copy at 41% of the usual £87
#   was still a find under a £10 target, 2026-11-11);
# - otherwise: well below the median of the *same cover's* live listings
#   — prices are compared per cover, never per book, since a reprint is
#   usually the cheapest copy of anything.
#
# Only a cover's cheapest listing can be a spread find: several bulk
# sellers at the same low price are that cover's going rate, not several
# bargains. A dismissed listing is never a find, but its price still
# counts towards the cover's median and listing count — dismissing one
# says "not that copy", not that the market changed; the cheapest copy
# Mark hasn't dismissed can still be a find.
#
# However few there are (Mark, 2026-12-29: a minimum of three kept 154 of the
# 308 covers for sale out of it). With two, that's one at 43% of the other or
# less. One alone has nothing to be cheap against, so every cover with only
# one or two copies is listed as well, find or not (`few`).
#
# Favourite artists' covers sort first. Thresholds are provisional until there's price history to set them from.
class Finds
  SPREAD = 0.6
  USUAL = 3 # listings, before their median is called what a cover usually goes for

  Find = Struct.new(:listing, :want, :cover, :median, :count, :reason, keyword_init: true) do
    def favourite? = cover.favourite

    # Too few to say what's usual.
    def few? = count < USUAL

    # What the other goes for, of the only two.
    def other = (2 * median - listing.total if count == 2)

    def ratio = median&.positive? ? listing.total.to_f / median : nil
  end

  def self.all(...) = for_sale(...).select(&:reason)

  # Everything for sale on a cover Mark wants, finds first: `reason` is nil
  # for one that isn't a find.
  def self.for_sale(profile: CollectingProfile.current)
    Want.includes(work: [ :provider_editions, :ebay_listings, { work_contributors: :contributor } ]).flat_map do |want|
      WishlistItemView.new(want, profile:).covers.select(&:chosen).flat_map { |cover| for_cover(want, cover) }
    end.sort_by { |f| [ { target: 0, spread: 1 }.fetch(f.reason, 2), f.favourite? ? 0 : 1, f.ratio || 0, f.listing.total ] }
  end

  # Everything for sale on one book's hunted covers, a find or not, cheapest
  # first; once only for a copy whose photo fits two covers.
  def self.for_book(view)
    view.hunted_covers.flat_map { |cover| for_cover(view.want, cover) }
        .sort_by { |f| [ f.listing.total, f.reason ? 0 : 1 ] }.uniq { |f| f.listing.id }
  end

  # The cheapest copy of each wanted cover with only one or two for sale,
  # cheapest first.
  def self.few(for_sale = self.for_sale) = cheapest_copies(for_sale.select(&:few?)).sort_by { |f| f.listing.total }

  # What each seller has of the books Mark wants, a find or not, to buy
  # together and save postage: their cheapest copy of each cover, for sellers
  # with two books or more, the most books first. -> { seller => [Find] }
  def self.by_seller(for_sale = self.for_sale)
    for_sale.select { |f| f.listing.seller }.group_by { |f| f.listing.seller }
            .transform_values { |offers| cheapest_copies(offers) }
            .select { |_, offers| books(offers) > 1 }
            .sort_by { |seller, offers| [ -books(offers), -offers.count(&:reason), seller.downcase ] }.to_h
  end

  def self.books(offers) = offers.map(&:want).uniq.size

  # One of each cover, in the order given; and once only for a copy whose
  # photo fits two covers.
  def self.cheapest_copies(offers)
    cheapest = offers.group_by { |f| [ f.want.id, f.cover.id ] }.values.map { |same| same.min_by { |f| f.listing.total } }
    offers.select { |f| cheapest.include?(f) }.uniq { |f| f.listing.id }
  end
  private_class_method :cheapest_copies

  def self.for_cover(want, cover)
    market = cover.priced.select(&:total)
    median = median(market.map(&:total))
    candidates = cover.listings.select(&:total)
    cheapest = candidates.min_by(&:total)
    candidates.map do |listing|
      reason =
        if want.target_price then (:target if listing.total <= want.target_price)
        elsif listing == cheapest && listing.total <= SPREAD * median then :spread
        end
      Find.new(listing:, want:, cover:, median:, count: market.size, reason:)
    end
  end

  def self.median(values)
    return if values.empty?

    sorted = values.sort
    mid = sorted.size / 2
    sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
  end
end
