# One issue of a magazine, on file or not. Once owned or wanted it has a
# Work, whose editions are its printings; until then it's a gap.
class PeriodicalIssue < ApplicationRecord
  # ISFDB's bindings for what isn't on paper.
  NOT_PAPER = /ebook|webzine|audio|digital/i

  belongs_to :periodical
  belongs_to :work, optional: true
  belongs_to :periodical_want, optional: true # wanted by collecting the run, not by itself

  enum :wish, { wanted: "wanted", not_wanted: "not_wanted" }

  validates :title, presence: true
  validates :work_id, uniqueness: true, allow_nil: true

  scope :in_order, -> { order(Arel.sql("date IS NULL, date, id")) }
  scope :paper, -> { where(paper: true) }
  # No number of any sort read from ISFDB: known by its date alone.
  scope :unnumbered, -> { where(number: nil, volume_number: nil) }
  scope :with_publication, ->(id) { where("printings @> ?", [ { id: id.to_i } ].to_json) }

  def self.print?(binding) = !binding.to_s.match?(NOT_PAPER)

  # "Interzone #94 (April 1995)", "Analog Science Fiction and Fact, June 2000"
  def name
    return [ title, label ].compact.join(", ") if number.blank?

    "#{title} ##{number}#{" (#{label})" if label}"
  end

  def publication_ids = printings.map { |p| p["id"] }

  def paper_printings = printings.select { |p| self.class.print?(p["binding"]) }

  # Paper first, as Periodicals::Issues orders them.
  def cover_url = printings.filter_map { |p| p["cover_url"].to_s.split("|").first.presence }.first

  def year = date.to_s[/\A\d{4}/]&.to_i

  # Where it stands: :owned on paper; :wanted, :not_wanted; :ebook when
  # that's all he has, which fills no gap (Mark, 2026-12-28); :missing; or
  # :not_paper, never sold on paper, so nothing to have.
  def status
    held = work ? work.editions.select { |e| e.copies.any?(&:owned?) } : []
    return :owned if held.any? { |e| !%w[ebook audiobook].include?(e.format) }
    return wish.to_sym if wish
    return :ebook if held.any?

    paper ? :missing : :not_paper
  end

  def manual?(field) = field_sources[field.to_s] == "manual"
end
