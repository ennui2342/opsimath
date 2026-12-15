require "test_helper"

class SalesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in_as users(:one) }

  def photo = fixture_file_upload("cover.png", "image/png")

  test "the camera page; the first photo makes the book, the next add to it; done sends it to be prepared" do
    get new_sale_url
    assert_select "[data-controller=sale-camera] input[type=file][capture=environment]"

    post photos_sales_url, params: { photo: }, as: :multipart
    item = SaleItem.last
    assert_equal [ item.id, 1 ], response.parsed_body.values_at("id", "photos")

    post photos_sale_url(item), params: { photo: }
    assert_equal 2, item.reload.photos.count

    assert_enqueued_with(job: SaleItemPrepareJob, args: [ item ]) do
      post submit_sale_url(item), as: :json
    end
  end

  test "a replaced copy's sale starts with its printing known" do
    work = Work.create!(title: "Norstrilia", literary_form: "novel")
    edition = Edition.create!(publisher: "Del Rey", publish_date: "1978", format: "paperback")
    EditionContent.create!(work:, edition:)
    edition.edition_identifiers.create!(id_type: "isfdb", value: "564")
    copy = Copy.create!(edition:, disposition: "replaced")

    post photos_sales_url, params: { photo:, edition_id: edition.id }

    item = SaleItem.last
    assert_equal [ "isfdb", "564", "Norstrilia", "pb", work, copy ], [ item.provider, item.provider_id, item.title, item.binding, item.work, item.copy ]
  end

  test "selling his own copy from the book page: linked to it from the start, so it's sold when it sells" do
    work = Work.create!(title: "The Burning Dark", literary_form: "novel")
    edition = Edition.create!(publisher: "Titan Books", publish_date: "2014", format: "paperback")
    EditionContent.create!(work:, edition:)
    copy = Copy.create!(edition:, disposition: "owned")

    get work_url(work)
    assert_select "a[href=?]", new_sale_path(edition_id: edition.id), text: "Sell this copy on eBay"

    post photos_sales_url, params: { photo:, edition_id: edition.id }
    item = SaleItem.last

    assert_equal copy, item.copy
    assert_equal({ "from_edition" => edition.id, "mine" => true }, item.catalogue_link)
    get work_url(work)
    assert_select "a[href=?]", sale_path(item), text: "Being sold"
  end

  test "the lists by tab, and the review page" do
    ready = SaleItem.create!(status: "identified", title: "Norstrilia", author: "Cordwainer Smith", price: 899, floor_price: 500,
                             condition: "good", description: "Read once.", postage_class: "large_letter", provider: "isfdb", provider_id: "1",
                             pricing: { "basis" => "same printing", "copies" => 4, "same_printing" => 3, "asking" => [ 1000 ], "target_total" => 1000 })
    SaleItem.create!(status: "sold", title: "Marrow", sold_price: 700, postage_class: "large_letter",
                     ship_to: { "name" => "A Buyer", "lines" => [ "1 High St", "Leeds", "LS1 1AA" ] })

    get sales_url
    assert_select "a[href=?]", sale_path(ready), text: /Norstrilia/
    get sales_url(tab: "to_post")
    assert_select "span", text: /Large Letter to A Buyer, Leeds LS1 1AA/

    get sale_url(ready)
    assert_response :success
    assert_select "p", text: /4 copies on eBay, 3 of this printing — priced from those/
  end

  test "Mark's corrections: condition, faults one a line, price in pounds, recorded as set by hand" do
    item = SaleItem.create!(status: "identified", title: "Norstrilia", price: 899, floor_price: 500)

    patch sale_url(item), params: { sale_item: { condition: "very_good", faults: "spine creasing\n\nprice sticker", price: "£9.49" } }

    item.reload
    assert_equal [ "very_good", [ "spine creasing", "price sticker" ], 949 ], [ item.condition, item.faults, item.price ]
    assert_equal [ "set by hand" ], item.price_changes.map(&:reason)
  end

  test "an imported listing's printing can be changed, its price kept" do
    item = SaleItem.create!(status: "listed", title: "All Flesh Is Grass", ebay_listing_id: "123", price: 1199, floor_price: 599,
                            provider: "isfdb", provider_id: "1",
                            candidates: [ { "provider" => "isfdb", "id" => "1", "title" => "All Flesh Is Grass", "publisher" => "Doubleday", "score" => 3 },
                                          { "provider" => "isfdb", "id" => "2", "title" => "All Flesh Is Grass", "publisher" => "Berkley", "score" => 2 } ])

    get sale_url(item)
    assert_select "summary", text: /Not this printing/

    post choose_printing_sale_url(item), params: { candidate: 1 }

    assert_equal [ "2", "Berkley", 1199 ], item.reload.values_at(:provider_id, :publisher, :price)
  end

  test "settings: the rules in pounds; the eBay steps" do
    get settings_selling_url
    assert_select "li", text: /Let opsimath sell as you/ # "Connect eBay", or waiting for keys where the credentials can't be read (CI)

    patch settings_selling_url, params: { large_letter_pence: "1.85", minimum_pence: "6", cut_percent: 15, postcode: "AB1 2CD" }

    settings = SellingSettings.current
    assert_equal [ 185, 600, 15, "AB1 2CD" ], [ settings.large_letter_pence, settings.minimum_pence, settings.cut_percent, settings.postcode ]
  end
end
