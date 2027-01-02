require "test_helper"

module Providers
  class GoogleBooksTest < ActiveSupport::TestCase
    # Answers each query as given; records them.
    class FakeClient
      attr_reader :asked

      def initialize(answers) = (@answers = answers; @asked = [])

      def search(query, order: nil) = (@asked << [ query, order ].compact.join(" by "); @answers.fetch(@asked.last, []))
    end

    def volume(id, title, author: "Ann Leckie", subtitle: nil, isbn: nil, date: "2027-02-02", ebook: false, cover: true, language: "en", pages: 0)
      { "id" => id, "saleInfo" => { "isEbook" => ebook },
        "volumeInfo" => { "title" => title, "subtitle" => subtitle, "authors" => [ author ].compact, "publisher" => "Orbit", "publishedDate" => date, "language" => language,
                          "pageCount" => pages, "industryIdentifiers" => (isbn ? [ { "type" => "ISBN_13", "identifier" => isbn } ] : [ { "type" => "OTHER", "identifier" => "OCLC:1" } ]),
                          "imageLinks" => ({ "thumbnail" => "http://books.google.com/x" } if cover) }.compact }
    end

    def provider(answers) = GoogleBooks.new(client: FakeClient.new(answers))

    test "a search: volumes grouped into books by title and author, a subtitle's sales talk ignored, placeholders left out" do
      works = provider("leckie" => [ volume("a", "Ancillary Justice", subtitle: "THE HUGO AWARD WINNER"), volume("b", "Ancillary Justice", ebook: true),
                                     volume("c", "New Ann Leckie Novel #2"), volume("f", "Tor July 2027 Title to to be Announced"), volume("d", "Little Truths: A Novel"), volume("e", "Anonymous", author: nil) ])
              .search_works(title: "leckie")

      assert_equal [ [ "Ancillary Justice", 2 ], [ "Little Truths", 1 ] ], works.map { |w| [ w.title, w.edition_count ] }
      assert_equal "Little Truths|Ann Leckie", works.last.id
      assert_equal 2027, works.last.first_year
    end

    test "numbered volumes are different books, however the number is given" do
      works = provider("best" => [ volume("a", "The Year's Best Science Fiction", subtitle: "21st Annual Collection"), volume("b", "The Year's Best Science Fiction: Fifth Annual Collection"),
                                   volume("c", "The Year's Best Science Fiction", subtitle: "Eleventh Annual Collection") ]).search_works(title: "best")
      assert_equal 3, works.size
    end

    test "a play, a musical or a study guide of a book isn't the book" do
      subtitles = [ "A Novel", "A Boy's Magical Summer", "A Play", "A One-act Play", "A Musical Based on the Novel by Ray Bradbury", "Study guide", "Curriculum Unit" ]
      volumes = subtitles.each_with_index.map { |s, i| volume("v#{i}", "Dandelion Wine", author: "Ray Bradbury", subtitle: s) }
      p = provider("wine" => volumes, %(intitle:"Dandelion Wine" inauthor:bradbury) => volumes)

      assert_equal [ 2, 1, 1, 1, 1, 1 ], p.search_works(title: "wine").map(&:edition_count)
      assert_equal %w[v0 v1], p.known_editions(isbns: [], work_ids: [ "Dandelion Wine|Ray Bradbury" ]).editions.map(&:id)
    end

    test "an edition: what Google knows, nothing for what it doesn't" do
      e = provider("x" => [ volume("G2", "Little Truths", isbn: "9780316290357", date: "2027-02") ]).search_works(title: "x").sole.editions.sole

      assert_equal [ "googlebooks", "G2", "9780316290357", "Orbit", "2027-02", "eng", nil, nil ],
                   [ e.provider, e.id, e.isbn13, e.publisher, e.publish_date, e.language, e.page_count, e.binding ]
      assert_equal "https://books.google.com/books/content?id=G2&printsec=frontcover&img=1&zoom=1", e.cover_url
    end

    test "a book's editions: its own ISBN's, and every volume of its title and author — no near misses" do
      mine = volume("a", "Thorns", author: "Robert Silverberg", isbn: "9780450031939")
      fielded = %(intitle:"Thorns" inauthor:silverberg)
      p = provider("isbn:9780450031939" => [ mine, volume("z", "Something Else", isbn: "9780000000019") ],
                   fielded => [ mine, volume("b", "Thorns", author: "Robert Silverberg"), volume("c", "Thorns and Roses", author: "Robert Silverberg"),
                                volume("d", "Thorns", author: "Someone Else") ])

      known = p.known_editions(isbns: [ "9780450031939" ], work_ids: [ "Thorns|Robert Silverberg" ])
      assert_equal %w[a b], known.editions.map(&:id)
      assert_equal KnownEditions.new(work_ids: [], editions: known.editions.first(1)), p.known_editions(isbns: [ "9780450031939" ]) # not which book it is
    end

    test "an author's newest, nobody else's" do
      p = provider("inauthor:Ann Leckie by newest" => [ volume("a", "By a Whisker"), volume("b", "Other", author: "Ann Smith"), volume("c", "Untitled Leckie"), volume("d", "NEW ANN LECKIE 2") ])
      assert_equal [ "By a Whisker" ], p.newest_by("Ann Leckie").map(&:title)
    end

    test "nothing known by ISBN or id is nothing" do
      assert_equal KnownEditions.new(work_ids: [], editions: []), provider({}).known_editions(isbns: [])
    end

    Compare = Struct.new(:ratio) do
      def compare(*) = ratio && Enrichment::CoverCompareClient::Result.new(ratio:, inliers: 500)
    end

    test "a cover: the full size when there is one, else the small; never the picture saying there's none" do
      small = format(GoogleBooks::COVER_URL, "G2")
      none = file_fixture("google_no_cover.png").binread # as Google sent it, 2026-12-30
      jpeg = { "Content-Type" => "image/jpeg" }
      stub_request(:get, small.sub("zoom=1", "zoom=0")).to_return({ body: none, headers: { "Content-Type" => "image/png" } }, { body: "FULL", headers: jpeg })
      stub_request(:get, small).to_return({ body: "SMALL", headers: jpeg }, { body: none }, { body: "SMALL", headers: jpeg })

      assert_equal "SMALL", HasCoverImage.fetch_image(small)[:io].read
      assert_nil HasCoverImage.fetch_image(small)
      assert_equal "FULL", HasCoverImage.fetch_again(small, compare: Compare.new(0.19))[:io].read
    end

    test "a full-size picture that isn't the small one's cover, or can't be compared with it, isn't used" do
      small = format(GoogleBooks::COVER_URL, "jbAwDwAAQBAJ") # Imaginary Communities, whose full size was a white page
      stub_request(:get, small.sub("zoom=1", "zoom=0")).to_return(body: "PAGE", headers: { "Content-Type" => "image/png" })
      stub_request(:get, small).to_return(body: "SMALL", headers: { "Content-Type" => "image/jpeg" })

      [ 0.0, 0.1, nil ].each { |ratio| assert_equal "SMALL", HasCoverImage.fetch_again(small, compare: Compare.new(ratio))[:io].read }
    end
  end
end
