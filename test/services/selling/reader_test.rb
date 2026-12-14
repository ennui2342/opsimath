require "test_helper"

module Selling
  class ReaderTest < ActiveSupport::TestCase
    test "sends the photos, shrunk, and returns Claude's record of the book" do
      item = SaleItem.create!(status: "photographed")
      2.times { item.photos.attach(io: File.open(Rails.root.join("test/fixtures/files/cover.png")), filename: "p.png") }
      answer = { "content" => [ { "type" => "tool_use", "name" => "record_book",
                                  "input" => { "title" => "Norstrilia", "author" => "Cordwainer Smith", "format" => "mass-market paperback",
                                               "condition" => "good", "faults" => [ "spine creasing" ], "value_notes" => [],
                                               "description" => "Del Rey 1978 paperback.", "identification_confidence" => "high" } } ] }
      sent = nil
      stub_request(:post, "https://api.anthropic.com/v1/messages").to_return do |request|
        sent = JSON.parse(request.body)
        { status: 200, body: answer.to_json }
      end

      reading = Reader.read(item, client: Anthropic::Client.new(api_key: "test-key"))

      assert_equal "Norstrilia", reading["title"]
      assert_equal %w[image image text], sent["messages"].first["content"].map { |b| b["type"] }
      assert_equal "image/jpeg", sent["messages"].first["content"].first.dig("source", "media_type")
      assert_equal "record_book", sent["tools"].sole["name"]
      assert_match "Answer only by calling the record_book tool", sent["system"]
    end

    test "Anthropic's error comes back as one" do
      item = SaleItem.create!(status: "photographed")
      item.photos.attach(io: File.open(Rails.root.join("test/fixtures/files/cover.png")), filename: "p.png")
      stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(status: 529, body: "overloaded")

      assert_raises(Anthropic::Client::Error) { Reader.read(item, client: Anthropic::Client.new(api_key: "test-key")) }
    end
  end
end
