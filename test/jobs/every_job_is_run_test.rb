require "test_helper"

# Every job must be run by some test, not only queued. WantPrintingsJob
# raised on every one of its 169 runs from 2026-11-04 to 2026-12-25: its
# only test checked that wanting a book enqueued it. A new job fails here
# until a test calls `TheJob.perform_now`.
class EveryJobIsRunTest < ActiveSupport::TestCase
  test "every job is run by a test" do
    jobs = Dir[Rails.root.join("app/jobs/**/*_job.rb")].map { |f| f.delete_prefix("#{Rails.root}/app/jobs/").delete_suffix(".rb").camelize } - %w[ApplicationJob]
    tests = (Dir[Rails.root.join("test/**/*_test.rb")] - [ __FILE__ ]).map { |f| File.read(f) }.join

    assert_operator jobs.size, :>, 20 # the glob found them
    never_run = jobs.reject { |job| tests.match?(/(?<![\w:])#{job}\.perform_now\b/) }
    assert_empty never_run, "no test runs these jobs (call JobName.perform_now in one, through its real services)"
  end
end
