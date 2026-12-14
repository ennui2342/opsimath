# A book Mark is selling — a duplicate, or a copy replaced by a better
# edition (docs/SELLING.md). Stock, not the collection: it links to the
# catalogued work (and the copy it was) when there is one, but is never
# itself part of the catalogue.
#
# Its life: photographed (photos taken, nothing read yet) → identified
# (Claude has read the photos and opsimath has found the printing, graded
# it and priced it) → listed on eBay → sold → posted. Off the main path:
# `donate` (worth less than the minimum, or at its floor too long),
# `withdrawn` (Mark took it off sale), `problem` (something needs him: the
# note says what).
class SaleItem < ApplicationRecord
  STATUSES = %w[photographed identified listed sold posted donate withdrawn problem].freeze
  # eBay's book conditions (Inventory API enum => what Mark sees)
  CONDITIONS = { "like_new" => "Like New", "very_good" => "Very Good", "good" => "Good", "acceptable" => "Acceptable" }.freeze
  POSTAGE_CLASSES = { "large_letter" => "Large Letter", "small_parcel" => "Small parcel", "bespoke" => "Set by hand" }.freeze

  belongs_to :work, optional: true
  belongs_to :copy, optional: true
  has_many_attached :photos
  has_many :price_changes, -> { order(:created_at) }, class_name: "SalePriceChange", dependent: :destroy
  has_many :ebay_listings, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :condition, inclusion: { in: CONDITIONS.keys }, allow_nil: true
  validates :postage_class, inclusion: { in: POSTAGE_CLASSES.keys }, allow_nil: true

  scope :to_review, -> { where(status: %w[photographed identified problem]) }
  scope :on_sale, -> { where(status: "listed") }
  scope :to_post, -> { where(status: "sold") }

  def identified? = provider_id.present?

  # Ready to list: a printing, a condition, a description, a price and a
  # postage charge.
  def ready? = identified? && condition && description.present? && price.to_i.positive? && postage_charge

  def display_title = title.presence || reading["title"].presence || "Book ##{id}"

  # What the buyer pays for postage, in pence: the class's rate, or the
  # figure Mark set for a bespoke one.
  def postage_charge(settings = SellingSettings.current)
    case postage_class
    when "large_letter" then settings.large_letter_pence
    when "small_parcel" then settings.small_parcel_pence
    when "bespoke" then postage_pence
    end
  end

  def at_floor? = price && floor_price && price <= floor_price

  # A new price, recorded with why.
  def reprice!(pence, reason:, now: Time.current)
    return if pence == price

    transaction do
      update!(price: pence, price_changed_at: now, at_floor_since: (floor_price && pence <= floor_price) ? (at_floor_since || now) : nil)
      price_changes.create!(price: pence, reason:)
    end
  end

  def ebay_condition = condition && { "like_new" => "LIKE_NEW", "very_good" => "USED_VERY_GOOD",
                                      "good" => "USED_GOOD", "acceptable" => "USED_ACCEPTABLE" }[condition]
end
