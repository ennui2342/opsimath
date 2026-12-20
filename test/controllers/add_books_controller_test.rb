require "test_helper"

class AddBooksControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one)
    isfdb = ENV.fetch("ISFDB_ADAPTER_URL") # the environment's own adapter URL — stubbed, never reached
    stub_request(:get, %r{https://covers\.test/.*}).to_return(status: 200, body: File.binread(Rails.root.join("test/fixtures/files/cover.png")),
                                                             headers: { "Content-Type" => "image/png" })
    pub = { "_isfdb_pub_id" => 55, "_isfdb_title_id" => 1911, "title" => "Crossfire", "authors" => [ "Nancy Kress" ],
            "publisher" => "Tor", "publish_date" => "2003-12", "binding" => "hc", "isbn_13" => "9780765304674", "isbn_10" => "",
            "cover_url" => "https://covers.test/55.png" }
    stub_request(:get, "#{isfdb}/search").with(query: hash_including({})).to_return(status: 200, body: [ pub ].to_json)
    stub_request(:get, "#{isfdb}/isbn/9780765304674/editions").to_return(status: 200, body: [ pub ].to_json)
    stub_request(:get, %r{openlibrary\.org/search\.json}).to_return(status: 200, body: { docs: [] }.to_json)
  end

  def found_token
    get add_book_url(q: "crossfire kress")
    css_select("a").map { |a| a["href"] }.find { |h| h.to_s.include?("found=") }.then { |h| Rack::Utils.parse_query(URI(h).query)["found"] }
  end

  test "the search box carries a barcode scanner, hidden until the browser has one" do
    get add_book_url

    assert_select "form[data-controller=barcode-scan]" do
      assert_select "button[hidden][data-action='barcode-scan#open']", text: "Scan barcode"
      assert_select "[data-barcode-scan-target=overlay][hidden] video"
    end
    assert_select "form[data-barcode-scan-secure-url-value=?][data-barcode-scan-autostart-value=false]",
                  "#{Rails.application.config.x.public_url}/add?scan=1"

    get add_book_url(scan: 1)
    assert_select "form[data-barcode-scan-autostart-value=true]"
  end

  test "a source that didn't answer is named on the page, not taken for an empty result" do
    stub_request(:get, "#{ENV.fetch("ISFDB_ADAPTER_URL")}/search").with(query: hash_including({})).to_return(status: 503)

    get add_book_url(q: "the second trip")

    assert_select "p[role=status]", text: /ISFDB didn't answer in time/
    assert_select "p", text: /\ANothing found for/
  end

  test "searched by ISBN: the printings with it come first, marked as yours" do
    isfdb = ENV.fetch("ISFDB_ADAPTER_URL")
    other = { "_isfdb_pub_id" => 54, "_isfdb_title_id" => 1911, "title" => "Crossfire", "authors" => [ "Nancy Kress" ],
              "publisher" => "Tor", "publish_date" => "2003-01", "binding" => "tp", "isbn_13" => "9780765300000", "cover_url" => "https://covers.test/54.png" }
    ours = { "_isfdb_pub_id" => 55, "_isfdb_title_id" => 1911, "title" => "Crossfire", "authors" => [ "Nancy Kress" ],
             "publisher" => "Tor", "publish_date" => "2003-12", "binding" => "hc", "isbn_13" => "9780765304674", "cover_url" => "https://covers.test/55.png" }
    stub_request(:get, "#{isfdb}/isbn/0765304678").with(query: hash_including({})).to_return(status: 200, body: [ ours ].to_json)
    stub_request(:get, "#{isfdb}/isbn/9780765304674/editions").to_return(status: 200, body: [ other, ours ].to_json)
    stub_request(:get, %r{openlibrary\.org/(isbn|api|search)}).to_return(status: 404)

    get add_book_url(q: "0765304678")
    link = css_select("a").map { |a| a["href"] }.find { |h| h.to_s.include?("found=") }
    assert_includes link, "isbn=0765304678"

    get link
    first_card = css_select("label").first
    assert_includes first_card.text, "Your ISBN"
    assert_includes first_card.text, "9780765304674"
  end

  test "the ISBN searched for marks its printings in 13-digit form too" do
    isfdb = ENV.fetch("ISFDB_ADAPTER_URL")
    ours = { "_isfdb_pub_id" => 55, "_isfdb_title_id" => 1911, "title" => "Crossfire", "authors" => [ "Nancy Kress" ],
             "publisher" => "Tor", "publish_date" => "2003-12", "binding" => "hc", "isbn_13" => "9780765304674", "cover_url" => "https://covers.test/55.png" }
    stub_request(:get, "#{isfdb}/isbn/9780765304674").with(query: hash_including({})).to_return(status: 200, body: [ ours ].to_json)
    stub_request(:get, %r{openlibrary\.org/(isbn|api|search)}).to_return(status: 404)

    get add_book_url(q: "978-0-7653-0467-4")
    get css_select("a").map { |a| a["href"] }.find { |h| h.to_s.include?("found=") }

    assert_includes css_select("label").first.text, "Your ISBN"
  end

  test "search shows each work with choose-edition and want-it" do
    get add_book_url(q: "crossfire kress")

    assert_response :success
    assert_select "p", text: "Crossfire"
    assert_select "a", text: "Choose edition"
    assert_select "button", text: "Want it"
  end

  test "choose the edition, own it and say it's read: work, edition, copy and reading" do
    token = found_token
    get add_book_editions_url(found: token)
    assert_response :success
    card = css_select("input[type=radio][name=card]").sole["value"]

    post add_book_url, params: { found: token, card:, holding: "mine", reading_status: "read",
                                 date_started: "2026-09-30", date_finished: "2026-11-01", rating: "5" }

    work = Work.find_by!(title: "Crossfire")
    assert_redirected_to work_path(work)
    edition = work.editions.sole
    assert_equal [ "Tor", "hardcover" ], [ edition.publisher, edition.format ]
    assert edition.copies.sole.owned?
    reading = work.readings.sole
    assert_equal [ "completed", 5, Date.new(2026, 9, 30), Date.new(2026, 11, 1) ],
                 [ reading.status, reading.rating.to_i, reading.date_started, reading.date_finished ]
  end

  test "a read with no start date keeps none; reading now starts today; a start after the finish isn't added" do
    work = Work.create!(title: "Crossfire", literary_form: "novel")
    work.provider_editions.create!(provider: "isfdb", provider_id: "55", publisher: "Tor", binding: "hc", isbn13: "9780765304674")
    get add_book_editions_url(work_id: work.id)
    assert_select "input[name=date_started]:not([value])"
    card = css_select("input[type=radio][name=card]").sole["value"]

    post add_book_url, params: { work_id: work.id, card:, holding: "not_mine", reading_status: "read", date_started: "", date_finished: "2026-11-01" }
    assert_nil work.readings.sole.date_started

    post add_book_url, params: { work_id: work.id, card:, holding: "not_mine", reading_status: "reading", date_started: "" }
    assert_equal Date.current, work.readings.find_by!(status: "reading").date_started

    assert_no_difference -> { Edition.count } do
      post add_book_url, params: { work_id: work.id, card:, holding: "not_mine", reading_status: "read",
                                   date_started: "2026-12-01", date_finished: "2026-11-01" }
    end
    assert_match(/before the start date/, flash[:alert])
  end

  test "want it: the work on the wishlist, no edition" do
    post add_book_url, params: { found: found_token, intent: "want" }

    work = Work.find_by!(title: "Crossfire")
    assert work.want
    assert_empty work.editions
  end

  test "a wanted book's edition picker reads its known editions, then getting it retires the want" do
    want = create_want(title: "Crossfire", author: "Nancy Kress")
    want.work.provider_editions.create!(provider: "isfdb", provider_id: "55", publisher: "Tor", binding: "hc", isbn13: "9780765304674")

    get add_book_editions_url(work_id: want.work_id)
    card = css_select("input[type=radio][name=card]").sole["value"]
    post add_book_url, params: { work_id: want.work_id, card:, holding: "mine" }

    assert_redirected_to work_path(want.work)
    assert_not Want.exists?(want.id)
    assert_equal 1, want.work.reload.editions.count
  end

  test "a catalogued work's picker fetches every Open Library work id it holds" do
    work = Work.create!(title: "Crossfire", literary_form: "novel")
    %w[OL1W OL2W].each { |id| work.work_identifiers.create!(id_type: "openlibrary_work", value: id) }
    %w[OL1W OL2W].each_with_index do |id, i|
      stub_request(:get, "https://openlibrary.org/works/#{id}/editions.json").with(query: hash_including({}))
        .to_return(status: 200, body: { entries: [ { key: "/books/OL#{i}M", publishers: [ "Pub #{i}" ], isbn_13: [ "978076530467#{i}" ] } ] }.to_json)
    end

    get add_book_editions_url(work_id: work.id)

    assert_select "input[type=radio][name=card]", 2
  end

  test "a book you already have: the new edition is alongside, replaces one you own, or isn't yours" do
    work = Work.create!(title: "Crossfire", literary_form: "novel")
    old = Edition.create!(publisher: "Pan", publish_date: "1978")
    EditionContent.create!(work:, edition: old)
    Copy.create!(edition: old, disposition: "owned")
    work.provider_editions.create!(provider: "isfdb", provider_id: "55", publisher: "Tor", binding: "hc", isbn13: "9780765304674")

    get add_book_editions_url(work_id: work.id)
    assert_select "input[name=holding][value=mine][checked]"
    assert_select "label", text: /it replaces my Pan 1978/
    card = css_select("input[type=radio][name=card]").sole["value"]

    post add_book_url, params: { work_id: work.id, card:, holding: "replaces:#{old.id}" }
    assert_equal "replaced", EditionHolding.status(old)
    assert_equal "owned", EditionHolding.status(work.editions.where.not(id: old.id).sole)

    post add_book_url, params: { work_id: work.id, card:, holding: "not_mine", read_from: "library", reading_status: "read" }
    newest = work.editions.order(:id).last
    assert_equal "not_mine", EditionHolding.status(newest)
    assert_equal "library", newest.readings.sole.source
  end

  test "a tampered or expired token is refused" do
    post add_book_url, params: { found: "nonsense", intent: "want" }

    assert_redirected_to add_book_path
    assert_equal 0, Want.count
  end
end
