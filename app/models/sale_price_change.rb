# One price a sale item was listed at, and why: "starting price", "cut
# after 14 days", "set by hand" (docs/SELLING.md).
class SalePriceChange < ApplicationRecord
  belongs_to :sale_item
end
