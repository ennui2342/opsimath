require "test_helper"

class WantPrintingsJobTest < ActiveJob::TestCase
  test "a book just wanted is filed in its series, and its covers grouped, straight away" do
    work = Work.create!(title: "Titanium Noir", literary_form: "novel")
    work.work_contributors.create!(contributor: Contributor.create!(name: "Nick Harkaway"), role: "author")
    want = work.create_want!
    author_dead!(want, "2015") # hunted, so its covers are grouped
    # The lookup itself (KnownEditionsRefresh) is tested on its own; here it finds ISFDB's printing.
    original = KnownEditionsRefresh.method(:refresh_work)
    KnownEditionsRefresh.define_singleton_method(:refresh_work) do |w|
      w.provider_editions.create!(provider: "isfdb", provider_id: "1", title: "Titanium Noir", binding: "pb", publish_date: "2023",
                                  series_id: 77, series_name: "Titanium Noir", series_num: 1)
    end
    stub_request(:post, "#{ENV.fetch('ISFDB_ADAPTER_URL')}/series/parents").to_return(status: 200, body: { series: [ { id: 77, name: "Titanium Noir" } ] }.to_json)
    begin
      WantPrintingsJob.perform_now(want.id)
    ensure
      KnownEditionsRefresh.define_singleton_method(:refresh_work, original)
    end

    assert_equal [ [ "Titanium Noir", 1 ] ], work.work_series.reload.map { |ws| [ ws.series.name, ws.position.to_i ] }
    assert_equal "1", work.provider_editions.sole.cover_group
  end
end
