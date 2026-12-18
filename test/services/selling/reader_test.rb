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
      assert_equal %w[text image text image text], sent["messages"].first["content"].map { |b| b["type"] }
      assert_equal "Photo 2", sent["messages"].first["content"][2]["text"]
      assert_equal "image/jpeg", sent["messages"].first["content"][1].dig("source", "media_type")
      assert_equal "record_book", sent["tools"].sole["name"]
      assert_match "Answer only by calling the record_book tool", sent["system"]
    end

    test "a lean read from the edge photos is a fault, even when Claude leaves it off the list" do
      item = SaleItem.create!(status: "photographed")
      item.photos.attach(io: File.open(Rails.root.join("test/fixtures/files/cover.png")), filename: "p.png")
      reading = ->(faults) do
        input = { "title" => "Fearless", "author" => "Jack Campbell", "format" => "mass-market paperback", "spine_lean" => "slight",
                  "condition" => "acceptable", "faults" => faults, "value_notes" => [], "description" => "Ace 2007.",
                  "identification_confidence" => "high" }
        stub_request(:post, "https://api.anthropic.com/v1/messages")
          .to_return(status: 200, body: { "content" => [ { "type" => "tool_use", "name" => "record_book", "input" => input } ] }.to_json)
        Reader.read(item, client: Anthropic::Client.new(api_key: "test-key"))["faults"]
      end

      assert_equal [ "tanned pages", "slight spine lean" ], reading.([ "tanned pages" ])
      assert_equal [ "spine leaning slightly" ], reading.([ "spine leaning slightly" ])
    end

    test "Anthropic's error comes back as one" do
      item = SaleItem.create!(status: "photographed")
      item.photos.attach(io: File.open(Rails.root.join("test/fixtures/files/cover.png")), filename: "p.png")
      stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(status: 529, body: "overloaded")

      assert_raises(Anthropic::Client::Error) { Reader.read(item, client: Anthropic::Client.new(api_key: "test-key")) }
    end
  end
end
