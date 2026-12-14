module Selling
  # Comparable eBay listings for a sale book (docs/SELLING.md, step 4):
  # copies of the same book on eBay UK, found by its ISBN and by title and
  # author, filtered as bargain hunting filters them (no job lots, the
  # right author and title), and recorded as EbayListing rows on the sale
  # item. Each is checked against the photo of Mark's own cover, so the
  # price can lean on copies of the same printing. Run when a book is
  # first priced, and nightly while it's for sale — a listing seen to go
  # long before its time is usually a sale, and those accumulate into
  # something like sold prices.
  class Comparables
    MAX_COMPARED = 25

    def self.run(item, **) = new(**).run(item)

    def initialize(client: Ebay::Client.new, compare: Enrichment::CoverCompareClient.new, now: Time.current)
      @client = client
      @compare = compare
      @now = now
    end

    # -> the item's live comparables
    def run(item)
      found = @client.search(q: query(item), category_ids: Ebay::Sweep::BOOKS_CATEGORY, filter: "itemLocationCountry:GB", sort: "price")
                     .map { |s| [ s, "keyword" ] }
      found += @client.search(gtin: item.isbn13).map { |s| [ s, "gtin" ] } if item.isbn13.present?
      own = [ item.ebay_listing_id, EbayAccount.current&.username ].compact

      found.uniq { |s, _| s["itemId"] }.each do |summary, found_by|
        next unless relevant?(item, summary)
        next if own.include?(summary["itemId"].to_s.split("|")[1]) || own.include?(summary.dig("seller", "username"))

        record(item, summary, found_by)
      end
      compare_covers(item)
      item.ebay_listings.reload.select { |l| l.ended_at.nil? }
    end

    private

    def query(item) = "#{item.title.to_s.split(/[:(]/).first.strip} #{item.author.to_s.split(/,| & | and /).first}"

    def relevant?(item, summary)
      title = summary["title"].to_s
      return false if title.match?(Ebay::Sweep::JUNK) || Ebay::Sweep::EXCLUDED_CONDITIONS.include?(summary["condition"])

      words = " #{fold(title)} "
      surname = fold(item.author.to_s.split(/,| & | and /).first.to_s.sub(/,?\s+(jr|sr)\.?\z/i, "")).split.last
      opening = fold(item.title.to_s.split(/[:(]/).first).split.first(Ebay::Sweep::TITLE_WORDS).join(" ")
      words.include?(" #{opening} ") && (surname.nil? || words.include?(" #{surname} "))
    end

    def record(item, summary, found_by)
      listing = item.ebay_listings.find_or_initialize_by(ebay_item_id: summary["itemId"])
      listing.assign_attributes(Ebay::Sweep.listing_attributes(summary).merge(last_seen_at: @now, ended_at: nil))
      listing.first_seen_at ||= @now
      listing.found_by ||= found_by
      listing.identified_by ||= "gtin" if found_by == "gtin"
      listing.save!
    end

    # Each not-yet-compared live listing's photo against Mark's cover: the
    # same cover is the same printing (or one sharing its art).
    def compare_covers(item)
      mine = own_cover(item) or return
      item.ebay_listings.where(ended_at: nil, cover_scores: {}).order(:price).limit(MAX_COMPARED).each do |listing|
        photo = listing.image_url.presence && HasCoverImage.fetch_image(listing.image_url)&.dig(:io)&.read
        result = photo && @compare.compare(mine, photo)
        next unless result

        same = CoverMatch.same?(result.ratio, result.inliers)
        listing.update!(cover_scores: { "mine" => { "ratio" => result.ratio, "inliers" => result.inliers } },
                        identified_by: same ? "cover" : (listing.identified_by || "unknown"))
      rescue StandardError => e
        Rails.logger.warn("selling comparables: listing #{listing.ebay_item_id} — #{e.class}: #{e.message}")
      end
    end

    def own_cover(item)
      photo = item.photos.min_by(&:id) or return
      photo.blob.open { |f| ImageProcessing::Vips.source(f).resize_to_limit(800, 800).convert("jpeg").call.read }
    rescue StandardError
      nil
    end

    def fold(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, " ").strip
  end
end
