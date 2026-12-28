require "test_helper"

module Periodicals
  # Titles as eBay's sellers wrote them, 2026-12-28.
  class ListingReaderTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    MONTHS = Date::MONTHNAMES.compact

    setup do
      @interzone = interzone(
        *(164..167).map { |n| magazine_pub(n, "#{MONTHS[n - 163]} 2001", "2001-%02d" % (n - 162), "##{n}") },
        magazine_pub(172, "October 2001", "2001-10", "#172"), magazine_pub(173, "November 2001", "2001-11", "#173"),
        magazine_pub(247, "July-August 2013", "2013-07", "#247"), magazine_pub(292, "Winter 2022", "2022", "#292/293"),
        magazine_pub(6, "Winter 1983", "1983-12", "#6"), magazine_pub(31, "Summer 2024", "2024-06", "#38"), magazine_pub(32, "Summer 2025", "2025-06", "#38")
      )
      # Known by volume; two in September, as Analog had in 1982.
      pubs = MONTHS.each_with_index.map { |m, i| magazine_pub(1000 + i, "#{m} 1982", "1982-%02d" % (i + 1), "Vol. CII, No. #{i + 1}", price: "$1.50") } +
             [ magazine_pub(1020, "Mid-September 1982", "1982-09", "Vol. CII, No. 13", price: "$1.50"), magazine_pub(1021, "December 1955", "1955-12", "Vol. LVI, No. 4", price: "$0.35") ]
      pubs.each { |p| p["title"] = p["title"].sub("Interzone", "Analog Science Fiction/Science Fact") }
      stub_isfdb("/magazines/9094/issues", { id: 9094, name: "Analog", publications: pubs })
      @analog = Periodical.create!(name: "Analog", isfdb_series_ids: [ 9094 ]).tap { |p| Sync.run([ p ]) }
    end

    def read(title, from: @interzone, **) = ListingReader.new(from).read(title, **)

    def numbers(...) = read(...)&.issues&.map(&:number)
    def labels(title, **) = read(title, from: @analog, **)&.issues&.map(&:label)

    test "one issue, by its number and its date" do
      assert_equal %w[247], numbers("INTERZONE No.247 JUL-AUG 2013 SCIENCE FICTION FANTASY MAGAZINE TT PRESS FREEPOST")
      assert_equal %w[167], numbers("Interzone 167 - Cox Andy (editor) - TTA Press - Acceptable - Paperback")
      assert_equal %w[292-293], numbers("Interzone 292/293 Double Issue 2022 Science Fiction VGC")
      assert_equal %w[165], numbers("Interzone Sci-Fi Magazine #165 - March 2001 (LOT#10889)")
      assert_equal %w[6], numbers("UK SF Magazine – INTERZONE No. 6, Winter 1983/84 – Keith Roberts")
      assert_not read("Interzone #167 May 2001").lot
    end

    test "what isn't an issue, or doesn't say which, is left" do
      [ "\"Interzone\": 3rd: Anthology, , Used; Good Book", "The best of Interzone - edited by David Pringle.", "Interzone by William S. Burroughs (Paperback, 2009)",
        "Interzone 38 science fiction magazine", "Black Static 166 April 2001", "Interzone #167 June 1994" ].each { |t| assert_nil read(t), t }
    end

    test "lots: what's found has to come to the number of copies" do
      lot = read("Interzone Magazine X5 #165 to 167, 172 & 173 VGC UK Sc-Fi 2001")
      assert_equal [ true, 5, %w[165 166 167 172 173] ], [ lot.lot, lot.copies, lot.issues.map(&:number) ]
      assert_equal %w[166 167], numbers("INTERZONE #166 & #167 (2001). UK Science Fiction magazine w stories")
      assert_equal %w[164 172 173], numbers("Interzone Magazine Bundle X3 (164 172 173) Science Fiction Fantasy")
      vague = read("Interzone Science Fiction magazine - 10 Issues")
      assert_equal [ true, 10, [] ], [ vague.lot, vague.copies, vague.issues ]
      assert_equal %w[164 165], numbers("INTERZONE SCIENCE FICTION MAGAZINE 2001 [2 ISSUES]", detail: "FANTASY HORROR MAGAZINE. Nos. 164 FEB + 165 MARCH 2001. [2 ISSUES ].")
    end

    test "a menu's entry; another magazine's on the same menu isn't one" do
      menu = "Interzone / Black Static Magazines Back Issues"
      assert_equal %w[164], numbers(menu, choice: "#164 - Feb 2001")
      assert_equal %w[164], numbers("INTERZONE Science Fiction Magazine - Pick An Issue", choice: "164 - February 2001")
      assert_nil read(menu, choice: "Black Static / Issue 164")
      assert_nil read(menu, choice: "Black Static - Vol 26 Feb/Mar 2001")
    end

    test "a magazine that goes by volume: by date, or volume and number" do
      assert_equal [ "October 1982" ], labels("Analog Science Fiction magazine vol 102, No 11 (October 1982)  - VERY GOOD cond")
      assert_equal [ "Mid-September 1982" ], labels("Analog Science Fiction vol 102 No 10 (mid September 1982)")
      assert_equal [ "September 1982" ], labels("ANALOG SCIENCE FICTION MAGAZINE Pulp September 1982")
      assert_equal [ "March 1982" ], labels("Analog Vol CII No. 3 science fiction magazine")
      assert_equal [ "May 1982" ], labels("ANALOG : SCIENCE FACT SCIENCE FICTION - 05/1982 US Edition")
      assert_equal %w[January\ 1982 April\ 1982], labels("Analog Magazine January & April 1982 Both Issues")
      assert_equal 13, labels("Analog Science Fiction and Science Fact – Complete 1982 Run (13 Issues)").size
      assert_nil labels("Analog Science Fiction 1982")
    end

    test "the British printing is another magazine, whether or not it says so" do
      assert_equal [ "December 1955" ], labels("Analog Science Fiction December 1955 Vol LVI")
      assert_nil labels("Analog Science Fiction Magazine December 1955 British")
      assert_nil labels("Analog Science Fiction, December 1955, Vol. XI, No. 12, John W. Campbell")
      assert_equal [ "June 1982" ], labels("Analog Science Fiction June 1982 FREE UK POST")
    end
  end
end
