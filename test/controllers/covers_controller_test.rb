require "test_helper"

class CoversControllerTest < ActionDispatch::IntegrationTest
  include JobTestHelper
  include ImageBackupTestHelper

  setup do
    sign_in_as users(:one)
    @dir = Dir.mktmpdir
    @was = ENV["COVER_CACHE_DIR"]
    ENV["COVER_CACHE_DIR"] = @dir
    @url = "https://www.isfdb.org/wiki/images/8/81/BKTG00707.jpg"
  end

  teardown do
    ENV["COVER_CACHE_DIR"] = @was
    FileUtils.remove_entry(@dir)
  end

  test "a cached cover is served from disk, cacheable" do
    HasCoverImage.cache_write(@url, "JPEGBYTES", "BKTG00707.jpg", "image/jpeg")

    get cover_url(u: @url)

    assert_response :success
    assert_equal "JPEGBYTES", response.body
    assert_equal "image/jpeg", response.media_type
    assert_match(/max-age=\d{8}, public/, response.headers["Cache-Control"]) # a year
  end

  test "an ISFDB cover comes from its image backups, or is pending: ISFDB itself is never asked" do
    with_image_backups do
      assert_no_enqueued_jobs { get cover_url(u: @url) }
      assert_response :success
      assert_equal "image/svg+xml", response.media_type
      assert_match(/aria-label="Cover pending"/, response.body)
      assert_match(/max-age=3600/, response.headers["Cache-Control"])
      assert_nil HasCoverImage.fetch_image(@url)

      install_images("8", { "8/81/BKTG00707.jpg" => ImageBackupTestHelper::JPEG })
      get cover_url(u: @url)
      assert_equal [ "image/jpeg", ImageBackupTestHelper::JPEG ], [ response.media_type, response.body ]
    end
  end

  test "a cover not cached yet: the browser goes to the provider while it's fetched into the cache" do
    @url = "https://covers.openlibrary.org/b/id/707-L.jpg"
    assert_enqueued_with(job: CoverCacheFetchJob, args: [ @url ]) { get cover_url(u: @url) }
    assert_redirected_to @url

    stub_request(:get, @url).to_return(status: 200, body: "JPEGBYTES", headers: { "Content-Type" => "image/jpeg" })
    perform_enqueued_jobs
    assert HasCoverImage.cached?(@url)
  end

  test "only known cover hosts: not an open proxy" do
    get cover_url(u: "http://169.254.169.254/latest/meta-data")
    assert_response :bad_request
  end

  test "cover_src goes through the proxy for a known host, and leaves anything else" do
    helper = ApplicationController.helpers
    assert_equal "/cover?u=#{CGI.escape(@url)}", helper.cover_src(@url)
    assert_equal "/rails/active_storage/x.jpg", helper.cover_src("/rails/active_storage/x.jpg")
    assert_nil helper.cover_src("")
  end

  test "a cover whose picture has changed gets a new address, as browsers keep the old one a year" do
    helper = ApplicationController.helpers
    address = -> { Current.cover_versions = nil; helper.cover_src(@url) }
    2.times { HasCoverImage.cache_write(@url, "PAGE", "x.png", "image/png") }
    first = address.()
    assert_equal "/cover?u=#{CGI.escape(@url)}", first

    HasCoverImage.cache_write(@url, "COVER", "x.jpg", "image/jpeg")
    second = address.()
    assert_match(/&v=\h{8}\z/, second)
    get second
    assert_equal "COVER", response.body

    HasCoverImage.cache_write(@url, "NEWER", "x.jpg", "image/jpeg")
    assert_not_includes [ first, second ], address.()
  end

  test "a cover we hold is served whatever site it's from; cover_src sends it here" do
    url = "https://www.bookscans.com/x.jpg"
    get cover_url(u: url)
    assert_response :bad_request
    assert_equal url, ApplicationController.helpers.cover_src(url)

    HasCoverImage.cache_write(url, "JPEGBYTES", "x.jpg", "image/jpeg")
    get ApplicationController.helpers.cover_src(url)
    assert_equal "JPEGBYTES", response.body
  end
end
