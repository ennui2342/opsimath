require "test_helper"

module Periodicals
  # Notes as ISFDB has them (2026-12-28).
  class IssueNumberTest < ActiveSupport::TestCase
    def read(note, **) = IssueNumber.read(note, **).to_a

    test "a whole number, as each magazine's notes write it" do
      {
        "#94" => "94",
        "#250 ISSN 0264-3596.<br>" => "250",
        "Double issue, #290-291 While this is intended to be" => "290-291",
        "<ul>\n<li>Issue 12\n<li>Data from Amazon.co.uk" => "12",
        "Data from Amazon.com as of 2025-02-03. Issue 220." => "220",
        "Issue number 30, an expanded version of the March 2022 issue." => "30",
        "<li>$10.99 in the United States. <li>Whole number 33. <li>ISSN: 2059-2590." => "33",
        "<li>Whole number Thirty-six. <li>ISSN" => "36",
        "<li>Whole number forty. <li>ISSN" => "40",
        "No. #199." => "199"
      }.each { |note, number| assert_equal [ number, nil, nil ], read(note), note }
    end

    test "a volume and its number, with the whole number where there is one" do
      assert_equal [ nil, "120", "6" ], read('<a href="http://www.isfdb.org/cgi-bin/pl.cgi?56978">May 2000</a>&#8592;Jun. 2000 Vol. CXX No. 6 ISSN 1059-2113')
      assert_equal [ nil, "135", "7-8" ], read("<li>Volume CXXXV, Nos. 7 & 8. No wh")
      assert_equal [ "445", "37", "2" ], read("Vol. 37, No. 2 (Whole Number 445). Cover illustration untitled.")
      assert_equal [ "411-412", "34", "4-5" ], read("Volume 34, No. 4 & 5 (Whole Number 411/412)<br> Cover art")
      assert_equal [ "384", "64", "5" ], read("<br>Vol 64, No 5, Whole No 384 Cover illustration untitled.")
      assert_equal [ nil, "1", "3" ], read("Cover is signed", title: "New Worlds, Volume 1, Number 3")
    end

    test "another magazine's number, a page or an ISSN isn't the issue's" do
      assert_equal [ "131", nil, nil ], read("#131 Magazines reviewed by Andy Cox : 'Albedo One, #15, 1997'")
      assert_equal [ nil, nil, nil ], read("Magazines reviewed : 'Albedo One, #15, 1997'. On pages 138-139, nothing.")
      assert_equal [ nil, nil, nil ], read("Jul. 1980. ISSN #0161-2328 Randall Garrett is spelled")
      assert_equal [ nil, nil, nil ], read("<!--isfdb specific--> An expanded version of the March 2022 issue.")
      assert_equal [ nil, nil, nil ], read(nil)
    end
  end
end
