require "test_helper"

module Periodicals
  class BarcodeTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    test "kept by what every issue shares; a book's isn't one" do
      # Interzone #244 and #267: the price digits and the add-on differ.
      assert_equal [ "9770264359" ], [ "9770264359220", "9770264359220 67", "977-0264359-15-2" ].map { |c| Barcode.key(c) }.uniq
      assert_equal [ "071486023418" ], [ "071486023418", "0071486023418", "071486023418 04", "071486023418 + 04" ].map { |c| Barcode.key(c) }.uniq
      [ "9780441172719", "070999012345 30054", "interzone 94", "0441172717", "" ].each { |c| assert_nil Barcode.key(c), c }
    end

    test "the ISSN in ISFDB's notes, when enough of them say it, is a magazine's barcode" do
      note = "#94\n<ul><li>ISSN 0264-3596.</ul>"
      pubs = [ [ 1, "1995-04" ], [ 2, "1995-05" ], [ 3, "1995-06" ] ].map { |id, date| magazine_pub(id, "Issue #{date}", date, note.sub("94", (93 + id).to_s)) }
      pubs << magazine_pub(4, "July 1995", "1995-07", "#97. ISSN: 0161-2328") << magazine_pub(5, "August 1995", "1995-08", "#98. ISSN 0264-3597") # another's; a misprint
      magazine = interzone(*pubs)
      assert_equal [ "9770264359" ], magazine.reload.barcodes
      assert_equal [ magazine ], Barcode.magazines(Barcode.key("9770264359220"))
      assert_equal "X", Barcode.check_digit("2434561")
    end
  end
end
