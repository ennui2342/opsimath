# The book's rating and review — one per work, revised over rereads, the
# definitive view of the book; each Reading keeps its own rating and notes
# (docs/DATA_MODEL.md, "Review"). A review can be a rating alone: the
# first rated read creates it that way (Reading#rate_the_book).
class Review < ApplicationRecord
  # Full history: reviews are written in opsimath now (docs/CATALOG.md).
  has_paper_trail

  enum :status, { draft: "draft", published: "published" }

  belongs_to :work

  validates :work_id, uniqueness: true
  validates :rating, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 5 }, allow_nil: true

  class Clash < StandardError; end

  def written? = text.present?

  # When two records of one book become one (WorkMerge, WorkRemoval), so do
  # their reviews: the written one is kept, and a blank rating is filled
  # from the other. Two written reviews are refused — one would be lost.
  def self.combine(from:, into:)
    theirs = from.review
    return unless theirs

    mine = into.review
    return theirs.update!(work: into) unless mine
    raise Clash, "both “#{into.title}” and “#{from.title}” have a written review — combine them by hand first" if mine.written? && theirs.written?

    kept, other = theirs.written? ? [ theirs, mine ] : [ mine, theirs ]
    kept.rating ||= other.rating
    other.destroy!
    kept.update!(work: into)
  end
end
