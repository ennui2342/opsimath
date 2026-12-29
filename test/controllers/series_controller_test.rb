require "test_helper"

class SeriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one)
    Rails.cache.clear
    @isfdb = ENV.fetch("ISFDB_ADAPTER_URL")
    @series = Series.create!(name: "The Snow Queen Cycle", isfdb_series_id: 448)
    @summer = Work.create!(title: "The Summer Queen", literary_form: "novel")
    @summer.work_identifiers.create!(id_type: "isfdb_title", value: "1086")
    WorkSeries.create!(work: @summer, series: @series, position: 3)
    edition = Edition.create!
    EditionContent.create!(work: @summer, edition:)
    Copy.create!(edition:, disposition: "owned")
    stub_request(:get, "#{@isfdb}/series/448/volumes?nested=true").to_return(status: 200, body: [
      volume(1180, 1, "The Snow Queen"), volume(793, 2, "World's End"), volume(1086, 3, "The Summer Queen"),
      volume(2074977, 0, "Le cycle de Tiamat: Volume 1", language: "fre")
    ].to_json)
  end

  def volume(id, position, title, language: "eng") = { external_id: id.to_s, position:, title:, release_date: "1980-04",
                                                        cover_url: "", language:, authors: [ "Joan D. Vinge" ] }

  test "every book in the series, in order, with a Want it for those Mark doesn't have; a translation's omnibus left out" do
    get series_url(@series)

    assert_equal [ "The Snow Queen", "World's End", "The Summer Queen" ], css_select("[data-card-title]").map { |t| t.text.strip }
    assert_select "[data-card=edition] a[href=?]", work_path(@summer)
    assert_select "form[action=?]", want_volume_series_path(@series), count: 2
    assert_no_match "Tiamat", response.body
  end

  test "Want it: the book joins the catalogue, the series and the wishlist" do
    post want_volume_series_url(@series), params: { title_id: 1180 }

    work = WorkIdentifier.find_by!(id_type: "isfdb_title", value: "1180").work
    assert_equal [ "The Snow Queen", 1 ], [ work.title, work.work_series.sole.position.to_i ]
    assert work.want
  end

  test "collecting the series wants every book Mark doesn't have; not this one sticks; stopping removes them" do
    post collect_series_url(@series)
    series_want = @series.reload.series_want
    assert_equal 2, SeriesWants::Sync.run(series_want)
    assert_equal 2, series_want.wants.count

    post exclude_series_url(@series), params: { title_id: 793 }
    assert_equal [ 793 ], series_want.reload.excluded_title_ids
    assert_equal 1, series_want.wants.count
    assert_equal 0, SeriesWants::Sync.run(series_want)

    delete collect_series_url(@series)
    assert_not SeriesWant.exists?(series_want.id)
    assert_nil WorkIdentifier.find_by(id_type: "isfdb_title", value: "1180")&.work&.want
  end

  test "a series not yet matched to ISFDB shows the catalogue's books" do
    @series.update!(isfdb_series_id: nil)

    get series_url(@series)

    assert_select "[data-card]", count: 1
    assert_match "full series appears once it's matched to ISFDB", response.body
  end

  test "two ISFDB titles of the same book in a series list it once" do
    stub_request(:get, "#{@isfdb}/series/448/volumes?nested=true").to_return(status: 200, body: [
      volume(1086, 3, "The Summer Queen"), volume(9999, 0, "The Summer Queen"), volume(1180, 1, "The Snow Queen")
    ].to_json)
    Rails.cache.clear

    get series_url(@series)

    assert_equal [ "The Snow Queen", "The Summer Queen" ], css_select("[data-card-title]").map { |t| t.text.strip }
  end

  # Vorkosigan Universe, as ISFDB has it: not numbered, so by publication.
  def saga(cordelia_position: nil, miles_position: nil)
    Rails.cache.clear
    book = ->(id, position, title, date, series, type: "NOVEL") { volume(id, position, title).merge(release_date: date, series_id: series, type:) }
    stub_request(:get, "#{@isfdb}/series/241/volumes?nested=true").to_return(status: 200, body: [
      book.(1, 1, "Shards of Honor", "1986-06", 628), book.(2, 1, "The Warrior's Apprentice", "1986-08", 242), book.(3, 2, "Barrayar", "1991-10", 628),
      book.(4, 2, "The Vor Game", "1990-09", 242), book.(5, 0, "Test of Honor", "1987", 241, type: "OMNIBUS")
    ].to_json)
    stub_request(:post, "#{@isfdb}/series/parents").to_return(status: 200, body: { series: [
      { id: 241, name: "Vorkosigan Universe", parent_id: nil, parent_position: nil },
      { id: 242, name: "Miles Vorkosigan", parent_id: 241, parent_position: miles_position },
      { id: 628, name: "Cordelia Vorkosigan", parent_id: 241, parent_position: cordelia_position }
    ] }.to_json)
    @universe = Series.find_or_create_by!(name: "Vorkosigan Universe", isfdb_series_id: 241)
  end

  def titles = css_select("[data-card-title]").map { |t| t.text.strip }

  test "a series made of others lists all their books, by publication when ISFDB doesn't number them, omnibuses last" do
    saga
    get series_url(@universe)

    assert_equal [ "Shards of Honor", "The Warrior's Apprentice", "The Vor Game", "Barrayar", "Test of Honor" ], titles
    assert_select "[data-order]", /In order of publication/
    assert_select "[data-card-number]", /Cordelia Vorkosigan #1/
  end

  test "ISFDB's numbers for the series inside put them one after another" do
    saga(cordelia_position: 1, miles_position: 2)
    get series_url(@universe)

    assert_equal [ "Shards of Honor", "Barrayar", "The Warrior's Apprentice", "The Vor Game", "Test of Honor" ], titles
    assert_select "[data-order]", /In ISFDB's order/
  end

  test "Mark's own order sticks, and a book that joins later falls in where it otherwise would" do
    saga
    get series_url(@universe, reorder: 1)
    assert_select "input[name=?][value='4']", "places[title:3]"

    patch order_series_url(@universe), params: { places: { "title:1" => "1", "title:2" => "2", "title:4" => "3", "title:3" => "1.5", "title:5" => "5" } }
    get series_url(@universe)
    assert_equal [ "Shards of Honor", "Barrayar", "The Warrior's Apprentice", "The Vor Game", "Test of Honor" ], titles
    assert_select "[data-order]", /In your order/

    @universe.reload.update!(book_order: @universe.book_order - [ "title:4" ])
    get series_url(@universe)
    assert_equal [ "Shards of Honor", "Barrayar", "The Warrior's Apprentice", "The Vor Game", "Test of Honor" ], titles

    delete order_series_url(@universe)
    assert_empty @universe.reload.book_order
  end

  test "a book wanted from the bigger series' page is filed in its own; collecting leaves the omnibuses" do
    saga
    post want_volume_series_url(@universe), params: { title_id: 3 }

    filed = WorkIdentifier.find_by!(id_type: "isfdb_title", value: "3").work.work_series.sole
    assert_equal [ "Cordelia Vorkosigan", 628, @universe, 2 ], [ filed.series.name, filed.series.isfdb_series_id, filed.series.parent, filed.position ]

    post collect_series_url(@universe)
    assert_equal 3, SeriesWants::Sync.run(@universe.reload.series_want)
    assert_nil WorkIdentifier.find_by(id_type: "isfdb_title", value: "5")

    get series_url(filed.series.tap { stub_request(:get, "#{@isfdb}/series/628/volumes?nested=true").to_return(status: 404) })
    assert_select "[data-part-of] a[href=?]", series_path(@universe)
  end
end
