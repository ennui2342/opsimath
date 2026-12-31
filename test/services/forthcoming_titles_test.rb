require "test_helper"

class ForthcomingTitlesTest < ActiveSupport::TestCase
  setup do
    @work = Work.create!(title: "The Second Corey", literary_form: "novel", field_sources: { "title" => "googlebooks" })
    @work.create_want!(seed_isbns: [ "9780316290357" ])
    @work.work_identifiers.create!(id_type: "googlebooks_work", value: "The Second Corey|James Corey")
  end

  def printing(id, title, isbn: "9780316290357", provider: "googlebooks", date: 1.year.from_now.to_date.iso8601)
    @work.provider_editions.create!(provider:, provider_id: id, title:, isbn13: isbn, publish_date: date, provider_work_id: "#{title}|James Corey")
  end

  test "a wanted book renamed before it's out takes its new title, and is found by it from then on" do
    printing("a", "Iron Tide")

    assert_equal 1, ForthcomingTitles.run
    assert_equal [ "Iron Tide", "googlebooks" ], [ @work.reload.title, @work.field_sources["title"] ]
    assert_includes @work.work_identifiers.pluck(:value), "Iron Tide|James Corey"
    assert_includes @work.work_alternate_titles.pluck(:title), "The Second Corey"
    assert_equal "Work retitled: “The Second Corey” → Google Books' “Iron Tide”", CatalogueEvent.find_by!(kind: "retitled").summary
    assert_equal 0, ForthcomingTitles.run
  end

  test "left alone while anything of its provider's still has the old title, or the ISBN isn't the one it was wanted by" do
    printing("a", "Iron Tide")
    old = printing("b", "The Second Corey", isbn: "9780000000019")
    assert_equal 0, ForthcomingTitles.run

    old.destroy!
    @work.want.update!(seed_isbns: [ "9780000000026" ])
    assert_equal 0, ForthcomingTitles.run
  end

  test "not once it's out, on ISFDB, or titled by Mark; nor for a placeholder" do
    row = printing("a", "Iron Tide")
    row.update!(publish_date: "2020")
    assert_equal 0, ForthcomingTitles.run

    row.update!(publish_date: 1.year.from_now.to_date.iso8601, title: "Untitled Corey 2")
    assert_equal 0, ForthcomingTitles.run

    row.update!(title: "Iron Tide")
    @work.update!(field_sources: { "title" => "manual" })
    assert_equal 0, ForthcomingTitles.run

    @work.update!(field_sources: { "title" => "googlebooks" })
    @work.work_identifiers.create!(id_type: "isfdb_title", value: "1")
    assert_equal 0, ForthcomingTitles.run
  end
end
