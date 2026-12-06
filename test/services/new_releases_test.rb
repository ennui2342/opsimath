require "test_helper"

class NewReleasesTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:rows) do
    attr_reader :asked

    def releases(author_ids:, since:)
      @asked = [ author_ids, since ]
      rows
    end
  end

  TODAY = Date.new(2026, 12, 6)

  setup do
    author("Becky Chambers", "55")
    author("Claire North", "202096")
  end

  def author(name, isfdb)
    work = Work.create!(title: "A book by #{name}", literary_form: "novel")
    Contributor.create!(name:, external_ids: { "isfdb" => isfdb }).tap { |c| WorkContributor.create!(work:, contributor: c, role: "author") }
  end

  def row(id, title, type: "NOVEL", date: "2026-11-17", authors: [ [ 55, "Becky Chambers", nil ] ], matched: [ 55 ], **extra)
    { "_isfdb_title_id" => id, "title" => title, "type" => type, "date" => date, "language" => "eng", "variant_of" => nil,
      "matched_author_ids" => matched, "authors" => authors.map { |i, n, d| { "id" => i, "name" => n, "died_date" => d } } }
      .merge(extra.transform_keys(&:to_s))
  end

  def run_with(*rows) = NewReleases.run(client: FakeClient.new(rows), today: TODAY)

  def lines = CatalogueEvent.where(kind: NewReleases::KIND).order(:id).map(&:summary)

  test "a new book by a catalogue author is recorded once, linked to ISFDB, with its date" do
    client = FakeClient.new([ row(3692001, "As You Wake, Break the Shell") ])

    assert_equal 1, NewReleases.run(client:, today: TODAY)
    assert_equal 0, NewReleases.run(client:, today: TODAY) # already announced
    assert_equal [ "[As You Wake, Break the Shell](https://www.isfdb.org/cgi-bin/title.cgi?3692001) by Becky Chambers — 17 Nov 2026" ], lines
    assert_equal TODAY - 30, client.asked.last
    assert_equal %w[202096 55], client.asked.first.sort
  end

  test "a pen name ISFDB credits under the real name shows as the catalogue has it" do
    run_with(row(3667956, "As We Fall Through Time", date: "2026-10-13", authors: [ [ 34221, "Catherine Webb", nil ] ], matched: [ 202096 ]))

    assert_match "by Claire North (as Catherine Webb) — 13 Oct 2026", lines.sole
  end

  test "not news: omnibuses, uncredited, other languages, retitlings, old translations, chapbooks of old stories, long-dead authors" do
    run_with(
      row(1, "The Complete Earthsea", type: "OMNIBUS"),
      row(2, "The Weird Tales Collection", type: "ANTHOLOGY", authors: [ [ 9, "uncredited", nil ] ]),
      row(3, "Kinderen van de strijd", language: "dut"),
      row(4, "A Retitled Old Book", variant_of: 40, variant_of_language: "eng", variant_of_date: "1979"),
      row(5, "Paprika", variant_of: 50, variant_of_language: "jpn", variant_of_date: "1993"),
      row(6, "The Sun People", type: "CHAPBOOK", contents_first_date: "1938-04-00"),
      row(7, "Asteroid 745: Mauritia", authors: [ [ 55, "Donald A. Wollheim", "1990-11-02" ] ])
    )

    assert_empty lines
  end

  test "news: a new English translation of a recent book, a new novella, a book soon after its author's death" do
    run_with(
      row(11, "On the Calculation of Volume V", variant_of: 60, variant_of_language: "dan", variant_of_date: "2023"),
      row(12, "Tomas the Castaway", type: "CHAPBOOK", contents_first_date: "2026-10-14"),
      row(13, "Ever New Earths", type: "NONFICTION", authors: [ [ 55, "James Sallis", "2026-01-27" ] ])
    )

    assert_equal 3, lines.size
    assert_match(/Tomas the Castaway.* · novella\z/, lines.second)
  end

  test "a book already in the catalogue isn't news; a forthcoming one says when" do
    work = Work.create!(title: "Monsters of Ohio", literary_form: "novel")
    work.work_identifiers.create!(id_type: "isfdb_title", value: "21", source: "add_book")

    run_with(row(21, "Monsters of Ohio"), row(22, "A Song of Sugar Sparrows", type: "CHAPBOOK", date: "2027-01-12"),
             row(23, "Lazarus Is Waiting", date: "9999"))

    assert_equal [ "out 12 Jan 2027 · novella", "forthcoming" ], lines.map { |l| l.split(" — ").last }
  end

  test "an adapter without /releases: nothing, no error" do
    assert_equal 0, NewReleases.run(client: FakeClient.new(nil), today: TODAY)
  end

  test "the morning digest puts new books first, in date order" do
    run_with(row(32, "Later", date: "2026-11-24"), row(31, "Earlier", date: "2026-11-03"))
    CatalogueEvent.create!(origin: "known_editions", kind: "linked", summary: "Something found in ISFDB")

    sections = CatalogueReport.digest_sections(CatalogueEvent.unreported.from_jobs.order(:created_at).to_a)

    assert_equal "📚 New books by your authors", sections.first.title
    assert_equal %w[Earlier Later], sections.first.lines.map { |l| l[/\[(\w+)\]/, 1] }
  end
end
