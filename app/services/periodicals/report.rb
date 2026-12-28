module Periodicals
  # What in a magazine's run needs a person's eye: issues ISFDB's notes give
  # no number for, a number on two issues, and numbers in the run that no
  # issue has (one ISFDB lacks, or a note misread).
  class Report
    def initialize(periodical)
      @issues = periodical.issues.in_order.to_a
    end

    def unnumbered = @issues.select { |i| i.number.nil? && i.volume_number.nil? }

    # -> [[number, [PeriodicalIssue]]]
    def repeated = @issues.select(&:number).group_by(&:number).select { |_, same| same.many? }.to_a

    # Only for a magazine that numbers its whole run. Analog doesn't.
    def absent
      numbers = @issues.filter_map(&:number).flat_map { |n| Range.new(*n.split("-").map(&:to_i).minmax).to_a }.uniq
      numbers.any? ? (numbers.min..numbers.max).to_a - numbers : []
    end
  end
end
