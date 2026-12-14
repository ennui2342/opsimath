module Selling
  # Finds the printing a sale book is (docs/SELLING.md, step 2), from what
  # Claude read off its photos: by the ISBN when it has one — searched as
  # Add a book searches, keeping the printings with that ISBN — else by
  # title and author. Candidates are scored on publisher, year, format and
  # how well their ISFDB cover matches the photo of the front; the best is
  # chosen and the runners-up kept for the review screen. The work and
  # its details come with it.
  class Identify
    CANDIDATES = 6
    SEARCH_RESULTS = 3
    BINDINGS = { "mass-market paperback" => "pb", "trade paperback" => "tp", "hardback" => "hc" }.freeze
    GENERIC = Ebay::PrintingIdentifier::GENERIC_PUBLISHER_WORDS

    def self.run(item, **) = new(**).run(item)

    def initialize(compare: Enrichment::CoverCompareClient.new)
      @compare = compare
    end

    # -> the chosen Providers::Edition, or nil when nothing was found
    def run(item)
      reading = item.reading
      @work = nil
      editions = candidates(reading)
      return nil if editions.empty?

      front = front_photo(item)
      scored = editions.map { |e| [ e, score(e, reading, front) ] }.sort_by { |_, s| -s }
      chosen = scored.first.first
      apply!(item, chosen, scored)
      chosen
    end

    # Mark chose another of the candidates on the review screen.
    def self.choose(item, index)
      data = item.candidates.fetch(Integer(index)).symbolize_keys
      edition = Providers::Edition.new(**data.slice(*Providers::Edition.members))
      new(compare: nil).send(:apply!, item, edition, item.candidates.map { |c| [ Providers::Edition.new(**c.symbolize_keys.slice(*Providers::Edition.members)), c["score"].to_f ] })
    end

    def candidates(reading)
      isbn = Isbn.normalize(reading["isbn"].to_s)&.then { |i| i.length == 13 ? i : Isbn.to_13(i) }
      if isbn
        found = editions_for(isbn).select { |e| e.isbn == isbn }
        return found if found.any?
      end
      # A book Mark has catalogued — nearly everything he sells — is one of
      # its known printings: a search for "Hothouse Aldiss" found the
      # collections it's in first, and The Male Response won on publisher
      # and year (his past sales, 2026-12-14).
      if (@work = self.class.catalogued_work(reading["title"], reading["author"]))
        known = AddBook::EditionCards.from_provider_editions(@work.provider_editions.select(&:physical?))
        return known if known.any?
      end
      query = [ reading["title"], reading["author"].to_s.split(/,| and | & /).first ].compact.join(" ")
      return [] if query.strip.empty?

      # The book first: a search for "Jewels of Aptor Delany" brings his
      # other books, and Out of the Dead City won on publisher and year
      # (2026-12-14). Printings of the title read, when there are any —
      # of exactly that title first (Orbitsville, not Orbitsville Departure).
      found = editions_for(query)
      same = found.select { |e| same_title?(e.title, reading["title"]) }
      exact = same.select { |e| fold(e.title) == fold(reading["title"]) }
      [ exact, same, found ].find(&:any?) || []
    end

    # The catalogued book of that title (TitleWords' fold, a subtitle and
    # leading article aside) by an author of that surname.
    def self.catalogued_work(title, author)
      core = fold(title)
      surname = author.to_s.split(/,| and | & /).first.to_s.split.last.to_s.downcase
      return nil if core.blank? || surname.blank?

      Work.includes(:contributors, :provider_editions).where("works.title ILIKE ?", "%#{Work.sanitize_sql_like(core.split.first)}%")
          .find { |w| fold(w.title) == core && w.contributors.any? { |c| I18n.transliterate(c.name).downcase.split.last == I18n.transliterate(surname) } }
    end

    def self.fold(title) = TitleWords.fold(title.to_s.split(/[:(]/).first.to_s).sub(/\A(the|a|an) /, "")

    def fold(title) = self.class.fold(title)

    private

    def editions_for(query)
      AddBook::Search.run(query).first(SEARCH_RESULTS)
                     .flat_map { |r| AddBook::EditionSource.for_found(r.to_payload) }
                     .reject { |e| e.binding.to_s.match?(/ebook|audio|digital/i) }
                     .uniq { |e| [ e.provider, e.id ] }
    end

    # One title holds the other's words (TitleWords' fold), leading article
    # aside: "The Jewels of Aptor" and "Jewels of Aptor"; a subtitle either
    # side is fine.
    def same_title?(theirs, ours)
      a, b = [ theirs, ours ].map { |t| fold(t) }
      a.present? && b.present? && (a == b || a.start_with?("#{b} ") || b.start_with?("#{a} "))
    end

    def score(edition, reading, front)
      s = 0.0
      s += 3 if same_publisher?(edition.publisher, reading["publisher"])
      year = edition.publish_date.to_s[/\A\d{4}/]&.to_i
      s += 2 if year && reading["year"] && year == reading["year"].to_i
      s += 1 if BINDINGS[reading["format"]] && edition.binding.to_s.downcase == BINDINGS[reading["format"]]
      s += 1 if edition.provider == "isfdb" # the printing ISFDB knows, details and cover artist included
      if front && edition.cover_url.present? && (cover = cover(edition.cover_url)) && (r = @compare.compare(front, cover))
        s += CoverMatch.same?(r.ratio, r.inliers) ? 4 + r.ratio.to_f : r.ratio.to_f
      end
      s
    rescue StandardError => e
      Rails.logger.warn("selling identify: cover compare for #{edition.provider} #{edition.id} — #{e.class}: #{e.message}")
      s
    end

    def apply!(item, chosen, scored)
      item.update!(
        provider: chosen.provider, provider_id: chosen.id.to_s, provider_work_id: chosen.work_id&.to_s,
        title: chosen.title.presence || item.reading["title"], author: author(chosen, item.reading),
        publisher: chosen.publisher, publish_date: chosen.publish_date, binding: chosen.binding,
        page_count: chosen.page_count, isbn13: chosen.isbn, printing_cover_url: chosen.cover_url,
        cover_artist: chosen.cover_artist, work: @work || work_for(chosen) || item.work,
        candidates: scored.first(CANDIDATES).map { |e, s| e.to_h.merge(score: s.round(2)) }
      )
    end

    def author(edition, reading)
      names = Array(edition.try(:author_names)).compact
      names.any? ? names.join(" & ") : reading["author"]
    end

    def work_for(edition)
      if edition.provider == "isfdb" && edition.work_id
        Work.joins(:work_identifiers).find_by(work_identifiers: { id_type: "isfdb_title", value: edition.work_id.to_s })
      end || (edition.isbn && Edition.joins(:edition_identifiers).find_by(edition_identifiers: { id_type: "isbn13", value: edition.isbn })&.works&.first)
    end

    def front_photo(item)
      photo = item.photos.min_by(&:id) or return
      photo.blob.open do |file|
        ImageProcessing::Vips.source(file).resize_to_limit(800, 800).convert("jpeg").call.read
      end
    rescue StandardError
      nil
    end

    def cover(url)
      @covers ||= {}
      @covers.fetch(url) { @covers[url] = HasCoverImage.fetch_image(url)&.dig(:io)&.read }
    end

    # Any of the printing's publishers ("Panther / Granada"), and an
    # imprint counts as its publisher ("Bantam Spectra" is Bantam, "Roc UK"
    # Roc): The Fall of the Towers' 1986 Bantam Spectra printing lost to
    # 1982's "Bantam Books" without it, Mark's past sales, 2026-12-15.
    def same_publisher?(theirs, ours)
      o = publisher_core(ours)
      return false if o.blank?

      theirs.to_s.split(" / ").map { |p| publisher_core(p) }.any? { |t| t.present? && (t == o || t.start_with?("#{o} ") || o.start_with?("#{t} ")) }
    end

    def publisher_core(name)
      (I18n.transliterate(name.to_s).downcase.gsub(/[^a-z0-9]+/, " ").split - GENERIC).join(" ")
    end
  end
end
