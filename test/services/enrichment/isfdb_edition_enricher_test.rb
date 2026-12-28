require "test_helper"

module Enrichment
  class IsfdbEditionEnricherTest < ActiveSupport::TestCase
    BASE_URL = "http://isfdb-adapter.test:8080"

    # Real response shape, confirmed live (curl against the actual
    # adapter after wiring up its Ingress) for ISBN 0441172717.
    DUNE_RESPONSE = {
      provider: "isfdb", provider_display: "ISFDB", title: "Dune", subtitle: "",
      authors: [ "Frank Herbert" ], publisher: "Ace Books", publish_date: "2010",
      isbn_10: "0441172717", isbn_13: "9780441172719", description: "",
      cover_url: "https://covers.example.test/dune.jpg", language: "eng", page_count: 883,
      categories: [], binding: "pb",
      _isfdb_pub_id: 426303, _isfdb_title_id: 2036, _isfdb_series_id: 869, _isfdb_series_num: 1
    }.freeze

    setup do
      @client = Isfdb::Client.new(base_url: BASE_URL)
      @edition = Edition.create!(format: "paperback")
      EditionIdentifier.create!(edition: @edition, id_type: "isbn10", value: "0441172717")
    end

    test "skips an edition with no isbn identifier at all" do
      bare_edition = Edition.create!(format: "paperback")

      result = IsfdbEditionEnricher.enrich(bare_edition, client: @client)

      assert_equal :skipped, result.status
      assert_equal 0, EnrichmentRecord.count
    end

    test "skips when isfdb-adapter has no match for this isbn (a real 404)" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 404)

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :skipped, result.status
    end

    test "reports failure without raising on a service error" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 503)

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :failed, result.status
      assert_match(/503/, result.message)
    end

    test "records an EnrichmentRecord and fills blank fields on a real match" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "fake-jpeg-bytes", headers: { "Content-Type" => "image/jpeg" })

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal :success, result.status

      record = EnrichmentRecord.sole
      assert_equal "Edition", record.entity_type
      assert_equal @edition.id, record.entity_id
      assert_equal "isfdb", record.provider
      assert_equal "426303", record.external_id
      assert_equal "Dune", record.raw_payload["title"]

      # Captures what isfdb's fetch literally proposed, independent of
      # what apply_fields decided to do with each one.
      assert_equal "Ace Books", record.fields["publisher"]
      assert_equal "eng", record.fields["language"]
      assert_equal 883, record.fields["page_count"]
      assert_equal "2010", record.fields["publish_date"]
      assert_equal "paperback", record.fields["format"]
      assert_equal "mass_market", record.fields["format_detail"]
      assert_equal "https://covers.example.test/dune.jpg", record.fields["cover_image"]
      # The EnrichmentRecord holds its own downloaded copy of the cover,
      # independent of whatever the Edition itself ends up with.
      assert record.cover_image.attached?
      assert_equal "fake-jpeg-bytes", record.cover_image.download

      assert_equal "Ace Books", @edition.publisher
      assert_equal "eng", @edition.language
      assert_equal 883, @edition.page_count
      assert_equal "2010", @edition.publish_date
      assert_equal "isfdb", @edition.field_sources["publisher"]

      # "pb" -> paperback/mass_market; format was already "paperback" so
      # that's :unchanged, but format_detail was blank so it gets filled.
      assert_equal "paperback", @edition.format
      assert_equal "mass_market", @edition.format_detail

      assert @edition.edition_identifiers.exists?(id_type: "isfdb", value: "426303")
      # ISFDB carries both ISBN forms; the edition only had isbn10, so isbn13 gets filled.
      assert_equal "9780441172719", @edition.edition_identifiers.find_by(id_type: "isbn13")&.value
      assert @edition.cover_image.attached?
      assert_equal "isfdb", @edition.field_sources["cover_image"]
    end

    test "cover_artists (edition-level, ISFDB-only) fills cover_artist, joining multiple credited artists" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(
        status: 200, body: [ DUNE_RESPONSE.merge(cover_artists: [ "Sara Wood", "Jim Tierney" ]) ].to_json
      )
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Sara Wood, Jim Tierney", @edition.reload.cover_artist
      assert_equal "isfdb", @edition.field_sources["cover_artist"]
      assert_equal "Sara Wood, Jim Tierney", EnrichmentRecord.sole.fields["cover_artist"]
    end

    test "no cover_artists in the response leaves cover_artist blank, not an error" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_nil @edition.reload.cover_artist
    end

    test "when an isbn matches multiple isfdb publications, prefers the one whose year matches what's already on file" do
      @edition.update!(publish_date: "1985") # real evidence for which printing this is
      older_printing = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111)
      newer_printing = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303)
      # isfdb-adapter orders most-recent-first — the newer printing leads
      # the array, same as its own single-result default would return.
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ newer_printing, older_printing ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_equal "New English Library", @edition.reload.publisher # the year-matching printing, not the newest
      assert_equal 111_111, EnrichmentRecord.sole.raw_payload["_isfdb_pub_id"]
    end

    test "with no publish_date on file yet and multiple printings, raises an enrichment_printing_choice — doesn't guess" do
      # True for every RSS-auto-created edition — book_published is
      # Work-level, never written to Edition.publish_date.
      assert_nil @edition.publish_date
      newer_printing = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303, cover_url: "https://covers.example.test/a.jpg")
      older_printing = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111, cover_url: "https://covers.example.test/b.jpg")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ newer_printing, older_printing ].to_json)
      stub_request(:get, %r{https://covers\.example\.test/}).to_return(status: 200, body: "img", headers: { "Content-Type" => "image/jpeg" })

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_nil @edition.reload.publisher # nothing applied
      assert_empty EnrichmentRecord.where(entity: @edition) # no fetch committed either

      decision = PendingDecision.sole
      assert_equal "enrichment_printing_choice", decision.kind
      assert_equal @edition.id, decision.payload["entity_id"]
      assert_equal "0441172717", decision.payload["isbn"]
      assert_equal [ 426_303, 111_111 ], decision.payload["candidates"].map { |c| c["_isfdb_pub_id"] }
      assert_equal %w[111111 426303].sort, decision.candidate_covers.map { |a| a.filename.base }.sort # one per printing
    end

    test "raising an enrichment_printing_choice supersedes a co-located enrichment_conflict for the same edition + isfdb source" do
      isfdb_conflict = PendingDecision.create!(kind: "enrichment_conflict", payload: {
        "entity_type" => "Edition", "entity_id" => @edition.id, "source" => "isfdb", "fields" => %w[publisher page_count]
      })
      goodreads_conflict = PendingDecision.create!(kind: "enrichment_conflict", payload: {
        "entity_type" => "Edition", "entity_id" => @edition.id, "source" => "goodreads", "fields" => %w[publisher]
      })
      a = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303)
      b = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "img", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "accepted", isfdb_conflict.reload.status  # subsumed by the printing choice
      assert_equal "pending", goodreads_conflict.reload.status # a different source's dispute — left alone
      assert PendingDecision.pending.exists?(kind: "enrichment_printing_choice")
    end

    test "when the known year matches no candidate, raises an enrichment_printing_choice rather than guessing newest" do
      @edition.update!(publish_date: "1999") # doesn't match either candidate below
      newer_printing = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303)
      older_printing = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ newer_printing, older_printing ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "img", headers: { "Content-Type" => "image/jpeg" })

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "the same ISBN matching several printings but only one for the known year still resolves automatically" do
      @edition.update!(publish_date: "1985")
      a = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303)
      b = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111)
      c = DUNE_RESPONSE.merge(publisher: "Gollancz", publish_date: "2021", _isfdb_pub_id: 222_222)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ c, a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_equal "New English Library", @edition.reload.publisher
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
    end

    test "re-enriching a still-ambiguous edition refreshes the same printing-choice decision, not a second one" do
      a = DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "2010", _isfdb_pub_id: 426_303)
      b = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", _isfdb_pub_id: 111_111)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "img", headers: { "Content-Type" => "image/jpeg" })

      2.times { IsfdbEditionEnricher.enrich(@edition, client: @client) }

      assert_equal 1, PendingDecision.where(kind: "enrichment_printing_choice").count
      assert_equal 2, PendingDecision.sole.candidate_covers.count # not re-attached on the second pass
    end

    # #same_edition? — 2026-09-04, confirmed against the real pending
    # backlog: 74% of raised printing-choice decisions were several ISFDB
    # pub records for the exact same real printing (a collaborative wiki
    # re-entered independently), not a genuine "which one do I own"
    # question. These merge automatically instead of asking a human.

    test "duplicate isfdb records agreeing on everything but publish_date precision merge, preferring the more precise one" do
      less_precise = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, publish_date: "2010")
      more_precise = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, publish_date: "2010-06")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ less_precise, more_precise ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
      assert_equal "2010-06", @edition.reload.publish_date
      assert_equal 222_222, EnrichmentRecord.sole.raw_payload["_isfdb_pub_id"]
    end

    test "duplicate isfdb records tied on publish_date merge, preferring the one with a cover artist credited" do
      no_artist = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111)
      with_artist = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "John Schoenherr" ])
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ no_artist, with_artist ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
      assert_equal "John Schoenherr", @edition.reload.cover_artist
      assert_equal 222_222, EnrichmentRecord.sole.raw_payload["_isfdb_pub_id"]
    end

    test "a non-distinguishing publisher variant across duplicate isfdb records still merges automatically" do
      plain = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, publisher: "Ace Books")
      joined_imprint = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, publisher: "Ace Books / Berkley", cover_artists: [ "X" ])
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ plain, joined_imprint ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
      assert_equal "Ace Books / Berkley", @edition.reload.publisher # the richer (more complete) candidate won
    end

    test "a small page-count variance between duplicate isfdb records still merges — the least reliable, least important field here" do
      # Both credit the same cover artist: the page count is the *only*
      # thing differing, so its tolerance applies. (When a candidate also
      # leaves the artist blank, the tolerance is withheld — see the next
      # test.)
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, page_count: 883, cover_artists: [ "X" ], publish_date: "2010")
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, page_count: 900, cover_artists: [ "X" ], publish_date: "2010-06") # ~1.9% apart, richer (more precise date) wins
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
      assert_equal 900, @edition.reload.page_count
    end

    test "a page-count variance PLUS a blank cover artist on one side raises for review — two soft matches don't stack" do
      # Mark, 2026-09-05 ("is it right for automerge? this sounds no
      # different"): a blank credit already leans on blank-isn't-a-
      # disagreement to call these one edition; the page tolerance on top
      # of that is a second guess, and a blank-credited 191pp printing may
      # really be a differently-illustrated edition (Fahrenheit 451).
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, page_count: 883, cover_artists: [ "X" ])
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, page_count: 900, cover_artists: [])
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "a page-count difference beyond the tolerance still raises for review — a real physical difference, not counting noise" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, page_count: 300)
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, page_count: 900)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    # The 2026-09-05 audit — every dimension #same_edition? checks beyond
    # binding/publisher/page_count, found by going through every field an
    # isfdb-adapter candidate actually carries against the real accepted
    # backlog (63 of 164 turned out wrong under the first cut, including
    # re-collapsing the exact Anubis Gates case that motivated this whole
    # mechanism — see docs/INTEGRATIONS.md).

    test "a genuinely re-illustrated reissue (different cover artist) raises for review, even with identical publisher/binding/pages" do
      original = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, cover_artists: [ "John Schoenherr" ])
      reissue = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "Jim Burns" ])
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ original, reissue ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "a real decade-plus reprint gap (different known years) raises for review, even with identical publisher/binding/pages" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, publish_date: "1986")
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, publish_date: "1993")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "candidates sharing an isbn but pointing at a different isfdb title record raise for review" do
      novel = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, _isfdb_title_id: 2036)
      other_work = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, _isfdb_title_id: 999_999)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ novel, other_work ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "candidates that are byte-for-byte identical except pub_id still merge when _isfdb_title_id is nil on both — Array#one? without a block checks truthiness, not count, and nil isn't truthy" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, _isfdb_title_id: nil)
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, _isfdb_title_id: nil)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
    end

    test "candidates crediting different authors raise for review" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, authors: [ "Frank Herbert" ])
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, authors: [ "Brian Herbert" ])
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "candidates in different isfdb series raise for review" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, _isfdb_series_id: 869)
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, _isfdb_series_id: 123_456)
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "candidates in different languages raise for review" do
      a = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, language: "eng")
      b = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, language: "fre")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ a, b ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :needs_review, result.status
      assert_equal "enrichment_printing_choice", PendingDecision.sole.kind
    end

    test "a blank value on one side of any exact-match dimension never disqualifies a merge on its own" do
      sparse = DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, cover_artists: [], publish_date: "", language: "")
      full = DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "John Schoenherr" ], publish_date: "2010-06", language: "eng")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ sparse, full ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_empty PendingDecision.where(kind: "enrichment_printing_choice")
      assert_equal "John Schoenherr", @edition.reload.cover_artist # the richer candidate won, as before
    end

    test "cluster_candidates folds byte-identical duplicate records but keeps distinct publish years apart" do
      c = ->(pub, **over) { DUNE_RESPONSE.merge(_isfdb_pub_id: pub, **over).stringify_keys }
      candidates = [
        c.call(1, publish_date: "1993-09", cover_artists: [ "A" ]),
        c.call(2, publish_date: "1993-09", cover_artists: [ "A" ]), # ISFDB entered the 1993 printing twice
        c.call(3, publish_date: "2001-05", cover_artists: [ "A" ]), # a genuinely later printing — its own card
        c.call(4, publish_date: "2000",    cover_artists: [ "B" ])  # different cover artist too
      ]

      clusters = IsfdbEditionEnricher.cluster_candidates(candidates)

      assert_equal [ [ 1, 2 ], [ 3 ], [ 4 ] ], clusters.map { |g| g.map { |x| x["_isfdb_pub_id"] }.sort }.sort
    end

    test "cluster_candidates folds an undated record into the one dated printing it matches, but leaves it alone when it matches two" do
      c = ->(pub, **over) { DUNE_RESPONSE.merge(_isfdb_pub_id: pub, **over).stringify_keys }

      one_match = [
        c.call(1, publish_date: "1993-09", cover_artists: [ "A" ]),
        c.call(2, publish_date: "",        cover_artists: [ "A" ]) # undated — only the 1993 printing to match
      ]
      assert_equal [ [ 1, 2 ] ], IsfdbEditionEnricher.cluster_candidates(one_match).map { |g| g.map { |x| x["_isfdb_pub_id"] }.sort }

      two_matches = [
        c.call(1, publish_date: "1993-09", cover_artists: [ "A" ]),
        c.call(2, publish_date: "2001-05", cover_artists: [ "A" ]),
        c.call(3, publish_date: "",        cover_artists: [ "A" ]) # undated — matches both, can't be filed under a guess (Chanur's Legacy #71)
      ]
      assert_equal 3, IsfdbEditionEnricher.cluster_candidates(two_matches).size
    end

    test "cluster_candidates does not let a blank cover artist bridge two genuinely different editions of the same year" do
      c = ->(pub, **over) { DUNE_RESPONSE.merge(_isfdb_pub_id: pub, **over).stringify_keys }
      candidates = [
        c.call(1, cover_artists: [ "Donna Diamond" ],   page_count: 179, publish_date: "1989"),
        c.call(2, cover_artists: [],                    page_count: 179, publish_date: "1989"), # uncredited — really the Donna Diamond printing (same 179pp, same year)
        c.call(3, cover_artists: [ "Joseph Mugnaini" ], page_count: 191, publish_date: "1989"),
        c.call(4, cover_artists: [ "Joseph Mugnaini" ], page_count: 192, publish_date: "1989")  # 1pp off — counting noise, same as #3
      ]

      clusters = IsfdbEditionEnricher.cluster_candidates(candidates)

      assert_equal [ [ 1, 2 ], [ 3, 4 ] ], clusters.map { |g| g.map { |x| x["_isfdb_pub_id"] }.sort }.sort
    end

    test "cluster_candidates keeps an uncredited printing as its own card when it matches two credited editions equally" do
      c = ->(pub, **over) { DUNE_RESPONSE.merge(_isfdb_pub_id: pub, **over).stringify_keys }
      candidates = [
        c.call(1, cover_artists: [ "Donna Diamond" ],   page_count: 179),
        c.call(2, cover_artists: [ "Joseph Mugnaini" ], page_count: 179), # same page count as #1 now
        c.call(3, cover_artists: [],                    page_count: 179)  # matches both — can't be filed under a guess
      ]

      clusters = IsfdbEditionEnricher.cluster_candidates(candidates)

      assert_equal 3, clusters.size
    end

    test "same_edition_for? re-checks the equivalence rule alone, with no edition needed" do
      merged = [
        DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111).stringify_keys,
        DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "X" ]).stringify_keys
      ]
      not_merged = [
        DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, cover_artists: [ "John Schoenherr" ]).stringify_keys,
        DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "Jim Burns" ]).stringify_keys
      ]

      assert IsfdbEditionEnricher.same_edition_for?(merged)
      assert_not IsfdbEditionEnricher.same_edition_for?(not_merged)
    end

    test "resolve_candidate_for re-evaluates an already-raised decision's stored candidates without a new fetch" do
      edition = Edition.create!
      candidates = [
        DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111).stringify_keys,
        DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_artists: [ "X" ]).stringify_keys
      ]

      winner = IsfdbEditionEnricher.resolve_candidate_for(edition, candidates)

      assert_equal 222_222, winner["_isfdb_pub_id"]
      assert_not_requested :get, /isfdb-adapter/
    end

    test "attach_candidate_covers_for re-downloads covers a decision lost (e.g. accepted, then reopened) without a new isbn fetch" do
      pending = PendingDecision.create!(kind: "enrichment_printing_choice", payload: { "entity_type" => "Edition", "entity_id" => 0 })
      candidates = [
        DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, cover_url: "https://covers.example.test/a.jpg").stringify_keys,
        DUNE_RESPONSE.merge(_isfdb_pub_id: 222_222, cover_url: "https://covers.example.test/b.jpg").stringify_keys
      ]
      stub_request(:get, %r{https://covers\.example\.test/}).to_return(status: 200, body: "img", headers: { "Content-Type" => "image/jpeg" })

      assert_equal 0, pending.candidate_covers.count
      IsfdbEditionEnricher.attach_candidate_covers_for(pending, candidates)

      assert_equal %w[111111 222222].sort, pending.candidate_covers.map { |a| a.filename.base }.sort
      assert_not_requested :get, /isfdb-adapter/
    end

    test "attach_candidate_covers_for skips a candidate that already has its cover, matching the dedup #flag_printing_choice itself relies on" do
      pending = PendingDecision.create!(kind: "enrichment_printing_choice", payload: { "entity_type" => "Edition", "entity_id" => 0 })
      pending.candidate_covers.attach(io: StringIO.new("already-here"), filename: "111111.jpg", content_type: "image/jpeg")
      candidates = [ DUNE_RESPONSE.merge(_isfdb_pub_id: 111_111, cover_url: "https://covers.example.test/a.jpg").stringify_keys ]

      IsfdbEditionEnricher.attach_candidate_covers_for(pending, candidates)

      assert_not_requested :get, "https://covers.example.test/a.jpg"
      assert_equal "already-here", pending.candidate_covers.sole.download
    end

    test "commit_choice resets the edition to the chosen printing wholesale, no conflict gate" do
      @edition.update!(publisher: "Wrong Publisher On File", publish_date: "2003", page_count: 999,
                       cover_artist: "Someone Else",
                       field_sources: { "publisher" => "goodreads", "publish_date" => "goodreads", "page_count" => "goodreads", "cover_artist" => "goodreads" })
      chosen = DUNE_RESPONSE.merge(publisher: "New English Library", publish_date: "1985", page_count: 412,
                                   cover_artists: [ "Bruce Pennington" ], _isfdb_pub_id: 111_111)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "cover-bytes", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.commit_choice(@edition, chosen.deep_stringify_keys)

      @edition.reload
      assert_equal "New English Library", @edition.publisher
      assert_equal "1985", @edition.publish_date
      assert_equal 412, @edition.page_count
      assert_equal "Bruce Pennington", @edition.cover_artist
      assert_equal %w[isfdb isfdb isfdb isfdb],
                   @edition.field_sources.values_at("publisher", "publish_date", "page_count", "cover_artist")
      assert @edition.cover_image.attached?
      assert_empty PendingDecision.all
      assert_equal "111111", @edition.edition_identifiers.find_by(id_type: "isfdb").value
    end

    test "commit_choice clears a field the chosen printing leaves blank, dropping its stale provenance" do
      @edition.update!(publish_date: "2003", field_sources: { "publish_date" => "goodreads" })
      chosen = DUNE_RESPONSE.merge(publish_date: "", _isfdb_pub_id: 111_111) # this printing has no date
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.commit_choice(@edition, chosen.deep_stringify_keys)

      @edition.reload
      assert_nil @edition.publish_date
      assert_not @edition.field_sources.key?("publish_date")
    end

    test "commit_choice drops other isfdb identifiers a past wrong merge attached, keeping the chosen pub" do
      EditionIdentifier.create!(edition: @edition, id_type: "isfdb", value: "847371")
      EditionIdentifier.create!(edition: @edition, id_type: "isfdb", value: "253097")
      chosen = DUNE_RESPONSE.merge(_isfdb_pub_id: 361_403)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.commit_choice(@edition, chosen.deep_stringify_keys)

      assert_equal %w[361403], @edition.edition_identifiers.where(id_type: "isfdb").pluck(:value)
    end

    test "commit_choice keeps format when the chosen printing's binding is present but unmapped" do
      @edition.update!(format: "hardcover", format_detail: "library", field_sources: { "format" => "goodreads" })
      chosen = DUNE_RESPONSE.merge(binding: "quarto", _isfdb_pub_id: 111_111) # not in FORMAT_BY_PTYPE
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.commit_choice(@edition, chosen.deep_stringify_keys)

      assert_equal "hardcover", @edition.reload.format # our mapping gap, not ISFDB saying "no format"
    end

    test "reprocess re-applies an already-fetched payload without a new EnrichmentRecord or network call" do
      data = JSON.parse(DUNE_RESPONSE.to_json) # string-keyed, matching a real stored raw_payload
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.reprocess(@edition, data)
      @edition.reload

      assert_equal 0, EnrichmentRecord.count # no new fetch happened
      assert_equal "Ace Books", @edition.publisher
      assert_equal "2010", @edition.publish_date
      assert @edition.edition_identifiers.exists?(id_type: "isfdb", value: "426303")
    end

    test "a genuinely conflicting non-blank field bundles the whole fetch into an edition mismatch, holding back even the fills" do
      @edition.update!(publisher: "Berkley Windhover") # language/page_count/publish_date/etc. all still blank
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "Berkley Windhover", @edition.publisher # the conflict, untouched
      assert_nil @edition.language # a blank field isn't proof this fetch is safe — held back too

      decision = PendingDecision.where(kind: "enrichment_conflict").sole
      assert_equal %w[publisher language page_count publish_date format_detail cover_image], decision.payload["fields"]
    end

    test "a generic-suffix publisher variant is merged toward the more complete form, real example" do
      @edition.update!(publisher: "Tor")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Tor Books") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Tor Books", @edition.reload.publisher
      assert_equal "isfdb", @edition.field_sources["publisher"]
      assert_equal 0, PendingDecision.count
    end

    test "'&' and the word 'and' are the same connector — no conflict, no change" do
      @edition.update!(publisher: "Faber & Faber")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Faber and Faber") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Faber & Faber", @edition.reload.publisher # untouched — treated as identical
      assert_equal 0, PendingDecision.count
    end

    test "the shorter side of a generic-suffix variant is left alone — already the more complete form" do
      @edition.update!(publisher: "DAW Books")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "DAW") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "DAW Books", @edition.reload.publisher
      assert_equal 0, PendingDecision.count
    end

    test "an isolated region-flavored publisher variant IS merged — it's an ISBN-keyed fact about this exact printing, not a guess" do
      @edition.update!(publisher: "Orbit")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Orbit (US)") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Orbit (US)", @edition.reload.publisher
      assert_equal 0, PendingDecision.count
    end

    test "an imprint/parent form joined by a slash IS merged — same entity with its lineage attached, not a competing name" do
      # "Gollancz" -> "Gollancz / Orion" is ISFDB's house style for
      # imprint-and-parent; the "/" is the tell. Trusted like a territory
      # qualifier — an ISBN-keyed fact about this printing.
      @edition.update!(publisher: "Gollancz")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Gollancz / Orion") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Gollancz / Orion", @edition.reload.publisher
      assert_equal 0, PendingDecision.count
    end

    test "publisher variants differing only by a generic corporate form or a bracketed/comma tail are still merged mechanically" do
      [
        [ "Bloomsbury", "Bloomsbury Publishing PLC" ],   # legal form
        [ "Ace", "Ace Books" ],                          # generic "Books" suffix
        [ "DAW", "DAW Ltd" ],                            # legal form
        [ "Arrow Books", "Arrow Books (London)" ],        # bracketed city tail
        [ "Orbit", "Orbit (Hachette)" ],                 # bracketed parent tail
        [ "Berkley Books", "Berkley Books, New York" ]    # comma-led tail
      ].each do |current, proposed|
        edition = Edition.create!
        EditionIdentifier.create!(edition: edition, id_type: "isbn10", value: "0441172717")
        edition.update!(publisher: current)
        plan = IsfdbEditionEnricher.new(edition, client: nil).send(:plan_publisher, proposed)
        assert_includes %i[refine unchanged], plan.action, "#{current.inspect} vs #{proposed.inspect}"
      end
    end

    test "the retired fuzzy rules — descriptive/format/genre imprint lines — now go to review, not a silent merge" do
      # These used to be swallowed by NON_DISTINGUISHING_PUBLISHER_WORDS
      # ("paperbacks", "science", "fiction"). They're distinct imprints;
      # whether they're equivalent is now an authority-file call, not a
      # guess (Mark, 2026-09-06).
      [
        [ "Gollancz", "Gollancz Paperbacks" ],
        [ "Tor", "Tor Science Fiction" ],
        [ "New English Library", "NEL" ]
      ].each do |current, proposed|
        edition = Edition.create!
        edition.update!(publisher: current)
        plan = IsfdbEditionEnricher.new(edition, client: nil).send(:plan_publisher, proposed)
        assert_equal :conflict, plan.action, "#{current.inspect} vs #{proposed.inspect}"
      end
    end

    test "an authority-file term makes two publisher strings equivalent — no conflict, catalog value refined to the preferred form" do
      term = AuthorityTerm.create!(vocabulary: "publisher", preferred_label: "Tor.com")
      term.register_variant("Tordotcom")
      edition = Edition.create!(publisher: "Tordotcom")

      plan = IsfdbEditionEnricher.new(edition, client: nil).send(:plan_publisher, "Tor.com")

      assert_equal :refine, plan.action
      assert_equal "Tor.com", plan.value
    end

    test "an authority-file term is consulted by publisher_equivalent? for clustering / same_edition?" do
      term = AuthorityTerm.create!(vocabulary: "publisher", preferred_label: "Pan Books")
      term.register_variant("Pan Macmillan UK")

      assert IsfdbEditionEnricher.new(nil, client: nil).send(:publisher_equivalent?, "Pan Books", "Pan Macmillan UK")
      assert_not IsfdbEditionEnricher.new(nil, client: nil).send(:publisher_equivalent?, "Pan Books", "Panther")
    end

    test "a distinct extra name is still a conflict even when a tail qualifier is also present" do
      @edition.update!(publisher: "Granada")
      plan = IsfdbEditionEnricher.new(@edition, client: nil).send(:plan_publisher, "Panther Granada")
      assert_equal :conflict, plan.action
    end

    test "a publisher name that merely contains the other but adds a distinct name is a conflict, not a silent merge" do
      # "Futura Orbit" contains "Orbit", but "Futura" is a real imprint
      # name, not a generic-form or region word — the containment is a
      # coincidence, so it goes to review rather than being resolved
      # either way. Real production case (pending decision 13).
      @edition.update!(publisher: "Futura Orbit")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Orbit") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Futura Orbit", @edition.reload.publisher # untouched
      decision = PendingDecision.sole
      assert_includes decision.payload["fields"], "publisher"
      diffs = decision.field_diffs.index_by { |d| d[:field] }
      assert_equal "Futura Orbit", diffs["publisher"][:current]
      assert_equal "Orbit", diffs["publisher"][:proposed]
    end

    test "the same distinct-name containment is a conflict in the other direction too — the longer form isn't assumed correct" do
      @edition.update!(publisher: "Orbit")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Futura Orbit") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "Orbit", @edition.reload.publisher # not silently refined to the longer name
      assert_includes PendingDecision.sole.payload["fields"], "publisher"
    end

    test "two fields disagreeing at once bundles into one edition-mismatch review, neither applied nor split into separate field decisions" do
      @edition.update!(publisher: "Berkley Windhover", publish_date: "1978")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "1979-06") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "Berkley Windhover", @edition.publisher # untouched
      assert_equal "1978", @edition.publish_date # untouched

      decision = PendingDecision.where(kind: "enrichment_conflict").sole
      assert_equal "Edition", decision.payload["entity_type"]
      assert_equal @edition.id, decision.payload["entity_id"]
      # language/page_count/format_detail/cover_image all ride along too,
      # even though only publisher and publish_date actually disagree —
      # once any field's a genuine conflict, the whole fetch is held back
      # together rather than letting the "safe-looking" blanks fill
      # silently (see IsfdbEditionEnricher#apply_fields).
      assert_equal %w[publisher language page_count publish_date format_detail cover_image], decision.payload["fields"]

      diffs = decision.field_diffs.index_by { |d| d[:field] }
      assert_equal "Berkley Windhover", diffs["publisher"][:current]
      assert_equal "Ace Books", diffs["publisher"][:proposed]
      assert_equal "1978", diffs["publish_date"][:current]
      assert_equal "1979-06", diffs["publish_date"][:proposed]
      assert_nil diffs["language"][:current]
      assert_equal "eng", diffs["language"][:proposed]

      # The EnrichmentRecord captures what isfdb literally proposed
      # regardless of the bundle being held back from apply_fields.
      record = EnrichmentRecord.sole
      assert_equal "Ace Books", record.fields["publisher"]
      assert_equal "1979-06", record.fields["publish_date"]
    end

    test "a would-be-safe refinement is held back too when it co-occurs with a genuine conflict on the same edition" do
      # publisher here would be a safe generic-suffix refinement in
      # isolation ("Tor" -> "Tor Books"), but publish_date genuinely
      # conflicts on the same edition — real data shows this co-occurrence
      # pattern means the whole ISBN match likely describes a different
      # specific printing, so the refinement isn't trusted either.
      @edition.update!(publisher: "Tor", publish_date: "1978")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Tor Books", publish_date: "1985") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "Tor", @edition.publisher # NOT merged, even though it looked safe in isolation
      assert_equal "1978", @edition.publish_date
      assert PendingDecision.exists?(kind: "enrichment_conflict")
    end

    test "a would-be-safe blank fill is held back too when it co-occurs with a genuine conflict on the same edition" do
      # language/page_count/publish_date would normally auto-fill in
      # isolation (the destination is blank) — but a blank field isn't
      # proof this fetch describes the same printing, so once publisher
      # genuinely conflicts, none of them are trusted silently either.
      @edition.update!(publisher: "Berkley Windhover") # language/page_count/publish_date left blank
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Ace Books") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "Berkley Windhover", @edition.publisher # the one real conflict, untouched
      assert_nil @edition.language # NOT applied — held back alongside the conflict
      assert_nil @edition.publish_date # NOT applied — held back alongside the conflict

      decision = PendingDecision.where(kind: "enrichment_conflict", status: "pending").sole
      assert_includes decision.payload["fields"], "language"
      assert_includes decision.payload["fields"], "publish_date"
    end

    test "a cover download failure doesn't block the other fields from applying" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 500)

      result = IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal :success, result.status
      assert_not @edition.reload.cover_image.attached?
      assert_equal "Ace Books", @edition.publisher
    end

    test "a cover that differs from the one already attached fills outright — isbn already confidently resolved this exact printing" do
      @edition.cover_image.attach(io: StringIO.new("old-cover-bytes"), filename: "old.jpg", content_type: "image/jpeg")
      @edition.update!(field_sources: { "cover_image" => "isfdb" })
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "new-cover-bytes-from-isfdb", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      # No candidate ambiguity at this point (a reused isbn would have
      # raised enrichment_printing_choice instead of ever reaching here)
      # — so a differing cover is just this printing's real cover,
      # applied like any other fill, same as publisher/language/etc.
      assert_equal "new-cover-bytes-from-isfdb", @edition.cover_image.download
      assert_equal "isfdb", @edition.field_sources["cover_image"]
      assert_equal "Ace Books", @edition.publisher
      assert_equal 0, PendingDecision.count
    end

    test "a cover that's byte-identical to the one already attached is a no-op, not noise" do
      @edition.cover_image.attach(io: StringIO.new("same-bytes"), filename: "old.jpg", content_type: "image/jpeg")
      @edition.update!(field_sources: { "cover_image" => "isfdb" })
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "same-bytes", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "same-bytes", @edition.cover_image.download # unchanged
      assert_equal 0, PendingDecision.count
    end

    test "isfdb's cover replaces a Goodreads-sourced cover outright, on the strength of the isbn match — not a general trust hierarchy" do
      # CoverApplier's byte/visual-compare-then-conflict gate is still the
      # rule for everyone else (see cover_applier_test.rb) — this is
      # IsfdbEditionEnricher specifically asserting `authoritative: true`,
      # earned by its own isbn-confident candidate resolution, not ISFDB
      # simply outranking Goodreads.
      @edition.cover_image.attach(io: StringIO.new("goodreads-cover-bytes"), filename: "gr.jpg", content_type: "image/jpeg")
      @edition.update!(field_sources: { "cover_image" => "goodreads" })
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "new-cover-bytes-from-isfdb", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "new-cover-bytes-from-isfdb", @edition.cover_image.download
      assert_equal "isfdb", @edition.field_sources["cover_image"]
      assert_equal 0, PendingDecision.count
    end

    test "a cover conflict co-occurring with a real field conflict bundles into one mismatch with both entries" do
      @edition.update!(publisher: "Berkley Windhover")
      @edition.cover_image.attach(io: StringIO.new("old-cover-bytes"), filename: "old.jpg", content_type: "image/jpeg")
      @edition.update!(field_sources: { "cover_image" => "isfdb" })
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Ace Books") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "new-cover-bytes-from-isfdb", headers: { "Content-Type" => "image/jpeg" })

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      @edition.reload

      assert_equal "Berkley Windhover", @edition.publisher # untouched

      decision = PendingDecision.where(kind: "enrichment_conflict").sole
      assert_equal %w[publisher language page_count publish_date format_detail cover_image], decision.payload["fields"]
    end

    test "re-enriching an edition with an already-unresolved edition mismatch reuses the decision instead of spawning a second one" do
      @edition.update!(publisher: "Berkley Windhover", publish_date: "1978")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publisher: "Ace Books", publish_date: "1979-06") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)
      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal 1, PendingDecision.where(kind: "enrichment_conflict").count
    end

    test "a more precise publish_date from isfdb is applied as a refinement, not flagged as a conflict" do
      @edition.update!(publish_date: "2010")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publish_date: "2010-06") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "2010-06", @edition.reload.publish_date
      assert_equal "isfdb", @edition.field_sources["publish_date"]
      assert_equal 0, PendingDecision.count
    end

    test "a less precise publish_date from isfdb is left alone — we already know more" do
      @edition.update!(publish_date: "2010-06-15")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE.merge(publish_date: "2010") ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "2010-06-15", @edition.reload.publish_date
      assert_equal 0, PendingDecision.count
    end

    test "the same publish_date value at the same precision is a no-op, not a conflict" do
      @edition.update!(publish_date: "2010")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "2010", @edition.reload.publish_date
      assert_equal 0, PendingDecision.count
    end

    test "a genuinely different publish_date (neither value extends the other) is a real conflict" do
      @edition.update!(publish_date: "2011")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ DUNE_RESPONSE ].to_json) # "2010"
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "2011", @edition.reload.publish_date # untouched
      decision = PendingDecision.where(kind: "enrichment_conflict").where("payload @> ?", { fields: [ "publish_date" ] }.to_json).sole
      diff = decision.field_diffs.find { |d| d[:field] == "publish_date" }
      assert_equal "2011", diff[:current]
      assert_equal "2010", diff[:proposed]
    end

    test "unmapped pub_ptype values are left alone rather than guessed at" do
      response = DUNE_RESPONSE.merge(binding: "quarto")
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 200, body: [ response ].to_json)
      stub_request(:get, "https://covers.example.test/dune.jpg").to_return(status: 200, body: "x")

      IsfdbEditionEnricher.enrich(@edition, client: @client)

      assert_equal "paperback", @edition.reload.format # untouched default, not guessed from "quarto"
      assert_nil @edition.format_detail
    end
  end
end
