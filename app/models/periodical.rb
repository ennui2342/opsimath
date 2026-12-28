# A magazine (docs/MAGAZINES.md): Interzone, Astounding / Analog. Not a
# Series, which is a story's; its issues come from ISFDB (Periodicals::Sync).
class Periodical < ApplicationRecord
  has_many :issues, class_name: "PeriodicalIssue", dependent: :destroy
  has_many :ebay_listings, dependent: :destroy
  has_one :want, class_name: "PeriodicalWant", dependent: :destroy
  belongs_to :related_periodical, class_name: "Periodical", optional: true

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
  validate :isfdb_series_are_its_own

  before_validation { self.slug = name.to_s.parameterize if slug.blank? }

  def to_param = slug

  private

  # An issue in two magazines would be owned in one and a gap in the other.
  def isfdb_series_are_its_own
    other = Periodical.where.not(id:).where("isfdb_series_ids && ARRAY[?]::integer[]", isfdb_series_ids).first if isfdb_series_ids.any?
    errors.add(:isfdb_series_ids, "are already #{other.name}'s") if other
  end
end
