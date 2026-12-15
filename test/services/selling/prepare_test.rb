require "test_helper"

module Selling
  class PrepareTest < ActiveSupport::TestCase
    class FakeReader
      def initialize(reading) = @reading = reading
      def ready? = true
      def read(_item) = @reading
    end

    class FakeIdentify
      def initialize(found) = @found = found

      def run(item)
        return nil unless @found

        item.update!(provider: "isfdb", provider_id: "564", title: "Norstrilia", author: "Cordwainer Smith", binding: "pb", page_count: 277)
        true
      end
    end

    class FakeComparables
      def initialize(prices) = @prices = prices

      def run(item)
        @prices.each_with_index do |p, i|
          item.ebay_listings.find_or_create_by!(ebay_item_id: "v1|#{i}|0") do |l|
            l.assign_attributes(title: "Norstrilia Cordwainer Smith", price: p, shipping: 0, condition: "Good", buying_options: [ "FIXED_PRICE" ],
                                found_by: "keyword", identified_by: "cover", first_seen_at: Time.current, last_seen_at: Time.current)
          end
        end
      end
    end

    READING = { "title" => "Norstrilia", "author" => "Cordwainer Smith", "format" => "mass-market paperback", "spine_width_mm" => 15,
                "condition" => "good", "faults" => [ "spine creasing" ], "value_notes" => [ "first printing" ],
                "description" => "Del Rey 1978.", "identification_confidence" => "high" }.freeze

    setup do
      SellingSettings.current.update!(large_letter_pence: 200, minimum_pence: 500)
      @item = SaleItem.create!(status: "photographed")
    end

    def prepare(found: true, prices: [ 1000, 1200 ], reading: READING)
      Prepare.new(reader: FakeReader.new(reading), identify: FakeIdentify.new(found), comparables: FakeComparables.new(prices)).run(@item)
      @item.reload
    end

    test "a book started from his catalogued edition keeps its printing: the photos only grade it" do
      @item.update!(catalogue_link: { "from_edition" => 1, "mine" => true }, provider: "isfdb", provider_id: "564", title: "Norstrilia",
                    publisher: "Del Rey / Ballantine", binding: "pb")
      identify = FakeIdentify.new(false) # would find nothing, and isn't asked

      Prepare.new(reader: FakeReader.new(READING), identify:, comparables: FakeComparables.new([ 1000, 1100 ])).run(@item)

      assert_equal "identified", @item.reload.status
      assert_equal "Del Rey / Ballantine", @item.publisher
    end

    test "read, identified, graded, posted as a Large Letter, priced: ready for review" do
      prepare

      assert_equal [ "identified", "good", "large_letter", 799 ], [ @item.status, @item.condition, @item.postage_class, @item.price ]
      assert_equal [ "spine creasing" ], @item.faults
      assert_equal [ "starting price" ], @item.price_changes.map(&:reason)
      assert @item.ready?
    end

    test "worth under the minimum: to donate" do
      prepare(prices: [ 500, 550 ])

      assert_equal "donate", @item.status
    end

    test "a signed copy priced as an ordinary one under the minimum isn't donated: Mark prices it" do
      prepare(prices: [ 500, 550 ], reading: READING.merge("value_notes" => [ "signed by the author on the title page" ]))

      assert_equal [ "identified", nil ], [ @item.status, @item.price ]
      assert_match "Signed by the author on the title page — ordinary copies go for about £5.00 delivered", @item.note
      assert_not @item.ready? # no price until he sets one
    end

    test "a signed copy priced above the minimum keeps the price, with a note to check it" do
      prepare(reading: READING.merge("value_notes" => [ "signed" ]))

      assert_equal [ "identified", 799 ], [ @item.status, @item.price ]
      assert_match "Priced as an ordinary copy, but: signed", @item.note
    end

    test "no printing found, or nothing to price by: a note saying so" do
      prepare(found: false)
      assert_equal "problem", @item.status
      assert_match "choose it by hand", @item.note

      @item.update!(status: "photographed")
      prepare(prices: [])
      assert_equal "identified", @item.status
      assert_match "set a price", @item.note
    end

    test "without an Anthropic key the book waits, photographed" do
      reader = FakeReader.new(READING)
      def reader.ready? = false

      Prepare.new(reader:, identify: FakeIdentify.new(true), comparables: FakeComparables.new([])).run(@item)

      assert_equal "photographed", @item.reload.status
    end
  end

  class IdentifyTest < ActiveSupport::TestCase
    def edition(id, publisher:, date:, binding: "pb", isbn13: nil, provider: "isfdb")
      Providers::Edition.new(provider:, id:, work_id: "1457", title: "Norstrilia", isbn13:, publisher:, binding:, publish_date: date,
                             page_count: 277, author_names: [ "Cordwainer Smith" ])
    end

    test "the printing whose publisher, year and format the book shows wins; the rest are kept to choose from" do
      item = SaleItem.create!(status: "photographed", reading: { "title" => "Norstrilia", "author" => "Cordwainer Smith",
                                                                  "publisher" => "Del Rey", "year" => 1978, "format" => "mass-market paperback" })
      identify = Identify.new(compare: nil)
      choices = [ edition("1", publisher: "Gollancz", date: "2008"), edition("2", publisher: "Del Rey / Ballantine", date: "1978-11"),
                  edition("3", publisher: "Del Rey / Ballantine", date: "1975-05") ]
      identify.define_singleton_method(:editions_for) { |_query| choices }

      identify.run(item)

      assert_equal [ "2", "Del Rey / Ballantine", "1978-11", "Cordwainer Smith" ], [ item.provider_id, item.publisher, item.publish_date, item.author ]
      assert_equal %w[2 3 1], item.candidates.map { |c| c["id"] }

      Identify.choose(item, 1)
      assert_equal "3", item.reload.provider_id
    end

    test "without an ISBN, printings of the book read come first: not the author's other books" do
      identify = Identify.new(compare: nil)
      identify.define_singleton_method(:editions_for) do |_query|
        [ Providers::Edition.new(provider: "isfdb", id: "1", title: "Out of the Dead City", publisher: "Sphere", publish_date: "1968"),
          Providers::Edition.new(provider: "isfdb", id: "2", title: "The Jewels of Aptor", publisher: "Sphere", publish_date: "1968") ]
      end

      assert_equal [ "2" ], identify.candidates({ "title" => "Jewels of Aptor", "author" => "Samuel R. Delany" }).map(&:id)
    end

    test "with an ISBN, only the printings carrying it" do
      identify = Identify.new(compare: nil)
      identify.define_singleton_method(:editions_for) do |_query|
        [ Providers::Edition.new(provider: "isfdb", id: "9", isbn13: "9780345275585"), Providers::Edition.new(provider: "isfdb", id: "8", isbn13: "9780000000000") ]
      end

      assert_equal [ "9" ], identify.candidates({ "isbn" => "978-0-345-27558-5" }).map(&:id)
    end
  end
end
