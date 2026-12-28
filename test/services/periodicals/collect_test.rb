require "test_helper"

module Periodicals
  class CollectTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    setup { @interzone = interzone } # paper #94, #95 (1995), #262 (2016); #298 an ebook

    def collect(**range) = @interzone.create_want!(range) && Collect.run(@interzone)
    def wanted = PeriodicalIssue.wanted.in_order.map(&:number)

    test "the whole run: every paper issue he hasn't got, but not one he isn't interested in" do
      Filing.own!([ issue(94) ])
      issue(95).not_wanted!
      assert_equal 1, collect
      assert_equal %w[262], wanted
      assert_equal 0, Collect.run(@interzone) # again: nothing more
      assert_equal 0, Want.count # never on the books' wishlist
    end

    test "a range by number or year, open at either end" do
      { { from_value: 95 } => %w[95 262], { to_value: 1995 } => %w[94 95], { from_value: 262, to_value: 95 } => %w[95 262] }.each do |range, numbers|
        PeriodicalWant.destroy_all
        PeriodicalIssue.update_all(wish: nil)
        collect(**range)
        assert_equal numbers, wanted, range
      end
      assert_equal [ "the whole run", "#90 to #120", "from 1995", "up to #193" ],
                   [ [ nil, nil ], [ 90, 120 ], [ 1995, nil ], [ nil, 193 ] ].map { |r| PeriodicalWant.scope_name(*r) }
    end

    test "narrowed or stopped, only the wishes it made go" do
      issue(94).wanted!
      collect
      assert_equal %w[94 95 262], wanted
      @interzone.want.update!(from_value: 200)
      Collect.run(@interzone)
      assert_equal %w[94 262], wanted
      @interzone.want.stop!
      assert_equal %w[94], wanted
    end

    test "the nightly job wants an issue ISFDB adds, and an ebook he has is still a gap" do
      Filing.own!([ issue(95) ])
      issue(95).work.editions.sole.update!(format: "ebook")
      collect(from_value: 95)
      assert_equal :wanted, issue(95).status
      pubs = PeriodicalTestHelper::RUN.map { |p| magazine_pub(*p) } + [ magazine_pub(9, "March 2026", "2026-03", "#306") ]
      stub_isfdb("/magazines/25495/issues", { id: 25495, name: "Interzone", publications: pubs })
      PeriodicalSyncJob.perform_now
      assert_equal %w[95 262 306], wanted
    end
  end
end
