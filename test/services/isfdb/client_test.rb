require "test_helper"

module Isfdb
  class ClientTest < ActiveSupport::TestCase
    BASE_URL = "http://isfdb-adapter.test:8080"

    setup do
      @client = Client.new(base_url: BASE_URL)
    end

    test "lookup_isbn requests every candidate and returns the parsed array" do
      # Real response shape, confirmed live against the actual adapter
      # (curl http://isfdb-adapter.k8s.ecafe.org:8080/isbn/0441172717?all=true)
      # after adding the `all` param (2026-08-10) — most-recent-printing
      # first, same order isfdb-adapter's own single-result default uses.
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(
        status: 200,
        body: [
          {
            provider: "isfdb", provider_display: "ISFDB", title: "Dune", subtitle: "",
            authors: [ "Frank Herbert" ], publisher: "Ace Books", publish_date: "2010",
            isbn_10: "0441172717", isbn_13: "9780441172719", description: "", cover_url: "",
            language: "eng", page_count: 883, categories: [], binding: "pb",
            _isfdb_pub_id: 426303, _isfdb_title_id: 2036, _isfdb_series_id: 869, _isfdb_series_num: 1
          }
        ].to_json,
        headers: { "Content-Type" => "application/json" }
      )

      result = @client.lookup_isbn("0441172717")

      assert_equal 1, result.length
      assert_equal "Dune", result.first["title"]
      assert_equal "Ace Books", result.first["publisher"]
      assert_equal "pb", result.first["binding"]
      assert_equal 426303, result.first["_isfdb_pub_id"]
    end

    test "ISFDB's HTML entities are read as the letters they stand for, wherever they are" do
      stub_request(:get, "#{BASE_URL}/titles/7/editions").to_return(
        status: 200, body: [ { title: "Press Enter &#9646;", cover_artists: [ "&#22825;&#37326;" ], page_count: 9, magazine: { name: "Q &amp; A" } } ].to_json
      )

      assert_equal [ { "title" => "Press Enter ▮", "cover_artists" => [ "天野" ], "page_count" => 9, "magazine" => { "name" => "Q & A" } } ], @client.title_editions(7)
    end

    test "lookup_isbn returns an empty array on a real 404 (not in the mirror)" do
      stub_request(:get, "#{BASE_URL}/isbn/0000000000?all=true").to_return(status: 404, body: { detail: "isbn not found" }.to_json)

      assert_equal [], @client.lookup_isbn("0000000000")
    end

    test "lookup_isbn raises on a 503 (mid-refresh database error)" do
      stub_request(:get, "#{BASE_URL}/isbn/0441172717?all=true").to_return(status: 503, body: { error: "database error" }.to_json)

      assert_raises(ServiceError) { @client.lookup_isbn("0441172717") }
    end

    test "lookup_editions returns every printing of the title" do
      stub_request(:get, "#{BASE_URL}/isbn/0765304678/editions").to_return(
        status: 200,
        body: [
          { title: "Crossfire", isbn_10: "0765304678", isbn_13: "9780765304674", binding: "hc", _isfdb_pub_id: 8297 },
          { title: "Crossfire", isbn_10: "0765343894", isbn_13: "9780765343895", binding: "pb", _isfdb_pub_id: 8299 }
        ].to_json,
        headers: { "Content-Type" => "application/json" }
      )

      result = @client.lookup_editions("0765304678")

      assert_equal %w[9780765304674 9780765343895], result.map { |e| e["isbn_13"] }
    end

    test "lookup_editions returns [] when the ISBN isn't in the mirror" do
      stub_request(:get, "#{BASE_URL}/isbn/0000000000/editions").to_return(status: 404)

      assert_equal [], @client.lookup_editions("0000000000")
    end

    test "lookup_editions raises on a 503" do
      stub_request(:get, "#{BASE_URL}/isbn/0765304678/editions").to_return(status: 503)

      assert_raises(ServiceError) { @client.lookup_editions("0765304678") }
    end
  end
end
