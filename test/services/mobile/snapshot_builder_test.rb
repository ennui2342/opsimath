require "test_helper"
require "sqlite3"

module Mobile
  class SnapshotBuilderTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    PNG = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")

    setup do
      @work = Work.create!(title: "Neuromancer", literary_form: "novel", original_publication_year: 1984)
      WorkContributor.create!(work: @work, contributor: Contributor.create!(name: "William Gibson"), role: "author", display_order: 0)
      @edition = Edition.create!(format: "paperback", publisher: "Ace Books", publish_date: "1984", page_count: 271, cover_artist: "Bruce Pennington")
      EditionContent.create!(work: @work, edition: @edition)
      EditionIdentifier.create!(edition: @edition, id_type: "isbn13", value: "9780441569595")
      EditionIdentifier.create!(edition: @edition, id_type: "isfdb", value: "55210")
      @edition.cover_image.attach(io: StringIO.new(PNG), filename: "c.png", content_type: "image/png")
      Copy.create!(edition: @edition, disposition: "owned")

      @wishlist = create_want(title: "Vagabonds", author: "Hao Jingfang", isbns: [ "9781534422087", "1534422080" ],
                              external_ids: { "goodreads" => "49454725" })
    end

    def build_and_open
      @result = SnapshotBuilder.build(version: 7)
      @path = Tempfile.new([ "snap", ".sqlite3" ]).path
      IO.copy_stream(@result.io, @path)
      db = SQLite3::Database.new(@path)
      db.results_as_hash = true
      db
    end

    teardown { @result&.io&.close }

    test "a magazine's whole run is in it, gaps too; an issue only ever an ebook isn't" do
      magazine = interzone
      Periodicals::Filing.own!([ issue(94) ])
      issue(95).update!(wish: "wanted")
      db = build_and_open
      assert_equal [ "Interzone", "interzone" ], db.execute("SELECT * FROM magazines").sole.values_at("name", "names")
      rows = db.execute("SELECT * FROM magazine_issues ORDER BY id")
      assert_equal [ %w[94 owned], %w[95 wanted], %w[262 missing] ], rows.map { |r| r.values_at("number", "status") }
      assert_equal [ "work:#{issue(94).work_id}", nil, nil ], rows.map { |r| r["entry_id"] }
      assert_equal [ magazine.id ], rows.map { |r| r["magazine_id"] }.uniq
    end

    test "one entry per work and wishlist item, with search columns" do
      db = build_and_open
      assert_equal 2, @result.entry_count

      work = db.execute("SELECT * FROM entries WHERE kind = 'work'").first
      assert_equal "work:#{@work.id}", work["id"]
      assert_equal "William Gibson", work["authors"]
      assert_equal 1, work["owned"]
      assert_equal 0, work["wishlisted"]
      assert_equal "neuromancer", work["search_title"]

      wl = db.execute("SELECT * FROM entries WHERE kind = 'wishlist'").first
      assert_equal "Vagabonds", wl["title"]
      assert_equal "9781534422087", wl["isbn13"]
      assert_equal "49454725", wl["goodreads"]
      assert_equal 1, wl["wishlisted"]
    end

    test "owned editions hang off the work entry, carrying ISBNs, page count, disposition and linkable ids" do
      db = build_and_open
      editions = db.execute("SELECT entry_id, publisher, page_count, disposition, cover_artist, reading_status, isbn13, isfdb, goodreads FROM editions")
      assert_equal 1, editions.size
      assert_equal "work:#{@work.id}", editions.first["entry_id"]
      assert_equal "Ace Books", editions.first["publisher"]
      assert_equal 271, editions.first["page_count"]
      assert_equal "owned", editions.first["disposition"]
      assert_equal "Bruce Pennington", editions.first["cover_artist"]
      assert_equal "tbr", editions.first["reading_status"]
      assert_equal "9780441569595", editions.first["isbn13"]
      assert_equal "55210", editions.first["isfdb"]
      assert_nil editions.first["goodreads"]
    end

    test "an edition whose ISFDB cover we're waiting for is marked, for the pocket card" do
      assert_equal 0, build_and_open.execute("SELECT cover_pending FROM editions").first["cover_pending"]
      @work.provider_editions.create!(provider: "isfdb", provider_id: "55210", cover_url: "https://www.isfdb.org/wiki/images/5/50/A.jpg")
      @edition.cover_image.purge
      assert_equal 1, build_and_open.execute("SELECT cover_pending FROM editions").first["cover_pending"]
    end

    test "an audiobook's narrator is in its edition row, for the pocket card's detail line" do
      @edition.update!(format: "audiobook", narrator: "Andrew Kishino")
      assert_equal "Andrew Kishino", build_and_open.execute("SELECT narrator FROM editions").first["narrator"]
    end

    test "a retired edition is exported as a card and indexed against its own edition_id" do
      retired = Edition.create!(publisher: "Grafton UK")
      EditionContent.create!(work: @work, edition: retired)
      EditionIdentifier.create!(edition: retired, id_type: "isbn13", value: "9780586213872")
      Copy.create!(edition: retired, disposition: "replaced")

      db = build_and_open

      rows = db.execute("SELECT publisher, disposition FROM editions WHERE entry_id = ? ORDER BY disposition", "work:#{@work.id}")
      assert_equal [ [ "Ace Books", "owned" ], [ "Grafton UK", "replaced" ] ], rows.map { |r| [ r["publisher"], r["disposition"] ] }

      # scanning the retired printing resolves to the work with its own card matched
      row = db.execute("SELECT entry_id, edition_id FROM isbn_index WHERE isbn13 = ?", "9780586213872").first
      assert_equal "work:#{@work.id}", row["entry_id"]
      assert_equal retired.id, row["edition_id"]
    end

    test "embeds the :thumb as a WebP BLOB, and caches it in MobileThumb" do
      db = build_and_open
      thumb = db.execute("SELECT thumb FROM editions").first["thumb"]
      assert thumb.is_a?(String)
      assert thumb.start_with?("RIFF"), "expected a WebP (RIFF) blob"

      key = @edition.cover_image.variant(:thumb).processed.key
      assert_equal thumb, MobileThumb.fetch([ key ])[key], "the miss should have backfilled the cache"
    end

    test "a cached MobileThumb is used verbatim, without re-downloading the blob" do
      key = @edition.cover_image.variant(:thumb).processed.key
      MobileThumb.store(key, "CACHED BYTES")

      db = build_and_open
      thumb = db.execute("SELECT thumb FROM editions").first["thumb"]
      assert_equal "CACHED BYTES".b, thumb
    end

    test "isbn_index folds every ISBN to ISBN-13 for exact lookup" do
      db = build_and_open
      rows = db.execute("SELECT isbn13, entry_id, edition_id FROM isbn_index ORDER BY isbn13")
        .map { |r| [ r["isbn13"], r["entry_id"], r["edition_id"] ] }
      assert_equal [
        [ "9780441569595", "work:#{@work.id}", @edition.id ],
        [ "9781534422087", "wishlist:#{@wishlist.id}", nil ]
      ], rows
    end

    test "the editions ISFDB knows for an owned work widen the index" do
      [ [ "1", "9780441569595" ], [ "2", "9780722186978" ], [ "3", nil ] ].each do |pub, isbn13| # own printing + two siblings
        @work.provider_editions.create!(provider: "isfdb", provider_id: pub, isbn13:, isbn10: (isbn13 ? nil : "0586066454"))
      end

      db = build_and_open

      rows = db.execute("SELECT isbn13, entry_id, edition_id FROM isbn_index")
        .map { |r| [ r["isbn13"], r["entry_id"], r["edition_id"] ] }
      wid = "work:#{@work.id}"
      assert_includes rows, [ "9780441569595", wid, @edition.id ]       # owned edition — the exact match
      assert_includes rows, [ "9780722186978", wid, nil ]               # sibling printing -> work, no edition
      assert_includes rows, [ Isbn.to_13("0586066454"), wid, nil ]      # an ISBN-10-only edition, folded to 13
      assert_equal 1, rows.count { |i13, _, _| i13 == "9780441569595" } # not also added as a null row
    end

    test "a wanted book carries its covers' eBay prices and is scannable by every printing" do
      want = create_want(title: "The Birthgrave", author: "Tanith Lee", isbns: [ "9780879971779" ])
      author_dead!(want, "2015")
      add_printing(want, 2, binding: "pb", publish_date: "1979", publisher: "Orbit", cover_artist: "Peter Jones",
                            cover_group: "2", isbn10: "0860079422")
      want.update!(target_price: 500)
      now = Time.current
      [ 450, 900, 1200, 300 ].each_with_index do |price, i|
        want.work.ebay_listings.create!(ebay_item_id: "l#{i}", title: "Birthgrave", price:, shipping: 0, found_by: "keyword",
                                        matched_pub_ids: [ 2 ], identified_by: "cover", first_seen_at: now, last_seen_at: now,
                                        status: i == 3 ? "dismissed" : "new") # dismissed still counts towards the price
      end

      db = build_and_open
      eid = "wishlist:#{want.id}"

      assert_equal [ { "target_pence" => 500, "rule" => "a_format" } ], db.execute("SELECT target_pence, rule FROM wants WHERE entry_id = ?", [ eid ])
      cover = db.execute("SELECT * FROM covers WHERE entry_id = ?", [ eid ]).sole
      assert_equal [ "2", "Peter Jones", 1, 675, 4, 300 ],
                   cover.values_at("cover_id", "artists", "chosen", "median_pence", "listing_count", "cheapest_pence")
      isbn = Isbn.to_13("0860079422")
      assert_equal [ [ isbn, eid, "2" ] ], db.execute("SELECT * FROM cover_isbns").map(&:values)
      assert_includes db.execute("SELECT isbn13, entry_id FROM isbn_index").map(&:values), [ isbn, eid ]
    end

    test "meta carries version, entry count, generation time" do
      db = build_and_open
      meta = db.execute("SELECT key, value FROM meta").to_h { |r| [ r["key"], r["value"] ] }
      assert_equal "7", meta["version"]
      assert_equal "2", meta["entry_count"]
      assert_equal @result.generated_at.iso8601, meta["generated_at"]
    end
  end
end
