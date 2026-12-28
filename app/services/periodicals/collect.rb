module Periodicals
  # Turns a PeriodicalWant into wishes: every paper issue in its range that
  # Mark hasn't got and has said nothing about is wanted. "Not interested"
  # keeps an issue out for good. Nightly from Periodicals::Sync, and when
  # anything on the magazine's page changes.
  class Collect
    # -> number of issues newly wanted
    def self.run(periodical)
      want = periodical.reload_want or return 0

      PeriodicalIssue.transaction do
        in_scope = Run.new(periodical, from: want.from_value, to: want.to_value).shown
        # The range narrowed: what it wanted outside goes.
        want.issues.wanted.where.not(id: in_scope.map(&:id)).update_all(wish: nil, periodical_want_id: nil, updated_at: Time.current)
        gaps = in_scope.select { |i| i.paper && i.wish.nil? && %i[missing ebook].include?(i.status) }
        PeriodicalIssue.where(id: gaps.map(&:id)).update_all(wish: "wanted", periodical_want_id: want.id, updated_at: Time.current)
      end
    end
  end
end
