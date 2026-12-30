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

  test "collecting: a book had before ISFDB listed it is linked, not added again — and not wanted if owned" do
    snow, worlds = [ "The Snow Queen", "World's End" ].map do |title|
      Work.create!(title:, literary_form: "novel").tap { |w| w.work_contributors.create!(contributor: Contributor.for_name!("Joan D. Vinge"), role: "author") }
    end
    edition = Edition.create!
    EditionContent.create!(work: snow, edition:)
    Copy.create!(edition:, disposition: "owned")

    assert_equal 1, SeriesWants::Sync.run(SeriesWant.create!(series: @series))
    assert_equal [ snow, worlds ], Work.where(title: [ "The Snow Queen", "World's End" ]).order(:id).to_a
    assert_equal %w[1180 793], [ snow, worlds ].map { |w| w.work_identifiers.sole.value }
    assert_equal [ nil, true ], [ snow.reload.want, worlds.reload.want.present? ]
  end

  test "a series not yet matched to ISFDB shows the catalogue's books" do
    @series.update!(isfdb_series_id: nil)

    get series_url(@series)

    assert_select "[data-card]", count: 1
    assert_match "full series appears once it's matched to ISFDB", response.body
  end

  test "an apostrophe in the name is one in the tab's title" do
    @series.update!(name: "Remembrance of Earth's Past")
    get series_url(@series)
    assert_select "title", text: "Remembrance of Earth's Past — opsimath"
  end

  test "two ISFDB titles of the same book in a series list it once" do
    stub_request(:get, "#{@isfdb}/series/448/volumes?nested=true").to_return(status: 200, body: [
      volume(1086, 3, "The Summer Queen"), volume(9999, 0, "The Summer Queen"), volume(1180, 1, "The Snow Queen")
    ].to_json)
    Rails.cache.clear

    get series_url(@series)

    assert_equal [ "The Snow Queen", "The Summer Queen" ], css_select("[data-card-title]").map { |t| t.text.strip }
  end

  test "two translations of a book are listed once, Mark's if he has one; a collection of a series' novellas comes last" do
    owned = Work.create!(title: "The Tower of the Swallow", literary_form: "novel").tap { |w| w.work_identifiers.create!(id_type: "isfdb_title", value: "72") }
    stub_request(:get, "#{@isfdb}/series/448/volumes?nested=true").to_return(status: 200, body: [
      volume(80, 0, "Novellas 1-2").merge(type: "COLLECTION", series_id: 449), volume(81, 1, "A Novella").merge(type: "CHAPBOOK", series_id: 448),
      volume(71, 4, "The Tower of Swallows").merge(type: "NOVEL", series_id: 448, main_title_id: 70),
      volume(owned.work_identifiers.sole.value.to_i, 4, "The Tower of the Swallow").merge(type: "NOVEL", series_id: 448, main_title_id: 70),
      volume(91, 5, "Season of Storms").merge(type: "NOVEL", series_id: 448, main_title_id: 90), volume(92, 5, "Storm Season").merge(type: "NOVEL", series_id: 448, main_title_id: 90)
    ].to_json)
    Rails.cache.clear
    stub_request(:post, "#{@isfdb}/series/parents").to_return(status: 200, body: { series: [ { id: 449, name: "Collected", parent_id: 448, parent_position: nil } ] }.to_json)
    WorkSeries.where(series: @series).delete_all

    get series_url(@series)

    assert_equal [ "A Novella", "The Tower of the Swallow", "Season of Storms", "Novellas 1-2" ], titles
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

  def isfdb_lists(*books)
    Rails.cache.clear
    stub_request(:get, "#{@isfdb}/series/448/volumes?nested=true").to_return(status: 200, body: books.map { |id, position, title, type|
      volume(id, position, title).merge(type:, series_id: 448)
    }.to_json)
  end

  def collected
    series_want = SeriesWant.find_or_create_by!(series: @series)
    SeriesWants::Sync.run(series_want)
    series_want.wants.reload.map(&:title).sort
  end

  test "collecting takes the numbered books, whatever they are, and the novel where two share a number" do
    isfdb_lists [ 1086, 1, "The Summer Queen", "NOVEL" ], [ 11, 2, "A Second Novel", "NOVEL" ], [ 12, 2, "A Tie-in Novella", "CHAPBOOK" ],
                [ 13, 3, "A Novella", "CHAPBOOK" ], [ 14, 4, "Stories", "COLLECTION" ], [ 15, 0, "Books 1-2", "OMNIBUS" ], [ 16, 0, "A Gamebook", "NOVEL" ]

    assert_equal [ "A Novella", "A Second Novel", "Stories" ], collected

    get series_url(@series)
    assert_select "[data-also]", "Also filed here"
    assert_equal [ "A Gamebook", "A Tie-in Novella", "Books 1-2" ], titles.last(3).sort
    assert_select "form[action=?]", want_volume_series_path(@series), count: 3
    assert_select "form[action=?]", exclude_series_path(@series), count: 0
  end

  test "a series ISFDB doesn't number is its novels" do
    isfdb_lists [ 1086, 0, "The Summer Queen", "NOVEL" ], [ 21, 0, "Another Novel", "NOVEL" ], [ 22, 0, "A Novella", "CHAPBOOK" ], [ 23, 0, "Both", "OMNIBUS" ]

    assert_equal [ "Another Novel" ], collected
  end

  # Morgaine, 2026-12-30: an omnibus and a gamebook had been wanted before.
  test "wants collecting made for books that aren't the series itself go; one Mark asked for stays" do
    books = [ [ 1086, 1, "The Summer Queen", "NOVEL" ], [ 31, 2, "Second", "NOVEL" ], [ 32, 0, "The Complete Queen", "OMNIBUS" ], [ 33, 0, "A Gamebook", "NOVEL" ] ]
    isfdb_lists(*books)
    series_want = SeriesWant.create!(series: @series)
    omnibus, gamebook = SeriesVolumes.for(@series).entries.last(2).sort_by(&:title_id)
    SeriesWants::Sync.want_volume(@series, omnibus, series_want:)
    post want_volume_series_url(@series), params: { title_id: gamebook.title_id }

    assert_equal [ "Second" ], collected
    assert_nil WorkIdentifier.find_by(id_type: "isfdb_title", value: "32")
    assert WorkIdentifier.find_by!(id_type: "isfdb_title", value: "33").work.want
  end

  test "a book filed twice, once with its number, is one of the series" do
    @summer.work_identifiers.create!(id_type: "isfdb_title", value: "9999")
    @summer.work_identifiers.find_by!(value: "1086").destroy!
    isfdb_lists [ 1086, 1, "The Summer Queen", "NOVEL" ], [ 9999, 0, "The Summer Queen", "NOVEL" ]

    assert_not SeriesVolumes.for(@series).entries.sole.extra
  end
end
