# Mark's selling rules (docs/SELLING.md), one row: what postage to charge,
# the least a book is worth listing for, and how its price comes down
# until it sells. Pence and days.
class SellingSettings < ApplicationRecord
  self.table_name = "selling_settings"

  def self.current = first || create!

  %i[large_letter_pence small_parcel_pence minimum_pence cut_percent cut_every_days floor_percent floor_days].each do |field|
    validates field, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  end
  validates :cut_percent, :floor_percent, numericality: { less_than: 100 }
end
