# Mark's existing eBay listings brought under opsimath's price cuts
# (Selling::Import), from Settings → Selling.
class SaleImportJob < ApplicationJob
  queue_as :default

  def perform
    count = Selling::Import.run
    CatalogueEvent.record(kind: "sales_imported", origin: "selling", summary: "Brought #{count} eBay #{'listing'.pluralize(count)} into selling")
  end
end
