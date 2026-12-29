require "test_helper"

class CoverCacheWarmJobTest < ActiveJob::TestCase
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

  def printing(url, work: Work.create!(title: "Book #{url}", literary_form: "novel"))
    work.provider_editions.create!(provider: "isfdb", provider_id: url, cover_url: url)
    url
  end

  def answers(url, status: 200, type: "image/jpeg") = stub_request(:get, url).to_return(status:, body: "JPEGBYTES", headers: { "Content-Type" => type })

  def run_job = CoverCacheWarmJob.perform_now(pause: 0)

  test "every linked cover, whatever the site, once; ISFDB's own are left to its backups" do
    urls = [ printing("https://m.media-amazon.com/a.jpg"), printing("http://bookscans.com/b.jpg") ]
    urls.each { |url| answers(url) }
    printing("https://www.isfdb.org/wiki/images/8/81/X.jpg")

    assert_equal 2, run_job
    assert urls.all? { |url| HasCoverImage.cached?(url) }
    assert_equal 0, run_job
  end

  test "books Mark wants come first, and the sites are taken in turn" do
    asked = []
    record = ->(request) { asked << request.uri.host; { status: 200, body: "JPEG", headers: { "Content-Type" => "image/jpeg" } } }
    stub_request(:get, /example/).to_return(record)
    3.times { |n| printing("https://one.example/#{n}.jpg") }
    2.times { |n| printing("https://two.example/#{n}.jpg") }
    work = Work.create!(title: "Wanted", literary_form: "novel")
    Want.create!(work:)
    printing("https://mine.example/x.jpg", work:)

    run_job

    assert_equal "mine.example", asked.first
    assert_equal [ %w[one.example two.example] ] * 2, asked[1..4].each_slice(2).map(&:sort)
  end

  test "a picture that's gone is left for 90 days; a web page is never kept as a cover" do
    gone = answers(printing("https://m.media-amazon.com/gone.jpg"), status: 404)
    page = printing("https://m.media-amazon.com/page.jpg")
    answers(page, type: "text/html")

    2.times { assert_equal 0, run_job }
    assert_requested gone, times: 1
    assert_not HasCoverImage.cached?(page)
    travel(91.days) { run_job }
    assert_requested gone, times: 2
  end

  test "a site that keeps refusing doesn't hold up the others" do
    refused = stub_request(:get, /fantasticfiction/).to_return(status: 403)
    8.times { |n| printing("https://www.fantasticfiction.com/#{n}.jpg") }
    8.times { |n| answers(printing("https://m.media-amazon.com/#{n}.jpg")) }

    capturing_notifications { assert_equal 8, run_job }
    assert_requested refused, times: CoverSource::LIMIT
  end

  test "Discord is told when it hasn't run for days, or ever" do
    assert_match(/never/, capturing_notifications { CoverCacheWarmJob.warn_if_overdue }.sole.description)
    run_job
    assert_empty capturing_notifications { CoverCacheWarmJob.warn_if_overdue }
    travel(4.days) { assert_equal 1, capturing_notifications { CoverCacheWarmJob.warn_if_overdue }.size }
  end
end
