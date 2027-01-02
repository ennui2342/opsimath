module AddBook
  # Step 0 of adding a book (docs/CATALOG.md, "The two-step model"): find
  # the work. Every provider is searched at once (Providers.search_works);
  # their works are grouped into one result per book — same short title
  # and author surname — carrying every provider's record, nothing merged.
  # A result already in the catalogue says so: by a stored provider work
  # id first (WorkIdentifier), else by title and author.
  #
  # An ISBN typed into the box is looked up instead, in every provider
  # that knows ISBNs, and its work found from there.
  #
  # Ranked by how well the title and author match what was typed — the
  # providers' own matching is loose (isfdb-adapter matches any title or
  # author word: "hackers steven levy" brings back Steven Spielberg) — and
  # cut to the best MAX_RESULTS. ISFDB title records whose known editions
  # are all in other languages (a novel's translations are separate
  # titles there) are left out.
  class Search
    Result = Struct.new(:title, :authors, :first_year, :cover_url, :provider_works, :work, keyword_init: true) do
      def providers = provider_works.map(&:provider).uniq

      # The day it's out, when that's to come.
      def out_on
        ReleaseDate.ahead(provider_works.flat_map { |w| Array(w.editions).map(&:publish_date) }, first_year: [ first_year, work&.original_publication_year ].compact.min)
      end

      def edition_count = provider_works.sum { |w| w.edition_count.to_i }

      # What the next request needs, compactly (it travels signed): each
      # provider work with a few of its ISBNs — enough to fetch its full
      # edition list — or, for an ISFDB title with no ISBN'd printing,
      # those printings themselves (they can't be looked up again).
      def to_payload
        {
          "title" => title, "authors" => authors, "first_year" => first_year, "cover_url" => cover_url,
          "provider_works" => provider_works.map do |w|
            isbns = Array(w.editions).filter_map(&:isbn).uniq.first(5)
            { "provider" => w.provider, "id" => w.id, "isbns" => isbns,
              "editions" => (isbns.empty? ? Array(w.editions).first(30).map(&:to_h) : []) }
          end
        }
      end
    end

    WORK_ID_TYPES = Providers.work_id_types.freeze
    MAX_RESULTS = 15

    def self.run(query, **) = new(**).run(query)

    # Providers that failed or didn't answer in time, by name.
    def missed = @missed.uniq

    # The magazine an ISBN turned out to be an issue of, by name: ISFDB says
    # so for the few that have ISBNs (Shoreline of Infinity), and the other
    # providers would offer it as a book.
    attr_reader :magazine

    def initialize(providers: Providers.with(:search_works))
      @providers = providers
      @missed = []
    end

    def run(query)
      query = query.to_s.strip
      return [] if query.length < 2

      if (upc = UpcLookup.parse(query))
        return group(upc_isbns(*upc).flat_map { |i| isbn_works(i) }.reject { |w| foreign_only?(w) })
      end

      isbn = Isbn.normalize(query)
      return [] if isbn && (@magazine = magazine_of(isbn))

      works = isbn ? isbn_works(isbn) : search(query)
      @author = author_typed(works, query) unless isbn
      works = (works + Providers.newest_by(@author, providers: @providers, missed: @missed)).uniq { |w| [ w.provider, w.id ] } if @author
      results = group(works.reject { |w| foreign_only?(w) })
      isbn ? results : rank(results, query).first(MAX_RESULTS)
    end

    private

    # The words as typed, and the forms ISFDB's word search would otherwise
    # miss: a possessive typed without its apostrophe ("years" for
    # "year's" — "Harrison years best" never found The Year's Best Science
    # Fiction No. 1), and a number as digits or words ("best 2" / "best
    # two" — anthologies vary, Mark, 2026-11-15).
    #
    # The other forms only when the words as typed find no title that holds
    # them all — each search costs seconds (Machines & Men took four, and
    # "Machine's" was no help).
    def search(query)
      works = Providers.search_works(title: query, providers: @providers, missed: @missed)
      return works if works.any? { |w| self.class.title_holds?(w.title, query) }

      (works + self.class.variants(query).drop(1).flat_map { |q| Providers.search_works(title: q, providers: @providers, missed: @missed) })
        .uniq { |w| [ w.provider, w.id ] }
    end

    # The author, when it's an author's name that was typed: more of the works
    # found are by someone of that name than have it in the title ("grass"
    # finds Tepper's book, not Günter Grass's). As the results give it, the
    # one most of them do ("leckie" is Ann Leckie).
    def author_typed(works, query)
      words = fold(query).split
      held, others = works.partition { |w| (words - fold(w.title).split).empty? }
      names = others.filter_map { |w| Array(w.authors).find { |a| (words - fold(a).split).empty? } }
      names.group_by { |a| fold(a) }.values.max_by(&:size)&.first if names.size > held.size
    end

    # By the author typed, however each provider writes the name ("Ursula Le
    # Guin", "Ursula K. Le Guin").
    def theirs?(result)
      result.authors.any? { |a| WorkMatcher.surname(a) == WorkMatcher.surname(@author) && fold(a)[0] == fold(@author)[0] }
    end

    # Every word typed (bar an author's) is in the title — a word typed
    # that isn't, an author's name say, doesn't count against it.
    def self.title_holds?(title, query)
      held = " #{TitleWords.fold(title)} "
      words = TitleWords.fold(query).split
      words.count { |w| held.include?(" #{w} ") } >= [ words.size - 2, 1 ].max
    end

    def self.variants(query)
      base = [ query, apostrophised(query) ].compact.uniq
      (base + base.flat_map { |q| [ numbers_as(q, :words), numbers_as(q, :digits) ] }).compact.uniq
    end

    # The query with its numbers as words ("2" → "two") or as digits
    # ("two", "II" → "2"); nil when there are none to change.
    def self.numbers_as(query, form)
      alt = query.gsub(/[[:alnum:]]+/) do |word|
        down = word.downcase
        if form == :words && word.match?(/\A\d+\z/) && word.to_i <= 20 then TitleWords::NUMBER_WORDS[word.to_i]
        elsif form == :digits && !word.match?(/\A\d+\z/) && (n = TitleWords.number(down)) then n.to_s
        else word
        end
      end
      alt == query ? nil : alt
    end

    def self.apostrophised(query)
      alt = query.gsub(/\b([A-Za-z]{3,}[^s'’])s\b/) { "#{Regexp.last_match(1)}'s" }
      alt == query ? nil : alt
    end

    # A US mass-market's UPC + add-on: its candidate ISBNs (UpcLookup).
    def upc_isbns(upc, add_on)
      UpcLookup.call(upc:, add_on:).isbns.first(MAX_RESULTS)
    rescue StandardError => e
      Rails.logger.warn("add book: UPC #{upc} #{add_on} — #{e.class}: #{e.message}")
      []
    end

    def magazine_of(isbn)
      @providers.find { |p| p.respond_to?(:magazine_for_isbn) }&.magazine_for_isbn(isbn)
    rescue StandardError => e
      Rails.logger.warn("add book: whether #{isbn} is a magazine — #{e.class}: #{e.message}") # isbn_works says it's missed
      nil
    end

    def isbn_works(isbn)
      @providers.flat_map do |provider|
        provider.respond_to?(:works_for_isbn) ? provider.works_for_isbn(isbn) : []
      rescue StandardError => e
        Rails.logger.warn("add book: #{provider.name} ISBN #{isbn} — #{e.class}: #{e.message}")
        @missed << provider.name
        []
      end
    end

    ENGLISH = AddBook::EditionCards::ENGLISH

    def foreign_only?(work)
      eds = Array(work.editions)
      work.provider == "isfdb" && eds.any? && eds.none? { |e| ENGLISH.include?(e.language.to_s.downcase) }
    end

    # An author's name typed: their books before those about them, and first
    # the ones not out yet, soonest first (Mark, 2026-12-30). Otherwise title
    # words found count double, author words once, and a title that is just
    # the words typed comes before one that holds them (Little Truths, Big
    # Little Truths). Then a book more providers know; the order they gave.
    def rank(results, query)
      words = fold(query).split
      results.each_with_index.sort_by do |r, i|
        title = " #{fold(r.title)} "
        authors = " #{fold(r.authors.join(' '))} "
        score = words.sum { |w| (title.include?(" #{w} ") ? 2 : 0) + (authors.include?(" #{w} ") ? 1 : 0) }
        exact = (fold(short(r.title)).split - words).empty?
        theirs = @author && theirs?(r)
        [ theirs ? 0 : 1, theirs ? 0 : -score, (r.out_on if theirs) || "9999", exact && !theirs ? 0 : 1, -r.providers.size, i ]
      end.map(&:first)
    end

    # One result per book: the same title up to the colon, by the same author
    # — but not two volumes of a series named before it, each with something
    # different after ("Luna: New Moon", "Luna: Wolf Moon" and "Luna: Moon
    # Rising" were one result until 2027-01-02, so adding one could put it on
    # another Mark has). A record with nothing after the colon is the one
    # volume's, when there's only one; else it's shown apart, as it can't say.
    def group(works)
      works.group_by { |w| [ WorkMatcher.key(short(w.title)), surname(w) ] }.flat_map { |_, alike| volumes(alike) }.map do |group|
        Result.new(
          title: group.first.title, authors: group.flat_map { |w| Array(w.authors) }.uniq { |a| fold(a) }.first(3),
          first_year: group.filter_map(&:first_year).min, cover_url: group.filter_map(&:cover_url).first,
          provider_works: group, work: catalogue_work(group)
        )
      end
    end

    def volumes(alike)
      by_volume = alike.group_by { |w| WorkMatcher.volume(w.title) }
      by_volume.keys.count(&:present?) > 1 ? by_volume.values : [ alike ]
    end

    # By ISFDB's title record, else by title and author, else by another
    # provider's id — but not where ISFDB says they're different books: Open
    # Library files The Lord of the Rings under The Two Towers, so that was
    # "in your catalogue" for having the other.
    def catalogue_work(group)
      on_isfdb, others = group.partition { |w| w.provider == "isfdb" }
      linked(on_isfdb).first || catalogue.find(group.first.title, surname(group.first)) ||
        linked(others).find { |work| on_isfdb.empty? || work.work_identifiers.none? { |i| i.id_type == "isfdb_title" } }
    end

    def linked(works)
      works.lazy.filter_map { |w| WorkIdentifier.order(:id).find_by(id_type: WORK_ID_TYPES[w.provider], value: w.id)&.work }
    end

    def catalogue = @catalogue ||= CatalogueTitles.new

    def surname(work) = WorkMatcher.surname(Array(work.authors).first)

    def short(title) = title.to_s.split(/[:(]/).first.to_s

    def fold(text) = TitleWords.fold(text)
  end
end
