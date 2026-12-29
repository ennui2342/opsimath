require "test_helper"

class SeriesParentsTest < ActiveSupport::TestCase
  def parents(*rows)
    stub_request(:post, "#{ENV.fetch('ISFDB_ADAPTER_URL')}/series/parents")
      .to_return(status: 200, body: { series: rows.map { |id, name, parent_id, position| { id:, name:, parent_id:, parent_position: position } } }.to_json)
  end

  test "a series gets the bigger one it's in, added if it isn't here; every one above it too" do
    wax = Series.create!(name: "Wax and Wayne", isfdb_series_id: 3)
    Series.create!(name: "Mark's own")
    parents([ 1, "Cosmere", nil, nil ], [ 2, "Mistborn", 1, nil ], [ 3, "Wax and Wayne", 2, 2 ])

    assert_equal 2, SeriesParents.run
    assert_equal [ "Mistborn", "Cosmere" ], wax.reload.ancestors.map(&:name)
    assert_equal 2, wax.parent_position
    assert_requested :post, /parents/, body: { ids: [ 3 ] }.to_json
    assert_equal 0, SeriesParents.run
  end

  test "ISFDB files going round in a circle are followed once" do
    a = Series.create!(name: "A", isfdb_series_id: 1)
    parents([ 1, "A", 2, nil ], [ 2, "B", 1, nil ])

    SeriesParents.run
    assert_equal [ "B" ], a.reload.ancestors.map(&:name)
  end

  test "an adapter that doesn't know yet changes nothing" do
    Series.create!(name: "A", isfdb_series_id: 1)
    stub_request(:post, "#{ENV.fetch('ISFDB_ADAPTER_URL')}/series/parents").to_return(status: 405)

    assert_equal 0, SeriesParents.run
  end
end
