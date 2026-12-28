module Ebay
  # Searches eBay UK for the magazines Mark wants issues of, and records
  # what's for sale (docs/MAGAZINES.md, "Bargain hunting"). By magazine, not
  # by issue: two hundred wanted Interzones are one search.
  #
  # - Every listing that names an issue is kept, wanted or not: together
  #   they say what an issue goes for, and wishes change by the day.
  # - A "choose your issue" listing is opened, and each issue on its menu
  #   that's in stock recorded as a listing of its own (one had 166).
  # - A lot whose title doesn't say which issues has its description read,
  #   once.
  class PeriodicalSweep
    PAGE = 200
    PAGES = 5 # cheapest first, so what's past a thousand is the dearest
    MENUS = 40
    DETAILS = 40
    CONTEXT = %w[science fiction magazine stories].freeze

    Result = Struct.new(:magazines, :calls, :kept, :created, :failed, keyword_init: true) do
      def to_s = "searched=#{magazines} calls=#{calls} kept=#{kept} new=#{created} failed=#{failed.size}"
    end

    def self.run(...) = new(...).run

    def initialize(client: Client.new, now: Time.current)
      @client = client
      @now = now
    end

    def run
      @result = Result.new(magazines: 0, calls: 0, kept: 0, created: 0, failed: [])
      Periodicals::Offers.hunted.each do |periodical|
        @result.magazines += 1
        sweep(periodical)
      rescue Error => e
        @result.failed << periodical.name
        Rails.logger.warn("eBay sweep: #{periodical.name} — #{e.message}")
      end
      @result
    end

    private

    def sweep(periodical)
      reader = Periodicals::ListingReader.new(periodical)
      menus, listings = search(reader).partition { |s| s["itemGroupType"] }
      listings.each { |summary| record(periodical, reader, summary) }
      menus.uniq { |s| group_id(s) }.first(MENUS).each { |summary| open_menu(periodical, reader, summary) }
      read_lots(periodical, reader)
    end

    def search(reader)
      reader.names.flat_map { |name| pages(query(reader, name)) }
            .uniq { |s| s["itemId"] }.reject { |s| Sweep::EXCLUDED_CONDITIONS.include?(s["condition"]) }
    end

    # "analog (science,fiction,…)": a common word needs company, or it's
    # synthesisers. Brackets are eBay's "any of these".
    def query(reader, name)
      reader.plain?(name) ? name.join(" ") : "#{name.join(' ')} (#{CONTEXT.join(',')})"
    end

    def pages(q)
      (0...PAGES).each_with_object([]) do |page, all|
        found = call { @client.search(q:, category_ids: Sweep::BOOKS_CATEGORY, filter: "itemLocationCountry:GB", sort: "price", limit: PAGE, offset: page * PAGE) }
        all.concat(found)
        break all if found.size < PAGE
      end
    end

    def call
      @result.calls += 1
      yield
    end

    # The listing's id, shared by everything on its menu: "v1|<this>|<choice>".
    def group_id(summary) = summary["itemId"].split("|")[1]

    def open_menu(periodical, reader, summary)
      items = call { @client.item_group(group_id(summary)) }
      told = telling(items)
      kept = items.filter_map do |item|
        next if item.dig("estimatedAvailabilities", 0, "estimatedAvailabilityStatus") == "OUT_OF_STOCK"

        choice = aspects(item).values_at(*told).compact.uniq.join(", ")
        reading = choice.present? && reader.read(item["title"].to_s, choice:) or next
        save(periodical, summary.merge(item, "title" => "#{choice}: #{item['title']}"), reading, found_by: "menu").ebay_item_id
      end
      # Sold out, or off the menu.
      periodical.ebay_listings.live.where("ebay_item_id LIKE ?", "v1|#{group_id(summary)}|%").where.not(ebay_item_id: kept).update_all(ended_at: @now)
    end

    # The aspects that tell one item on the menu from another ("Issue No").
    def telling(items)
      items.flat_map { |i| aspects(i).keys }.uniq.select { |name| items.map { |i| aspects(i)[name] }.uniq.size > 1 }
    end

    def aspects(item) = Array(item["localizedAspects"]).to_h { |a| [ a["name"], a["value"] ] }

    def record(periodical, reader, summary)
      known = periodical.ebay_listings.find_by(ebay_item_id: summary["itemId"])
      reading = reader.read(summary["title"].to_s, detail: known&.detail) or return
      save(periodical, summary, reading, listing: known, found_by: "keyword")
    end

    def save(periodical, summary, reading, found_by:, listing: nil)
      listing ||= periodical.ebay_listings.find_or_initialize_by(ebay_item_id: summary["itemId"])
      @result.kept += 1
      @result.created += 1 if listing.new_record?
      listing.assign_attributes(Sweep.listing_attributes(summary).merge(last_seen_at: @now, ended_at: nil, identified_by: "title"))
      listing.url = listing.url&.sub(/&amdata=.*\z/, "")
      listing.first_seen_at ||= @now
      listing.found_by ||= found_by
      listing.assign_attributes(understood(reading))
      listing.save!
      listing
    end

    def understood(reading) = { periodical_issue_ids: reading.issues.map(&:id), lot: reading.lot, copies: reading.copies }

    def read_lots(periodical, reader)
      periodical.ebay_listings.live.where(lot: true, periodical_issue_ids: [], detail: nil).order(:price).limit(DETAILS).each do |listing|
        item = call { @client.item(listing.ebay_item_id) }
        text = ActionController::Base.helpers.strip_tags(item.to_h["description"].to_s.gsub(%r{<(style|script)\b.*?</\1>}mi, " ").gsub("<", " <"))
        listing.detail = CGI.unescapeHTML(text).squish.first(4000)
        reading = reader.read(listing.title, detail: listing.detail)
        listing.assign_attributes(understood(reading)) if reading
        listing.save!
      end
    end
  end
end
