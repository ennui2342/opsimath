module Selling
  # A sale book's starting price and floor (docs/SELLING.md, step 4), from
  # its comparable eBay listings, with the evidence kept for the review
  # screen. Mark wants books sold, not top prices: the start is the lower
  # quartile of what comparable copies ask, delivered and adjusted for
  # condition — or what copies that went quickly went for, when there are
  # enough of those — less the postage the buyer pays on top. The floor is
  # FLOOR of that, never under the minimum. Same-printing copies count
  # when there are at least SAME_ENOUGH of them; otherwise any copy of the
  # book does.
  class Pricer
    SAME_ENOUGH = 2
    QUICK = 21.days # a Buy It Now listing gone within this was probably sold
    # How eBay's condition names compare with "Very Good"
    CONDITION_FACTORS = { "Brand New" => 1.2, "New" => 1.2, "Like New" => 1.05, "Very Good" => 1.0, "Good" => 0.85,
                          "Acceptable" => 0.65, "Used" => 0.9, "Pre-owned" => 0.9 }.freeze
    OURS = { "like_new" => 1.05, "very_good" => 1.0, "good" => 0.85, "acceptable" => 0.65 }.freeze

    Price = Struct.new(:start, :floor, :evidence, keyword_init: true)

    def self.price(item, settings: SellingSettings.current) = new(settings:).price(item)

    def initialize(settings:)
      @settings = settings
    end

    # -> Price, or nil when there's nothing to go on
    def price(item)
      listings = item.ebay_listings.reject(&:auction?)
      same = listings.select { |l| %w[cover gtin].include?(l.identified_by) }
      pool, basis = same.size >= SAME_ENOUGH ? [ same, "same printing" ] : [ listings, "any copy of the book" ]
      asking = pool.select { |l| l.ended_at.nil? }.filter_map { |l| adjusted(l, item) }.sort
      quick = pool.select { |l| l.ended_at && l.ended_at - l.first_seen_at <= QUICK }.filter_map { |l| adjusted(l, item) }.sort
      return nil if asking.empty? && quick.size < SAME_ENOUGH

      total = [ (quartile(asking) if asking.any?), (median(quick) if quick.size >= SAME_ENOUGH) ].compact.min
      start = charm([ total - item.postage_charge(@settings).to_i, 0 ].max)
      floor = [ charm(start * @settings.floor_percent / 100), @settings.minimum_pence ].max
      Price.new(start:, floor: [ floor, start ].min, evidence: {
        "basis" => basis, "asking" => asking, "quick" => quick, "same_printing" => same.size, "copies" => listings.size,
        "target_total" => total, "computed_at" => Time.current.iso8601
      })
    end

    private

    # A listing's delivered price, as if it were in Mark's copy's condition.
    def adjusted(listing, item)
      total = listing.total or return
      theirs = CONDITION_FACTORS.fetch(listing.condition.to_s, 0.9)
      (total * OURS.fetch(item.condition.to_s, 0.9) / theirs).round
    end

    def quartile(sorted) = sorted[(sorted.size - 1) / 4]

    def median(sorted) = (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2

    # Down to the nearest 49p or 99p: £7.99, £7.49.
    def charm(pence)
      return pence if pence < 100

      pounds, rest = pence.divmod(100)
      rest >= 99 ? pounds * 100 + 99 : (rest >= 49 ? pounds * 100 + 49 : (pounds - 1) * 100 + 99)
    end
  end
end
