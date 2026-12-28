require "application_system_test_case"

# The pocket app (docs/MOBILE.md) in a real browser, on a real snapshot:
# "do I have Interzone #94?" in a shop (docs/MAGAZINES.md).
class PocketMagazinesTest < ApplicationSystemTestCase
  include JobTestHelper
  include PeriodicalTestHelper

  setup do
    @interzone = interzone(magazine_pub(1, "April 1995", "1995-04", "#94"), magazine_pub(2, "May 1995", "1995-05", "#95"),
                           magazine_pub(3, "June 1995", "1995-06", "#96"), magazine_pub(4, "January-February 2016", "2016-01", "#262", isbn: "9780993441370"),
                           magazine_pub(5, "May 2024", "2024-05", "#298", binding: "ebook"))
    @interzone.update!(barcodes: [ "9770264359" ])
    Periodical.create!(name: "Analog", isfdb_series_ids: [ 9094 ])
    Periodicals::Filing.own!([ issue(94) ])
    issue(95).update!(wish: "wanted")
    Work.create!(title: "Interzone: The 1st Anthology", literary_form: "anthology").then do |work|
      edition = Edition.create!(format: "paperback")
      EditionContent.create!(work:, edition:)
      Copy.create!(edition:, disposition: "owned")
    end
    MobileSnapshot.regenerate!

    visit new_session_path
    fill_in "email_address", with: users(:one).email_address
    fill_in "password", with: "password"
    click_on "Sign in"
    assert_text "Magazines"
    visit mobile_app_path
    assert_selector "#status", text: /snapshot|updated|entries|ago|now/i
  end

  def search(text) = fill_in("q", with: text)

  test "a magazine's gaps, one issue, and its barcode typed" do
    search "interzone"
    assert_text "you own 1 of 4 · 1 wanted · 2 missing"
    assert_text "Missing 96, 262"
    assert_text "Interzone: The 1st Anthology" # books still found
    assert_no_text "298" # never on paper

    search "interzone 94"
    assert_selector ".pill.owned"
    search "interzone 95"
    assert_selector ".pill.wish", text: "WANTED"
    search "Interzone No. 96"
    assert_selector ".pill.neither", text: "NOT OWNED"
    search "interzone 1995"
    assert_selector ".issues li", count: 3
    search "interzone 999"
    assert_text "no issue “999” known"
    search "9780993441370"
    assert_text "Interzone #262"

    search "9770264359220"
    find(".ask input").set("96")
    assert_selector ".answer", text: "NOT OWNED"
  end

  test "a magazine whose issues have no numbers is told, and asked for, by year" do
    PeriodicalIssue.update_all(number: nil)
    MobileSnapshot.regenerate!
    visit mobile_app_path
    assert_text "just now"
    search "interzone"
    assert_text "Own 1995 (1)"
    assert_text "Add a year or a date"
    search "9770264359220"
    find(".ask input").set("June 1995")
    assert_selector ".answer", text: "NOT OWNED"
  end

  test "a barcode not known yet is asked about once, and kept on the phone" do
    search "071486023418"
    click_on "Interzone"
    assert_selector ".ask", text: "Interzone: which issue?"
    visit mobile_app_path
    assert_selector "#status", text: /snapshot|updated|entries|ago|now/i
    search "071486023418"
    assert_selector ".ask", text: "Interzone: which issue?"
  end

  test "what the camera reads: a book's, a magazine's, a US paperback's" do
    read = ->(text, add_on = nil) { evaluate_script("OpsimathScan.interpret([{ text: #{text.to_json}, extra: #{{ EanAddOn: add_on }.to_json.to_json} }])") }
    assert_equal({ "kind" => "isbn", "isbn" => "9780441569595" }, read.("9780441569595"))
    assert_equal({ "kind" => "magazine", "code" => "9770264359220" }, read.("9770264359220", "02"))
    assert_equal({ "kind" => "magazine", "code" => "071486023418", "addOn" => "25" }, read.("0071486023418", "25"))
    assert_equal({ "kind" => "upc", "upc" => "076714004993", "addOn" => "55010" }, read.("0076714004993", "55010"))
    # An add-on has to read the same twice; a magazine's 977 needs none.
    assert_equal [ true, false, true ], evaluate_script(<<~JS)
      (() => { const us = { kind: "magazine", code: "071486023418", addOn: "25" }, c = OpsimathScan.confirmer();
        return [!!c({ kind: "magazine", code: "9770264359220" }), !!c(us), !!c(us)]; })()
    JS
  end
end
