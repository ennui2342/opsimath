# eBay's four grades are too coarse to price a faded spine or a sun-faded
# strip: a minus or plus within the grade (Good−, Good+), with Claude's
# reason, moves the price a step (docs/SELLING.md, step 3; Mark,
# 2026-12-20). reassessing_since marks a book being re-graded after Mark
# corrected its faults, so the page can say its price and description are
# being redone.
class AddConditionStepToSaleItems < ActiveRecord::Migration[8.1]
  def change
    add_column :sale_items, :condition_step, :string
    add_column :sale_items, :condition_reason, :text
    add_column :sale_items, :reassessing_since, :datetime
  end
end
