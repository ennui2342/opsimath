# Everything the wishlist book page shows (docs/BARGAIN_HUNTING.md, "Front
# end"): the covers Mark can choose between — the rule's candidate
# printings, one choice per cover group — whether each is chosen, and
# the live eBay listings sorted onto them, cheapest first. Listings that
# aren't on any offered cover (another format, printing unknown, not yet
# identified) are kept apart for an eyeball check.
class WishlistItemView
  # `listings`: what's shown — live, not dismissed, cheapest first.
  # `priced`: the cover's market — live listings including dismissed ones,
  # whose prices are still what the cover sells for (Finds' median).
  # `new`: one of its printings was announced as new in the last NEW_FOR
  # (a newsworthy printing, KnownEditionsRefresh#record_events).
  Cover = Struct.new(:id, :printings, :artists, :favourite, :chosen, :listings, :priced, :new, keyword_init: true) do
    def cover_url = printings.filter_map(&:cover_url).first

    def first_year = printings.filter_map(&:year).min

    # "Orbit 1979, 1985" — publishers in order, each with its years.
    def summary
      printings.sort_by { |p| p.year || 9999 }.group_by { |p| p.publisher.to_s.split(" / ").first.presence || "?" }
               .map { |pub, ps| "#{pub} #{ps.map { |p| p.year || 'undated' }.uniq.join(', ')}" }.join(" · ")
    end

    def cheapest = listings.first

    def priced = self[:priced] || listings
  end

  attr_reader :want, :verdict, :rule

  attr_reader :all_formats

  # `all_formats:` offers every physical printing's cover, not just the
  # rule's candidates (CollectingProfile#offered_printings).
  def initialize(want, profile: CollectingProfile.current, all_formats: false)
    @want = want
    @profile = profile
    @all_formats = all_formats
    printings = want.printings
    @rule = profile.verdict(want, printings, ignore_override: true)
    @verdict = profile.verdict(want, printings)
    @favourites = profile.favourite_artists
    @market = want.work.ebay_listings.select { |l| l.ended_at.nil? && %w[new dismissed].include?(l.status) }
                    .sort_by { |l| l.total || Float::INFINITY }
    @live = @market.select { |l| l.status == "new" }
  end

  NEW_FOR = 30.days

  def hunted? = verdict.hunt?

  # The ISFDB pub ids announced as new printings of this book lately.
  def new_pub_ids
    @new_pub_ids ||= CatalogueEvent.where(kind: "new_printings", work_id: want.work_id, created_at: NEW_FOR.ago..)
                                   .flat_map { |e| Array(e.details["provider_ids"]) if e.details["provider"] == "isfdb" }.compact.map(&:to_i).to_set
  end

  def overridden? = !want.printing_override_ids.nil?

  def covers
    offered = @all_formats ? @profile.offered_printings(want, all_formats: true) : rule.wanted
    @covers ||= offered.group_by { |p| p.cover_group&.to_i || p.isfdb_pub_id }.map do |id, printings|
      ids = printings.map(&:isfdb_pub_id)
      artists = printings.flat_map(&:artists).uniq
      Cover.new(id:, printings:, artists:, favourite: (artists & @favourites).any?,
                chosen: printings.any? { |p| verdict.wanted?(p) },
                listings: @live.select { |l| (l.matched_pub_ids & ids).any? }, new: ids.any? { |i| new_pub_ids.include?(i) },
                priced: @market.select { |l| (l.matched_pub_ids & ids).any? })
    end.sort_by { |c| [ c.first_year || 9999, c.id ] }
  end

  # The covers being hunted. Usually the chosen ones among those the rule
  # offers, but a cover chosen outside the rule (from "all formats", an
  # artist's page, or a better copy of a hardback) is hunted too.
  def hunted_covers
    chosen = covers.select(&:chosen)
    return chosen if all_formats || !overridden?

    offered = covers.map(&:id)
    chosen + self.class.new(want, profile: @profile, all_formats: true).covers.select { |c| c.chosen && offered.exclude?(c.id) }
  end

  # Live listings on no hunted cover, by why: :other_printing (identified,
  # but not as one he wants), :unknown, :pending (as in other_listings).
  def unhunted_listings
    by_reason(@live - hunted_covers.flat_map(&:listings))
  end

  # Live listings on none of the offered covers, by why: :other_printing
  # (identified, but a format or printing the rule doesn't offer),
  # :unknown (couldn't be identified), :pending (not tried yet).
  def other_listings
    by_reason(@live - covers.flat_map(&:listings))
  end

  private def by_reason(listings)
    listings.group_by do |l|
      if l.identified_by.nil? then :pending
      elsif l.matched_pub_ids.empty? then :unknown
      else :other_printing
      end
    end
  end

  # Printing override for the chosen cover ids: every printing on a chosen
  # cover, plus any already chosen on a cover this view didn't show (one
  # picked in "all formats", or from an artist page, survives saving the
  # rule's view) — or nil when that's exactly the rule's own choice, so
  # the default stays in charge and new printings keep arriving.
  def self.override_for(view, chosen_ids)
    shown = view.covers.flat_map { |c| c.printings.map(&:isfdb_pub_id) }
    chosen = view.covers.select { |c| chosen_ids.include?(c.id) }.flat_map { |c| c.printings.map(&:isfdb_pub_id) }
    unseen = Array(view.want.printing_override_ids) - shown
    ids = (chosen + unseen).uniq
    ids.sort == view.rule.wanted.map(&:isfdb_pub_id).sort ? nil : ids
  end
end
