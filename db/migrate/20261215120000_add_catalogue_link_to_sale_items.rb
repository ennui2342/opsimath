class AddCatalogueLinkToSaleItems < ActiveRecord::Migration[8.1]
  # What linking a sale to the catalogue added (Selling::CatalogueLink) —
  # its own copy, an edition, a work — so a change of printing can take
  # them away again.
  def change
    add_column :sale_items, :catalogue_link, :jsonb, null: false, default: {}
  end
end
