require "test_helper"

class FindsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one)
    [ "The Birthgrave", "Volkhavaar" ].each_with_index do |title, i|
      want = create_want(title:, author: "Tanith Lee")
      author_dead!(want, "2015")
      add_printing(want, 10 + i, binding: "pb", publish_date: "1979", publisher: "Orbit", cover_group: (10 + i).to_s)
      now = Time.current
      want.work.ebay_listings.create!(ebay_item_id: "x#{i}", title:, url: "https://www.ebay.co.uk/itm/x#{i}", price: 500 + i, shipping: 0, seller: "shelf & life",
                                      found_by: "keyword", matched_pub_ids: [ 10 + i ], identified_by: "cover", first_seen_at: now, last_seen_at: now)
    end
  end

  test "sellers with two books wanted are listed though neither is a find, and each has a page" do
    get finds_path
    assert_match "No finds just now", response.body

    get finds_path(show: "few")
    assert_select "[data-few] article", 2

    get finds_path(by: "seller")
    assert_select "[data-seller] a[href=?]", finds_path(seller: "shelf & life"), /2 books you want, from £5\.00/

    get finds_path(seller: "shelf & life")
    assert_select "article", 2
    assert_select "article", /The only copy of this cover for sale/

    get finds_path(seller: "gone")
    assert_response :success
    assert_match "No longer two or more books", response.body
  end
end
