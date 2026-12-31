require "test_helper"

class ReleaseDateTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 31)

  def ahead(*dates, **) = ReleaseDate.ahead(dates, today: TODAY, **)

  test "the first date a book is out, when that's to come" do
    assert_equal "2027-02-16", ahead("2027-02-16", "2027-06-10", nil)
    assert_nil ahead("2027-02-16", "2025"), "one edition is out"
    assert_nil ahead
    assert_nil ahead("2026"), "some time this year: not known to be ahead"
    assert_nil ahead("8888-00-00", "0000-00-00"), "ISFDB's unknown and never published"
    assert_equal "2027-02", ahead("2027-02-00")
  end

  test "the day, where another edition of that month gives it" do
    assert_equal "2027-06-10", ahead("2027-06", "2027-06-10")
  end

  test "an old book reissued next year isn't forthcoming" do
    assert_nil ahead("2027-02-04", first_year: 1980)
    assert_equal "2027-02-04", ahead("2027-02-04", first_year: 2027)
  end

  test "labels as much as is known" do
    assert_equal [ "16 Feb 2027", "Feb 2027", "2027", "2027-02-31" ], %w[2027-02-16 2027-02 2027 2027-02-31].map { |d| ReleaseDate.label(d) }
  end
end
