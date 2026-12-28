require "test_helper"

module Periodicals
  class IssuesTest < ActiveSupport::TestCase
    def pub(id, title, date, note: "", binding: "A4") = { "id" => id, "title" => title, "date" => date, "binding" => binding, "note" => note }

    test "the paper copy and the ebook are one issue, by its date as printed, whatever number the ebook's note gives" do
      issue = Issues.group([
        pub(2, "Shoreline of Infinity, Summer 2025", "2025-06", note: "Issue number thirty-nine.", binding: "ebook"),
        pub(1, "Shoreline of Infinity, Summer 2025", "2025-06", note: "Whole number thirty-eight.", binding: "octavo")
      ]).sole
      assert_equal [ "38", "Summer 2025", "Shoreline of Infinity", "2025-06", [ 1, 2 ] ],
                   [ issue.number, issue.label, issue.title, issue.date, issue.printings.map { |p| p["id"] } ]
    end

    test "one number is one issue under two dates, and two when they're far apart" do
      near = [ pub(1, "Shoreline of Infinity, March 2022", "2022-03", note: "Issue 30"), pub(2, "Shoreline of Infinity, Spring 2022", "2022-04", note: "Issue 30") ]
      assert_equal 1, Issues.group(near).size

      far = [ pub(1, "Asimov's Science Fiction, March 1985", "1985-03", note: "Whole No. 189"), pub(2, "Asimov's Science Fiction, July 1993", "1993-07", note: "Whole No. 189") ]
      assert_equal %w[1985-03 1993-07], Issues.group(far).map(&:date)
    end

    test "a weekly's issues stay apart" do
      issues = Issues.group([ pub(1, "Analog Science Fiction/Science Fact, June 22, 1981", "1981-06-22"), pub(2, "Analog Science Fiction/Science Fact, July 20, 1981", "1981-07-20") ])
      assert_equal [ "June 22, 1981", "July 20, 1981" ], issues.map(&:label)
    end

    test "numbers that run on through the volumes are whole numbers; ones that start again aren't" do
      new_worlds = (100..111).map { |n| pub(n, "New Worlds Science Fiction, #{Date::MONTHNAMES[n - 99]} 1961", format("1961-%02d", n - 99), note: "Vol #{n / 3}, No #{n}") }
      assert_equal (100..111).map(&:to_s), Issues.group(new_worlds).map(&:number)

      analog = (0..23).map { |n| pub(n, "Analog, #{Date::MONTHNAMES[n % 12 + 1]} #{1970 + n / 12}", format("%d-%02d", 1970 + n / 12, n % 12 + 1), note: "Vol. #{80 + n / 6}, No. #{n % 6 + 1}") }
      issues = Issues.group(analog)
      assert_equal 24, issues.size
      assert_empty issues.filter_map(&:number)
      assert_equal [ "80", "1" ], [ issues.first.volume, issues.first.volume_number ]
    end

    test "names: the date after the comma, or none" do
      assert_equal [ "Analog Science Fiction -> Science Fact", "January 1967" ], Issues.split_title("Analog Science Fiction -&gt; Science Fact, January 1967")
      assert_equal [ "Astounding Science-Fiction", "December 1943" ], Issues.split_title("Astounding Science-Fiction,December 1943")
      assert_equal [ "New Worlds", "Volume 1, Number 3" ], Issues.split_title("New Worlds, Volume 1, Number 3")
      assert_equal [ "Shoreline of Infinity Festival Special", nil ], Issues.split_title("Shoreline of Infinity Festival Special")
    end

    test "undated issues come last" do
      assert_equal [ 2, 1 ], Issues.group([ pub(1, "A Special", ""), pub(2, "Interzone, May 1998", "1998-05") ]).map { |i| i.printings.sole["id"] }
    end
  end
end
