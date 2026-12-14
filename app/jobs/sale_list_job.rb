# One reviewed sale book onto eBay (Selling::Lister), from "List all
# ready". A failure stays on the book as its note.
class SaleListJob < ApplicationJob
  queue_as :default

  def perform(sale_item)
    Selling::Lister.new.list(sale_item)
  rescue Ebay::Error, ArgumentError => e
    sale_item.update!(note: "Not listed: #{e.message}")
  end
end
