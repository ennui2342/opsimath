require "test_helper"

module Selling
  class IdentifyTest < ActiveSupport::TestCase
    # Hothouse, sold 2025-12-07: a search found the collections it's in
    # first, and The Male Response won on publisher and year.
    test "a book Mark has catalogued is one of its known printings, without a search" do
      work = Work.create!(title: "Hothouse", literary_form: "novel")
      work.work_contributors.create!(contributor: Contributor.for_name!("Brian W. Aldiss"), role: "author", display_order: 0)
      known = { provider: "isfdb", work_id: work.id, title: "Hothouse", binding: "pb", provider_work_id: "1200" }
      ProviderEdition.create!(**known, provider_id: "264993", publisher: "Four Square Books", publish_date: "1964")
      ProviderEdition.create!(**known, provider_id: "826670", publisher: "Panther / Granada", publish_date: "1979")
      ProviderEdition.create!(**known, provider_id: "9", publisher: "Kindle", publish_date: "2012", binding: "ebook")
      item = SaleItem.create!(status: "posted", reading: { "title" => "Hothouse", "author" => "Brian Aldiss", "publisher" => "Granada", "year" => 1979,
                                                         "format" => "mass-market paperback" })

      chosen = Identify.new(compare: nil).run(item)

      assert_equal "826670", chosen.id
      assert_equal work, item.reload.work
      assert_equal %w[826670 264993], item.candidates.map { |c| c["id"] }
    end

    test "an imprint is its publisher, and any of a joint imprint counts" do
      identify = Identify.new(compare: nil)
      assert identify.send(:same_publisher?, "Bantam Spectra", "Bantam")
      assert identify.send(:same_publisher?, "Roc UK", "Roc")
      assert identify.send(:same_publisher?, "Panther / Granada", "Granada")
      assert_not identify.send(:same_publisher?, "Signet / New American Library", "Granada")
      assert_not identify.send(:same_publisher?, "Pan Books", "Panther")
    end
  end
end
