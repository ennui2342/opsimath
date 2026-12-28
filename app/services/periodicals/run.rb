module Periodicals
  # A magazine's run as its page shows it: issues by year, each owned,
  # wanted or a gap, narrowed to a view and a range.
  class Run
    SHOWS = { "all" => "All", "missing" => "Missing", "wanted" => "Wanted", "owned" => "Owned" }.freeze
    PICK = { "missing" => %i[missing wanted ebook], "wanted" => %i[wanted], "owned" => %i[owned ebook] }.freeze

    attr_reader :periodical, :show, :from, :to

    # `from`, `to`: issue numbers or years; "1995" is a year.
    def initialize(periodical, show: nil, from: nil, to: nil, includes: { work: { editions: :copies } })
      @periodical = periodical
      @show = SHOWS.key?(show) ? show : "all"
      @from, @to = [ from, to ].map { |v| v.to_s[/\d+/]&.to_i }
      @includes = includes
    end

    # 1995 is a year; an issue's number is never so high.
    def self.year?(bound) = bound.between?(1800, 2100)

    def issues = @issues ||= @periodical.issues.in_order.includes(@includes).to_a

    def status(issue) = (@statuses ||= issues.to_h { |i| [ i.id, i.status ] })[issue.id]

    # The run is what was sold on paper, less what he isn't interested in.
    def total = owned + wanted + missing
    def owned = count(:owned)
    def wanted = count(:wanted)
    # An issue he has only as an ebook is still a gap (Mark, 2026-12-28).
    def missing = issues.count { |i| i.paper && %i[missing ebook].include?(status(i)) }

    def shown
      @shown ||= issues.select { |i| in_range?(i) && (@show == "all" || PICK.fetch(@show).include?(status(i))) }
    end

    # -> [[year or nil, [PeriodicalIssue]]]
    def by_year = shown.chunk_while { |a, b| a.year == b.year }.map { |same| [ same.first.year, same ] }

    private

    def count(status) = issues.count { |i| status(i) == status }

    def in_range?(issue) = (@from.nil? || at_least?(issue, @from)) && (@to.nil? || at_most?(issue, @to))

    def at_least?(issue, bound) = value(issue, bound, :last)&.>=(bound)

    def at_most?(issue, bound) = value(issue, bound, :first)&.<=(bound)

    def value(issue, bound, which) = self.class.year?(bound) ? issue.year : issue.number&.scan(/\d+/)&.public_send(which)&.to_i
  end
end
