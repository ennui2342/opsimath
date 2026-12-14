require "test_helper"

module Selling
  # A sale book's place in the catalogue (docs/SELLING.md, "The catalogue").
  class CatalogueLinkTest < ActiveSupport::TestCase
    setup do
      @work = Work.create!(title: "Beloved Son", literary_form: "novel")
      @work.work_identifiers.create!(id_type: "isfdb_title", value: "8308", source: "test")
      @sphere = edition("Sphere", "1980", isfdb: "300")
      Copy.create!(edition: @sphere, disposition: "owned")
    end

    def edition(publisher, year, isfdb:)
      e = Edition.create!(publisher:, publish_date: year, format: "paperback")
      EditionContent.create!(work: @work, edition: e)
      e.edition_identifiers.create!(id_type: "isfdb", value: isfdb)
      e
    end

    def sale(provider_id:, status: "listed", title: "Beloved Son", work_id: "8308", publisher: "Pocket Books", **)
      card = { "provider" => "isfdb", "id" => provider_id, "work_id" => work_id, "title" => title, "publisher" => publisher,
               "publish_date" => "1979-04", "binding" => "pb", "author_names" => [ "George Turner" ], "score" => 6.0 }
      SaleItem.create!(status:, title:, author: "George Turner", provider: "isfdb", provider_id:, provider_work_id: work_id,
                       publisher:, publish_date: "1979-04", binding: "pb", candidates: [ card ], price: 249, sold_price: 249, **)
    end

    test "an older edition he deleted comes back as a replaced copy, beside the one he keeps" do
      item = sale(provider_id: "255325", work: @work)

      copy = CatalogueLink.link(item)

      assert_equal "replaced", copy.disposition
      assert_equal [ "isfdb", "255325" ], copy.edition.edition_identifiers.find_by(id_type: "isfdb").then { |i| [ i.id_type, i.value ] }
      assert_includes @work.editions.reload, copy.edition
      assert_equal({ "edition" => true, "copy" => true }, item.reload.catalogue_link)
    end

    test "a spare of the printing he keeps is a second copy of that edition; the edition is still his" do
      item = sale(provider_id: "300", work: @work)

      copy = CatalogueLink.link(item)

      assert_equal @sphere, copy.edition
      assert_equal %w[owned replaced], @sphere.copies.order(:id).map(&:disposition)
      assert_equal "owned", EditionHolding.status(@sphere.reload)
      assert_equal [ [ "Owned", :success ], [ "Spare on eBay £2.49", :default ], [ "TBR", :default ] ], Ui::EditionCardComponent.new(edition: @sphere).status_badges
    end

    test "his catalogue copy, when he's selling the one he has, becomes sold when it sells" do
      item = sale(provider_id: "300", work: @work, catalogue_link: { "mine" => true })
      copy = CatalogueLink.link(item)
      assert_equal [ @sphere.copies.first, "owned" ], [ copy, copy.disposition ]
      assert_equal [ [ "Owned", :success ], [ "On eBay £2.49", :default ], [ "TBR", :default ] ], Ui::EditionCardComponent.new(edition: @sphere.reload).status_badges

      item.update!(status: "sold", sold_price: 299)
      copy.update!(disposition: "sold") # as Orders#sold! does for his own copy
      assert_equal [ [ "Sold £2.99", :default ] ], Ui::EditionCardComponent.new(edition: @sphere.reload).status_badges
    end

    test "a book never catalogued is added, owned until it sells; already sold, it goes in sold" do
      item = sale(provider_id: "999", work_id: "777", title: "Space Relations", publisher: "Orbit", status: "posted")

      copy = CatalogueLink.link(item)

      assert_equal "sold", copy.disposition
      assert_equal "Space Relations", item.reload.work.title
      assert_equal "777", item.work.work_identifiers.find_by(id_type: "isfdb_title").value
      assert_equal({ "work" => true, "edition" => true, "copy" => true }, item.catalogue_link)
    end

    test "choosing another printing takes away what linking added" do
      item = sale(provider_id: "255325", work: @work)
      CatalogueLink.link(item)

      assert_difference -> { Edition.count } => -1, -> { Copy.count } => -1 do
        CatalogueLink.unlink(item.reload)
      end
      assert_nil item.reload.copy
      assert_equal [ @sphere ], @work.editions.reload.to_a
    end

    test "setting the edition not mine keeps a copy that was sold" do
      item = sale(provider_id: "300", work: @work, status: "posted")
      spare = CatalogueLink.link(item)

      EditionHolding.update(@sphere, status: "not_mine")

      assert_equal [ spare ], @sphere.copies.reload.to_a
    end
  end
end
