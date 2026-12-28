require "test_helper"

class WishlistCoverGroupingTest < ActiveSupport::TestCase
  # "Same cover" when both images' bytes (the stubbed download is the
  # URL's last path segment) start with the same letter.
  class FakeCompare
    attr_reader :calls

    def initialize = @calls = 0

    def compare(a, b)
      @calls += 1
      same = a[0] == b[0]
      Enrichment::CoverCompareClient::Result.new(ratio: same ? 0.3 : 0.0, inliers: same ? 600 : 0)
    end
  end

  setup do
    stub_request(:get, %r{https://covers\.test/.*}).to_return { |req| { status: 200, body: req.uri.path.split("/").last } }
    @profile = CollectingProfile.new(recent_years: 5, favourite_artist_min_owned: 5)
    @item = create_want
    author_dead!(@item, "2015")
  end

  def printing(pub_id, binding, year, cover)
    add_printing(@item, pub_id, binding:, publish_date: year, cover_url: cover && "https://covers.test/#{cover}")
  end

  def group(compare = FakeCompare.new) = WishlistCoverGrouping.new(compare:, profile: @profile).run

  test "printings with the same art share the earliest printing's group, within a binding" do
    printing(1, "pb", "1977", "skull-77")
    printing(2, "pb", "1979", "ophis-79")
    printing(3, "pb", "1985", "ophis-79")   # same URL
    printing(4, "pb", "1986", "skull-86")   # same art, different scan
    printing(5, "tp", "2010", "skull-tp")   # same art, other binding
    printing(6, "pb", "1990", nil)          # no cover

    group

    groups = @item.work.provider_editions.pluck(:provider_id, :cover_group).to_h { |id, group| [ id.to_i, group.to_i ] }
    assert_equal({ 1 => 1, 2 => 2, 3 => 2, 4 => 1, 5 => 5, 6 => 6 }, groups)
  end

  test "a book is regrouped only when its printings change" do
    printing(1, "pb", "1977", "skull-77")
    printing(2, "pb", "1979", "ophis-79")
    group

    compare = FakeCompare.new
    assert_equal 0, group(compare).grouped
    assert_equal 0, compare.calls

    printing(3, "pb", "1985", "web-85")
    assert_equal 1, group.grouped
    assert_equal "3", @item.work.provider_editions.find_by(provider_id: "3").cover_group
  end

  test "an ISFDB cover still pending: grouped again once, when image backups come in" do
    extend ImageBackupTestHelper
    with_image_backups do
      printing(1, "pb", "1977", "skull-77")
      add_printing(@item, 2, binding: "pb", publish_date: "1979", cover_url: "https://www.isfdb.org/wiki/images/5/50/A.jpg")
      same = Object.new.tap { |c| c.define_singleton_method(:compare) { |*| Enrichment::CoverCompareClient::Result.new(ratio: 0.3, inliers: 600) } }
      second = -> { @item.work.provider_editions.find_by(provider_id: "2").cover_group }

      assert_equal 1, group(same).grouped
      assert_equal "2", second.call # nothing to compare it by yet
      assert_equal 0, group(same).grouped

      install_images("5", { "5/50/A.jpg" => ImageBackupTestHelper::JPEG })
      assert_equal 1, group(same).grouped
      assert_equal "1", second.call
      assert_equal 0, group(same).grouped
    end
  end

  test "books that aren't hunted are left alone" do
    author_living!(@item) # living author, no A-format: buy new
    printing(1, "tp", "1977", "skull-77")

    assert_equal 0, group.hunted
    assert_nil @item.work.provider_editions.first.cover_group
  end
end
