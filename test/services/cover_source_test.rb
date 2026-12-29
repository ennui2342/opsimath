require "test_helper"

class CoverSourceTest < ActiveSupport::TestCase
  include JobTestHelper

  setup do
    @dir = Dir.mktmpdir
    @was = ENV["COVER_CACHE_DIR"]
    ENV["COVER_CACHE_DIR"] = @dir
  end

  teardown do
    ENV["COVER_CACHE_DIR"] = @was
    FileUtils.remove_entry(@dir)
  end

  def url(n) = "https://www.fantasticfiction.com/images/n0/n#{n}.jpg"

  def refuse(code = 403) = stub_request(:get, /fantasticfiction/).to_return(status: code)

  test "a site that refuses five covers in a row is left alone for a month, said once, then tried with one" do
    asked = refuse
    events = capturing_notifications { 8.times { |n| assert_nil HasCoverImage.fetch_image(url(n)) } }
    assert_requested asked, times: 5
    assert_match(/www\.fantasticfiction\.com is refusing cover downloads: not asking it again until/, events.sole.title)

    travel 31.days do
      later = capturing_notifications { 3.times { |n| HasCoverImage.fetch_image(url(n)) } }
      assert_empty later
    end
    assert_requested asked, times: 6
  end

  test "one that starts answering again is asked as before" do
    refuse
    5.times { |n| HasCoverImage.fetch_image(url(n)) }
    stub_request(:get, /fantasticfiction/).to_return(status: 200, body: "JPEG", headers: { "Content-Type" => "image/jpeg" })

    assert_nil HasCoverImage.fetch_image(url(1))
    travel(31.days) { assert HasCoverImage.fetch_image(url(1)) }
    assert HasCoverImage.fetch_image(url(2))
  end

  test "a cover that arrives wipes the slate: refusals of single pictures don't add up" do
    2.times do
      refuse
      4.times { |n| HasCoverImage.fetch_image(url(n)) }
      stub_request(:get, /fantasticfiction/).to_return(status: 200, body: "JPEG", headers: { "Content-Type" => "image/jpeg" })
      assert HasCoverImage.fetch_image(url(rand(100..999_999)))
    end
  end

  test "too many requests waits a day, and another site is unaffected" do
    refuse(429)
    5.times { |n| HasCoverImage.fetch_image(url(n)) }
    assert CoverSource.new("www.fantasticfiction.com").resting?
    assert_not CoverSource.new("m.media-amazon.com").resting?
    travel(25.hours) { assert_not CoverSource.new("www.fantasticfiction.com").resting? }
  end
end
