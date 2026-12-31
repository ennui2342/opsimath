require "test_helper"

class UnreleasedCoversTest < ActiveSupport::TestCase
  URL = "https://covers.openlibrary.org/b/id/1-L.jpg".freeze

  setup do
    @dir = Dir.mktmpdir
    @was = ENV["COVER_CACHE_DIR"]
    ENV["COVER_CACHE_DIR"] = @dir
    @work = Work.create!(title: "Little Truths", literary_form: "novel")
    @printing = @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M", publish_date: "2027-02-02", cover_url: URL)
    answers("HOLDING")
    HasCoverImage.fetch_image(URL)
    @edition = Edition.create!(field_sources: { "cover_image" => "openlibrary" })
    EditionContent.create!(work: @work, edition: @edition)
    @want = @work.create_want!
    [ @edition, @want ].each { |r| r.attach_cover_from_url(URL) }
    answers("DESIGN")
  end

  teardown do
    ENV["COVER_CACHE_DIR"] = @was
    FileUtils.remove_entry(@dir)
  end

  def answers(body) = stub_request(:get, URL).to_return(status: 200, body:, headers: { "Content-Type" => "image/jpeg" })

  def look_again(today: Date.new(2026, 12, 30)) = UnreleasedCovers.run(pause: 0, today:)

  def aged = FileUtils.touch(HasCoverImage.cache_paths(URL).first, mtime: 8.days.ago.to_time)

  def covers = [ @edition, @want ].map { |r| r.reload.cover_image.download }

  test "weekly, a changed picture replaces the old one wherever it was saved" do
    assert_equal 0, look_again # a day old
    assert_equal %w[HOLDING HOLDING], covers

    aged
    assert_equal 1, look_again
    assert_equal %w[DESIGN DESIGN], covers
    assert_equal "DESIGN", HasCoverImage.fetch_image(URL)[:io].read
  end

  test "a cover Mark chose stays, and so does one from elsewhere" do
    @edition.update!(field_sources: { "cover_image" => "manual" })
    @want.cover_image.attach(io: StringIO.new("ANOTHER"), filename: "a.jpg", content_type: "image/jpeg")
    aged

    assert_equal 1, look_again
    assert_equal %w[HOLDING ANOTHER], covers
  end

  test "until three months after it's out, whatever the date's precision" do
    aged
    dues = { "2027-02-02" => 1, "2027" => 1, "2026-10" => 1, "2026" => 1, "2026-09" => 1, "2026-08" => 0, "2025" => 0, "9999" => 0 }
    dues.each do |date, due|
      @printing.update!(publish_date: date)
      assert_equal due, UnreleasedCovers.new(today: Date.new(2026, 12, 30)).due.size, date
    end
  end

  test "a site not answering leaves what we have" do
    aged
    stub_request(:get, URL).to_return(status: 503)
    assert_equal 0, look_again
    assert_equal %w[HOLDING HOLDING], covers
  end
end
