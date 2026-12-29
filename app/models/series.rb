# A story's series, as ISFDB has it: the only source of them since 2026-12-29
# (docs/CATALOG.md, "Series from ISFDB"). One without an `isfdb_series_id` is
# left from the Goodreads import (GoodreadsSeriesRetirement). ISFDB files a book in one series, but a series can be part of a
# bigger one (`parent`: Cordelia Vorkosigan, in Vorkosigan Universe), which
# SeriesParents keeps.
class Series < ApplicationRecord
  has_paper_trail

  enum :status, { ongoing: "ongoing", complete: "complete" }

  belongs_to :parent, class_name: "Series", optional: true
  has_many :children, class_name: "Series", foreign_key: :parent_id, inverse_of: :parent, dependent: :nullify
  has_many :series_arcs, dependent: :destroy
  has_many :work_series, dependent: :destroy
  has_many :works, through: :work_series
  has_many :enrichment_records, as: :entity, dependent: :destroy
  has_one :series_want, dependent: :destroy

  validates :name, presence: true

  # The bigger series it's in, nearest first.
  def ancestors
    found = []
    up = parent
    while up && up != self && found.exclude?(up)
      found << up
      up = up.parent
    end
    found
  end
end
