# One reviewed sale book onto eBay (Selling::Lister), from "List all
# ready". eBay refuses a call now and then: the book is tried again, the
# listing carrying on from the step it reached, a few times over the next
# hour; still refused, the reason stays on it as its note.
class SaleListJob < ApplicationJob
  queue_as :default

  retry_on Ebay::Error, wait: 15.minutes, attempts: 5 do |job, error|
    job.arguments.first.update!(note: "Not listed: #{error.message}")
  end

  def perform(sale_item)
    return if sale_item.status == "listed"

    Selling::Lister.new.list(sale_item)
  rescue ArgumentError => e
    sale_item.update!(note: "Not listed: #{e.message}")
  end
end
