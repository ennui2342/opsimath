require "test_helper"

class ForthcomingBooksTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 31)

  # Lists an author's newest, by name; an exception is raised.
  Newest = Struct.new(:books, :asked) do
    def name = "googlebooks"
    def capabilities = %i[newest_by]
    def newest_by(author) = ((self.asked ||= []) << author; books.fetch(author, []).then { |b| b.is_a?(Exception) ? raise(b) : b })
  end

  # What's known of a title.
  Knowing = Struct.new(:works) do
    def name = "isfdb"
    def capabilities = %i[search_works]
    def search_works(title:, author: nil) = works.is_a?(Exception) ? raise(works) : works
  end

  setup { @reed = author("Robert Reed") }

  # One whose night it is.
  def author(name, night: 0, **attrs)
    id = Contributor.maximum(:id).to_i + 1
    id += 1 until id % 7 == (TODAY.jd + night) % 7
    Contributor.create!(id:, name:, **attrs).tap do |c|
      WorkContributor.create!(work: Work.create!(title: "A book by #{name}", literary_form: "novel"), contributor: c, role: "author")
    end
  end

  def book(title, date, by: "Robert Reed", first_year: nil, language: "en")
    Providers::Work.new(provider: "googlebooks", id: title, title:, authors: [ by ], first_year:, languages: [ language ],
                        editions: [ Providers::Edition.new(provider: "googlebooks", id: title, publish_date: date) ])
  end

  def run_with(newest, knowing: [], today: TODAY)
    @provider = newest.is_a?(Newest) ? newest : Newest.new({ "Robert Reed" => newest })
    ForthcomingBooks.run(today:, providers: [ @provider ], knowing: [ Knowing.new(knowing) ])
  end

  def titles = CatalogueEvent.where(kind: NewReleases::KIND).order(:id).map { |e| e.details["title"] }

  test "a book not out yet is announced once, soonest first, linked to where it can be wanted" do
    books = [ book("Iron Tide", "2027-07-13"), book("Glass Sea", "2027-02") ]

    assert_equal 2, run_with(books)
    assert_equal 0, run_with(books)
    assert_equal [ "Glass Sea", "Iron Tide" ], titles
    assert_match %r{\A\[Iron Tide\]\(.*/add\?q=Iron\+Tide\+Robert\+Reed\) by Robert Reed — out 13 Jul 2027 · Google Books\z}, CatalogueEvent.last.summary
  end

  test "not news: out already, someone else's, another language, a reissue, one in the catalogue" do
    WorkContributor.create!(work: Work.create!(title: "Sister Alice", literary_form: "novel"), contributor: @reed, role: "author")
    run_with([ book("Out", "2026-11-01"), book("Freeze Point", "2027-06-08", by: "Bruce Robert Reed Coffin"), book("Acier", "2027-05-01", language: "fr"),
               book("Marrow: A Novel", "2027-05-01"), book("Sister Alice", "2027-05-01"), book("New One", "2027-05-01") ],
             knowing: [ Providers::Work.new(provider: "isfdb", id: "1", title: "Marrow", authors: [ "Robert Reed" ], first_year: 2000) ])

    assert_equal [ "New One" ], titles
  end

  test "a middle name the author hasn't is someone else's, when the same answer has books by exactly the author's name" do
    king, hamilton = author("Stephen King"), author("Peter F. Hamilton")
    agribusiness = book("Agribusiness and Entrepreneurship", "2027-01-08", by: "Stephen a King")
    never_flinch = book("Never Flinch", "2025-05-27", by: "Stephen King")
    news = ->(who, *works) { ForthcomingBooks.new(today: TODAY, providers: [], knowing: [ Knowing.new([]) ]).news(who, works).map(&:title) }

    assert_empty news.(king, agribusiness, never_flinch)
    assert_equal [ "A New One" ], news.(author("Ursula Le Guin"), book("A New One", "2027-05-01", by: "Ursula K. Le Guin"))
    assert_equal [ "Hesperus" ], news.(hamilton, book("Hesperus", "2027-06-01", by: "Peter Hamilton"), book("Exodus", "2024-09-17", by: "Peter F. Hamilton"))
  end

  test "whether it's a reissue unknown, as a provider didn't answer: left for next week" do
    assert_equal 0, run_with([ book("Iron Tide", "2027-07-13") ], knowing: Timeout::Error.new)
    assert_equal 1, run_with([ book("Iron Tide", "2027-07-13") ])
  end

  test "ISFDB listing it later doesn't announce it again" do
    run_with([ book("Iron Tide", "2027-07-13") ])
    @reed.update!(external_ids: { "isfdb" => "55" })
    row = { "_isfdb_title_id" => 9, "title" => "The Iron Tide", "type" => "NOVEL", "date" => "2027-07-13", "language" => "eng", "variant_of" => nil,
            "matched_author_ids" => [ 55 ], "authors" => [ { "id" => 55, "name" => "Robert Reed", "died_date" => nil } ] }
    client = Struct.new(:rows) { def releases(**) = rows }.new([ row ])

    assert_equal 0, NewReleases.run(client:, today: TODAY)
    assert_equal 1, NewReleases.run(client: client.class.new([ row.merge("_isfdb_title_id" => 10, "title" => "Another") ]), today: TODAY)
  end

  test "every living author is asked once a week, the long dead never" do
    author("Tomorrow's", night: 1)
    author("Philip K. Dick", died_date: "1982-03-02")
    asked = 7.times.map { |i| run_with([], today: TODAY + i); @provider.asked.to_a }

    assert_equal [ [ "Robert Reed" ], [ "Tomorrow's" ] ], asked.first(2)
    assert_equal ForthcomingBooks.new.authors.map(&:name).sort, asked.flatten.sort
    assert_not_includes asked.flatten, "Philip K. Dick"
  end

  test "one author failing doesn't stop the rest; every one failing, or no allowance at all, is an error" do
    author("Ann Leckie")
    assert_equal 1, run_with(Newest.new({ "Robert Reed" => Timeout::Error.new, "Ann Leckie" => [ book("Little Truths", "2027-09-14", by: "ANN. LECKIE") ] }))

    names = 10.times.map { |i| author("Author #{('a'.ord + i).chr * 3}").name }
    failing = [ "Robert Reed", "Ann Leckie", *names ].index_with { Timeout::Error.new }
    assert_raises(Timeout::Error) { run_with(Newest.new(failing)) }
    assert_raises(Providers::AllowanceSpent) { run_with(Newest.new({ "Robert Reed" => Providers::AllowanceSpent.new("spent") })) }
  end
end
