require "digest"

module Providers
  # Google Books (GoogleBooks::Client; docs/CATALOG.md, "Google Books"):
  # knows books before they're out, which ISFDB and Open Library mostly
  # don't. Ranked third.
  #
  # It lists volumes, with nothing to say which are the same book, so they're
  # grouped here by title and author, strictly: a numbered volume is its own
  # book ("Year's Best Science Fiction", by its subtitle's "21st Annual
  # Collection"), or the shop app would say Mark has one he doesn't. A
  # work's id is its title and author, which is also how it's asked for again.
  class GoogleBooks
    WORK_ID_TYPE = "googlebooks_work".freeze
    COVER_HOST = "books.google.com".freeze
    COVER_URL = "https://#{COVER_HOST}/books/content?id=%s&printsec=frontcover&img=1&zoom=1".freeze
    ISBN_ATTEMPTS = 3 # each is a request
    # What it sends, as a success, for a cover it hasn't got: the size of a
    # full cover, and of a small one (2026-12-30).
    NO_COVER = %w[d42f3acc24f36b7e8a3337460d9545e3a22df51a cc7313f0f2ac7aa7bc990e3b8bbc9fddd0a19f70].freeze
    WORDED = /\A(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|\w+teenth|twent\w+|thirt\w+|fort\w+|one|two|three|four|five|six|seven|eight|nine|ten)\z/

    # A subtitle saying it's something made from the book, not the book:
    # "A Musical Based on the Novel by Ray Bradbury", "Study guide".
    MADE_FROM = /\A(an? )?((one|two|three)-act |full-length |stage )?(play|musical)\b|\b(study guide|teacher'?s guide|curriculum unit|lesson plans?|screenplay|graphic novel|(stage|comic|graphic) adaptation)\b/i

    # Without a key, opsimath has the providers it had.
    def self.configured? = ::GoogleBooks::Client.key.present?

    def initialize(client: ::GoogleBooks::Client.new)
      @client = client
    end

    def name = "googlebooks"

    def capabilities = %i[known_editions search_works loose_isbns newest_by]

    # The volumes with the book's own ISBNs, and those of its title and
    # author. An ISBN alone doesn't say which book it is here: a volume of He
    # Who Shapes / The Infinity Box is called The Infinity Box, and would
    # bring every edition of that. So it gives no work id, and the caller
    # finds that by title (KnownEditionsRefresh#fetch).
    def known_editions(isbns:, work_ids: [])
      own = isbns.first(ISBN_ATTEMPTS).flat_map { |isbn| with_isbn(isbn) }
      named = work_ids.flat_map { |id| of_work(id) }
      KnownEditions.new(work_ids:, editions: (own + named).uniq { |v| v["id"] }.map { |v| edition(v) })
    end

    # Title and author, or the words typed in the add-a-book box.
    def search_works(title:, author: nil, complete: false)
      works(@client.search(author ? fielded(title, author) : title))
    end

    # An author's latest works, forthcoming first. Not quoted, and in this
    # order: by relevance it left out Merlin's Way and three of Adrian
    # Tchaikovsky's four for 2027 (2026-12-31).
    def newest_by(author)
      surname = WorkMatcher.surname(author)
      works(@client.search("inauthor:#{author.delete('"')}", order: "newest")).select { |w| w.authors.any? { |a| WorkMatcher.surname(a) == surname } }
    end

    def works_for_isbn(isbn) = works(with_isbn(isbn))

    # The addresses to try for one of its covers, the full-size one
    # first. About half have it, and it isn't always the same picture.
    def self.cover_urls(url)
      url.start_with?("https://#{COVER_HOST}/") ? [ url.sub("zoom=1", "zoom=0"), url ].uniq : [ url ]
    end

    def self.no_cover?(bytes) = NO_COVER.include?(Digest::SHA1.hexdigest(bytes))

    private

    # Google also answers an ISBN with near misses.
    def with_isbn(isbn)
      thirteen = isbn.to_s.length == 10 ? Isbn.to_13(isbn) : isbn.to_s
      @client.search("isbn:#{isbn}").select { |v| volume_isbn(v) == thirteen }
    end

    def of_work(id)
      title, author = id.split("|", 2)
      @client.search(fielded(title, author)).select { |v| work_key(v) == key(title, author) }
    end

    # intitle's words in quotes, the author's not: quoted, it misses books.
    def fielded(title, author) = %(intitle:"#{title.delete('"')}" inauthor:#{WorkMatcher.surname(author)})

    def works(volumes)
      volumes.reject { |v| title_of(v).blank? || authors(v).empty? || Providers.placeholder?(title_of(v), authors(v)) }.group_by { |v| work_key(v) }.values.map do |group|
        first = group.first
        Work.new(provider: name, id: work_id(first), title: full_title(first), authors: authors(first),
                 first_year: group.filter_map { |v| date(v).to_s[/\A\d{4}/]&.to_i }.min,
                 cover_url: group.filter_map { |v| cover_url(v) }.first, edition_count: group.size,
                 editions: group.map { |v| edition(v) }, languages: group.filter_map { |v| v.dig("volumeInfo", "language") }.uniq)
      end
    end

    def work_id(volume) = "#{full_title(volume)}|#{authors(volume).first}"

    def work_key(volume) = key(full_title(volume), authors(volume).first)

    def key(title, author) = [ WorkMatcher.key(title), WorkMatcher.surname(author) ]

    def title_of(volume) = volume.dig("volumeInfo", "title").to_s

    def authors(volume) = Array(volume.dig("volumeInfo", "authors"))

    # Its subtitle only when that says which volume it is, or that it's a play
    # or a study guide (Dandelion Wine has five, 2026-12-31); otherwise it's
    # sales talk ("THE HUGO, NEBULA AND ARTHUR C. CLARKE AWARD WINNER") or "A Novel".
    def full_title(volume)
      subtitle = volume.dig("volumeInfo", "subtitle")
      numbered = subtitle.to_s.downcase.scan(/[a-z0-9]+/).any? { |w| w.match?(/\d/) || w.match?(WORDED) }
      [ title_of(volume).sub(/:\s*an? novel\z/i, ""), (subtitle if numbered || subtitle.to_s.tr("’", "'").match?(MADE_FROM)) ].compact.join(": ")
    end

    def volume_isbn(volume) = identifier(volume, "ISBN_13") || identifier(volume, "ISBN_10")&.then { |i| Isbn.to_13(i) }

    def identifier(volume, type)
      Array(volume.dig("volumeInfo", "industryIdentifiers")).find { |i| i["type"] == type }&.fetch("identifier", nil).presence
    end

    def date(volume) = volume.dig("volumeInfo", "publishedDate").to_s[/\A\d{4}(-\d{2}(-\d{2})?)?\z/]

    def cover_url(volume) = (format(COVER_URL, volume["id"]) if volume.dig("volumeInfo", "imageLinks"))

    LANGUAGES = { "en" => "eng" }.freeze

    # Its format isn't said, beyond being an ebook.
    def edition(volume)
      info = volume["volumeInfo"]
      Edition.new(
        provider: name, id: volume["id"], work_id: work_id(volume), title: full_title(volume),
        isbn13: identifier(volume, "ISBN_13"), isbn10: identifier(volume, "ISBN_10"), publisher: info["publisher"].presence,
        binding: ("ebook" if volume.dig("saleInfo", "isEbook")), publish_date: date(volume),
        language: LANGUAGES.fetch(info["language"], info["language"]).presence,
        page_count: info["pageCount"].to_i.positive? ? info["pageCount"] : nil,
        cover_url: cover_url(volume), author_names: authors(volume)
      )
    end
  end
end
