require "test_helper"

# eBay out of reach for longer than Ebay::Client's own retries: the
# nightly eBay jobs run again, and the last failure is raised, so it alerts.
class EbayTimeoutRetryTest < ActiveJob::TestCase
  include JobTestHelper

  setup do
    want = create_want(title: "Hello Summer, Goodbye", author: "Michael G. Coney")
    author_dead!(want) # so the sweep hunts it
    @book = SaleItem.create!(status: "identified", title: "Norstrilia", author: "Cordwainer Smith")
    Ebay::Client.define_method(:sleep) { |_seconds| nil }
  end

  teardown { Ebay::Client.remove_method(:sleep) }

  [ EbaySweepJob, SellingNightlyJob ].each do |job|
    test "#{job}: run again 5 minutes later, and recovers" do
      with_ebay_search do
        stub_request(:get, JobTestHelper::EBAY_SEARCH).to_timeout
        freeze_time do
          assert_enqueued_with(job:, at: 5.minutes.from_now) { job.perform_now }
        end

        stub_request(:get, JobTestHelper::EBAY_SEARCH).to_return(status: 200, body: { itemSummaries: [] }.to_json)
        assert_nothing_raised { perform_enqueued_jobs }
        assert_no_enqueued_jobs(only: job)
      end
    end

    test "#{job}: still out of reach on the third run, it fails" do
      with_ebay_search do
        stub_request(:get, JobTestHelper::EBAY_SEARCH).to_timeout
        run = job.new
        2.times { run.perform_now } # each enqueues the next
        assert_raises(Net::OpenTimeout) { run.perform_now }
        assert_requested :get, JobTestHelper::EBAY_SEARCH, times: 3 * 4
      end
    end
  end
end
