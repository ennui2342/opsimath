require "test_helper"

class PeriodicalsControllerTest < ActionDispatch::IntegrationTest
  include JobTestHelper
  include PeriodicalTestHelper

  setup do
    sign_in_as(users(:one))
    @interzone = interzone
  end

  def shown = css_select("[data-issue]").map { |n| n["data-issue"] }

  test "the page: the run's progress, and each issue where it stands" do
    Periodicals::Filing.own!([ issue(94) ])
    issue(95).wanted!
    get periodical_path(@interzone)
    assert_response :success
    assert_select "[data-progress]", "you own 1 of 3 · 1 wanted · 1 missing"
    assert_equal %w[owned wanted missing not_paper], shown
    assert_select "[data-card=edition] [data-card-number]", "#94"

    get periodical_path(@interzone, show: "missing")
    assert_equal %w[wanted missing], shown
    get periodical_path(@interzone, from: 95, to: 262)
    assert_equal %w[wanted missing], shown
    get periodical_path(@interzone, from: 1995, to: 1995)
    assert_equal %w[owned wanted], shown
  end

  test "ticking: own, want, not interested, neither, and back to the same view" do
    ids = [ issue(94).id, issue(95).id ]
    post mark_periodical_path(@interzone), params: { mark: "own", issue_ids: ids, show: "missing", from: 90 }
    assert_redirected_to periodical_path(@interzone, show: "missing", from: 90)
    assert_equal "2 issues added to your collection.", flash[:notice]
    assert_equal "Added 2 issues of Interzone: #94 and #95", CatalogueEvent.where(kind: "added").sole.summary

    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: ids + [ issue(262).id ] }
    assert_equal [ "1 issue wanted.", :wanted, :owned ], [ flash[:notice], issue(262).status, issue(94).status ]
    assert_equal 0, Want.where(work_id: PeriodicalIssue.select(:work_id)).count # the wishlist isn't buried

    post mark_periodical_path(@interzone), params: { mark: "not_wanted", issue_ids: [ issue(262).id ] }
    assert_equal :not_wanted, issue(262).status
    post mark_periodical_path(@interzone), params: { mark: "clear", issue_ids: [ issue(262).id ] }
    assert_equal :missing, issue(262).status

    post mark_periodical_path(@interzone), params: { mark: "disown", issue_ids: ids }
    assert_equal [ "2 issues taken off your collection.", :missing ], [ flash[:notice], issue(94).status ]

    post mark_periodical_path(@interzone), params: { mark: "own" }
    assert_equal "Tick some issues first.", flash[:alert]
  end

  test "another magazine's issue can't be marked from this one" do
    other = Periodical.create!(name: "Analog").issues.create!(title: "Analog")
    post mark_periodical_path(@interzone), params: { mark: "want", issue_ids: [ other.id ] }
    assert_nil other.reload.wish
  end

  test "adding a magazine that changed its name as one" do
    stub_isfdb("/magazines/search", [ { id: 9094, name: "Analog", parent: { id: 1, name: "Astounding/Analog" }, publication_count: 1, first_year: 1972, last_year: 1972 },
                                      { id: 25495, name: "Interzone", parent: nil, publication_count: 4, first_year: 1995, last_year: 2024 } ])
    get periodicals_path(q: "analog")
    assert_select "input[name='series_ids[]']", 1 # Interzone is his already
    stub_isfdb("/magazines/9094/issues", { id: 9094, name: "Analog", publications: [ magazine_pub(50, "April 1972", "1972-04", "").merge("title" => "Analog, April 1972") ] })
    stub_isfdb("/magazines/20465/issues", { id: 20465, name: "Astounding", publications: [ magazine_pub(51, "May 1935", "1935-05", "").merge("title" => "Astounding Stories, May 1935") ] })
    post periodicals_path, params: { series_ids: [ 9094, 20465 ], names: { "9094" => "Analog" }, name: "Astounding / Analog" }
    assert_redirected_to "/magazines/astounding-analog"
    assert_equal [ "Astounding Stories, May 1935", "Analog, April 1972" ], Periodical.find_by(slug: "astounding-analog").issues.in_order.map(&:name)
  end

  test "ISFDB not answering: said, and nothing half added" do
    stub_request(:get, %r{/magazines/}).to_return(status: 503)
    get periodicals_path(q: "analog")
    assert_response :success
    assert_match(/magazines aren.*available/, response.body)
    assert_no_difference(-> { Periodical.count }) { post periodicals_path, params: { series_ids: [ 9094 ], names: { "9094" => "Analog" } } }
    assert_match(/wasn.t added/, flash[:alert])
  end

  test "works on file as books, filed as issues from the page" do
    work = Work.create!(title: "Interzone #95", literary_form: "anthology")
    get periodical_path(@interzone)
    assert_select "[data-on-file] a", "Interzone #95"
    post file_periodical_path(@interzone), params: { work_ids: [ work.id ] }
    assert_equal work, issue(95).work
    follow_redirect!
    assert_select "[data-on-file]", 0
  end

  test "correcting an issue, and its page as a book" do
    Periodicals::Filing.own!([ issue(94) ])
    target = issue(94)
    get edit_periodical_issue_path(@interzone, target)
    assert_response :success
    patch periodical_issue_path(@interzone, target), params: { issue: { number: "#93", label: "April 1995" } }
    assert_equal [ "93", { "number" => "manual" } ], target.reload.then { |i| [ i.number, i.field_sources ] }

    get work_path(target.work)
    assert_select "h1", "Interzone #93 (April 1995)"
    assert_select "a[href='#{periodical_path(@interzone)}']", "Interzone"
    assert_no_match(/Add to wishlist/, response.body)
  end

  test "the Books list is books; a search finds issues too" do
    Periodicals::Filing.own!([ issue(94), issue(95) ])
    get works_path
    assert_no_match(/Interzone #94/, response.body)
    get works_path(q: "interzone")
    assert_match(/Interzone #94/, response.body)
  end

  test "signed out: nothing" do
    sign_out
    get periodicals_path
    assert_redirected_to new_session_path
  end
end
