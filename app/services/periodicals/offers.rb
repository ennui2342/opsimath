module Periodicals
  # What eBay has of the issues Mark wants of a magazine, and what of it is a
  # bargain (docs/MAGAZINES.md, "Bargain hunting"). Worked out when asked,
  # from the listings Ebay::PeriodicalSweep keeps.
  #
  # A bargain is at or under the magazine's target price for an issue; with
  # none set, well under what issues of about its age are going for (an
  # Astounding of 1938 and one of 1958 aren't the same market). A lot is
  # judged by its price for each issue in it he wants.
  class Offers
    SPREAD = Finds::SPREAD
    ENOUGH = 5 # listings, to say what's usual
    AGE = 3 # years either side

    # `issues`: the wanted ones it has. `each`: pence for each of those.
    Offer = Struct.new(:listing, :issues, :each, :usual, :reason, keyword_init: true) do
      def lot? = listing.lot
      def bargain? = !reason.nil?
      def ratio = usual&.positive? ? each.to_f / usual : nil
    end

    # Magazines with an issue wanted.
    def self.hunted
      Periodical.where(id: PeriodicalIssue.wanted.select(:periodical_id)).order(:name).to_a
    end

    # -> every hunted magazine with a bargain
    def self.with_bargains = hunted.map { |p| new(p) }.select { |o| o.bargains.any? }

    attr_reader :periodical

    def initialize(periodical)
      @periodical = periodical
    end

    # Not one already owned on paper, whatever its wish says.
    def wanted = @wanted ||= issues.values.select { |i| i.status == :wanted }

    # The cheapest listing of each wanted issue, in the run's order.
    def issue_offers
      @issue_offers ||= singles.group_by { |l| l.periodical_issue_ids.first }
                               .filter_map { |id, listings| offer(listings.min_by(&:total), [ issues[id] ]) if wanted_ids.include?(id) }
                               .sort_by { |o| [ o.issues.first.date.to_s, o.issues.first.id ] }
    end

    # Lots with something he wants, the most first; then those that don't
    # say what's in them.
    def lots
      @lots ||= begin
        open = listings.select { |l| l.lot && l.status == "new" && l.total }
        said, unsaid = open.partition { |l| l.periodical_issue_ids.any? }
        said.filter_map { |l| (has = l.periodical_issue_ids & wanted_ids).any? && offer(l, issues.values_at(*has)) }
            .sort_by { |o| [ -o.issues.size, o.each ] } + unsaid.sort_by(&:total).map { |l| Offer.new(listing: l, issues: []) }
      end
    end

    def bargains = @bargains ||= (lots + issue_offers).select(&:bargain?)

    # Everything one seller has that he wants, to post together: the most
    # first. -> [[seller, [Offer]]]
    def by_seller
      all = singles.select { |l| wanted_ids.include?(l.periodical_issue_ids.first) }
                   .group_by { |l| [ l.seller, l.periodical_issue_ids.first ] }
                   .map { |(_, id), same| offer(same.min_by(&:total), [ issues[id] ]) }
      (all + lots.select { |o| o.issues.any? }).group_by { |o| o.listing.seller }
                                               .sort_by { |seller, offers| [ -offers.flat_map(&:issues).uniq.size, seller.to_s ] }
    end

    private

    def issues = @issues ||= periodical.issues.in_order.includes(work: { editions: :copies }).index_by(&:id)

    def wanted_ids = @wanted_ids ||= wanted.map(&:id)

    # A dismissed one still counts towards what's usual (as in Finds).
    def listings = @listings ||= periodical.ebay_listings.live.where(status: %w[new dismissed]).to_a

    def singles = listings.select { |l| !l.lot && l.status == "new" && l.total && l.periodical_issue_ids.any? }

    def offer(listing, has)
      each = (listing.total.to_f / has.size).round
      usual = Finds.median(has.filter_map { |i| usual(i.year) })
      target = periodical.target_price
      reason = if target then (:target if each <= target)
      elsif usual && each <= SPREAD * usual then :spread
      end
      Offer.new(listing:, issues: has, each:, usual:, reason:)
    end

    def usual(year)
      @usual ||= Hash.new do |known, y|
        near = priced.select { |age, _| y.nil? || age.nil? || (age - y).abs <= AGE }.map(&:last)
        known[y] = (Finds.median(near) if near.size >= ENOUGH)
      end
      @usual[year]
    end

    def priced
      @priced ||= listings.reject(&:lot).filter_map { |l| l.total && [ issues[l.periodical_issue_ids.first]&.year, l.total ] }
    end
  end
end
