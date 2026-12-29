module Ebay
  # Searches eBay UK for every wishlist book the collecting profile says
  # to hunt, and records what it finds as EbayListing rows
  # (docs/BARGAIN_HUNTING.md, "Search"). Two calls per book:
  #
  # - keywords — "<short title> <author>", Books category, UK sellers,
  #   cheapest first, so the 50-result page drops the expensive copies,
  #   never the bargains;
  # - the ISBN the book was wanted under (Want#seed_isbns), as a cross-check.
  #
  # Listings are filtered to the right book (author surname and the
  # title's opening words in the listing title; no job lots or bundles)
  # and upserted. Identifying the printing is Ebay::PrintingIdentifier's
  # job, run afterwards.
  #
  # A "choose your own" listing (Ebay::Menu) that turns up is opened, once,
  # and each book on it that's in stock and wanted, not just the one that
  # found it, is recorded as a listing of its own (2026-12-29: 38 menus, one
  # with 15 wanted books, all but invisible when only a listing's own title
  # was read).
  #
  # A live listing not seen for ENDED_AFTER is marked ended. Absence from
  # one search proves nothing — an expensive copy can drop off the end of
  # a cheapest-first page — so only a past auction end time ends a
  # listing sooner.
  class Sweep
    BOOKS_CATEGORY = "267".freeze # Books, Comics & Magazines
    # Job lots, and the study guides that share a classic's title.
    JUNK = /\b(#{[
      'job ?lot', 'bundle', 'lot of', 'set of', '\d+\s*books', 'collection of', 'x\s*\d+\s*books',
      'york notes', 'study (guide|texts?)', 'cliffs ?notes', 'spark ?notes', 'coles notes', 'workbook',
      'summary of', 'analysis of'
    ].join('|')})\b/i
    EXCLUDED_CONDITIONS = [ "For parts or not working" ].freeze
    ENDED_AFTER = 7.days
    TITLE_WORDS = 3
    MENUS = 100 # opened a night, a call each; the searches found 38
    SPOKEN = /\b(audio ?books?|audio cds?|cassettes?)\b/i

    Result = Struct.new(:hunted, :searches, :menus, :seen, :created, :ended, :failed, keyword_init: true) do
      def to_s = "hunted=#{hunted} searches=#{searches} menus=#{menus} seen=#{seen} new=#{created} ended=#{ended} failed=#{failed}"
    end

    def self.run(**) = new(**).run

    def initialize(client: Client.new, profile: CollectingProfile.current, now: Time.current)
      @client = client
      @profile = profile
      @now = now
    end

    # An EbayListing's fields from a Browse API item summary (shared with
    # Selling::Comparables).
    def self.listing_attributes(summary)
      shipping = Array(summary["shippingOptions"]).first
      {
        title: summary["title"],
        url: summary["itemWebUrl"],
        image_url: Array(summary["thumbnailImages"]).first&.dig("imageUrl") || summary.dig("image", "imageUrl"),
        price: pence(summary["price"]),
        current_bid: pence(summary["currentBidPrice"]),
        shipping: pence(shipping&.dig("shippingCost")),
        shipping_type: shipping&.dig("shippingCostType"),
        original_currency: summary.dig("price", "convertedFromCurrency"),
        condition: summary["condition"],
        buying_options: Array(summary["buyingOptions"]),
        auction_ends_at: summary["itemEndDate"],
        bid_count: summary["bidCount"],
        seller_country: summary.dig("itemLocation", "country"),
        seller: summary.dig("seller", "username"),
        seller_feedback_score: summary.dig("seller", "feedbackScore"),
        seller_feedback_percentage: summary.dig("seller", "feedbackPercentage")
      }
    end

    def self.pence(amount)
      amount && (BigDecimal(amount["value"]) * 100).round
    end

    def run(wants = Want.includes(work: [ :provider_editions, { work_contributors: :contributor } ]))
      result = Result.new(hunted: 0, searches: 0, menus: 0, seen: 0, created: 0, ended: 0, failed: 0)
      @menus = {} # group id => what the search said of it
      hunted = []
      wants.each do |want|
        next unless @profile.verdict(want).hunt?

        result.hunted += 1
        hunted << want
        sweep(want, result)
      rescue Error => e
        result.failed += 1
        Rails.logger.warn("eBay sweep: want ##{want.id} — #{e.message}")
      end
      open_menus(hunted, result)
      result.ended = end_stale_listings
      result
    end

    private

    def sweep(want, result)
      found = keyword_search(want).map { |s| [ s, "keyword" ] }
      result.searches += 1
      if (isbn = want.seed_isbns.first)
        found += @client.search(gtin: isbn).map { |s| [ s, "gtin" ] }
        result.searches += 1
      end

      menus, found = found.partition { |summary, _| Menu.menu?(summary) }
      menus.each { |summary, _| @menus[Menu.group_id(summary)] ||= summary }

      found.uniq { |summary, _| summary["itemId"] }.each do |summary, found_by|
        next unless relevant?(want, summary)

        result.seen += 1
        result.created += 1 if record(want, summary, found_by)
      end
    end

    def keyword_search(want)
      @client.search(q: "#{short_title(want.title)} #{want.author_name}", category_ids: BOOKS_CATEGORY,
                     filter: "itemLocationCountry:GB", sort: "price")
    end

    def relevant?(want, summary)
      title = summary["title"].to_s
      return false if title.match?(JUNK) || EXCLUDED_CONDITIONS.include?(summary["condition"])

      words = " #{fold(title)} "
      surname = fold(want.author_name.to_s.sub(/,?\s+(jr|sr)\.?\z/i, "")).split.last
      opening = fold(short_title(want.title)).split.first(TITLE_WORDS).join(" ")
      words.include?(" #{opening} ") && (surname.nil? || words.include?(" #{surname} "))
    end

    def open_menus(wants, result)
      names = wants.map { |want| [ want, MenuName.new(want) ] }
      @menus.values.reject { |s| s["title"].to_s.match?(SPOKEN) || EXCLUDED_CONDITIONS.include?(s["condition"]) }.first(MENUS).each do |summary|
        open_menu(summary, names, result)
      rescue Error => e
        result.failed += 1
        Rails.logger.warn("eBay sweep: menu #{summary['itemId']} — #{e.message}")
      end
    end

    def open_menu(summary, names, result)
      menu = Menu.new(summary, @client.item_group(Menu.group_id(summary)))
      result.menus += 1
      kept = menu.choices.select { |c| c.in_stock && !c.label.match?(SPOKEN) && !c.label.match?(JUNK) }.flat_map do |choice|
        entry = MenuName::Entry.new(choice.label, menu.title)
        names.select { |_, name| name.on?(entry) }.map do |want, _|
          result.seen += 1
          result.created += 1 if record(want, choice.summary, "menu")
          [ want.work_id, choice.id ]
        end
      end
      # Sold out, or off the menu.
      Menu.rows(EbayListing.for_wants.live, Menu.group_id(summary)).reject { |l| kept.include?([ l.work_id, l.ebay_item_id ]) }
          .each { |l| l.update!(ended_at: @now) }
    end

    # -> true when the listing is new.
    def record(want, summary, found_by)
      listing = want.work.ebay_listings.find_or_initialize_by(ebay_item_id: summary["itemId"])
      created = listing.new_record?
      listing.assign_attributes(self.class.listing_attributes(summary).merge(last_seen_at: @now, ended_at: nil))
      listing.first_seen_at ||= @now
      listing.found_by ||= found_by
      listing.save!
      created
    end

    def end_stale_listings
      EbayListing.live.where("last_seen_at < ? OR auction_ends_at < ?", @now - ENDED_AFTER, @now)
                 .update_all(ended_at: @now)
    end


    # The title up to any subtitle or series suffix: "World's Edge: A
    # Mosaic Novel" -> "World's Edge".
    def short_title(title) = title.split(/[:(]/).first.strip

    # Lower-case ASCII words, punctuation dropped — so "Hello Summer,
    # Goodbye" and "Cortázar" compare as listing titles write them.
    def fold(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, " ").strip
  end
end
