module AddBook
  # Step 1 of adding a book (docs/CATALOG.md, "The two-step model"): the
  # work's editions from every provider, one card per publisher + cover —
  # the way Mark chooses his edition. Nothing is merged: a card is a
  # bundle of provider records.
  #
  # - ISFDB printings with the same publisher and the same cover share a
  #   card: the same scan (Orbit's 1979 and 1985 Birthgrave), or the same
  #   ISBN and cover artist when one has no image to compare. Two different
  #   images are two cards (Pan's two Sphere covers). The card's record is
  #   the printing with a cover and a date, and its cover is that one's.
  # - An Open Library edition joins the ISFDB card that has its ISBN — if
  #   only one does: a reused ISBN on several covers (Orbit's Birthgrave
  #   0860079422, 1977 and 1979/85) can't say which, so it stays apart.
  #   Otherwise Open Library editions group by ISBN among themselves (it
  #   lists one Tor edition under "Tor" and "Tom Doherty Associates").
  # - Other-language editions are left out unless asked for (Open Library
  #   lists translations under the work); ebook and audio come last.
  class EditionCards
    Card = Struct.new(:editions, keyword_init: true) do
      def primary
        editions.select { |e| e.provider == "isfdb" }.min_by { |e| [ e.cover_url.present? ? 0 : 1, e.publish_date.present? ? 0 : 1 ] } ||
          editions.each_with_index.min_by { |e, i| [ Providers.rank(e.provider), i ] }&.first
      end

      # The cover of the printing the card saves (its primary), so what's
      # shown is what's chosen.
      def cover_url = primary.cover_url.presence || editions.sort_by.with_index { |e, i| [ Providers.rank(e.provider), i ] }.filter_map(&:cover_url).first

      def publisher = primary.publisher.presence || editions.filter_map(&:publisher).first

      def years = editions.filter_map { |e| e.publish_date.to_s[/\A\d{4}/] }.uniq.sort

      def isbns = editions.filter_map(&:isbn).uniq

      def cover_artist = editions.filter_map(&:cover_artist).first

      def providers = editions.map(&:provider).uniq

      def physical? = editions.any? { |e| !e.binding.to_s.match?(ProviderEdition::NON_PHYSICAL) }

      def format_label = EditionCards.format_label(primary.binding)

      def sort_key = [ physical? ? 0 : 1, years.first || "9999", publisher.to_s ]
    end

    FORMAT_LABELS = { "pb" => "Mass-market paperback", "tp" => "Trade paperback", "hc" => "Hardback", "ebook" => "Ebook",
                      "digest" => "Digest" }.freeze
    ENGLISH = [ nil, "", "eng", "en", "english" ].freeze

    def self.format_label(binding)
      return if binding.blank?

      FORMAT_LABELS[binding.downcase] || binding.to_s.downcase.capitalize
    end

    # -> [cards, hidden_count]
    def self.build(editions, all_languages: false)
      shown, hidden = editions.partition { |e| all_languages || ENGLISH.include?(e.language.to_s.downcase) }
      isfdb, others = shown.partition { |e| e.provider == "isfdb" }

      cards = []
      # Scanned printings first, so a card starts from its cover and a
      # printing without one joins a card it matches; a card never holds two
      # different scans, even through a printing without one (Women's
      # Press Woman on the Edge of Time: 1989, unscanned, matched both
      # 1987's cover and 1991's, and the 1987 cover was hidden, 2026-11-14).
      isfdb.sort_by.with_index { |e, i| [ e.cover_url.present? ? 0 : 1, i ] }.each do |e|
        home = cards.find { |c| c.editions.any? { |o| same_cover?(e, o) } && c.editions.none? { |o| different_scans?(e, o) } }
        home ? home.editions << e : cards << Card.new(editions: [ e ])
      end
      others.group_by { |e| e.isbn || "#{e.provider}:#{e.id}" }.each_value do |eds|
        homes = eds.first.isbn ? cards.select { |c| c.isbns.include?(eds.first.isbn) } : []
        homes.one? ? homes.first.editions.concat(eds) : cards << Card.new(editions: eds)
      end
      [ cards.sort_by(&:sort_key), hidden.size ]
    end

    # Two printings with cover images that differ are never one card, even
    # with the same ISBN and artist: Pan's Sphere (0330301276, Geoff Hunt)
    # is in ISFDB three times with two different covers — the 1988 original
    # and a Jurassic Park reissue — and one card showed one and saved the
    # other (2026-11-11). Two scans of one cover then show as two cards,
    # the harmless way round. A printing without an image still joins.
    #
    # Nor are two formats: a card shows one (Legend's 1990 Heads trade
    # paperback shares the hardback's scan, and was hidden in the hardback's
    # card, 2026-11-15). A printing whose format isn't known still joins.
    def self.same_cover?(a, b)
      return false unless publisher_core(a.publisher) == publisher_core(b.publisher)
      return false if a.binding.present? && b.binding.present? && a.binding.to_s.downcase != b.binding.to_s.downcase
      return a.cover_url == b.cover_url if a.cover_url.present? && b.cover_url.present?

      a.isbn.present? && a.isbn == b.isbn && a.cover_artist.present? && a.cover_artist == b.cover_artist
    end

    def self.different_scans?(a, b) = a.cover_url.present? && b.cover_url.present? && a.cover_url != b.cover_url

    GENERIC_PUBLISHER_WORDS = %w[books book publishing publishers press paperbacks paperback ltd inc the co].freeze

    # "Panther / Granada" -> "panther", "Pan Books" -> "pan".
    def self.publisher_core(publisher)
      words = I18n.transliterate(publisher.to_s.split(" / ").first.to_s).downcase.gsub(/[^a-z0-9]+/, " ").split
      (words - GENERIC_PUBLISHER_WORDS).join(" ")
    end

    # A catalogued work's known editions (provider_editions) as provider
    # records — no network.
    def self.from_provider_editions(rows)
      rows.map do |r|
        Providers::Edition.new(provider: r.provider, id: r.provider_id, work_id: r.provider_work_id, author_names: r.author_names,
                               title: r.title, isbn13: r.isbn13, isbn10: r.isbn10,
                               publisher: r.publisher, binding: r.binding, publish_date: r.publish_date, language: r.language,
                               page_count: r.page_count, cover_url: r.cover_url, cover_artist: r.cover_artist,
                               pub_series_id: r.pub_series_id, pub_series_name: r.pub_series_name, pub_series_num: r.pub_series_num,
                               series_id: r.series_id, series_name: r.series_name, series_num: r.series_num)
      end
    end
  end
end
