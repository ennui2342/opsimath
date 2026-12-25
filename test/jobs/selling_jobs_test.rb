require "test_helper"

# The selling jobs, each run whole against a stubbed eBay.
class SellingJobsTest < ActiveJob::TestCase
  include JobTestHelper

  TRADING = "https://api.ebay.com/ws/api.dll".freeze
  READING = { "title" => "Norstrilia", "author" => "Cordwainer Smith", "condition" => "good", "spine_width_mm" => 15, "faults" => [ "spine creasing" ],
              "value_notes" => [], "description" => "Del Rey 1978." }.freeze

  setup do
    SellingSettings.current.update!(large_letter_pence: 200, small_parcel_pence: 350, minimum_pence: 100, cut_percent: 10, cut_every_days: 14,
                                    floor_days: 30, postcode: "AB1 2CD", town: "Somewhere")
    EbayAccount.create!(environment: Ebay::Environment.name, username: "mark", refresh_token: "r", access_token: "a",
                        access_token_expires_at: 1.hour.from_now, merchant_location_key: "opsimath-home",
                        fulfillment_policy_ids: { "large_letter" => "FL", "small_parcel" => "FS" }, return_policy_id: "R", payment_policy_id: "P")
  end

  def item(**attrs)
    SaleItem.create!(status: "identified", title: "Norstrilia", author: "Cordwainer Smith", publisher: "Del Rey", publish_date: "1978-11",
                     binding: "pb", page_count: 277, provider: "isfdb", provider_id: "564", condition: "good", description: "Del Rey 1978.",
                     postage_class: "large_letter", price: 899, start_price: 899, floor_price: 500, **attrs)
  end

  # eBay's Trading API, answering each call by name with this XML inside its response.
  def stub_trading(**answers)
    stub_request(:post, TRADING).to_return do |request|
      call = request.headers.find { |k, _| k.casecmp?("X-Ebay-Api-Call-Name") }.last
      { status: 200, body: %(<?xml version="1.0"?><#{call}Response xmlns="urn:ebay:apis:eBLBaseComponents"><Ack>Success</Ack>#{answers.fetch(call.to_sym)}</#{call}Response>) }
    end
  end

  def comparables = [ ebay_summary("1", "Norstrilia Cordwainer Smith", price: "9.00"), ebay_summary("2", "Norstrilia by Cordwainer Smith", price: "11.00") ]

  test "photographed: Claude's reading, comparables from eBay, and a price" do
    book = item(status: "photographed", price: nil, start_price: nil, floor_price: nil, condition: nil, catalogue_link: { "from_edition" => 1 })

    replacing(Selling::Reader, :ready?, -> { true }) do
      replacing(Selling::Reader, :read, ->(_item) { READING }) do
        with_ebay_search(*comparables) { SaleItemPrepareJob.perform_now(book) }
      end
    end

    book.reload
    assert_equal [ "identified", "good", 2 ], [ book.status, book.condition, book.ebay_listings.size ]
    assert_operator book.price, :>, 0
  end

  test "faults corrected: graded again, his own price kept" do
    book = item(reading: READING, reassessing_since: Time.current)

    replacing(Selling::Reader, :reassess, ->(_item, grade: nil) { READING.merge("condition" => "acceptable", "description" => "Worn.") }) do
      with_ebay_search { SaleItemReassessJob.perform_now(book, keep_price: true) }
    end

    assert_equal [ "acceptable", "Worn.", 899, nil ], book.reload.values_at(:condition, :description, :price, :reassessing_since)
  end

  test "listed on eBay; a book that isn't ready says why instead" do
    stub_trading(AddFixedPriceItem: "<ItemID>168999</ItemID>")
    book = item
    unready = item(description: nil)

    SaleListJob.perform_now(book)
    SaleListJob.perform_now(unready)

    assert_equal %w[listed 168999], book.reload.values_at(:status, :ebay_listing_id)
    assert_match(/Not listed: .*isn't ready/, unready.reload.note)
  end

  test "nightly: comparables refreshed, and a book unsold for a fortnight cut in price" do
    stub_trading(ReviseFixedPriceItem: "")
    book = item(status: "listed", ebay_listing_id: "168999", ebay_sku: "opsimath-1", listed_at: 20.days.ago, price_changed_at: 20.days.ago)

    with_ebay_search(*comparables) { SellingNightlyJob.perform_now }

    assert_equal 2, book.ebay_listings.reload.size
    assert_operator book.reload.price, :<, 899
    assert_requested :post, TRADING
  end

  test "orders: a sale marks the book sold and tells Mark" do
    book = item(status: "listed", ebay_listing_id: "168999", ebay_sku: "opsimath-1")
    order = { orderId: "12-345", creationDate: "2026-12-20T10:00:00.000Z", lineItems: [ { sku: "opsimath-1", lineItemId: "9", lineItemCost: { value: "8.99" } } ],
              fulfillmentStartInstructions: [ { shippingStep: { shipTo: { fullName: "A Buyer", contactAddress: { city: "Leeds", countryCode: "GB" } } } } ] }
    stub_request(:get, %r{\Ahttps://api\.ebay\.com/sell/fulfillment/v1/order\?}).to_return(status: 200, body: { orders: [ order ] }.to_json)
    stub_request(:get, "https://api.ebay.com/sell/fulfillment/v1/order/12-345").to_return(status: 200, body: { orderFulfillmentStatus: "NOT_STARTED" }.to_json)

    sent = capturing_notifications { assert_equal 1, SellingOrdersJob.perform_now }

    assert_equal [ "sold", 899 ], book.reload.values_at(:status, :sold_price)
    assert_equal "Sold: Norstrilia", sent.sole.title
  end

  test "import: a listing made in the eBay app comes under selling" do
    stub_trading(
      GetMyeBaySelling: "<ActiveList><ItemArray><Item><ItemID>555</ItemID><Title>Marrow Robert Reed</Title><ListingType>FixedPriceItem</ListingType>" \
                        "<SellingStatus><CurrentPrice>4.50</CurrentPrice></SellingStatus></Item></ItemArray>" \
                        "<PaginationResult><TotalNumberOfPages>1</TotalNumberOfPages></PaginationResult></ActiveList>",
      GetItem: "<Item><ConditionID>5000</ConditionID><Description>Orbit 2001.</Description><ItemSpecifics>" \
               "<NameValueList><Name>Book Title</Name><Value>Marrow</Value></NameValueList>" \
               "<NameValueList><Name>Author</Name><Value>Robert Reed</Value></NameValueList></ItemSpecifics></Item>"
    )
    stub_isfdb("/search", [])
    stub_request(:get, /openlibrary\.org/).to_return(status: 200, body: { docs: [], entries: [] }.to_json)

    SaleImportJob.perform_now

    assert_equal [ "Marrow", 450, "good", "listed" ], SaleItem.find_by!(ebay_listing_id: "555").values_at(:title, :price, :condition, :status)
    assert_match(/Brought 1 eBay listing/, CatalogueEvent.find_by!(kind: "sales_imported").summary)
  end
end
