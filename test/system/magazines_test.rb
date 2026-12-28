require "application_system_test_case"

class MagazinesTest < ApplicationSystemTestCase
  include JobTestHelper
  include PeriodicalTestHelper

  setup do
    # #264 was printed twice, so it has a menu of printings.
    @interzone = interzone(magazine_pub(1, "April 1995", "1995-04", "#94"), magazine_pub(2, "May 2016", "2016-05", "#264"),
                           magazine_pub(3, "May 2016", "2016-05", "#264", price: "$9"))
    visit new_session_path
    fill_in "email_address", with: users(:one).email_address
    fill_in "password", with: "password"
    click_on "Sign in"
    assert_text "Magazines"
  end

  def outlined?(number)
    evaluate_script("getComputedStyle(document.getElementById('periodical_issue_#{issue(number).id}')).boxShadow").match?(/ 0px 0px 0px 2px/)
  end

  # Shoreline of Infinity's twice-printed issues were all outlined (Mark, 2026-12-28).
  test "an issue is outlined only when it's ticked, menu of printings or not" do
    visit periodical_path(@interzone)
    assert_selector "select[aria-label^='Which printing']"
    assert_equal [ false, false ], [ outlined?(94), outlined?(264) ]
    find("[aria-label='Tick Interzone #264 (May 2016)']").click
    assert_text "1 ticked"
    assert_equal [ false, true ], [ outlined?(94), outlined?(264) ]
  end
end
