require "test_helper"

module AddBook
  class SearchTest < ActiveSupport::TestCase
    FakeProvider = Struct.new(:name, :works, :isbn_works) do
      def capabilities = %i[search_works]
      def search_works(title:, author: nil) = works
      def works_for_isbn(_isbn) = isbn_works
    end

    def work(provider, id, title, authors, **attrs) = Providers::Work.new(provider:, id:, title:, authors:, **attrs)

    test "one result per book across providers; a stored provider id marks it as catalogued" do
      catalogued = Work.create!(title: "Crossfire", literary_form: "novel")
      catalogued.work_identifiers.create!(id_type: "openlibrary_work", value: "OL1W")
      isfdb = FakeProvider.new("isfdb", [ work("isfdb", "1911", "Crossfire", [ "Nancy Kress" ], first_year: 2003),
                                          work("isfdb", "77", "Crossfire Trail", [ "Louis L'Amour" ]) ])
      ol = FakeProvider.new("openlibrary", [ work("openlibrary", "OL1W", "Crossfire", [ "Nancy Kress" ], cover_url: "https://c/1.jpg") ])

      results = Search.new(providers: [ isfdb, ol ]).run("crossfire kress")

      assert_equal 2, results.size
      kress = results.find { |r| r.title == "Crossfire" }
      assert_equal %w[isfdb openlibrary], kress.providers
      assert_equal [ 2003, "https://c/1.jpg" ], [ kress.first_year, kress.cover_url ]
      assert_equal catalogued, kress.work
      assert_nil results.find { |r| r.title == "Crossfire Trail" }.work
    end

    test "a book already catalogued without provider ids is found by title and author" do
      work = Work.create!(title: "The Birthgrave", literary_form: "novel")
      work.work_contributors.create!(contributor: Contributor.create!(name: "Tanith Lee"), role: "author")
      provider = FakeProvider.new("isfdb", [ work("isfdb", "5", "The Birthgrave", [ "Tanith Lee" ]) ])

      assert_equal work, Search.new(providers: [ provider ]).run("birthgrave").sole.work
    end

    test "a book whose title starts with a word folding changes is found too" do
      author = Contributor.create!(name: "Philip K. Dick")
      found = [ "Vulcan's Hammer", "Six Wakes", "S.F. Stories", "Élan" ].map do |title|
        book = Work.create!(title:, literary_form: "novel")
        book.work_contributors.create!(contributor: author, role: "author")
        provider = FakeProvider.new("openlibrary", [ work("openlibrary", "OL#{book.id}W", title, [ "Philip K. Dick" ]) ])
        Search.new(providers: [ provider ]).run(title).sole.work
      end

      assert_equal [ "Vulcan's Hammer", "Six Wakes", "S.F. Stories", "Élan" ], found.map { |w| w&.title }
    end

    test "volumes of a series named before the colon are books of their own, not one Mark has" do
      wolf = Work.create!(title: "Luna: Wolf Moon", literary_form: "novel")
      wolf.work_identifiers.create!(id_type: "isfdb_title", value: "2132311")
      wolf.work_contributors.create!(contributor: Contributor.create!(name: "Ian McDonald"), role: "author")
      isfdb = FakeProvider.new("isfdb", [ work("isfdb", "1888988", "Luna: New Moon", [ "Ian McDonald" ]), work("isfdb", "2132311", "Luna: Wolf Moon", [ "Ian McDonald" ]) ])
      ol = FakeProvider.new("openlibrary", [ work("openlibrary", "OL1W", "Luna", [ "Ian McDonald" ]), work("openlibrary", "OL2W", "Luna: Wolf Moon", [ "Ian McDonald" ]) ])

      results = Search.new(providers: [ isfdb, ol ]).run("luna").to_h { |r| [ r.title, [ r.provider_works.map(&:id), r.work ] ] }

      assert_equal [ [ "1888988" ], nil ], results["Luna: New Moon"]
      assert_equal [ %w[2132311 OL2W], wolf ], results["Luna: Wolf Moon"]
      assert_equal [ "OL1W" ], results["Luna"].first
    end

    test "another provider's link to a book ISFDB says is a different one doesn't make it that book" do
      rings = Work.create!(title: "The Lord of the Rings", literary_form: "omnibus")
      rings.work_identifiers.create!(id_type: "isfdb_title", value: "1")
      rings.work_identifiers.create!(id_type: "openlibrary_work", value: "OL27479W")
      isfdb = FakeProvider.new("isfdb", [ work("isfdb", "1609", "The Two Towers", [ "J. R. R. Tolkien" ]) ])
      ol = FakeProvider.new("openlibrary", [ work("openlibrary", "OL27479W", "The Two Towers", [ "J. R. R. Tolkien" ]) ])

      assert_nil Search.new(providers: [ isfdb, ol ]).run("two towers").sole.work
      assert_equal rings, Search.new(providers: [ ol ]).run("two towers").sole.work # nothing else to go on
    end

    test "a subtitle only some records give doesn't split a book" do
      isfdb = FakeProvider.new("isfdb", [ work("isfdb", "2", "The Dispossessed: An Ambiguous Utopia", [ "Ursula K. Le Guin" ]) ])
      ol = FakeProvider.new("openlibrary", [ work("openlibrary", "OL1W", "The Dispossessed", [ "Ursula K. Le Guin" ]) ])

      assert_equal %w[isfdb openlibrary], Search.new(providers: [ isfdb, ol ]).run("dispossessed").sole.providers
    end

    test "ranked by how well title and author match; foreign-only ISFDB titles left out" do
      english = Providers::Edition.new(provider: "isfdb", id: "1", language: "eng")
      hungarian = Providers::Edition.new(provider: "isfdb", id: "2", language: "hun")
      provider = FakeProvider.new("isfdb", [
        work("isfdb", "9", "Steven Spielberg's Amazing Stories", [ "Steven Spielberg" ], editions: [ english ]),
        work("isfdb", "8", "Hackers", [ "Steven Levy" ], editions: [ english ]),
        work("isfdb", "7", "Hackers", [ "Steven Levy" ], editions: [ hungarian ]) # its translation: dropped
      ])

      results = Search.new(providers: [ provider ]).run("hackers steven levy")

      assert_equal [ "Hackers", "Steven Spielberg's Amazing Stories" ], results.map(&:title)
      assert_equal [ "8" ], results.first.provider_works.map(&:id)
    end

    test "a possessive typed without its apostrophe still finds the book" do
      apostrophe_only = Class.new do
        def name = "isfdb"
        def capabilities = %i[search_works]
        def search_works(title:, author: nil)
          return [] unless title.include?("year's")

          [ Providers::Work.new(provider: "isfdb", id: "36241", title: "The Year's Best Science Fiction No. 1", authors: [ "Harry Harrison", "Brian W. Aldiss" ]) ]
        end
      end.new

      results = Search.new(providers: [ apostrophe_only ]).run("harrison years best science fiction")

      assert_equal [ "The Year's Best Science Fiction No. 1" ], results.map(&:title)
      assert_equal "Year's Best Stars", Search.apostrophised("Years Best Stars").sub("Star's", "Stars")
      assert_nil Search.apostrophised("The Boss")
    end

    test "a number as digits, words or Roman numerals finds and ranks the same book" do
      words_only = Class.new do
        def name = "isfdb"
        def capabilities = %i[search_works]
        def search_works(title:, author: nil)
          return [] unless title.include?("two")

          [ Providers::Work.new(provider: "isfdb", id: "1", title: "Best SF Two", authors: [ "Edmund Crispin" ]),
            Providers::Work.new(provider: "isfdb", id: "2", title: "Best SF Three", authors: [ "Edmund Crispin" ]) ]
        end
      end.new

      results = Search.new(providers: [ words_only ]).run("best sf 2")

      assert_equal "Best SF Two", results.first.title
      assert_equal [ "best sf 2", "best sf two" ], Search.variants("best sf 2")
      assert_equal "Dangerous Visions 2", Search.numbers_as("Dangerous Visions II", :digits)
      assert_nil Search.numbers_as("I, Robot", :digits)
    end

    # A provider that can list an author's newest too.
    class NewestProvider < FakeProvider
      attr_accessor :newest, :asked
      def capabilities = %i[search_works newest_by]
      def newest_by(author) = (self.asked = author; newest)
    end

    def dated(id, title, date, first_year: nil, author: "Ann Leckie")
      work("googlebooks", id, title, [ author ], first_year:, editions: [ Providers::Edition.new(provider: "googlebooks", id:, publish_date: date) ])
    end

    test "an author's name: what they have coming is asked for, and comes first, soonest first; a reissue doesn't" do
      soon, later = [ 2.months, 8.months ].map { |t| t.from_now.to_date.iso8601 }
      isfdb = FakeProvider.new("isfdb", [ work("isfdb", "1", "Ancillary Justice", [ "Ann Leckie" ], first_year: 2013), work("isfdb", "2", "Provenance", [ "Ann Leckie" ], first_year: 2017),
                                          work("isfdb", "3", "Reading Ann Leckie", [ "A Critic" ]) ])
      google = NewestProvider.new("googlebooks", [ dated("a", "Little Truths", later) ])
      google.newest = [ dated("a", "Little Truths", later), dated("b", "By a Whisker", soon), dated("c", "Provenance", soon) ]

      results = Search.new(providers: [ isfdb, google ]).run("leckie")

      assert_equal "Ann Leckie", google.asked
      assert_equal [ "By a Whisker", "Little Truths", "Provenance", "Ancillary Justice", "Reading Ann Leckie" ], results.map(&:title)
      assert_equal [ soon, later, nil, nil, nil ], results.map(&:out_on)
      assert_equal 1, results.second.provider_works.size
    end

    test "a surname that's more a title: the title's search" do
      google = NewestProvider.new("googlebooks", [ dated("a", "Grass", "1989", author: "Sheri S. Tepper"), dated("b", "Leaves of Grass", "1855", author: "Walt Whitman"),
                                                   dated("c", "The Tin Drum", "1959", author: "Günter Grass") ])

      assert_equal [ "Grass", "Leaves of Grass", "The Tin Drum" ], Search.new(providers: [ google ]).run("grass").map(&:title)
      assert_nil google.asked
    end

    test "a title: no author's newest is asked for, and the title itself comes before one holding its words" do
      google = NewestProvider.new("googlebooks", [ dated("a", "Big Little Truths", "2019", author: "Jo Bloggs"), dated("b", "Little Truths", 8.months.from_now.to_date.iso8601) ])

      assert_equal [ "Little Truths", "Big Little Truths" ], Search.new(providers: [ google ]).run("little truths").map(&:title)
      assert_nil google.asked
    end

    test "an ISBN is looked up rather than searched" do
      provider = FakeProvider.new("isfdb", [], [ work("isfdb", "1911", "Crossfire", [ "Nancy Kress" ]) ])

      assert_equal [ "Crossfire" ], Search.new(providers: [ provider ]).run("978-0-7653-0467-4").map(&:title)
    end

    test "the payload carries a few ISBNs per provider work, or the printings when there are none" do
      ed = Providers::Edition.new(provider: "isfdb", id: "9", isbn13: "9780765304674")
      bare = Providers::Edition.new(provider: "isfdb", id: "10", publisher: "Gnome Press")
      result = Search::Result.new(title: "T", authors: [], provider_works: [ work("isfdb", "1", "T", [], editions: [ ed ]),
                                                                            work("isfdb", "2", "T", [], editions: [ bare ]) ])

      payload = result.to_payload["provider_works"]

      assert_equal [ [ "9780765304674" ], [] ], payload.map { |pw| pw["isbns"] }
      assert_equal [ 0, 1 ], payload.map { |pw| pw["editions"].size }
    end
  end
end
