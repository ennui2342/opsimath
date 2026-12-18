module Selling
  # A sale book onto eBay, its price changed, or it taken off
  # (docs/SELLING.md, steps 6 and 7). Every listing goes through the
  # Trading API by its item id, whether opsimath listed it (SKU
  # "opsimath-<id>") or Mark did in the eBay app before (Import): the app
  # can edit Trading listings and not Inventory API ones, and Mark sets
  # each one's postage there, which turns on Simple Delivery (2026-12-18).
  # No Best Offer: Mark turned it off on his listings to spare himself
  # offers and messages (2026-12-14) — the price cuts do the work.
  class Lister
    CATEGORY = "261186".freeze # Books, Comics & Magazines > Books
    TITLE_LIMIT = 80
    FORMATS = { "pb" => "Paperback", "tp" => "Paperback", "hc" => "Hardcover" }.freeze
    # eBay's condition ids for books, as the Trading API takes them.
    # A new listing starts this far ahead, so Mark can switch it to Simple
    # Delivery in the eBay app before it goes live: he picks Simple
    # Delivery under postage and saves (saving alone doesn't switch it),
    # and it starts on time. Stopping the schedule in the app to start it
    # early is several more taps, so an hour, not the week first tried
    # (2026-12-18). Scheduling is free (eBay's fee quote); one he doesn't
    # get to starts on opsimath's postage.
    SCHEDULE_AHEAD = 1.hour
    CONDITION_IDS = { "like_new" => "2750", "very_good" => "4000", "good" => "5000", "acceptable" => "6000" }.freeze

    def initialize(client: nil, account: EbayAccount.current, settings: SellingSettings.current)
      @account = account
      @client = client || (account && Ebay::SellerClient.new(account))
      @settings = settings
    end

    def ready? = @account&.connected? && @account.policies_ready?

    def list(item, now: Time.current)
      raise Ebay::Error, "eBay isn't connected and set up (Settings → Selling)" unless ready?
      raise ArgumentError, "#{item.display_title} isn't ready to list" unless item.ready?

      listing_id = @client.add_listing(listing(item, upload_photos(item), start_at: now + SCHEDULE_AHEAD))
      item.update!(ebay_sku: listing_sku(item), ebay_listing_id: listing_id, status: "listed", listed_at: now, note: nil)
      link_to_catalogue(item)
    end

    # eBay's check of the listing, nothing listed: what it would refuse.
    def verify(item) = @client.add_listing(listing(item, upload_photos(item)), verify: true)

    # The listing, for SellerClient#add_listing. Its UUID is eBay's guard
    # against listing a book twice when a call is retried.
    def listing(item, pictures, start_at: nil)
      large = item.postage_class == "large_letter"
      own_postage = item.postage_class == "bespoke" && @account.fulfillment_policy_ids["own"] != false
      { sku: listing_sku(item), title: listing_title(item), description: description_html(item), category: CATEGORY,
        price_pence: item.price, condition_id: CONDITION_IDS.fetch(item.condition),
        condition_description: item.faults.join("; ").truncate(1000).presence, specifics: aspects(item), isbn: item.isbn13,
        pictures:, postal_code: @settings.postcode, location: @settings.town.presence,
        shipping_policy: @account.fulfillment_policy_ids[large ? "large_letter" : "small_parcel"],
        return_policy: @account.return_policy_id, payment_policy: @account.payment_policy_id,
        # A set postage for a hardback, on opsimath's own flat-rate policy
        # only: Simple Delivery prices it from the parcel.
        postage_pence: (item.postage_charge(@settings) if own_postage),
        package: package(item), start_at:, uuid: SecureRandom.hex(16).upcase }
    end

    # Listed, it's in the catalogue (CatalogueLink) — but the listing
    # never fails over it.
    def link_to_catalogue(item)
      CatalogueLink.link(item)
    rescue StandardError => e
      Rails.logger.error("selling: catalogue link for sale #{item.id} — #{e.class}: #{e.message}")
      item.update!(note: "Listed, but not linked to the catalogue: #{e.message}")
    end

    # A listed book's new price, on eBay — before opsimath records it, so
    # the two never disagree: a refused change is tried again next time.
    def update_price(item, pence = item.price) = @client.revise_legacy_price(item.ebay_listing_id, pence)

    # A listed book's text on eBay brought up to date — title, description,
    # condition note, item specifics — after Mark edits it, or for one
    # listed in the eBay app before opsimath (2026-12-14). Its photos and
    # price stay as they are.
    def refresh(item)
      @client.revise_legacy_listing(item.ebay_listing_id, title: listing_title(item), description: description_html(item),
                                    condition_description: item.faults.join("; ").truncate(1000), specifics: aspects(item))
    end

    def end_listing(item) = @client.end_legacy(item.ebay_listing_id)

    # What buyers search for, most important first: the title and author,
    # SIGNED and the edition when the photos show them, publisher, year,
    # format, and "Science Fiction" if there's room — a subtitle goes
    # first, then the least important, to fit eBay's 80 characters. The
    # edition is "First Edition" for a first printing, or the book's own
    # wording when that's truer ("First UK Edition" — Space Relations,
    # Millington 1974, after Charterhouse's 1973; "First Tor Edition").
    def listing_title(item)
      signed = item.value_notes.any? { |n| n.match?(/\bsigned\b/i) }
      edition = item.reading["edition_label"].presence || ("First Edition" if item.reading["first_printing"] == true)
      publisher = item.publisher.to_s.split(" / ").first.to_s.sub(/\s+(Books|Publishing|Paperbacks)\z/i, "").presence
      parts = [ [ item.title, 0 ], ([ "by #{item.author}", 1 ] if item.author.present?), ([ "SIGNED", 2 ] if signed),
                ([ edition, 3 ] if edition), ([ publisher, 5 ] if publisher), [ item.publish_date.to_s[0, 4].presence, 4 ],
                [ FORMATS[item.binding.to_s.downcase], 6 ], [ "Science Fiction", 7 ] ].compact.reject { |text, _| text.blank? }
      fits = -> { parts.sum { |text, _| text.length + 1 } - 1 <= TITLE_LIMIT }
      parts[0] = [ item.title.split(":").first.strip, 0 ] unless fits.()
      parts.delete(parts.max_by { |_, rank| rank }) until fits.() || parts.size == 1
      parts.map(&:first).join(" ").truncate(TITLE_LIMIT, separator: " ")
    end

    private

    def listing_sku(item) = item.ebay_sku || "opsimath-#{item.id}"

    def upload_photos(item)
      item.photos.sort_by(&:id).first(24).map { |p| @client.upload_image(jpeg(p), filename: "#{listing_sku(item)}-#{p.id}.jpg") }
    end

    # The parcel, for eBay's Simple Delivery to price the postage: the type
    # by postage class, the weight estimated from format and pages (a
    # 300-page mass-market paperback is about 215 g), a wrap's worth added.
    WEIGHTS = { "pb" => [ 50, 0.55 ], "tp" => [ 80, 0.9 ], "hc" => [ 200, 1.1 ] }.freeze
    SIZES = { "pb" => [ 18, 11 ], "tp" => [ 20, 13 ], "hc" => [ 24, 16 ] }.freeze

    def package(item)
      binding = WEIGHTS.key?(item.binding.to_s.downcase) ? item.binding.to_s.downcase : "pb"
      base, per_page = WEIGHTS[binding]
      grams = (base + per_page * (item.page_count || 300) + 30).round
      length, width = SIZES[binding]
      mm = Postage.thickness_of(item)
      depth = mm ? ((mm + Postage::WRAP_MM) / 10.0).round(1) : (item.postage_class == "large_letter" ? 2.5 : 3.5)
      { type: item.postage_class == "large_letter" ? "LargeEnvelope" : "PackageThickEnvelope", grams:,
        length_cm: length, width_cm: width, depth_cm: depth }
    end

    def aspects(item)
      {
        "Author" => [ item.author ], "Book Title" => [ item.title ], "Publisher" => [ item.publisher ],
        "Publication Year" => [ item.publish_date.to_s[0, 4].presence ], "Format" => [ FORMATS[item.binding.to_s.downcase] ],
        "Language" => [ "English" ], "Number of Pages" => [ item.page_count&.to_s ], "Genre" => [ "Science Fiction" ],
        # eBay's filters buyers use (the first listing had neither, 2026-12-14)
        "Signed" => [ (item.value_notes.any? { |n| n.match?(/\bsigned\b/i) } ? "Yes" : "No") ],
        "Edition" => [ item.reading["edition_label"].presence || ("First Edition" if item.reading["first_printing"] == true) ]
      }.transform_values(&:compact).reject { |_, v| v.empty? || v.all?(&:blank?) }
    end

    def money(pence) = { value: format("%.2f", pence / 100.0), currency: "GBP" }

    def description_html(item)
      details = [ item.publisher, item.publish_date.to_s[0, 4].presence, FORMATS[item.binding.to_s.downcase],
                  ("#{item.page_count} pages" if item.page_count), ("cover by #{item.cover_artist}" if item.cover_artist.present?) ].compact
      lines = [ "<p>#{ERB::Util.h(item.description)}</p>", "<p>#{ERB::Util.h(details.join(' · '))}</p>" ]
      lines << "<p>Posted in a protective book wrap.</p>" if item.postage_class == "large_letter"
      lines.join("\n")
    end

    def jpeg(photo)
      photo.blob.open { |f| ImageProcessing::Vips.source(f).resize_to_limit(1600, 1600).convert("jpeg").saver(quality: 85).call.read }
    end
  end
end
