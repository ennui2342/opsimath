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
  #
  # Condition is the grade and the step within it (Good−, Good+): a copy
  # worse than most at its grade is priced 10% under, better 5% over.
  #
  # Mark's own sales of the same printing within OWN_WITHIN — what a buyer
  # actually paid him, adjusted for condition as the listings are — lift
  # the start towards them, as far as the listings' median (one lucky
  # sale shouldn't leave a book unsold for months); one that went within
  # QUICK, the start never goes under. Only the same printing: a book's
  # value is the printing's (Neuromancer, Mark, 2026-12-15). With no
  # listings at all, they price it alone.
  class Pricer
    SAME_ENOUGH = 2
    QUICK = 21.days # a Buy It Now listing gone within this was probably sold
    OWN_WITHIN = 2.years
    # How eBay's condition names compare with "Very Good"
    CONDITION_FACTORS = { "Brand New" => 1.2, "New" => 1.2, "Like New" => 1.05, "Very Good" => 1.0, "Good" => 0.85,
                          "Acceptable" => 0.65, "Used" => 0.9, "Pre-owned" => 0.9 }.freeze
    OURS = { "like_new" => 1.05, "very_good" => 1.0, "good" => 0.85, "acceptable" => 0.65 }.freeze
    # Within the grade: a copy worse or better than most at it (Good−, Good+;
    # Mark, 2026-12-20). A fault bad enough for more drops it a grade instead.
    STEPS = { "minus" => 0.9, "plus" => 1.05 }.freeze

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
      own = own_sales(item)
      return nil if asking.empty? && quick.size < SAME_ENOUGH && own.empty?

      postage = item.postage_charge(@settings).to_i
      total = [ (quartile(asking) if asking.any?), (median(quick) if quick.size >= SAME_ENOUGH) ].compact.min
      start = total && [ total - postage, 0 ].max
      start = with_own_sales(start, own, (median(asking) - postage if asking.any?))
      start = charm(start)
      floor = [ charm(start * @settings.floor_percent / 100), @settings.minimum_pence ].max
      Price.new(start:, floor: [ floor, start ].min, evidence: {
        "basis" => basis, "asking" => asking, "quick" => quick, "same_printing" => same.size, "copies" => listings.size,
        "target_total" => total, "own" => own, "grade" => item.grade, "step" => item.condition_step,
        "step_reason" => item.condition_reason.presence, "computed_at" => Time.current.iso8601
      })
    end

    # His sales of this printing, as if in this copy's condition: the price
    # paid (postage aside) and whether it went within QUICK.
    def own_sales(item)
      return [] if item.provider.blank? || item.provider_id.blank?

      SaleItem.where(status: %w[sold posted], provider: item.provider, provider_id: item.provider_id.to_s)
              .where.not(id: item.id).where(sold_at: OWN_WITHIN.ago..).where.not(sold_price: nil).order(sold_at: :desc).map do |s|
        theirs = sold_condition(s)
        { "price" => (s.sold_price * ours(item) / OURS.fetch(theirs)).round, "paid" => s.sold_price,
          "sold_at" => s.sold_at.to_date.iso8601, "condition" => theirs, "quick" => !!(s.listed_at && s.sold_at - s.listed_at <= QUICK) }
      end
    end

    # Its grade; a sale from the eBay app has none — "vgc" in its title is
    # Very Good, else Good.
    def sold_condition(sale)
      return sale.condition if OURS.key?(sale.condition.to_s)

      sale.reading["listing_title"].to_s.match?(/\bvgc\b|very good/i) ? "very_good" : "good"
    end

    def with_own_sales(start, own, cap)
      return start if own.empty?

      paid = median(own.map { |s| s["price"] }.sort)
      start = start.nil? ? paid : [ start, [ paid, cap || paid ].min ].max
      quick = own.select { |s| s["quick"] }.map { |s| s["price"] }
      quick.any? ? [ start, quick.min ].max : start
    end

    private

    # A listing's delivered price, as if it were in Mark's copy's condition.
    def adjusted(listing, item)
      total = listing.total or return
      theirs = CONDITION_FACTORS.fetch(listing.condition.to_s, 0.9)
      (total * ours(item) / theirs).round
    end

    # This copy against a Very Good one: its grade, and the step within it.
    def ours(item) = OURS.fetch(item.condition.to_s, 0.9) * STEPS.fetch(item.condition_step.to_s, 1.0)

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
