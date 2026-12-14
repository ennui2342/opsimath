# A sale book's photos to a priced draft for Mark to review
# (Selling::Prepare), in the background so the camera page is ready for
# the next book at once.
class SaleItemPrepareJob < ApplicationJob
  queue_as :default

  def perform(sale_item) = Selling::Prepare.run(sale_item)
end
