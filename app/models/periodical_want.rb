# Collecting a magazine: its whole run, or a range by issue number or year,
# open at either end. Periodicals::Collect turns it into wishes on the
# issues Mark doesn't have, again each night, so a new issue joins too.
class PeriodicalWant < ApplicationRecord
  belongs_to :periodical
  has_many :issues, class_name: "PeriodicalIssue", dependent: :nullify

  # A range typed backwards is still that range.
  before_validation { self.from_value, self.to_value = to_value, from_value if from_value && to_value && from_value > to_value }

  # "the whole run", "#90 to #120", "1995 to 1999", "from #194"
  def scope_name = self.class.scope_name(from_value, to_value)

  def self.scope_name(from, to)
    return "the whole run" unless from || to

    from_name, to_name = [ from, to ].map { |v| v && (Periodicals::Run.year?(v) ? v.to_s : "##{v}") }
    return "#{from_name} to #{to_name}" if from && to

    from ? "from #{from_name}" : "up to #{to_name}"
  end

  # Stop collecting: the wishes it made go; those Mark made himself stay.
  def stop!
    transaction do
      issues.wanted.update_all(wish: nil, updated_at: Time.current)
      destroy!
    end
  end
end
