require "test_helper"

# Jobs a page or a one-off starts, each run whole.
class OnDemandJobsTest < ActiveJob::TestCase
  include JobTestHelper

  test "an author's page: linked to ISFDB, and their bibliography stored" do
    author = Contributor.create!(name: "Tanith Lee")
    stub_isfdb("/authors/search", [ { external_id: "57", name: "Tanith Lee" } ])
    stub_isfdb("/authors/57", { external_id: "57", died_date: "2015-05-24", works: [ { _isfdb_title_id: 1, title: "The Birthgrave" } ] })

    AuthorBibliographyJob.perform_now(author.id)

    author.reload
    assert_equal [ "57", "2015-05-24", [ "The Birthgrave" ] ], [ author.external_ids["isfdb"], author.died_date, author.isfdb_works.map { |w| w["title"] } ]
  end

  test "a cover on a page: fetched into the cache" do
    url = "https://covers.openlibrary.org/b/id/#{SecureRandom.random_number(10**9)}-L.jpg"
    stub_request(:get, url).to_return(status: 200, body: "JPEGBYTES", headers: { "Content-Type" => "image/jpeg" })

    CoverCacheFetchJob.perform_now(url)

    assert_requested :get, url
  end

  test "wishlist cover backfill: with no Goodreads feed, the cover ISFDB has for the ISBN" do
    want = create_want(title: "Off The Feed", isbns: [ "9780765304674" ])
    stub_request(:get, /goodreads\.com/).to_return(status: 404)
    stub_isfdb("/isbn/9780765304674", [ { title: "Off The Feed", cover_url: "https://www.isfdb.org/wiki/images/x/cover.jpg" } ])
    stub_request(:get, "https://www.isfdb.org/wiki/images/x/cover.jpg")
      .to_return(status: 200, body: "isfdb-bytes", headers: { "Content-Type" => "image/jpeg" })

    assert_equal 1, MobileWishlistCoverBackfillJob.perform_now.attached
    assert_equal "isfdb-bytes", want.reload.cover_image.download
  end
end
