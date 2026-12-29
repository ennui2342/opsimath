require "test_helper"

class GoodreadsSeriesRetirementTest < ActiveSupport::TestCase
  def book(title, series_id: nil, series_name: nil, series_num: nil)
    Work.create!(title:, literary_form: "novel").tap do |work|
      work.provider_editions.create!(provider: "isfdb", provider_id: "#{work.id}01", title:, binding: "pb", series_id:, series_name:, series_num:)
    end
  end

  setup do
    @saga = Series.create!(name: "Vorkosigan Saga")
    @shards = book("Shards of Honor", series_id: 628, series_name: "Cordelia Vorkosigan", series_num: 1)
    @apprentice = book("The Warrior's Apprentice", series_id: 242, series_name: "Miles Vorkosigan", series_num: 1)
    WorkSeries.create!(work: @shards, series: @saga, position: 1)
    WorkSeries.create!(work: @apprentice, series: @saga, position: 2)
    @alone = Series.create!(name: "Empyrion")
    @homeless = book("Empyrion")
    WorkSeries.create!(work: @homeless, series: @alone, position: 1)
    @quiet = Series.create!(name: "The Quiet War", isfdb_series_id: 5)
    WorkSeries.create!(work: book("Gardens of the Sun", series_id: 5, series_name: "The Quiet War", series_num: 2), series: @quiet, position: 9)
  end

  test "the plan says where each book goes, and changes nothing" do
    plan = GoodreadsSeriesRetirement.new.plan.index_by { |e| e.series.name }

    assert_equal [ [ "Cordelia Vorkosigan", 1 ], [ "Miles Vorkosigan", 1 ] ], plan["Vorkosigan Saga"].rows.map { |r| [ r.series_name, r.series_num ] }
    assert plan["Vorkosigan Saga"].clean?
    assert_not plan["Empyrion"].clean?
    assert_equal 3, Series.count
  end

  test "Goodreads' series go and their books are in ISFDB's; one with a book ISFDB files nowhere stays unless named" do
    # the old wishlist's table still points at one (Foreigner, 2026-12-29)
    Series.connection.exec_insert("INSERT INTO wishlist_items (title, series_id, created_at, updated_at) VALUES ('Barrayar', #{@saga.id}, now(), now())")
    assert_equal [ 1, 2, 1 ], GoodreadsSeriesRetirement.new.run

    assert_not Series.exists?(@saga.id)
    assert_equal [ [ "Cordelia Vorkosigan", 1 ] ], @shards.work_series.reload.map { |ws| [ ws.series.name, ws.position ] }
    assert_equal 2, @quiet.work_series.sole.position
    assert Series.exists?(@alone.id)

    GoodreadsSeriesRetirement.new.run(drop: [ @alone.id ])
    assert_not Series.exists?(@alone.id)
    assert_empty @homeless.work_series.reload
  end
end
